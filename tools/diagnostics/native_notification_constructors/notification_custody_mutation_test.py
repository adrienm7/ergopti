# tools/diagnostics/native_notification_constructors/notification_custody_mutation_test.py
"""Verified dependency bytes, capability custody and the official source member."""

import contextlib
import hashlib
import io
import json
import runpy
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_native as subject


class Base(unittest.TestCase):
    def folder(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Path(directory.name).resolve()

    def refuses(self, reason, function, *arguments):
        with self.assertRaises(ValueError) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Dependencies(Base):
    def test_only_the_pinned_bytes_execute_under_their_own_module_name(self):
        path = self.folder() / "dependency.py"
        path.write_bytes(b"NAME = __name__\nFILE = __file__\n")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        with mock.patch.dict(subject.DEPENDENCIES, {"inventory": digest}):
            module = subject.pinned_module(path, "inventory")
            self.assertEqual((module.NAME, module.FILE), ("notification_inventory", str(path)))
            path.write_bytes(b"raise SystemExit\n")
            self.refuses("dependency_source_refused", subject.pinned_module, path, "inventory")


class Custody(Base):
    def test_a_foreign_native_owner_acquires_nothing(self):
        acquire = mock.Mock()
        borrowed = subject.retained_acquirer(SimpleNamespace(acquire_owned=acquire), "mine", [])
        self.refuses("foreign_native_owner_refused", borrowed.acquire_owned, ["a"], "other", print)
        acquire.assert_not_called()

    def test_the_capability_is_retained_then_adopted(self):
        owners, adopted = [], []

        def acquire(arguments, native, register, **options):
            register("capability")
            return (arguments, native, options)

        borrowed = subject.retained_acquirer(SimpleNamespace(acquire_owned=acquire), "mine", owners)
        result = borrowed.acquire_owned(["a"], "mine", adopted.append, env=1)
        self.assertEqual(result, (["a"], "mine", {"env": 1}))
        self.assertEqual((owners, adopted), (["capability"], ["capability"]))

    def retire(self, refusals, output=None):
        """Settle two capabilities after the given per-attempt outcomes."""
        owners = [SimpleNamespace(reaped=False, receipt=lambda: {"pgid": 1})]
        owners.append(SimpleNamespace(reaped=True, receipt=lambda: {"pgid": 2}))
        attempts = []

        def settle(given):
            self.assertIs(given, owners)
            outcome = refusals[len(attempts)]
            attempts.append(outcome)
            if outcome == "raise":
                raise RuntimeError("refused")
            if outcome == "retired":
                owners[0].reaped = True

        output = self.folder() if output is None else output
        with mock.patch.object(subject.time, "sleep") as sleep:
            result = subject.retire_registered(
                SimpleNamespace(settle_registered=settle), owners, output
            )
        return result, attempts, sleep.call_args_list, output

    def test_a_clean_retirement_leaves_no_pending_record(self):
        result, attempts, pauses, output = self.retire(["retired"])
        self.assertEqual((result, attempts, pauses), (True, ["retired"], []))
        self.assertFalse((output / "pending-retirement.json").exists())

    def test_a_pending_retirement_is_recorded_and_retried(self):
        result, attempts, pauses, output = self.retire(["pending", "retired"])
        self.assertIs(result, True)
        self.assertEqual(pauses, [mock.call(0.05)])
        text = (output / "pending-retirement.json").read_text()
        self.assertTrue(text.endswith("}\n"))
        self.assertEqual(
            json.loads(text),
            {
                "native_pass": False,
                "controller_retains_capabilities": True,
                "capabilities": [{"pgid": 1}, {"pgid": 2}],
            },
        )

    def test_a_refusal_is_remembered_after_recovery(self):
        self.assertIs(self.retire(["raise", "retired"])[0], False)
        missing = self.folder() / "absent"
        self.assertIs(self.retire(["pending", "retired"], missing)[0], False)
        with mock.patch.object(subject.time, "sleep", side_effect=KeyboardInterrupt):
            owners = [SimpleNamespace(reaped=False, receipt=dict)]
            attempts = []

            def settle(given):
                attempts.append(1)
                owners[0].reaped = len(attempts) == 2

            inventory = SimpleNamespace(settle_registered=settle)
            self.assertIs(subject.retire_registered(inventory, owners, self.folder()), False)
            self.assertEqual(len(attempts), 2)


class OfficialSource(Base):
    SOURCE = b"the official notify source"

    def locate(self, members, present=("Contents/notify.lua",)):
        base = self.folder()
        app = base / "Hammerspoon.app"
        for name in present:
            (app / name).parent.mkdir(parents=True, exist_ok=True)
            (app / name).write_bytes(self.SOURCE)
        archive = base / "a.zip"
        with zipfile.ZipFile(archive, "w") as bundle:
            for name in members:
                bundle.writestr(name, b"" if name.endswith("/") else self.SOURCE)
        digest = hashlib.sha256(self.SOURCE).hexdigest()
        with mock.patch.object(subject, "NOTIFY_SOURCE", digest):
            return app, subject.notify_source_member(app, archive)

    def test_the_one_bundle_member_is_resolved_inside_the_application(self):
        app, path = self.locate(
            ["Hammerspoon.app/Contents/notify.lua", "Other.app/Contents/notify.lua"]
        )
        self.assertEqual(path, str(app / "Contents/notify.lua"))

    def test_an_absent_or_repeated_source_is_refused(self):
        for members in (
            [],
            ["Other.app/Contents/notify.lua"],
            ["Hammerspoon.app/a", "Hammerspoon.app/b"],
        ):
            self.refuses("native_notify_source_refused", self.locate, members)

    def test_a_missing_member_file_is_refused(self):
        with self.assertRaises(FileNotFoundError):
            self.locate(["Hammerspoon.app/Contents/notify.lua"], present=())


class Entry(Base):
    def run_script(self, argv, error=None, platform="linux"):
        printed = io.StringIO()
        patches = [
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", platform),
        ]
        if error is not None:
            patches.append(mock.patch("argparse.ArgumentParser.parse_args", side_effect=error))
        with contextlib.ExitStack() as stack, contextlib.redirect_stdout(printed):
            for patch in patches:
                stack.enter_context(patch)
            with self.assertRaises(SystemExit) as leaving:
                runpy.run_path(subject.__file__, run_name="__main__")
        return leaving.exception.code, json.loads(printed.getvalue())

    def test_exit_status_and_closed_reason(self):
        argv = ["x", "--source-root", "/r", "--source-sha", "a", "--output", "/o"]
        self.assertEqual(
            self.run_script(argv),
            (77, {"native_pass": False, "reason": "native_macos_python_required"}),
        )
        for error, reason in (
            (ValueError("source_sha_refused"), "source_sha_refused"),
            (ValueError("Private /path"), "ValueError"),
            (OSError("private"), "OSError"),
        ):
            self.assertEqual(
                self.run_script(argv, error), (1, {"native_pass": False, "reason": reason})
            )

    def test_importing_the_file_runs_nothing(self):
        done = subprocess.run(
            [sys.executable, "-B", "-c", "import run_native"],
            cwd=Path(subject.__file__).parent,
            capture_output=True,
        )
        self.assertEqual((done.returncode, done.stdout), (0, b""))


if __name__ == "__main__":
    unittest.main()
