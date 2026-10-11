#!/usr/bin/env python3
"""Adopt a reviewed shared-task template within the approved 0.5-vCPU/2-GiB budget."""
import copy
import json
import re
import time
from urllib.request import urlopen

import boto3

ACCOUNT = "876340401311"
REGION = "ap-northeast-2"
CLUSTER = "pharmnote-prototype"
CONTROL = f"/{CLUSTER}/uat/control"
REPOSITORY = f"{ACCOUNT}.dkr.ecr.{REGION}.amazonaws.com/{CLUSTER}-backend"


def require(value, message):
    if not value:
        raise RuntimeError(message)


def containers(task):
    return {item["name"]: item for item in task["containerDefinitions"]}


def env(container):
    return {item["name"]: item["value"] for item in container.get("environment", [])}


def render(template, active, manifest):
    """Preserve the deployed main image; UAT is pinned in the reviewed template."""
    request = copy.deepcopy(template)
    apps = containers(request)
    require(request["family"] == f"{CLUSTER}-backend" and
            request["cpu"] == "512" and request["memory"] == "2048",
            "Shared rollout requires the approved 512 CPU/2048 MiB allocation")
    require(set(apps) == {"backend", "uat-backend", "gateway", "gateway-init", "rds-tunnel"},
            "Apply the reviewed shared-task template first")
    require(sum(item.get("memory", item.get("memoryReservation", 0)) for item in apps.values()) <= 2048 and
            all(apps[name].get("memory", 0) > 0 for name in ("backend", "uat-backend", "gateway", "gateway-init")) and
            apps["rds-tunnel"].get("memoryReservation") == 16 and not apps["rds-tunnel"].get("memory"),
            "Shared containers need bounded memory and the tunnel needs its soft reservation")
    require(apps["backend"]["memory"] == 960 and apps["uat-backend"]["memory"] == 896,
            "Shared backend limits must reserve the approved main/UAT memory headroom")
    uat = env(apps["uat-backend"])
    require(manifest.get("verified") is True and manifest.get("state") == "active" and
            manifest.get("cloneId") == uat.get("UAT_CLONE_ID"),
            "Shared UAT must use the verified active generation")
    require(env(apps["backend"]).get("APP_ENVIRONMENT") == "main" and
            uat.get("APP_ENVIRONMENT") == "uat" and
            uat.get("DB_EXPECTED_NAME") == "pharmnote_uat" and
            uat.get("DB_EXPECTED_USERNAME") == "pharmnote_uat_runtime" and
            uat.get("SPRING_LIQUIBASE_ENABLED") == "false" and
            uat.get("INVITATION_PROVIDER") == "unconfigured",
            "Shared application isolation configuration is invalid")
    apps["backend"]["image"] = containers(active)["backend"]["image"]
    for name in ("backend", "uat-backend"):
        require(re.fullmatch(re.escape(REPOSITORY) + r"@sha256:[0-9a-f]{64}", apps[name]["image"]),
                "Both backends must use immutable reviewed images")
    for name in ("taskDefinitionArn", "revision", "status", "requiresAttributes", "compatibilities",
                 "registeredAt", "registeredBy", "deregisteredAt"):
        request.pop(name, None)
    return request


def ready(ecs, definition, required_containers=None):
    service = ecs.describe_services(cluster=CLUSTER, services=["backend"])["services"][0]
    if not (service["taskDefinition"] == definition and service["desiredCount"] ==
            service["runningCount"] == 1 and service["pendingCount"] == 0 and
            len(service["deployments"]) == 1 and
            service["deployments"][0].get("rolloutState") == "COMPLETED"):
        return False
    tasks = ecs.list_tasks(cluster=CLUSTER, serviceName="backend", desiredStatus="RUNNING")["taskArns"]
    if len(tasks) != 1:
        return False
    task = ecs.describe_tasks(cluster=CLUSTER, tasks=tasks)["tasks"][0]
    if task["taskDefinitionArn"] != definition:
        return False
    healthy = {c["name"] for c in task["containers"] if c.get("healthStatus") == "HEALTHY"}
    required = required_containers if required_containers is not None else {"backend", "uat-backend", "gateway"}
    return required.issubset(healthy)


