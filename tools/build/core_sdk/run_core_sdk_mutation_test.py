"""The fixed manual SDK entrypoint with the native receiver replaced."""

import contextlib
import hashlib
import importlib.util
import io
import os
import runpy
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mutation_support import FORMER_SLUG, HERE, ROOT

CORE = HERE / "core_sdk"
TOOL = CORE / "run_core_sdk.py"
SPEC = importlib.util.spec_from_file_location("run_core_sdk", TOOL)
RUN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUN)
RECEIVER = sys.modules["fixed_operational_sdk_receiver"]
PASS = (
    "PASS actual installed CLI, Console and Core SDK compilation and six native observer "
    "controls; installation/input/image retirement unqualified\n"
)


class Load(unittest.TestCase):
    def test_the_receiver_is_the_pinned_sibling(self):
        path = CORE / "receive_core_sdk.py"
        self.assertEqual(RUN.RECEIVER_SHA, hashlib.sha256(path.read_bytes()).hexdigest())
        self.assertEqual(RECEIVER.__file__, str(path))
        self.assertEqual(RUN.receive.__module__, RECEIVER.__name__)

    def copy(self, after=b""):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        tool = Path(owner.name) / TOOL.name
        shutil.copyfile(TOOL, tool)
        receiver = tool.with_name("receive_core_sdk.py")
        receiver.write_bytes((CORE / receiver.name).read_bytes() + after)
        return tool, receiver

    def test_a_changed_receiver_is_not_executed(self):
        tool, _ = self.copy(b"\n")
        with self.assertRaisesRegex(RuntimeError, "^Fixed SDK receiving source changed$"):
            runpy.run_path(str(tool))

    def test_a_receiver_replaced_while_read_is_not_executed(self):
        tool, receiver = self.copy()
        real = Path.read_bytes

        def read(path):
            data = real(path)
            if path == receiver:
                os.utime(path, ns=(1, 1))
            return data

        with mock.patch.object(Path, "read_bytes", read):
            with self.assertRaisesRegex(RuntimeError, "^Fixed SDK receiving source changed$"):
                runpy.run_path(str(tool))


class Main(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.temporary = Path(owner.name).resolve()
        self.calls, self.receipts = [], []
        self.refused = mock.patch.object(RECEIVER, "_REFUSED", [])
        self.refused.start()
        self.addCleanup(self.refused.stop)

    def attempt(self, receipt):
        module = SimpleNamespace(exclusive_receipt=lambda *a: self.receipts.append(a))
        return SimpleNamespace(receipt=receipt, module=module, settle=mock.Mock())

    def run_main(self, attempt=None, runner=None, arguments=()):
        def receive(*given):
            self.calls.append(given)
            return attempt

        out = io.StringIO()
        value = str(self.temporary) if runner is None else runner
        with (
            mock.patch.object(RUN, "receive", receive),
            mock.patch.object(sys, "argv", ["run", *arguments]),
            mock.patch.dict(os.environ, {"RUNNER_TEMP": value}),
            contextlib.redirect_stdout(out),
        ):
            receive.__module__ = RECEIVER.__name__
            status = RUN.main()
        return status, out.getvalue()

    def refuses(self, reason, **options):
        with self.assertRaises(RuntimeError) as caught:
            self.run_main(**options)
        self.assertEqual(str(caught.exception), reason)

    def test_success_publishes_the_receipt(self):
        attempt = self.attempt({"version": 1})
        self.assertEqual(self.run_main(attempt), (0, PASS))
        owner = self.temporary / f"{FORMER_SLUG}-core-sdk-operational"
        self.assertEqual(self.calls, [(ROOT, owner)])
        self.assertEqual(owner.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.receipts, [(owner / "RESULT.json", {"version": 1})])
        with self.assertRaises(FileExistsError):
            self.run_main(attempt)

    def test_arguments_and_temporary_root(self):
        self.refuses("SDK entrypoint accepts no arguments", arguments=("x",))
        link = self.temporary / "link"
        link.symlink_to(self.temporary)
        (self.temporary / "file").write_text("")
        reason = "Actual hosted temporary root unavailable"
        for runner in ("", ".", str(link), str(self.temporary / "file")):
            self.refuses(reason, runner=runner)
        with self.assertRaises(FileNotFoundError):
            self.run_main(runner=str(self.temporary / "absent"))
        self.assertEqual(self.calls, [])

    def test_a_relative_root_is_refused_before_it_is_looked_up(self):
        self.refuses("Actual hosted temporary root unavailable", runner="no-such-relative-root")

    def test_refused_receiving(self):
        attempt = self.attempt(None)
        self.refuses("Actual Core SDK receiving refused", attempt=attempt)
        attempt.settle.assert_not_called()
        self.assertEqual(self.receipts, [])

    def test_retained_debt_is_settled_before_refusing(self):
        attempt = self.attempt(None)
        attempt.settle.side_effect = [False, False, True]
        RECEIVER._REFUSED.append(attempt)
        with mock.patch("signal.pause") as pause:
            self.refuses("Actual Core SDK receiving refused", attempt=attempt)
        self.assertEqual((attempt.settle.call_count, pause.call_count), (3, 2))


class Script(unittest.TestCase):
    def test_run_as_a_script_a_received_sdk_exits_zero(self):
        receipts = []
        attempt = SimpleNamespace(
            receipt={"version": 1},
            module=SimpleNamespace(exclusive_receipt=lambda *given: receipts.append(given)),
        )

        def receiver(_code, space):
            # Stands for running the pinned receiver, which needs the SDK of a Mac.
            space["receive"] = lambda *_: attempt

        out = io.StringIO()
        with (
            tempfile.TemporaryDirectory() as folder,
            mock.patch.dict(os.environ, {"RUNNER_TEMP": str(Path(folder).resolve())}),
            mock.patch.object(sys, "argv", [str(TOOL)]),
            mock.patch.dict(sys.modules),
            contextlib.redirect_stdout(out),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(TOOL), init_globals={"exec": receiver}, run_name="__main__")
        self.assertEqual(caught.exception.code, 0)
        self.assertEqual(out.getvalue(), PASS)
        self.assertEqual([receipt for _, receipt in receipts], [{"version": 1}])

    def test_run_as_a_script_a_refusal_exits_one_and_names_only_its_class(self):
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(sys, "argv", [str(TOOL), "private-argument"]),
            mock.patch.dict(sys.modules),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(caught.exception.code, 1)
        self.assertEqual(out.getvalue(), "")
        self.assertEqual(err.getvalue(), "Core SDK receiving refused: RuntimeError\n")


if __name__ == "__main__":
    unittest.main()
