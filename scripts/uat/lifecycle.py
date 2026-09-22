"""UAT compute operations run in the same protected operator and database lock as cloning."""
from datetime import datetime, timedelta, timezone
import json
import os
import re
import secrets
import time
from urllib.request import urlopen

from database import MAIN, MAIN_ROLE, UAT, UAT_ROLE, connect, marker, require

GROUP = "pharmnote-prototype-uat"
CONTROL = "/pharmnote-prototype/uat/control"
REPOSITORY = "876340401311.dkr.ecr.ap-northeast-2.amazonaws.com/pharmnote-prototype-backend"
STOP_ROLE = "arn:aws:iam::876340401311:role/pharmnote-prototype-uat-scheduled-stop"


def service(operator, name):
    response = operator.ecs.describe_services(cluster=operator.cluster, services=[name])
    require(not response.get("failures") and len(response["services"]) == 1, "Expected service is absent")
    return response["services"][0]


def environment(container):
    return {item["name"]: item["value"] for item in container.get("environment", [])}


def verify_main(operator):
    current = service(operator, "backend")
    require(current["desiredCount"] == current["runningCount"] == 1 and current["pendingCount"] == 0, "Main service is not stable")
    require(all(deployment["rolloutState"] == "COMPLETED" for deployment in current["deployments"]), "Main is deploying")
    task = operator.ecs.describe_task_definition(taskDefinition=current["taskDefinition"])["taskDefinition"]
    backend = next(container for container in task["containerDefinitions"] if container["name"] == "backend")
    env = environment(backend)
    expected = {"APP_ENVIRONMENT": "main", "DB_RUNTIME_ENFORCE": "true", "DB_EXPECTED_NAME": MAIN, "DB_EXPECTED_USERNAME": MAIN_ROLE, "SPRING_LIQUIBASE_ENABLED": "false"}
    require(all(env.get(key) == value for key, value in expected.items()), "Deploy the isolated main runtime before starting UAT")
    values = {item["name"]: item["valueFrom"] for item in backend.get("secrets", [])}
    for name in ("DB_USERNAME", "DB_PASSWORD"):
        require(values.get(name) == f"arn:aws:ssm:ap-northeast-2:876340401311:parameter/pharmnote-prototype/main/runtime/{name}", "Main still has owner credentials")
    require(not any(name.startswith("DB_MIGRATION_") and name != "DB_MIGRATION_CONTEXTS" for name in env | values), "Migration credentials must not enter the app")


