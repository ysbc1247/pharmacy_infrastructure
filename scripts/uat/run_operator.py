#!/usr/bin/env python3
"""Launch the protected one-off operator, with an independent main recovery deadline."""
import argparse
from datetime import datetime, timedelta, timezone
import json
import os
import re
import time
import uuid
from urllib.request import urlopen

import boto3

ACCOUNT = "876340401311"
REGION = "ap-northeast-2"
CLUSTER = "pharmnote-prototype"
GROUP = f"{CLUSTER}-uat"


def require(value, message):
    if not value:
        raise RuntimeError(message)


def wait_main(ecs):
    limit = time.monotonic() + 300
    while time.monotonic() < limit:
        main = ecs.describe_services(cluster=CLUSTER, services=["backend"])["services"][0]
        if main["desiredCount"] == main["runningCount"] == 1 and main["pendingCount"] == 0:
            try:
                with urlopen("https://api.pharm-note.com/actuator/health/readiness", timeout=10) as response:
                    if response.status == 200 and json.load(response).get("status") == "UP":
                        return
            except (OSError, ValueError):
                pass
        time.sleep(5)
    raise RuntimeError("Main recovery is not healthy; independent recovery schedule has been retained")


def verify_standalone_runtime(ecs):
    response = ecs.describe_services(cluster=CLUSTER, services=["backend"])
    require(not response.get("failures") and len(response.get("services", [])) == 1,
            "Main runtime identity is unavailable")
    main = response["services"][0]
    definitions = {main["taskDefinition"]} | {d["taskDefinition"] for d in main.get("deployments", [])}
    for definition in definitions:
        task = ecs.describe_task_definition(taskDefinition=definition)["taskDefinition"]
        require(not any(c["name"] == "uat-backend" for c in task["containerDefinitions"]),
                "A shared UAT task is still deployed or draining; complete main-only recovery before legacy operations")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare-main-role", "clone", "promote", "rollback", "start", "stop"])
    parser.add_argument("--clone-id", required=True)
    parser.add_argument("--operator-digest", required=True)
    parser.add_argument("--image-digest", default="")
    parser.add_argument("--minutes", type=int, default=60)
    args = parser.parse_args()
    require(re.fullmatch(r"[a-z0-9][a-z0-9_-]{7,63}", args.clone_id), "Invalid generation")
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", args.operator_digest), "Operator must use a pinned digest")
    session = boto3.Session(region_name=REGION)
    require(session.client("sts").get_caller_identity()["Account"] == ACCOUNT, "Wrong AWS account")
    ecs, scheduler = session.client("ecs"), session.client("scheduler")
    template = ecs.describe_task_definition(taskDefinition=f"{GROUP}-operator")["taskDefinition"]
    require(template["family"] == f"{GROUP}-operator" and len(template["containerDefinitions"]) == 1, "Unexpected operator template")
    container = template["containerDefinitions"][0]
    require(container["name"] == "operator", "Unexpected operator container")
    configured = {item["name"]: item["value"] for item in container["environment"]}
    require(configured.get("UAT_RETIRED", "false") == "false",
            "UAT is retired. Runtime and lifecycle operations require an explicit reviewed reactivation")
    require(configured.get("UAT_CLONE_ID") == args.clone_id, "Apply the requested file generation before operating on it")
    require(configured.get("UAT_SHARED_TASK_ENABLED", "false") == "false",
            "UAT shares the main task. Disable shared routing/task mode and verify both backends stopped before legacy lifecycle operations")
    verify_standalone_runtime(ecs)
    container["image"] = f"{ACCOUNT}.dkr.ecr.{REGION}.amazonaws.com/{GROUP}-operator@{args.operator_digest}"
    allowed = ecs.meta.service_model.operation_model("RegisterTaskDefinition").input_shape.members
    definition = ecs.register_task_definition(**{key: value for key, value in template.items() if key in allowed})["taskDefinition"]["taskDefinitionArn"]
    network = ecs.describe_services(cluster=CLUSTER, services=["backend-uat"])["services"][0]["networkConfiguration"]
    command = [args.action, "--clone-id", args.clone_id]
    overrides = []
    operation = "uat-" + uuid.uuid4().hex
    recovery = None
    task = None
    if args.action == "start":
        require(re.fullmatch(r"sha256:[0-9a-f]{64}", args.image_digest) and 2 <= args.minutes <= 240, "Invalid image or session duration")
        command += ["--image-digest", args.image_digest, "--minutes", str(args.minutes)]
    if args.action == "clone":
        users = os.environ.get("UAT_ALLOWED_USER_IDS", "")
        require(users and all(str(uuid.UUID(value)) == value for value in users.split(",")), "Approved tester UUIDs are required")
        wait_main(ecs)
        recovery = "recover-" + uuid.uuid4().hex
        deadline = (datetime.now(timezone.utc) + timedelta(minutes=10)).strftime("%Y-%m-%dT%H:%M:%S")
        target = {"Arn": "arn:aws:scheduler:::aws-sdk:ecs:updateService", "RoleArn": f"arn:aws:iam::{ACCOUNT}:role/{GROUP}-main-recovery", "Input": json.dumps({"Cluster": CLUSTER, "Service": "backend", "DesiredCount": 1}), "RetryPolicy": {"MaximumEventAgeInSeconds": 86400, "MaximumRetryAttempts": 185}}
        scheduler.create_schedule(Name=recovery, GroupName=GROUP, ScheduleExpression=f"at({deadline})", ScheduleExpressionTimezone="UTC", FlexibleTimeWindow={"Mode": "OFF"}, ActionAfterCompletion="DELETE", State="ENABLED", Target=target, ClientToken=recovery)
        saved = scheduler.get_schedule(Name=recovery, GroupName=GROUP)
        require(saved["State"] == "ENABLED" and saved["ScheduleExpression"] == f"at({deadline})" and saved["Target"]["RoleArn"] == target["RoleArn"] and json.loads(saved["Target"]["Input"]) == json.loads(target["Input"]), "Main recovery schedule did not verify")
        overrides = [{"name": "MAIN_RECOVERY_SCHEDULE", "value": recovery}, {"name": "UAT_ALLOWED_USER_IDS", "value": users}]
    try:
        launched = ecs.run_task(cluster=CLUSTER, taskDefinition=definition, launchType="FARGATE", networkConfiguration=network, clientToken=operation, startedBy=operation[:36], overrides={"containerOverrides": [{"name": "operator", "command": command, "environment": overrides}]})
        require(not launched.get("failures") and len(launched.get("tasks", [])) == 1, "Operator could not start")
        task = launched["tasks"][0]["taskArn"]
        print(json.dumps({"operation": args.action, "cloneId": args.clone_id, "taskArn": task}), flush=True)
        limit = time.monotonic() + 1200
        while time.monotonic() < limit:
            state = ecs.describe_tasks(cluster=CLUSTER, tasks=[task])["tasks"][0]
            if state["lastStatus"] == "STOPPED":
                task = None
                result = next((item for item in state["containers"] if item["name"] == "operator"), {})
                require(result.get("exitCode") == 0, "Operator failed; inspect the sanitized operator log and generation journal")
                print(json.dumps({"operation": args.action, "cloneId": args.clone_id, "exitCode": 0}), flush=True)
                return
            time.sleep(5)
        raise RuntimeError("Operator exceeded its bounded completion wait")
    finally:
        try:
            if task:
                ecs.stop_task(cluster=CLUSTER, task=task, reason="Protected UAT operation runner ended")
        finally:
            # Recovery remains necessary even if StopTask itself fails or times out.
            if recovery:
                ecs.update_service(cluster=CLUSTER, service="backend", desiredCount=1)
                wait_main(ecs)
                try:
                    scheduler.delete_schedule(Name=recovery, GroupName=GROUP)
                except scheduler.exceptions.ResourceNotFoundException:
                    pass


if __name__ == "__main__":
    main()
