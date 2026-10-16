import importlib.util
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPTS = Path(os.environ.get('WORKFLOW_SCRIPTS', Path(__file__).resolve().parents[1]))
SCRIPT = SCRIPTS / 'host_workload.py'


class WorkloadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.processes = []

    def tearDown(self):
        for process in self.processes:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
        for process in self.processes:
            if process.stdout: process.stdout.close()
            if process.stderr: process.stderr.close()
        self.temp.cleanup()

    def start(self, code, *options, state=None, env=None):
        command = [sys.executable, str(SCRIPT), '--state-dir', str(state or self.root/'state'),
                   'run', '--label', 'test', '--grace-seconds', '0.3', *options,
                   '--', sys.executable, '-c', code]
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, env=env)
        self.processes.append(process)
        return process

    def until(self, predicate):
        deadline = time.monotonic()+5
        while not predicate():
            if time.monotonic() > deadline:
                self.fail('Condition did not become true')
            time.sleep(.02)

    def test_exclusion_and_timeout_do_not_start_second_command(self):
        marker = self.root/'started'
        first = self.start(f"from pathlib import Path; import time; Path({str(marker)!r}).touch(); time.sleep(.8)")
        self.until(marker.exists)
        second = self.start('raise SystemExit(99)', '--wait-seconds', '.1')
        self.assertEqual(second.wait(timeout=5), 75)
        self.assertEqual(first.wait(timeout=5), 0)
        self.assertEqual(self.start('pass').wait(timeout=5), 0)

    def test_waiter_runs_after_owner_and_lock_inode_is_preserved(self):
        marker = self.root/'started'
        first = self.start(f"from pathlib import Path; import time; Path({str(marker)!r}).touch(); time.sleep(.4)")
        self.until(marker.exists)
        inode = (self.root/'state/heavy.lock').stat().st_ino
        second = self.start('pass')
        self.assertEqual(first.wait(timeout=5), 0)
        self.assertEqual(second.wait(timeout=5), 0)
        self.assertEqual((self.root/'state/heavy.lock').stat().st_ino, inode)
        receipts = [json.loads(p.read_text()) for p in (self.root/'state').glob('*.json')]
        self.assertGreater(max(r['queue_seconds'] for r in receipts), .2)

    def test_failure_is_preserved(self):
        self.assertEqual(self.start('raise SystemExit(7)').wait(timeout=5), 7)
        receipt = json.loads(next((self.root/'state').glob('*.json')).read_text())
        self.assertEqual(receipt['status'], 'failed')
        self.assertNotIn('raise SystemExit', json.dumps(receipt))

    def test_timeout_kills_only_owned_process(self):
        unrelated = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(10)'])
        self.processes.append(unrelated)
        process = self.start('import time; time.sleep(10)', '--timeout-seconds', '.2')
        self.assertEqual(process.wait(timeout=5), 124, process.stderr.read() if process.stderr else "")
        self.assertIsNone(unrelated.poll())
        self.assertEqual(self.start('pass').wait(timeout=5), 0)

    def test_signal_releases_slot(self):
        marker = self.root/'started'
        process = self.start(f"from pathlib import Path; import time; Path({str(marker)!r}).touch(); time.sleep(10)")
        self.until(marker.exists)
        process.send_signal(signal.SIGTERM)
        self.assertEqual(process.wait(timeout=5), 143)
        self.assertEqual(self.start('pass').wait(timeout=5), 0)

    def test_runtime_does_not_hold_heavy_slot_and_stop_file_ends_it(self):
        marker = self.root/'started'
        stop = self.root/'stop'
        process = self.start(f"from pathlib import Path; import time; Path({str(marker)!r}).touch(); time.sleep(10)",
                             '--resource', 'runtime', '--stop-file', str(stop))
        self.until(marker.exists)
        self.assertEqual(self.start('pass', '--wait-seconds', '0').wait(timeout=5), 0)
        stop.touch()
        self.assertEqual(process.wait(timeout=5), 124, process.stderr.read() if process.stderr else "")

    def test_nested_wrapper_is_rejected(self):
        env = dict(os.environ, PHARMNOTE_WORKLOAD_ACTIVE='already-owned')
        self.assertEqual(self.start('pass', env=env).wait(timeout=5), 75)

    def test_lock_symlink_is_rejected(self):
        state = self.root/'state'
        state.mkdir()
        target = self.root/'unrelated'
        target.write_text('keep')
        (state/'heavy.lock').symlink_to(target)
        self.assertNotEqual(self.start('pass').wait(timeout=5), 0)
        self.assertEqual(target.read_text(), 'keep')

    def test_missing_executable_does_not_leave_slot_held(self):
        command = [sys.executable, str(SCRIPT), '--state-dir', str(self.root/'state'),
                   'run', '--label', 'missing', '--', '/definitely/not/a/command']
        self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
        self.assertEqual(self.start('pass').wait(timeout=5), 0)


class ProcessGroupRaceTests(unittest.TestCase):
    def test_darwin_denial_after_group_exit_is_not_a_cleanup_failure(self):
        from unittest.mock import Mock, patch
        sys.path.insert(0, str(SCRIPTS))
        import host_workload
        child = Mock(pid=12345)
        with patch.object(host_workload.os, 'killpg', side_effect=PermissionError), \
             patch.object(host_workload.subprocess, 'check_output', return_value='999 S\n12345 Z\n'):
            self.assertFalse(host_workload.signal_group(child, signal.SIGTERM))
        child.poll.assert_called_once()

    def test_real_live_group_permission_denial_is_never_hidden(self):
        from unittest.mock import Mock, patch
        sys.path.insert(0, str(SCRIPTS))
        import host_workload
        with patch.object(host_workload.os, 'killpg', side_effect=PermissionError), \
             patch.object(host_workload.subprocess, 'check_output', return_value='12345 S\n'):
            with self.assertRaises(PermissionError):
                host_workload.signal_group(Mock(pid=12345), signal.SIGTERM)


class ReceiptTests(unittest.TestCase):
    def test_changed_source_command_environment_and_ignored_dependency_digest(self):
        sys.path.insert(0, str(SCRIPTS))
        import validation_receipt
        with tempfile.TemporaryDirectory() as temp:
            old = Path.cwd()
            try:
                os.chdir(temp)
                subprocess.run(['git', 'init', '-q'], check=True)
                Path('source').write_text('first')
                first = validation_receipt.fingerprint(['test'])[1]
                self.assertNotEqual(first, validation_receipt.fingerprint(['other'])[1])
                Path('source').write_text('second')
                self.assertNotEqual(first, validation_receipt.fingerprint(['test'])[1])
                Path('source').write_text('first')
                os.environ['PHARMNOTE_RECEIPT_TEST'] = 'changed'
                self.assertNotEqual(first, validation_receipt.fingerprint(['test'])[1])
            finally:
                os.environ.pop('PHARMNOTE_RECEIPT_TEST', None)
                os.chdir(old)


if __name__ == '__main__':
    unittest.main()
