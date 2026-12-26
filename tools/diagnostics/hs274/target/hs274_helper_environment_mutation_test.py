"""Drive helper authentication and the native observation with fake processes."""

from contextlib import redirect_stdout
import copy
import hashlib
import io
import json
from pathlib import Path
import runpy
import shutil
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (the generated name projection)

import hs274_helper_environment as probe  # noqa: E402

APP = PRODUCTS["app.file_stem"]

SOURCES = {"source.swift": "current"}
FAILURE = "Native task environment acceptance failed: "


def sha(data):
    return hashlib.sha256(data).hexdigest()


class ArtifactCase(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.artifacts = self.root / "artifacts"
        self.artifacts.mkdir()
        self.archive = self.artifacts / f"{APP}.app.zip"
        self.archive.write_bytes(b"archive")
        self.identity = {
            "archive_sha256": sha(b"archive"),
            "archive_bytes": 7,
            "executable_sha256": sha(b"helper"),
            "sources": SOURCES,
        }
        self.receipt = self.artifacts / "native-helper.json"
        self.receipt.write_text(json.dumps(self.identity))
        self.patch(probe, "selection", lambda: {"identity": copy.deepcopy(self.identity)})
        self.patch(probe, "source_identity", lambda: SOURCES)

    def patch(self, target, name, value):
        patcher = patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)


class AuthenticationMutationTests(ArtifactCase):
    def assert_rejected(self, message):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            probe.authenticate(str(self.artifacts))

    def test_accepts_the_exact_package(self):
        self.assertEqual(probe.authenticate(str(self.artifacts)), self.archive)

    def test_each_artifact_is_unique(self):
        message = "Expected exactly one retained helper archive and receipt"
        for name in (f"{APP}.app.zip", "native-helper.json"):
            extra = self.artifacts / "more" / name
            extra.parent.mkdir(exist_ok=True)
            extra.write_bytes(b"x")
            with self.subTest(name):
                self.assert_rejected(message)
            extra.unlink()

    def test_each_artifact_must_not_be_redirected(self):
        for path in (self.archive, self.receipt):
            real = self.root / ("real-" + path.name)
            path.rename(real)
            path.symlink_to(real)
            with self.subTest(path.name):
                self.assert_rejected("Redirected native helper artifact")
            path.unlink()
            real.rename(path)

    def test_receipt_must_match(self):
        self.receipt.write_text(json.dumps(dict(self.identity, extra=1)))
        self.assert_rejected("Helper artifact differs from the accepted native receipt")

    def test_digest_and_size_are_both_required(self):
        self.archive.write_bytes(b"ARCHIVE")
        self.assert_rejected("Helper archive integrity failed")
        self.archive.write_bytes(b"archive")
        self.identity["archive_bytes"] = 8
        self.receipt.write_text(json.dumps(self.identity))
        self.assert_rejected("Helper archive integrity failed")

    def test_stale_sources(self):
        self.patch(probe, "source_identity", lambda: {})
        self.assert_rejected("Current native sources differ from the retained helper")


class Native:
    """Stand in for ditto, codesign and the launched application."""

    def __init__(self, case):
        self.case = case
        self.commands, self.cleaned = [], []
        self.executable_bytes = b"helper"
        self.receipt = {
            "good_exit": 0,
            "wrong_identity_exit": 64,
            "parent_identity_absent": True,
            "forbidden_started": False,
        }
        self.owners = [1]
        self.exit = None
        self.delay = 0
        self.polls = 0
        self.clock = 0.0
        self.sleeps = []

    def run(self, command, check):
        self.commands.append((command, check))
        if command[1] == "-x":
            self.case.assertTrue(Path(command[-1]).is_dir())
            helper = Path(command[-1]) / f"{APP}.app/Contents/MacOS/{APP}"
            helper.parent.mkdir(parents=True)
            helper.write_bytes(self.executable_bytes)
        elif command[0] == "/usr/bin/ditto":
            shutil.copytree(command[1], command[2])

    def publish(self):
        if self.receipt is not None:
            path = self.case.output / "result.json"
            path.write_text(json.dumps(self.receipt))

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.clock += 5
        if len(self.sleeps) == self.delay:
            self.publish()

    def popen(self, command, **options):
        self.launch = (command, options)
        options["stdout"].write(b"")
        if not self.delay:
            self.publish()
        return SimpleNamespace(poll=self.poll)

    def poll(self):
        self.polls += 1
        # A probe that stops honouring its bounds must fail, not hang the suite.
        self.case.assertLess(self.polls, 20)
        return self.exit

    def lifecycle(self):
        return SimpleNamespace(
            NativeProcesses=lambda: SimpleNamespace(matching=self.matching),
            cleanup=lambda *args: self.cleaned.append(args),
        )

    def matching(self, executable):
        self.matched = executable
        return self.owners