def main():
    session = boto3.Session(region_name=REGION)
    require(session.client("sts").get_caller_identity()["Account"] == ACCOUNT, "Wrong AWS account")
    ecs, ssm, ecr = (session.client(name) for name in ("ecs", "ssm", "ecr"))
    services = ecs.describe_services(cluster=CLUSTER, services=["backend", "backend-uat"])
    require(not services.get("failures") and len(services["services"]) == 2, "Expected services are absent")
    services = {s["serviceName"]: s for s in services["services"]}
    legacy = services["backend-uat"]
    require(all(legacy[key] == 0 for key in ("desiredCount", "runningCount", "pendingCount")),
            "Stop the standalone UAT service before shared rollout; never run two billed tasks")
    current = services["backend"]
    require(current["desiredCount"] == current["runningCount"] == 1 and current["pendingCount"] == 0
            and len(current["deployments"]) == 1 and current["deployments"][0].get("rolloutState") == "COMPLETED",
            "Main must be stable before shared rollout")
    previous = current["taskDefinition"]
    active = ecs.describe_task_definition(taskDefinition=previous)["taskDefinition"]
    template = ecs.describe_task_definition(taskDefinition=f"{CLUSTER}-backend")["taskDefinition"]
    clone = env(containers(template).get("uat-backend", {})).get("UAT_CLONE_ID")
    require(clone and re.fullmatch(r"[a-z0-9][a-z0-9_-]{7,63}", clone), "No shared generation configured")
    manifest = json.loads(ssm.get_parameter(Name=f"/{CLUSTER}/uat/generations/{clone}/manifest")["Parameter"]["Value"])
    request = render(template, active, manifest)
    for name in ("backend", "uat-backend"):
        digest = containers(request)[name]["image"].split("@", 1)[1]
        scan = ecr.describe_image_scan_findings(repositoryName=f"{CLUSTER}-backend", imageId={"imageDigest": digest})
        counts = scan.get("imageScanFindings", {}).get("findingSeverityCounts", {})
        require(scan.get("imageScanStatus", {}).get("status") == "COMPLETE" and
                counts.get("HIGH", 0) == counts.get("CRITICAL", 0) == 0, "Backend image scan has not passed")
    definition = ecs.register_task_definition(**request)["taskDefinition"]["taskDefinitionArn"]
    old_control = ssm.get_parameter(Name=CONTROL)["Parameter"]["Value"]
    control = {"state": "shared", "runtimeMode": "shared-task", "cloneId": clone,
               "taskDefinition": definition, "previousTaskDefinition": previous, "verified": False}
    # Existing migration tools require state=stopped. Mark shared before launch,
    # so an expired standalone journal cannot authorize schema work on live UAT.
    ssm.put_parameter(Name=CONTROL, Value=json.dumps(control), Type="String", Overwrite=True)
    try:
        ecs.update_service(cluster=CLUSTER, service="backend", taskDefinition=definition,
                           desiredCount=1, availabilityZoneRebalancing="DISABLED",
                           deploymentConfiguration={"minimumHealthyPercent": 0,
                           "maximumPercent": 100, "deploymentCircuitBreaker": {"enable": True, "rollback": True}})
        deadline = time.monotonic() + 900
        while time.monotonic() < deadline:
            if ready(ecs, definition):
                with urlopen("https://api.pharm-note.com/actuator/health/readiness", timeout=15) as response:
                    require(response.status == 200 and json.load(response).get("status") == "UP", "Main public readiness failed")
                control["verified"] = True
                ssm.put_parameter(Name=CONTROL, Value=json.dumps(control), Type="String", Overwrite=True)
                print(json.dumps(control))
                return
            state = ecs.describe_services(cluster=CLUSTER, services=["backend"])["services"][0]
            require(not any(d.get("rolloutState") == "FAILED" for d in state["deployments"]), "Shared rollout failed")
            time.sleep(10)
        raise RuntimeError("Shared rollout did not become healthy within 15 minutes")
    except BaseException:
        ecs.update_service(cluster=CLUSTER, service="backend", taskDefinition=previous, desiredCount=1)
        # Keep the fail-closed shared journal until the previous revision is
        # observed healthy. Do not make live UAT look stopped on interruption.
        ecs.get_waiter("services_stable").wait(cluster=CLUSTER, services=["backend"])
        recovered = ecs.describe_services(cluster=CLUSTER, services=["backend"])["services"][0]
        require(recovered["taskDefinition"] == previous and recovered["runningCount"] == 1 and
                recovered["pendingCount"] == 0 and len(recovered["deployments"]) == 1 and
                recovered["deployments"][0].get("rolloutState") == "COMPLETED",
                "Rollback not verified; shared maintenance guard retained")
        with urlopen("https://api.pharm-note.com/actuator/health/readiness", timeout=15) as response:
            require(response.status == 200 and json.load(response).get("status") == "UP",
                    "Rollback public readiness failed; shared maintenance guard retained")
        ssm.put_parameter(Name=CONTROL, Value=old_control, Type="String", Overwrite=True)
        raise


if __name__ == "__main__":
    main()
