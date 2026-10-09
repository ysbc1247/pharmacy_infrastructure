"""Failure-path tests use synthetic values and never contact AWS or a database."""
import copy
from contextlib import nullcontext
from datetime import datetime, timedelta, timezone
import io
import json
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import database
import lifecycle


def operator():
    op = MagicMock()
    op.cluster = "pharmnote-prototype"
    op.clone_id = "guard-test-01"
    op.prefix = f"/pharmnote-prototype/uat/generations/{op.clone_id}"
    op.lock.side_effect = lambda: nullcontext(MagicMock())
    op.get.return_value = json.dumps({"state": "stopped", "cloneId": op.clone_id})
    return op


class StartGuards(unittest.TestCase):
    def setUp(self):
        self.op = operator()
        self.patches = [patch.object(lifecycle, name) for name in ("verify_main", "verify_generation", "register_backend", "create_stop")]
        self.main, self.generation, self.register, self.stop_schedule = [item.start() for item in self.patches]
        for item in self.patches:
            self.addCleanup(item.stop)
        self.register.return_value = "uat-task:42"
        self.stop_schedule.return_value = ("stop-" + "a" * 24, datetime.now(timezone.utc) + timedelta(minutes=60))

    def test_no_start_when_schedule_verification_fails(self):
        self.stop_schedule.side_effect = RuntimeError("unverified stop")
        with self.assertRaisesRegex(RuntimeError, "unverified stop"):
            lifecycle.start(self.op, "sha256:" + "a" * 64, 60)
        self.op.ecs.update_service.assert_not_called()

    def test_no_start_when_main_is_not_restricted(self):
        self.main.side_effect = RuntimeError("owner credentials")
        with self.assertRaisesRegex(RuntimeError, "owner credentials"):
            lifecycle.start(self.op, "sha256:" + "a" * 64, 60)
        self.stop_schedule.assert_not_called()
        self.op.ecs.update_service.assert_not_called()

    def test_start_does_not_require_capacity_thresholds_or_metrics(self):
        for reason in ("insufficient reserve", "capacity metrics are unavailable"):
            with self.subTest(reason=reason):
                op = operator()
                op.capacity.side_effect = RuntimeError(reason)
                op.ecs.describe_services.return_value = {"services": [{"runningCount": 1, "pendingCount": 0, "taskDefinition": "uat-task:42", "deployments": [{"rolloutState": "COMPLETED"}]}]}
                response = io.BytesIO(b'{"status":"UP"}')
                response.status = 200
                with patch.object(lifecycle, "urlopen", return_value=response):
                    lifecycle.start(op, "sha256:" + "a" * 64, 60)
                op.capacity.assert_not_called()
                self.main.assert_called_with(op)
                self.generation.assert_called()
                self.stop_schedule.assert_called_with(op, 60)
                op.ecs.update_service.assert_called_once_with(cluster=op.cluster, service="backend-uat", taskDefinition="uat-task:42", desiredCount=1)
                self.assertEqual(op.replace_json.call_args.args[1]["state"], "running")

    def test_failed_rollout_stops_only_uat_and_retains_stop(self):
        self.op.ecs.describe_services.return_value = {"services": [{"runningCount": 0, "pendingCount": 0, "deployments": [{"rolloutState": "FAILED"}]}]}
        with self.assertRaisesRegex(RuntimeError, "healthy"):
            lifecycle.start(self.op, "sha256:" + "a" * 64, 60)
        self.assertEqual([call.kwargs["desiredCount"] for call in self.op.ecs.update_service.call_args_list], [1, 0])
        self.assertTrue(all(call.kwargs["service"] == "backend-uat" for call in self.op.ecs.update_service.call_args_list))
        state = self.op.replace_json.call_args.args[1]
        self.assertEqual(state["state"], "failed-start")
        self.assertEqual(state["stopSchedule"], "stop-" + "a" * 24)
        self.op.session.client.return_value.delete_schedule.assert_not_called()

    def test_readiness_records_exact_image_after_durable_deadline(self):
        events = []
        self.stop_schedule.side_effect = lambda *_: (events.append("schedule") or "stop-" + "a" * 24, datetime.now(timezone.utc) + timedelta(minutes=60))
        self.op.ecs.update_service.side_effect = lambda **_: events.append("start")
        self.op.ecs.describe_services.return_value = {"services": [{"runningCount": 1, "pendingCount": 0, "taskDefinition": "uat-task:42", "deployments": [{"rolloutState": "COMPLETED"}]}]}
        response = io.BytesIO(b'{"status":"UP"}')
        response.status = 200
        with patch.object(lifecycle, "urlopen", return_value=response):
            lifecycle.start(self.op, "sha256:" + "a" * 64, 60)
        self.assertEqual(events, ["schedule", "start"])
        self.assertEqual(self.op.replace_json.call_args.args[1]["state"], "running")


