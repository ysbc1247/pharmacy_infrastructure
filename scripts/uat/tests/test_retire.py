"""Retirement preserves main and never recovers by restarting UAT."""
import copy
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import retire_runtime as retire


class RetirementTests(unittest.TestCase):
    def setUp(self):
        self.image = retire.REPOSITORY + "@sha256:" + "a" * 64
        self.template = {"family": "pharmnote-prototype-backend", "cpu": "512", "memory": "2048",
                         "containerDefinitions": [
                             {"name": "backend", "image": "bootstrap", "memory": 1792,
                              "environment": [{"name": "APP_ENVIRONMENT", "value": "main"},
                                              {"name": "SPRING_LIQUIBASE_ENABLED", "value": "false"}]},
                             {"name": "rds-tunnel", "memoryReservation": 16}]}
        self.active = {"containerDefinitions": [{"name": "backend", "image": self.image},
                                                {"name": "uat-backend", "image": self.image}]}
        self.fallback = copy.deepcopy(self.template)
        self.fallback.update(status="ACTIVE", memory="1024")
        self.fallback["containerDefinitions"][0]["image"] = self.image

    def test_preserves_main_image_and_removes_uat(self):
        result = retire.render(self.template, self.active, self.fallback)
        self.assertEqual(result["memory"], "2048")
        self.assertEqual(retire.main_only(result)["image"], self.image)
        self.assertEqual(self.template["containerDefinitions"][0]["image"], "bootstrap")

    def test_shared_fallback_is_rejected(self):
        self.fallback["containerDefinitions"].append({"name": "uat-backend"})
        with self.assertRaisesRegex(RuntimeError, "no UAT"):
            retire.render(self.template, self.active, self.fallback)

    def test_different_recovery_image_is_rejected(self):
        self.fallback["containerDefinitions"][0]["image"] = retire.REPOSITORY + "@sha256:" + "b" * 64
        with self.assertRaisesRegex(RuntimeError, "same reviewed image"):
            retire.render(self.template, self.active, self.fallback)

    def test_uat_mount_or_secret_in_main_is_rejected(self):
        for field in ("mount", "secret"):
            template = copy.deepcopy(self.template)
            if field == "mount":
                template["volumes"] = [{"name": "uat-private-data"}]
            else:
                template["containerDefinitions"][0]["secrets"] = [{"valueFrom": "/pharmnote-prototype/uat/key"}]
            with self.subTest(field=field), self.assertRaisesRegex(RuntimeError, "must be absent"):
                retire.render(template, self.active, self.fallback)

    def test_wrong_capacity_is_rejected(self):
        self.template["memory"] = "1024"
        with self.assertRaisesRegex(RuntimeError, "capacity"):
            retire.render(self.template, self.active, self.fallback)

    def test_failed_rollout_recovers_only_main_and_reports_failure(self):
        fallback_arn = f"arn:aws:ecs:{retire.REGION}:{retire.ACCOUNT}:task-definition/{retire.CLUSTER}-backend:98"
        ecs, ssm, ecr, sts = (MagicMock() for _ in range(4))
        sts.get_caller_identity.return_value = {"Account": retire.ACCOUNT}
        ecs.describe_services.return_value = {"services": [
            {"serviceName": "backend", "taskDefinition": "shared:102", "desiredCount": 1,
             "runningCount": 1, "pendingCount": 0, "deployments": [{"rolloutState": "COMPLETED"}]},
            {"serviceName": "backend-uat", "desiredCount": 0, "runningCount": 0, "pendingCount": 0}]}
        definitions = {f"{retire.CLUSTER}-uat-operator": {"containerDefinitions": [
            {"environment": [{"name": "UAT_RETIRED", "value": "true"}]}]},
            "shared:102": self.active, f"{retire.CLUSTER}-backend": self.template, fallback_arn: self.fallback}
        ecs.describe_task_definition.side_effect = lambda **kw: {"taskDefinition": definitions[kw["taskDefinition"]]}
        ecs.register_task_definition.return_value = {"taskDefinition": {"taskDefinitionArn": "main:104"}}
        ecr.describe_image_scan_findings.return_value = {"imageScanStatus": {"status": "COMPLETE"}}
        session = MagicMock()
        session.client.side_effect = {"ecs": ecs, "ssm": ssm, "ecr": ecr, "sts": sts}.__getitem__
        with patch.object(retire.boto3, "Session", return_value=session), patch.object(
                sys, "argv", ["retire_runtime.py", "--rollback-task-definition", fallback_arn]), patch.object(
                retire, "wait_ready", side_effect=[RuntimeError("startup failed"), None]):
            with self.assertRaisesRegex(RuntimeError, "startup failed"):
                retire.main()
        calls = ecs.update_service.call_args_list
        self.assertFalse(calls[0].kwargs["deploymentConfiguration"]["deploymentCircuitBreaker"]["rollback"])
        self.assertEqual(calls[1].kwargs["taskDefinition"], fallback_arn)
        self.assertTrue(all(c.kwargs["service"] == "backend" for c in calls))
        self.assertIn('"state": "retired"', ssm.put_parameter.call_args.kwargs["Value"])
