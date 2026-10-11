#!/usr/bin/env python3
"""Deploy the reviewed main-only task and permanently retire UAT compute."""
import argparse
import copy
import json
import re
import time
from urllib.request import urlopen

import boto3

from deploy_shared import ACCOUNT, CLUSTER, CONTROL, REGION, REPOSITORY, containers, env, ready, require


def main_only(task):
    apps = containers(task)
    require(set(apps) == {"backend", "rds-tunnel"}, "Main-only task must contain no UAT or gateway")
    require(env(apps["backend"]).get("APP_ENVIRONMENT") == "main" and
            env(apps["backend"]).get("SPRING_LIQUIBASE_ENABLED") == "false",
            "Main-only task must retain restricted main runtime without migrations")
    require(not any("uat" in v["name"] for v in task.get("volumes", [])), "UAT file mounts must be absent")
    require(not any("/uat/" in s["valueFrom"] for s in apps["backend"].get("secrets", [])),
            "UAT credentials must be absent")
    return apps["backend"]


def render(template, active, fallback):
    request = copy.deepcopy(template)
    require(request["family"] == f"{CLUSTER}-backend" and request["cpu"] == "512" and
            request["memory"] == "2048", "Main requires approved 512 CPU/2048 MiB capacity")
    backend = main_only(request)
    require(backend.get("memory") == 1792, "Main container requires its approved 1792 MiB limit")
    image = containers(active)["backend"]["image"]
    require(re.fullmatch(re.escape(REPOSITORY) + r"@sha256:[0-9a-f]{64}", image),
            "Preserve the immutable deployed main image")
    require(fallback.get("status") == "ACTIVE" and fallback["family"] == request["family"] and
            main_only(fallback)["image"] == image,
            "Recovery must use an active main-only revision of the same reviewed image")
    backend["image"] = image
    for key in ("taskDefinitionArn", "revision", "status", "requiresAttributes", "compatibilities",
                "registeredAt", "registeredBy", "deregisteredAt"):
        request.pop(key, None)
    return request


def public_ready():
    with urlopen("https://api.pharm-note.com/actuator/health/readiness", timeout=15) as response:
        require(response.status == 200 and json.load(response).get("status") == "UP", "Main public readiness failed")


def wait_ready(ecs, definition):
    deadline = time.monotonic() + 900
    while time.monotonic() < deadline:
        state = ecs.describe_services(cluster=CLUSTER, services=["backend"])["services"][0]
        require(state["taskDefinition"] == definition and
                not any(d.get("rolloutState") == "FAILED" for d in state["deployments"]),
                "Main-only rollout failed or rolled back")
        if ready(ecs, definition, {"backend"}):
            public_ready()
            return
        time.sleep(10)
    raise RuntimeError("Main-only rollout exceeded 15 minutes")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rollback-task-definition", required=True)
    args = parser.parse_args()
    require(re.fullmatch(rf"arn:aws:ecs:{REGION}:{ACCOUNT}:task-definition/{CLUSTER}-backend:[0-9]+",
                         args.rollback_task_definition), "Use an exact main-only recovery task ARN")
    session = boto3.Session(region_name=REGION)
    require(session.client("sts").get_caller_identity()["Account"] == ACCOUNT, "Wrong AWS account")
    ecs, ssm, ecr = (session.client(name) for name in ("ecs", "ssm", "ecr"))
    services = ecs.describe_services(cluster=CLUSTER, services=["backend", "backend-uat"])
    require(not services.get("failures") and len(services["services"]) == 2, "Expected services are absent")
    services = {s["serviceName"]: s for s in services["services"]}
    legacy = services["backend-uat"]
    require(all(legacy[k] == 0 for k in ("desiredCount", "runningCount", "pendingCount")),
            "Standalone UAT must be stopped before retirement")
    current = services["backend"]
    require(current["desiredCount"] == current["runningCount"] == 1 and current["pendingCount"] == 0 and
            len(current["deployments"]) == 1 and current["deployments"][0].get("rolloutState") == "COMPLETED",
            "Main must be stable before retirement")
    operator = ecs.describe_task_definition(taskDefinition=f"{CLUSTER}-uat-operator")["taskDefinition"]
    require(env(operator["containerDefinitions"][0]).get("UAT_RETIRED") == "true",
            "Apply the permanent UAT retirement guard first")
    active = ecs.describe_task_definition(taskDefinition=current["taskDefinition"])["taskDefinition"]
    template = ecs.describe_task_definition(taskDefinition=f"{CLUSTER}-backend")["taskDefinition"]
    fallback = ecs.describe_task_definition(taskDefinition=args.rollback_task_definition)["taskDefinition"]
    request = render(template, active, fallback)
    digest = containers(request)["backend"]["image"].split("@", 1)[1]
    scan = ecr.describe_image_scan_findings(repositoryName=f"{CLUSTER}-backend", imageId={"imageDigest": digest})
    counts = scan.get("imageScanFindings", {}).get("findingSeverityCounts", {})
    require(scan.get("imageScanStatus", {}).get("status") == "COMPLETE" and
            counts.get("HIGH", 0) == counts.get("CRITICAL", 0) == 0, "Main image scan has not passed")
    definition = ecs.register_task_definition(**request)["taskDefinition"]["taskDefinitionArn"]
    control = {"state": "retiring", "runtimeMode": "main-only", "taskDefinition": definition,
               "previousTaskDefinition": current["taskDefinition"], "verified": False}
    ssm.put_parameter(Name=CONTROL, Value=json.dumps(control), Type="String", Overwrite=True)
    try:
        ecs.update_service(cluster=CLUSTER, service="backend", taskDefinition=definition, desiredCount=1,
                           availabilityZoneRebalancing="DISABLED", deploymentConfiguration={
                               "minimumHealthyPercent": 0, "maximumPercent": 100,
                               "deploymentCircuitBreaker": {"enable": True, "rollback": False}})
        wait_ready(ecs, definition)
    except BaseException:
        # Shared-task credentials/mount permissions have been removed. Never
        # recover to that shared revision and silently reactivate UAT.
        ecs.update_service(cluster=CLUSTER, service="backend", taskDefinition=args.rollback_task_definition,
                           desiredCount=1)
        wait_ready(ecs, args.rollback_task_definition)
        control.update(state="retired", taskDefinition=args.rollback_task_definition, verified=True,
                       recovery=True, memory=fallback["memory"])
        ssm.put_parameter(Name=CONTROL, Value=json.dumps(control), Type="String", Overwrite=True)
        raise
    ecs.update_service(cluster=CLUSTER, service="backend", deploymentConfiguration={
        "minimumHealthyPercent": 0, "maximumPercent": 100,
        "deploymentCircuitBreaker": {"enable": True, "rollback": True}})
    control.update(state="retired", verified=True, memory="2048")
    ssm.put_parameter(Name=CONTROL, Value=json.dumps(control), Type="String", Overwrite=True)
    print(json.dumps(control))


if __name__ == "__main__":
    main()