def verify_generation(operator, admin):
    manifest = json.loads(operator.get(f"{operator.prefix}/manifest") or "{}")
    require(manifest.get("verified") and manifest.get("state") == "active" and manifest.get("cloneId") == operator.clone_id, "Generation has not been promoted")
    active = marker(admin, UAT)
    require(active and active.get("cloneId") == operator.clone_id and active["oid"] == manifest["candidateOid"], "Active database identity differs from the manifest")
    require(active.get("authNotBefore") == manifest["authNotBefore"] == operator.get(f"{operator.prefix}/UAT_AUTH_NOT_BEFORE"), "Authentication generation differs")
    for role, other in ((UAT_ROLE, MAIN), (MAIN_ROLE, UAT)):
        require(not admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')", (role, other)).fetchone()[0], "Runtime database access crosses environments")
    for name in ("AUTH_JWT_SECRET", "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64"):
        value = operator.get(f"{operator.prefix}/{name}")
        require(value and value != operator.credentials[name], "UAT cryptographic material is not isolated")


def create_stop(operator, minutes):
    require(2 <= minutes <= 240, "Testing sessions must be between 2 and 240 minutes")
    require(os.environ["UAT_STOP_ROLE"] == STOP_ROLE, "Unexpected stop role")
    scheduler = operator.session.client("scheduler")
    name = "stop-" + secrets.token_hex(12)
    deadline = (datetime.now(timezone.utc) + timedelta(minutes=minutes)).replace(microsecond=0)
    expression = f"at({deadline.strftime('%Y-%m-%dT%H:%M:%S')})"
    target = {"Arn": "arn:aws:scheduler:::aws-sdk:ecs:updateService", "RoleArn": STOP_ROLE, "Input": json.dumps({"Cluster": operator.cluster, "Service": "backend-uat", "DesiredCount": 0}), "RetryPolicy": {"MaximumEventAgeInSeconds": 86400, "MaximumRetryAttempts": 185}}
    scheduler.create_schedule(Name=name, GroupName=GROUP, ScheduleExpression=expression, ScheduleExpressionTimezone="UTC", FlexibleTimeWindow={"Mode": "OFF"}, ActionAfterCompletion="DELETE", State="ENABLED", Target=target, ClientToken=name)
    saved = scheduler.get_schedule(Name=name, GroupName=GROUP)
    require(saved["State"] == "ENABLED" and saved["ScheduleExpression"] == expression and saved.get("ScheduleExpressionTimezone", "UTC") == "UTC" and saved["FlexibleTimeWindow"]["Mode"] == "OFF", "Stop schedule did not verify")
    require(saved["Target"]["Arn"] == target["Arn"] and saved["Target"]["RoleArn"] == STOP_ROLE and json.loads(saved["Target"]["Input"]) == json.loads(target["Input"]), "Stop target did not verify")
    return name, deadline


def register_backend(operator, digest):
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", digest or ""), "A pinned backend image digest is mandatory")
    ecr = operator.session.client("ecr")
    images = ecr.describe_images(repositoryName="pharmnote-prototype-backend", imageIds=[{"imageDigest": digest}])["imageDetails"]
    require(len(images) == 1 and images[0]["imageDigest"] == digest, "Backend image digest is absent")
    scan = ecr.describe_image_scan_findings(repositoryName="pharmnote-prototype-backend", imageId={"imageDigest": digest})
    counts = scan.get("imageScanFindings", {}).get("findingSeverityCounts", {})
    require(scan.get("imageScanStatus", {}).get("status") == "COMPLETE" and counts.get("HIGH", 0) == counts.get("CRITICAL", 0) == 0, "Backend image has not passed its vulnerability scan")
    template = operator.ecs.describe_task_definition(taskDefinition=os.environ["UAT_TEMPLATE_TASK_DEFINITION"])["taskDefinition"]
    require(template["family"] == "pharmnote-prototype-uat-backend", "Unexpected UAT task family")
    require(len(template["containerDefinitions"]) == 1, "Unexpected UAT sidecar")
    backend = template["containerDefinitions"][0]
    env = environment(backend)
    require(backend["name"] == "backend" and env.get("APP_ENVIRONMENT") == "uat" and env.get("UAT_CLONE_ID") == operator.clone_id and env.get("DB_EXPECTED_NAME") == UAT and env.get("DB_EXPECTED_USERNAME") == UAT_ROLE and env.get("SPRING_LIQUIBASE_ENABLED") == "false", "UAT template does not match the active database")
    expected_prefix = f"arn:aws:ssm:ap-northeast-2:876340401311:parameter{operator.prefix}/"
    expected_secrets = {"DB_USERNAME", "DB_PASSWORD", "AUTH_JWT_SECRET", "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64", "UAT_AUTH_NOT_BEFORE", "UAT_ALLOWED_USER_IDS"}
    require({item["name"] for item in backend.get("secrets", [])} == expected_secrets and len(backend["secrets"]) == len(expected_secrets), "Task is missing its generation credentials")
    require(all(item["valueFrom"] == expected_prefix + item["name"] for item in backend["secrets"]), "Task contains a secret outside its generation")
    backend["image"] = f"{REPOSITORY}@{digest}"
    allowed = operator.ecs.meta.service_model.operation_model("RegisterTaskDefinition").input_shape.members
    request = {key: value for key, value in template.items() if key in allowed}
    return operator.ecs.register_task_definition(**request)["taskDefinition"]["taskDefinitionArn"]


def start(operator, digest, minutes):
    with operator.lock() as admin:
        verify_main(operator)
        verify_generation(operator, admin)
        operator.capacity()
        current = json.loads(operator.get(CONTROL) or "{}")
        require(current.get("cloneId") == operator.clone_id and current.get("state") in ("stopped", "running"), "UAT control state needs recovery before start")
        task = register_backend(operator, digest)
        stop_name, deadline = create_stop(operator, minutes)
        state = {"state": "starting", "cloneId": operator.clone_id, "taskDefinition": task, "imageDigest": digest, "stopSchedule": stop_name, "stopAt": deadline.isoformat(), "verified": True}
        operator.replace_json(CONTROL, state)
        try:
            # The replacement stop is already durable. Remove only the recorded preceding deadline.
            old_stop = current.get("stopSchedule")
            if old_stop:
                require(re.fullmatch(r"stop-[0-9a-f]{24}", old_stop), "Unexpected prior stop schedule")
                try:
                    operator.session.client("scheduler").delete_schedule(Name=old_stop, GroupName=GROUP)
                except operator.session.client("scheduler").exceptions.ResourceNotFoundException:
                    pass
            operator.ecs.update_service(cluster=operator.cluster, service="backend-uat", taskDefinition=task, desiredCount=1)
            limit = min(time.monotonic() + 420, time.monotonic() + (deadline - datetime.now(timezone.utc)).total_seconds() - 10)
            while time.monotonic() < limit:
                current_service = service(operator, "backend-uat")
                if current_service["runningCount"] == 1 and current_service["pendingCount"] == 0 and len(current_service["deployments"]) == 1 and current_service["deployments"][0].get("rolloutState") == "COMPLETED" and current_service["taskDefinition"] == task:
                    try:
                        with urlopen("https://uat-api.pharm-note.com/actuator/health/readiness", timeout=10) as response:
                            if response.status == 200 and json.load(response).get("status") == "UP":
                                state["state"] = "running"
                                operator.replace_json(CONTROL, state)
                                print(json.dumps(state))
                                return
                    except (OSError, ValueError):
                        pass
                if any(item.get("rolloutState") == "FAILED" for item in current_service["deployments"]):
                    break
                time.sleep(5)
            raise RuntimeError("UAT did not become healthy within its bounded start window")
        except BaseException:
            operator.ecs.update_service(cluster=operator.cluster, service="backend-uat", desiredCount=0)
            state["state"] = "failed-start"
            operator.replace_json(CONTROL, state)
            raise


def stop(operator):
    with operator.lock():
        operator.ecs.update_service(cluster=operator.cluster, service="backend-uat", desiredCount=0)
        operator.wait_stopped("backend-uat")
        state = json.loads(operator.get(CONTROL) or "{}")
        require(state.get("cloneId") == operator.clone_id, "Stopped service, but the control generation differs; inspect before further action")
        state["state"] = "stopped"
        operator.replace_json(CONTROL, state)
        print(json.dumps(state))
