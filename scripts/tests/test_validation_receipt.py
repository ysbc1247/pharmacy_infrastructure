import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import validation_receipt as receipt


class ValidationReuseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.patches = [
            patch.object(receipt.host_workload, 'state_root', return_value=self.root/'workloads'),
            patch.object(receipt, 'fingerprint', return_value=(self.root, 'input')),
            patch.object(receipt.host_workload, 'main', return_value=0),
            patch.dict(os.environ, {}, clear=True),
        ]
        self.mocks = [p.start() for p in self.patches]
        self.runner = self.mocks[2]

    def tearDown(self):
        for p in reversed(self.patches): p.stop()
        self.temp.cleanup()

    def run_check(self, reuse=True, digest='a'*64):
        args = ['receipt', '--label', 'test', '--environment-digest', digest]
        if reuse: args += ['--reuse']
        with patch.object(sys, 'argv', args+['--', 'test-command']):
            return receipt.main()

    def test_explicit_identical_success_reuses_without_running(self):
        self.assertEqual(self.run_check(), 0)
        self.assertEqual(self.run_check(), 0)
        self.assertEqual(self.runner.call_count, 1)

    def test_ci_and_nonreuse_always_execute(self):
        self.run_check()
        with patch.dict(os.environ, {'CI':'true'}): self.run_check()
        self.run_check(reuse=False)
        self.assertEqual(self.runner.call_count, 3)

    def test_failed_revalidation_invalidates_prior_success(self):
        self.run_check()
        self.runner.return_value = 3
        self.assertEqual(self.run_check(reuse=False), 3)
        self.runner.return_value = 0
        self.run_check()
        self.assertEqual(self.runner.call_count, 3)

    def test_external_digest_change_and_expiration_force_execution(self):
        self.run_check()
        self.run_check(digest='b'*64)
        for path in (self.root/'validation').glob('*.json'):
            data=json.loads(path.read_text()); data['finished_at']=0
            path.write_text(json.dumps(data))
        self.run_check()
        self.assertEqual(self.runner.call_count, 3)

    def test_inputs_changing_during_execution_do_not_create_receipt(self):
        self.mocks[1].side_effect=[(self.root,'before'),(self.root,'after')]
        self.run_check()
        self.assertEqual(list((self.root/'validation').glob('*.json')), [])