class ObservationMutationTests(ArtifactCase):
    def setUp(self):
        super().setUp()
        self.output = self.root / "output"
        self.hammerspoon = self.root / "Source.app"
        self.hammerspoon.mkdir()
        self.native = Native(self)
        self.registered = []
        self.patch(probe.sys, "platform", "darwin")
        self.patch(probe.subprocess, "run", self.native.run)
        self.patch(probe.subprocess, "Popen", self.native.popen)
        self.patch(probe.time, "sleep", self.native.sleep)
        self.patch(probe.time, "monotonic", lambda: self.native.clock)
        self.patch(probe, "native_lifecycle", self.native.lifecycle)
        self.patch(
            probe,
            "register_application",
            lambda report, app: self.registered.append(app) or report.update(registered=True),
        )
        environment = {
            "RUNNER_ENVIRONMENT": "github-hosted",
            "ERGOPTI_LAUNCHER_INODE": "stale",
            "KEEP": "1",
        }
        patcher = patch.dict("os.environ", environment)
        patcher.start()
        self.addCleanup(patcher.stop)

    def observe(self):
        probe.observe(str(self.artifacts), str(self.hammerspoon), str(self.output))

    def test_accepted_observation(self):
        self.observe()
        runtime = self.output / "runtime"
        app = runtime / f"{APP}.app"
        helper = app / "Contents/MacOS" / APP
        copied = runtime / "Hammerspoon.app"
        self.assertEqual(
            self.native.commands,
            [
                (["/usr/bin/ditto", "-x", "-k", str(self.archive), str(runtime)], True),
                (["/usr/bin/codesign", "--verify", "--strict", "--deep", str(app)], True),
                (["/usr/bin/ditto", str(self.hammerspoon), str(copied)], True),
            ],
        )
        self.assertEqual(self.registered, [copied])
        source = Path(probe.__file__).resolve().parent
        self.assertEqual(
            (runtime / "init.lua").read_bytes(),
            (source / "hs274-helper-environment.lua").read_bytes(),
        )
        identity = helper.stat()
        config = json.loads((runtime / "helper-environment-config.json").read_text())
        self.assertEqual(
            config,
            {
                "repo": str(source.parents[1]),
                "helper": str(helper),
                "result": str(self.output / "result.json"),
                "wrong_inode": str(identity.st_ino + 1),
                "environment": {
                    "ERGOPTI_LAUNCHER_EXECUTABLE": str(helper),
                    "ERGOPTI_LAUNCHER_DEVICE": str(identity.st_dev),
                    "ERGOPTI_LAUNCHER_INODE": str(identity.st_ino),
                },
            },
        )
        command, options = self.native.launch
        init = str(runtime / "init.lua")
        expected = ["/usr/bin/open", "-n", "-g", "-W", str(copied), "--args"]
        self.assertEqual(command, expected + ["-MJConfigFile", init])
        self.assertEqual(options["env"]["KEEP"], "1")
        self.assertNotIn("ERGOPTI_LAUNCHER_INODE", options["env"])
        self.assertEqual(options["stderr"], probe.subprocess.STDOUT)
        self.assertEqual(options["stdout"].name, str(self.output / "launch.log"))
        executable = copied / "Contents/MacOS/Hammerspoon"
        self.assertEqual(self.native.matched, executable)
        self.assertEqual(self.native.cleaned[0][1], executable)
        written = (self.output / "receipt.json").read_text()
        self.assertTrue(written.startswith('{\n  "registered"'))
        self.assertTrue(written.endswith("}\n"))
        self.assertEqual(
            json.loads(written),
            {
                "registered": True,
                "result": self.native.receipt,
                "application_cleanup": "confirmed",
            },
        )

    def test_host_requirements(self):
        message = "^Native environment acceptance requires a hosted macOS runner$"
        for target, name, value in ((probe.sys, "platform", "linux"),):
            with patch.object(target, name, value):
                with self.assertRaisesRegex(RuntimeError, message):
                    self.observe()
        with patch.dict("os.environ", {"RUNNER_ENVIRONMENT": "self-hosted"}):
            with self.assertRaisesRegex(RuntimeError, message):
                self.observe()
        self.assertFalse(self.output.exists())

    def test_changed_executable_is_not_launched(self):
        self.native.executable_bytes = b"other"
        with self.assertRaisesRegex(ValueError, "^Extracted native helper executable changed$"):
            self.observe()
        self.assertEqual(self.registered, [])

    def test_every_acceptance_condition(self):
        for changes, owners in (
            ({"error": "boom"}, [1]),
            ({"good_exit": 1}, [1]),
            ({"wrong_identity_exit": 0}, [1]),
            ({"parent_identity_absent": 1}, [1]),
            ({"forbidden_started": None}, [1]),
            ({}, []),
            ({}, [1, 2]),
        ):
            with self.subTest(changes=changes, owners=owners):
                shutil.rmtree(self.output, ignore_errors=True)
                self.native.receipt = dict(self.native.receipt, **changes)
                self.native.owners = owners
                with self.assertRaisesRegex(RuntimeError, "^" + FAILURE + "{"):
                    self.observe()
                written = json.loads((self.output / "receipt.json").read_text())
                self.assertNotIn("result", written)
                self.assertEqual(written["application_cleanup"], "confirmed")
                for key in changes:
                    self.native.receipt.pop(key)
                self.native.receipt.update(
                    good_exit=0,
                    wrong_identity_exit=64,
                    parent_identity_absent=True,
                    forbidden_started=False,
                )

    def test_waits_for_the_result(self):
        self.native.delay = 2
        self.observe()
        self.assertEqual(self.native.sleeps, [0.05, 0.05])

    def test_unsettled_probe(self):
        message = "^Native Hammerspoon environment probe did not settle$"
        self.native.receipt = None
        with self.assertRaisesRegex(RuntimeError, message):
            self.observe()
        # Five simulated seconds per poll: the twentieth second ends the wait.
        self.assertEqual(len(self.native.sleeps), 4)
        self.assertEqual(len(self.native.cleaned), 1)
        shutil.rmtree(self.output)
        self.native.exit, self.native.sleeps = 0, []
        with self.assertRaisesRegex(RuntimeError, message):
            self.observe()
        self.assertEqual(self.native.sleeps, [])


