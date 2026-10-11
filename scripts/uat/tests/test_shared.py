"""Shared rollout must honor the approved memory budget and deployed main image."""
import copy
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import deploy_shared as shared


class SharedRolloutTests(unittest.TestCase):
    def setUp(self):
        self.template = {
            "family": "pharmnote-prototype-backend", "cpu": "512", "memory": "2048",
            "taskDefinitionArn": "template:1", "revision": 1,
            "containerDefinitions": [
                {"name": "backend", "image": "bootstrap", "memory": 960,
                 "environment": [{"name": "APP_ENVIRONMENT", "value": "main"}]},
                {"name": "uat-backend", "image": shared.REPOSITORY + "@sha256:" + "b" * 64,
                 "memory": 896, "environment": [{"name": k, "value": v} for k, v in {
                     "APP_ENVIRONMENT": "uat", "UAT_CLONE_ID": "shared-test-01",
                     "DB_EXPECTED_NAME": "pharmnote_uat", "DB_EXPECTED_USERNAME": "pharmnote_uat_runtime",
                     "SPRING_LIQUIBASE_ENABLED": "false", "INVITATION_PROVIDER": "unconfigured"}.items()]},
                {"name": "gateway", "memory": 32}, {"name": "rds-tunnel", "memoryReservation": 16},
                {"name": "gateway-init", "memory": 16}
            ]}
        self.active = {"containerDefinitions": [{"name": "backend", "image": shared.REPOSITORY + "@sha256:" + "a" * 64}]}
        self.manifest = {"verified": True, "state": "active", "cloneId": "shared-test-01"}

    def test_preserves_exact_deployed_main_and_pinned_uat_images(self):
        before = copy.deepcopy(self.template)
        result = shared.render(self.template, self.active, self.manifest)
        self.assertEqual(shared.containers(result)["backend"]["image"], shared.containers(self.active)["backend"]["image"])
        self.assertEqual(shared.containers(result)["uat-backend"]["image"], shared.containers(before)["uat-backend"]["image"])
        self.assertEqual(self.template, before)
        self.assertNotIn("taskDefinitionArn", result)
        self.assertNotIn("revision", result)

    def test_unapproved_task_capacity_is_rejected(self):
        for field, value in (("cpu", "1024"), ("memory", "1024"), ("memory", "4096")):
            with self.subTest(field=field, value=value):
                template = copy.deepcopy(self.template)
                template[field] = value
                with self.assertRaisesRegex(RuntimeError, "approved 512 CPU/2048 MiB"):
                    shared.render(template, self.active, self.manifest)

    def test_unbounded_or_overcommitted_containers_are_rejected(self):
        for memory in (0, 2048):
            self.template["containerDefinitions"][1]["memory"] = memory
            with self.assertRaisesRegex(RuntimeError, "bounded memory"):
                shared.render(self.template, self.active, self.manifest)
        self.template["containerDefinitions"][1]["memory"] = 896
        self.template["containerDefinitions"][3]["memory"] = 16
        with self.assertRaisesRegex(RuntimeError, "soft reservation"):
            shared.render(self.template, self.active, self.manifest)

    def test_larger_task_with_old_backend_limits_is_rejected(self):
        for index, old_limit in ((0, 560), (1, 400)):
            with self.subTest(container=index):
                template = copy.deepcopy(self.template)
                template["containerDefinitions"][index]["memory"] = old_limit
                with self.assertRaisesRegex(RuntimeError, "memory headroom"):
                    shared.render(template, self.active, self.manifest)

    def test_stale_generation_is_rejected(self):
        self.manifest["cloneId"] = "different-generation"
        with self.assertRaisesRegex(RuntimeError, "active generation"):
            shared.render(self.template, self.active, self.manifest)

    def test_mutable_main_image_is_rejected(self):
        self.active["containerDefinitions"][0]["image"] = shared.REPOSITORY + ":latest"
        with self.assertRaisesRegex(RuntimeError, "immutable"):
            shared.render(self.template, self.active, self.manifest)

    def test_accidental_main_database_in_uat_is_rejected(self):
        for item in self.template["containerDefinitions"][1]["environment"]:
            if item["name"] == "DB_EXPECTED_NAME":
                item["value"] = "pharmnote"
        with self.assertRaisesRegex(RuntimeError, "isolation"):
            shared.render(self.template, self.active, self.manifest)

    def test_healthy_service_is_not_enough_when_uat_container_is_unhealthy(self):
        ecs = MagicMock()
        ecs.describe_services.return_value = {"services": [{"taskDefinition": "shared:2", "desiredCount": 1,
            "runningCount": 1, "pendingCount": 0, "deployments": [{"rolloutState": "COMPLETED"}]}]}
        ecs.list_tasks.return_value = {"taskArns": ["task"]}
        ecs.describe_tasks.return_value = {"tasks": [{"taskDefinitionArn": "shared:2", "containers": [
            {"name": "backend", "healthStatus": "HEALTHY"}, {"name": "gateway", "healthStatus": "HEALTHY"},
            {"name": "uat-backend", "healthStatus": "UNHEALTHY"}]}]}
        self.assertFalse(shared.ready(ecs, "shared:2"))
        ecs.describe_tasks.return_value["tasks"][0]["containers"][2]["healthStatus"] = "HEALTHY"
        self.assertTrue(shared.ready(ecs, "shared:2"))

    def test_rolled_back_service_is_not_success(self):
        ecs = MagicMock()
        ecs.describe_services.return_value = {"services": [{"taskDefinition": "old:1"}]}
        self.assertFalse(shared.ready(ecs, "shared:2"))
        ecs.list_tasks.assert_not_called()
