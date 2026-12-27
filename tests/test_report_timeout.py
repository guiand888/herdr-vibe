#!/usr/bin/env python3
"""Characterize the reporter's call timeout without slow or flaky sleeps.

Run from the repository root:
    python3 -m unittest discover -s tests
"""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "report-herdr.py"
SPEC = importlib.util.spec_from_file_location("report_herdr", SCRIPT)
reporter = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(reporter)


class ReporterTimeoutTests(unittest.TestCase):
    def invoke_reporter(self, *, side_effect=None):
        env = {
            "HERDR_ENV": "1",
            "HERDR_PANE_ID": "w1:p1",
            "HERDR_SOCKET_PATH": "/disposable/herdr.sock",
            "HERDR_BIN_PATH": "/disposable/herdr",
        }
        stdout = io.StringIO()
        stderr = io.StringIO()
        with mock.patch.dict(os.environ, env, clear=True), \
                mock.patch.object(sys, "argv", [str(SCRIPT), "working"]), \
                mock.patch.object(sys, "stdin", io.StringIO(json.dumps({"session_id": "timeout-test"}))), \
                mock.patch.object(reporter.subprocess, "run") as run, \
                contextlib.redirect_stdout(stdout), \
                contextlib.redirect_stderr(stderr):
            if side_effect is None:
                run.return_value = mock.Mock(returncode=0)
            else:
                run.side_effect = side_effect
            result = reporter.main()
        return result, run, stdout.getvalue(), stderr.getvalue()

    def test_default_timeout_and_immediate_control(self):
        self.assertEqual(reporter.CALL_TIMEOUT_S, 8.0)
        result, run, stdout, stderr = self.invoke_reporter()

        self.assertIsNone(result)
        run.assert_called_once()
        argv = run.call_args.args[0]
        self.assertEqual(argv[:3], ["/disposable/herdr", "pane", "report-agent"])
        self.assertEqual(run.call_args.kwargs["timeout"], 8.0)
        self.assertIs(run.call_args.kwargs["check"], False)
        self.assertEqual(stdout, "")
        self.assertEqual(stderr, "")

    def test_timeout_is_contained_and_silent(self):
        timeout = subprocess.TimeoutExpired(cmd="/disposable/herdr", timeout=8.0)
        result, run, stdout, stderr = self.invoke_reporter(side_effect=timeout)

        self.assertIsNone(result)
        run.assert_called_once()
        self.assertEqual(stdout, "")
        self.assertEqual(stderr, "")


if __name__ == "__main__":
    unittest.main()
