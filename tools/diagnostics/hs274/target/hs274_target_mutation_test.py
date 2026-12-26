"""Pin target admission, launch arguments and exit handling against mutation."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from hs274_target import owned_target


class TargetMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.executable = self.root / "target"
        self.executable.write_bytes(b"fixture")
        self.process = SimpleNamespace(pid=42, returncode=0)
        self.native = SimpleNamespace(matching=lambda path: [])
        self.lifecycle = SimpleNamespace(
            NativeProcesses=lambda: self.native, cleanup=lambda *args: None
        )
        self.report = {}

    def own(self, environment=None, body=None):
        value = environment or str(self.executable)
        with (
            patch.dict("os.environ", {"HS274_CONTEXT_TARGET": value}),
            patch("hs274_target.subprocess.Popen", return_value=self.process) as self.launch,
        ):
            with owned_target(self.root, self.report, self.lifecycle) as config:
                if body:
                    body()
                return config

    def test_launch_arguments_and_receipts(self):
        config = self.own()
        request = str(self.root / "hs274-target-request.json")
        response = str(self.root / "hs274-target-response.json")
        self.assertEqual(
            config,
            {"target_pid": 42, "target_request": request, "target_response": response},
        )
        arguments, options = self.launch.call_args
        self.assertEqual(arguments[0], [str(self.executable), request, response])
        self.assertEqual(options["stderr"], subprocess.STDOUT)
        self.assertEqual(options["stdout"].name, str(self.root / "hs274-target.log"))
        self.assertEqual(
            self.report["context_target"],
            {"pid": 42, "executable": str(self.executable), "settled": True, "exit": 0},
        )

    def test_missing_executable_is_not_launched(self):
        with self.assertRaises(FileNotFoundError):
            self.own(str(self.root / "absent"))
        with self.assertRaisesRegex(ValueError, "^Native context target executable is missing$"):
            self.own(str(self.root))

    def test_either_stale_output_is_refused(self):
        for name in ("hs274-target-request.json", "hs274-target-response.json"):
            with self.subTest(name):
                (self.root / name).write_text("{}")
                with self.assertRaisesRegex(ValueError, "^Native target outputs already exist$"):
                    self.own()
                (self.root / name).unlink()

    def test_owned_executable_message(self):
        self.native.matching = lambda path: [1] if path == self.executable else []
        with self.assertRaisesRegex(
            RuntimeError, "^Native target executable already has an owner$"
        ):
            self.own()

    def test_failed_exit_is_reported(self):
        for status in (1, 15, -9):
            with self.subTest(status):
                (self.root / "hs274-target.log").unlink(missing_ok=True)
                self.process.returncode = status
                with self.assertRaisesRegex(
                    RuntimeError, "^Native context target exited unsuccessfully$"
                ):
                    self.own()
                self.assertEqual(self.report["context_target"]["exit"], status)
                self.assertEqual(
                    self.report["context_target"]["cleanup_error"],
                    "RuntimeError: Native context target exited unsuccessfully",
                )


if __name__ == "__main__":
    unittest.main()