class ScheduleAndArtifactGuards(unittest.TestCase):
    def test_schedule_target_tampering_is_rejected(self):
        op = operator()
        scheduler = op.session.client.return_value
        def readback(**_):
            saved = copy.deepcopy(scheduler.create_schedule.call_args.kwargs)
            saved["Target"]["Input"] = json.dumps({"Cluster": op.cluster, "Service": "backend", "DesiredCount": 0})
            return saved
        scheduler.get_schedule.side_effect = readback
        with patch.dict(os.environ, {"UAT_STOP_ROLE": lifecycle.STOP_ROLE}), self.assertRaisesRegex(RuntimeError, "target"):
            lifecycle.create_stop(op, 60)

    def test_scan_failure_prevents_task_registration(self):
        op = operator()
        ecr = op.session.client.return_value
        digest = "sha256:" + "a" * 64
        ecr.describe_images.return_value = {"imageDetails": [{"imageDigest": digest}]}
        for scan in ({"imageScanStatus": {"status": "IN_PROGRESS"}}, {"imageScanStatus": {"status": "COMPLETE"}, "imageScanFindings": {"findingSeverityCounts": {"HIGH": 1}}}):
            ecr.describe_image_scan_findings.return_value = scan
            with self.assertRaisesRegex(RuntimeError, "scan"):
                lifecycle.register_backend(op, digest)
        op.ecs.register_task_definition.assert_not_called()

    def test_actual_main_owner_secret_is_rejected(self):
        op = operator()
        op.ecs.describe_services.return_value = {"services": [{"desiredCount": 1, "runningCount": 1, "pendingCount": 0, "taskDefinition": "main:1", "deployments": [{"rolloutState": "COMPLETED"}]}]}
        env = {"APP_ENVIRONMENT": "main", "DB_RUNTIME_ENFORCE": "true", "DB_EXPECTED_NAME": database.MAIN, "DB_EXPECTED_USERNAME": database.MAIN_ROLE, "SPRING_LIQUIBASE_ENABLED": "false"}
        op.ecs.describe_task_definition.return_value = {"taskDefinition": {"containerDefinitions": [{"name": "backend", "environment": [{"name": key, "value": value} for key, value in env.items()], "secrets": [{"name": "DB_USERNAME", "valueFrom": "production-owner-secret"}]}]}}
        with self.assertRaisesRegex(RuntimeError, "owner credentials"):
            lifecycle.verify_main(op)


class CapacityGuards(unittest.TestCase):
    def test_stale_missing_or_low_capacity_metrics_fail_closed(self):
        op = operator()
        now = datetime.now(timezone.utc)
        good = {"cpu": 10, "memory": 200 * 1024**2, "storage": 10 * 1024**3, "connections": 10}
        def response(values):
            return {"MetricDataResults": [{"Id": key, "Values": [value] * 5, "StatusCode": "Complete", "Timestamps": [now] * 5} for key, value in values.items()]}
        connection = MagicMock()
        connection.execute.return_value.fetchone.return_value = (25 * 1024**2, 79)
        with patch.object(database, "connect", side_effect=lambda *_: nullcontext(connection)):
            op.session.client.return_value.get_metric_data.return_value = response(good)
            database.Operator.capacity(op)
            for key, value in {"cpu": 71, "memory": 90 * 1024**2, "storage": 4 * 1024**3, "connections": 60}.items():
                op.session.client.return_value.get_metric_data.return_value = response(good | {key: value})
                with self.assertRaisesRegex(RuntimeError, "reserve"):
                    database.Operator.capacity(op)
            stale = response(good)
            stale["MetricDataResults"][0]["Timestamps"] = [now - timedelta(minutes=10)] * 5
            op.session.client.return_value.get_metric_data.return_value = stale
            with self.assertRaisesRegex(RuntimeError, "stale"):
                database.Operator.capacity(op)
            op.session.client.return_value.get_metric_data.return_value = {"MetricDataResults": []}
            with self.assertRaisesRegex(RuntimeError, "incomplete"):
                database.Operator.capacity(op)


if __name__ == "__main__":
    unittest.main()
