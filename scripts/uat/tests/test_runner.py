"""Independent recovery must survive an interrupted or failed operator task."""
import copy
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import run_operator


class RecoveryRunnerTests(unittest.TestCase):
    def setUp(self):
        self.ecs, self.scheduler, self.sts = MagicMock(), MagicMock(), MagicMock()
        self.sts.get_caller_identity.return_value = {"Account": run_operator.ACCOUNT}
        session = MagicMock()
        session.client.side_effect = {"ecs": self.ecs, "scheduler": self.scheduler, "sts": self.sts}.__getitem__
        self.ecs.describe_task_definition.return_value = {"taskDefinition": {"family": "pharmnote-prototype-uat-operator", "containerDefinitions": [{"name": "operator", "environment": [{"name": "UAT_CLONE_ID", "value": "runner-test-01"}]}]}}
        self.ecs.meta.service_model.operation_model.return_value.input_shape.members = {"family": None, "containerDefinitions": None}
        self.ecs.register_task_definition.return_value = {"taskDefinition": {"taskDefinitionArn": "synthetic-operator:1"}}
        self.ecs.describe_services.return_value = {"services": [{"networkConfiguration": {"synthetic": True}}]}
        self.ecs.run_task.return_value = {"tasks": [{"taskArn": "synthetic-task"}]}
        self.scheduler.get_schedule.side_effect = lambda **_: copy.deepcopy(self.scheduler.create_schedule.call_args.kwargs)
        self.patches = [
            patch.object(run_operator.boto3, "Session", return_value=session),
            patch.object(run_operator, "wait_main"),
            patch.object(sys, "argv", ["run_operator.py", "clone", "--clone-id", "runner-test-01", "--operator-digest", "sha256:" + "a" * 64]),
            patch.dict(os.environ, {"UAT_ALLOWED_USER_IDS": "00000000-0000-0000-0000-000000000001"}),
            patch.object(run_operator, "verify_standalone_runtime"),
        ]
        self.session, self.wait_main, _, _, self.standalone = [item.start() for item in self.patches]
        for item in self.patches:
            self.addCleanup(item.stop)

    def test_wrong_aws_account_cannot_launch_operator(self):
        self.sts.get_caller_identity.return_value = {"Account": "111111111111"}
        with self.assertRaisesRegex(RuntimeError, "Wrong AWS account"):
            run_operator.main()
        self.ecs.run_task.assert_not_called()
        self.scheduler.create_schedule.assert_not_called()

    def test_shared_mode_refuses_legacy_lifecycle_before_any_mutation(self):
        self.ecs.describe_task_definition.return_value["taskDefinition"]["containerDefinitions"][0]["environment"].append(
            {"name": "UAT_SHARED_TASK_ENABLED", "value": "true"})
        for action in ("start", "stop", "clone", "promote", "rollback", "prepare-main-role"):
            with self.subTest(action=action), patch.object(sys, "argv", ["run_operator.py", action,
                    "--clone-id", "runner-test-01", "--operator-digest", "sha256:" + "a" * 64]):
                with self.assertRaisesRegex(RuntimeError, "shares the main task"):
                    run_operator.main()
        self.ecs.register_task_definition.assert_not_called()
        self.ecs.update_service.assert_not_called()
        self.ecs.run_task.assert_not_called()
        self.scheduler.create_schedule.assert_not_called()

    def test_retired_uat_refuses_all_lifecycle_operations_before_mutation(self):
        self.ecs.describe_task_definition.return_value["taskDefinition"]["containerDefinitions"][0]["environment"].append(
            {"name": "UAT_RETIRED", "value": "true"})
        for action in ("start", "stop", "clone", "promote", "rollback", "prepare-main-role"):
            with self.subTest(action=action), patch.object(sys, "argv", ["run_operator.py", action,
                    "--clone-id", "runner-test-01", "--operator-digest", "sha256:" + "a" * 64]):
                with self.assertRaisesRegex(RuntimeError, "UAT is retired"):
                    run_operator.main()
        self.ecs.register_task_definition.assert_not_called()
        self.ecs.update_service.assert_not_called()
        self.ecs.run_task.assert_not_called()
        self.scheduler.create_schedule.assert_not_called()

    def test_actual_shared_task_blocks_legacy_operation_after_flag_is_disabled(self):
        self.standalone.side_effect = RuntimeError("shared UAT is still deployed")
        with self.assertRaisesRegex(RuntimeError, "still deployed"):
            run_operator.main()
        self.ecs.register_task_definition.assert_not_called()
        self.ecs.run_task.assert_not_called()

    def test_main_is_restored_even_when_stopping_interrupted_operator_fails(self):
        self.ecs.describe_tasks.side_effect = RuntimeError("connection interrupted")
        self.ecs.stop_task.side_effect = RuntimeError("stop request failed")
        with self.assertRaisesRegex(RuntimeError, "stop request failed"):
            run_operator.main()
        self.ecs.update_service.assert_called_once_with(cluster=run_operator.CLUSTER, service="backend", desiredCount=1)
        self.assertEqual(self.wait_main.call_count, 2)
        self.scheduler.delete_schedule.assert_called_once()

    def test_unhealthy_main_keeps_independent_recovery_schedule(self):
        self.ecs.describe_tasks.return_value = {"tasks": [{"lastStatus": "STOPPED", "containers": [{"name": "operator", "exitCode": 1}]}]}
        self.wait_main.side_effect = [None, RuntimeError("main still unhealthy")]
        with self.assertRaisesRegex(RuntimeError, "main still unhealthy"):
            run_operator.main()
        self.ecs.update_service.assert_called_once_with(cluster=run_operator.CLUSTER, service="backend", desiredCount=1)
        self.scheduler.delete_schedule.assert_not_called()

    def test_unverified_recovery_schedule_prevents_task_launch(self):
        self.scheduler.get_schedule.side_effect = lambda **_: copy.deepcopy(self.scheduler.create_schedule.call_args.kwargs) | {"State": "DISABLED"}
        with self.assertRaisesRegex(RuntimeError, "schedule did not verify"):
            run_operator.main()
        self.ecs.run_task.assert_not_called()


class StandaloneRuntimeTests(unittest.TestCase):
    def test_draining_shared_revision_is_rejected_even_when_primary_is_main_only(self):
        ecs = MagicMock()
        ecs.describe_services.return_value = {"services": [{"taskDefinition": "main:2", "deployments": [
            {"taskDefinition": "main:2"}, {"taskDefinition": "shared:1"}]}]}
        ecs.describe_task_definition.side_effect = lambda **kw: {"taskDefinition": {"containerDefinitions": [
            {"name": "uat-backend" if kw["taskDefinition"] == "shared:1" else "backend"}]}}
        with self.assertRaisesRegex(RuntimeError, "still deployed or draining"):
            run_operator.verify_standalone_runtime(ecs)


if __name__ == "__main__":
    unittest.main()