class CommandLineMutationTests(unittest.TestCase):
    def run_script(self, *arguments):
        output = io.StringIO()
        with patch("sys.argv", ["probe", *arguments]), redirect_stdout(output):
            runpy.run_path(probe.__file__, run_name="__main__")
        return output.getvalue()

    def test_selection_reads_the_retained_package(self):
        package = json.loads(
            (
                Path(probe.__file__).parents[2] / "fixtures/hs274-native-helper-package.json"
            ).read_text()
        )
        self.assertEqual(probe.selection(), package)
        self.assertEqual(
            self.run_script("selection"),
            f"run_id={package['producer_run']}\nartifact_name={package['artifact_name']}\n",
        )

    def test_other_arguments_are_refused(self):
        message = (
            "Expected selection, or artifact directory, Hammerspoon app, and new output directory"
        )
        for arguments in ((), ("selection", "x"), ("a", "b")):
            with self.subTest(arguments):
                with self.assertRaises(SystemExit) as failure:
                    self.run_script(*arguments)
                self.assertEqual(str(failure.exception), message)

    def test_three_arguments_observe(self):
        with self.assertRaisesRegex(RuntimeError, "hosted macOS runner"):
            with patch.dict("os.environ", {"RUNNER_ENVIRONMENT": "local"}):
                self.run_script("a", "b", "c")


if __name__ == "__main__":
    unittest.main()
