#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_cold_bootstrap_receiving_mutation_test.py
"""Receive the cold installation inside a temporary world of fakes.

Nothing native runs (macos_cold_bootstrap_mutation_support.py fakes every native
edge): these pin what the receiver refuses, runs and records.
"""

import json
import os
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_dirs as app_dirs  # noqa: E402
import macos_cold_bootstrap as cold  # noqa: E402
import macos_engine  # noqa: E402
from macos_cold_bootstrap_mutation_support import (  # noqa: E402
    ARCHIVE,
    SHA,
    UV_OUTPUT,
    World,
    sha256,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.world = World(Path(temporary.name).resolve())

    def refused(self, message, kind=RuntimeError):
        with self.assertRaisesRegex(kind, message):
            self.world.receive()


class Success(Base):
    HOST = {
        "KEEP": "1",
        "DEVELOPER_DIR": "/dev-dir",
        "ERGOPTI_OTHER": "1",
        "UV_INDEX": "1",
        "PYTHONPATH": "1",
        "http_proxy": "1",
        "HTTPS_PROXY": "1",
        "All_Proxy": "1",
        "NO_PROXY": "1",
        "BASH_ENV": "1",
        "ENV": "1",
        "VIRTUAL_ENV": "1",
        "CONDA_PREFIX": "1",
    }

    def setUp(self):
        super().setUp()
        with mock.patch.dict(os.environ, self.HOST, clear=True):
            self.world.receive()

    def test_the_caller_runs_sandboxed_on_a_cold_private_home(self):
        world, output = self.world, self.world.output
        command, options, config = world.launched
        copied = output / f"{APP}.app"
        engine = macos_engine.engine_executable(copied)
        profile = output / "cold-runtime.sb"
        lua = world.repo / f"{rel('tools', 'diagnostics')}/macos/launch/macos_cold_bootstrap.lua"
        self.assertEqual(
            command,
            ["/usr/bin/sandbox-exec", "-f", str(profile), str(engine)]
            + ["-MJConfigFile", str(lua)],
        )
        self.assertEqual(options["stderr"], subprocess.STDOUT)
        self.assertEqual((output / "launch.log").read_bytes(), b"consumer log\n")
        home = output / "home"
        helper = copied / f"Contents/MacOS/{APP}"
        identity = helper.stat()
        self.assertEqual(
            options["env"],
            {
                "KEEP": "1",
                "DEVELOPER_DIR": "/dev-dir",
                "HOME": str(home),
                "TMPDIR": str(output / "tmp"),
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "XDG_CACHE_HOME": str(home / ".cache"),
                "ERGOPTI_CONFIG_DIR": str(home / "config"),
                "ERGOPTI_LAUNCHER_EXECUTABLE": str(helper),
                "ERGOPTI_LAUNCHER_DEVICE": str(identity.st_dev),
                "ERGOPTI_LAUNCHER_INODE": str(identity.st_ino),
                "ERGOPTI_COLD_BOOTSTRAP_CONFIG": str(output / "config.json"),
            },
        )
        driver = copied / "Contents/Resources" / cold.PREFIX / "macos"
        support = home / app_dirs.SUPPORT_RELATIVE
        self.assertEqual(
            config,
            {
                "home": str(home),
                "driver": str(driver),
                "shared": str(driver.parent / "common"),
                "venv": str(support / "mlx-venv"),
                "uv_root": str(support / "mlx-uv"),
                "helper": str(helper),
                "result": str(output / "result.json"),
                "denied_runtime_paths": [str(world.runtime)],
            },
        )
        self.assertTrue((output / "config.json").read_text().endswith("}\n"))
        self.assertEqual(home.stat().st_mode & 0o777, 0o700)
        self.assertEqual((output / "tmp").stat().st_mode & 0o777, 0o700)
        self.assertEqual(profile.read_text(), cold.sandbox_profile([str(world.runtime)]))

    def test_the_signature_is_verified_on_the_private_copy(self):
        copied = str(self.world.output / f"{APP}.app")
        self.assertEqual(
            self.world.calls[:2],
            [
                (["/usr/bin/ditto", str(self.world.app), copied], {"check": True}),
                (
                    ["/usr/bin/codesign", "--verify", "--strict", "--deep", copied],
                    {"check": True},
                ),
            ],
        )
        self.assertEqual(self.world.isolate.call_args.args[0].get("KEEP"), None)

    def test_the_installed_runtimes_are_probed_inside_the_sandbox(self):
        output = self.world.output
        config = self.world.launched[2]
        profile = str(output / "cold-runtime.sb")
        sandboxed = [c for c in self.world.calls if c[0][0] == "/usr/bin/sandbox-exec"]
        (python, python_options), (uv, uv_options) = sandboxed[-2:]
        head = ["/usr/bin/sandbox-exec", "-f", profile]
        self.assertEqual(python[:6], head + [config["venv"] + "/bin/python", "-I", "-c"])
        self.assertIn("import sys,platform,mlx_lm,huggingface_hub", python[6])
        self.assertIn("==(3,11);assert platform.machine()=='arm64';", python[6])
        self.assertEqual(uv, head + [config["uv_root"] + "/bin/uv", "--version"])
        for options, timeout in ((python_options, 120), (uv_options, 10)):
            self.assertEqual(options.pop("env"), self.world.launched[1]["env"])
            self.assertEqual(
                options,
                {"capture_output": True, "text": True, "timeout": timeout, "check": True},
            )

    def test_the_receipt_records_the_admitted_inputs_and_outcome(self):
        world, output = self.world, self.world.output
        text = (output / "receipt.json").read_text(encoding="utf-8")
        report = json.loads(text)
        self.assertEqual(text, json.dumps(report, indent=2) + "\n")
        copied = output / f"{APP}.app"
        runtime = world.runtime.stat()
        tool = f"{rel('tools', 'diagnostics')}/macos/launch/macos_cold_bootstrap"
        sources = {
            relative: sha256((world.repo / cold.PREFIX / relative).read_bytes())
            for relative in cold.SOURCE_PATHS
        }
        observation = {
            "path": str(world.runtime),
            "sha256": sha256(b"stock runtime"),
            "device": str(runtime.st_dev),
            "inode": str(runtime.st_ino),
            "bytes": 13,
            "read_denied": True,
            "native": True,
            "exec_denied": True,
        }
        profile = (output / "cold-runtime.sb").read_bytes()
        driver = copied / "Contents/Resources" / cold.PREFIX / "macos"
        fingerprint = ":".join(
            sha256((driver / name).read_bytes()) for name in ("pyproject.toml", "uv.lock")
        )
        self.assertEqual(report.pop("caller"), world.result)
        self.assertEqual(report, expected_report(sources, observation, profile, fingerprint, tool))

    def test_the_consumer_is_cleaned_up_through_the_native_lifecycle(self):
        native, engine, consumer = self.world.lifecycle[0]
        self.assertEqual(len(self.world.lifecycle), 1)
        self.assertEqual(engine, macos_engine.engine_executable(self.world.output / f"{APP}.app"))
        self.assertIsNone(consumer.poll())
        helper = self.world.output / f"{APP}.app/Contents/MacOS/{APP}"
        self.assertEqual(set(self.world.asked), {helper})
        self.assertEqual(self.world.signals, [])


def expected_report(sources, observation, profile, fingerprint, tool):
    return {
        "version": 1,
        "sha": SHA,
        "build_commit": SHA,
        "platform": "darwin",
        "architecture": "arm64",
        "runtime_environment": "controlled isolated cold environment",
        "signature_verified": True,
        "status": "passed",
        "sources": sources,
        "diagnostics": {tool + ".py": sha256(b"receiver"), tool + ".lua": sha256(b"caller")},
        "launcher_sha256": sha256(b"launcher"),
        "hammerspoon_sha256": sha256(b"engine"),
        "official_hammerspoon": {
            "version": "1.1.1",
            "sha256": sha256(ARCHIVE),
            "bytes": len(ARCHIVE),
        },
        "isolation": {
            "profile_sha256": sha256(profile),
            "paths": [observation["path"]],
            "observations": [observation],
            "host_files_preserved": True,
        },
        "uv": "uv 0.13.17",
        "uv_cli_output": UV_OUTPUT,
        "python": "3.11.9",
        "imports": "passed",
        "fingerprint": fingerprint,
        "helpers_retired": True,
        "managed_runtime_isolated_exec": True,
        "cleanup": True,
    }


class Admission(Base):
    def nothing_launched(self, message, kind=RuntimeError):
        self.refused(message, kind)
        self.assertIsNone(self.world.launched)

    def test_an_invalid_signature_stops_before_anything_runs(self):
        self.world.codesign_status = 1
        self.nothing_launched("codesign", subprocess.CalledProcessError)

    def test_the_launcher_and_the_engine_are_both_required(self):
        for path in (self.world.helper, macos_engine.engine_executable(self.world.app)):
            with self.subTest(path=path.name):
                data = path.read_bytes()
                path.unlink()
                shutil.rmtree(self.world.output, ignore_errors=True)
                self.nothing_launched("^Signed native launcher and embedded Hammerspoon are")
                path.write_bytes(data)

    def test_the_build_stamp_names_the_ci_commit_exactly_once(self):
        stamp = self.world.app / "Contents/Resources" / cold.PREFIX / "common/build_stamp.txt"
        for text in ("commit=other\n", f"commit={SHA}\ncommit={SHA}\n"):
            with self.subTest(text=text):
                stamp.write_text(text, encoding="utf-8")
                shutil.rmtree(self.world.output, ignore_errors=True)
                self.nothing_launched("^Cold signed application build stamp differs")

    def test_only_the_pinned_official_archive_is_accepted(self):
        archive = self.world.repo / "cache/Hammerspoon-1.1.1.zip"
        for data in (ARCHIVE + b"x", ARCHIVE[::-1]):
            with self.subTest(data=data):
                archive.write_bytes(data)
                shutil.rmtree(self.world.output, ignore_errors=True)
                self.nothing_launched("pinned official Hammerspoon archive")

    def test_another_engine_version_is_refused(self):
        info = macos_engine.engine_bundle(self.world.app) / "Contents/Info.plist"
        info.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "1.1.0"}))
        self.nothing_launched("^Cold native Hammerspoon version differs$")

    def test_a_stale_bundled_source_is_refused(self):
        stale = cold.SOURCE_PATHS[0]
        (self.world.app / "Contents/Resources" / cold.PREFIX / stale).write_text("old")
        self.nothing_launched("^Cold bundle source is stale: " + stale)

    def test_a_refused_compactor_is_not_read_as_an_empty_source(self):
        self.world.compactor_status = 1
        self.nothing_launched("node", subprocess.CalledProcessError)


class Outcome(Base):
    def failed(self, message):
        self.refused(message)
        report = self.world.receipt()
        self.assertEqual(report["status"], "failed")
        self.assertEqual(len(self.world.lifecycle), 1)
        return report

    def test_a_consumer_that_exits_without_a_receipt_fails(self):
        self.world.publish_at = float("inf")
        self.world.exit_code = 0
        report = self.failed("^Cold Hammerspoon caller did not publish a terminal receipt$")
        self.assertEqual(self.world.clock.sleeps, [])
        self.assertNotIn("caller", report)

    def test_the_caller_has_1920_seconds_polled_every_fifth_of_a_second(self):
        self.world.publish_at = 1919.5
        self.world.receive()
        self.assertEqual(set(self.world.clock.sleeps), {0.2})
        self.assertEqual(self.world.receipt()["status"], "passed")

    def test_the_caller_is_abandoned_at_the_deadline(self):
        self.world.publish_at = 1920.5
        self.failed("did not publish a terminal receipt")
        self.assertGreaterEqual(self.world.clock.now, 1920)
        self.assertLess(self.world.clock.now, 1920.3)

    def steps_of(self, seconds):
        """Make every wait last exactly this long, so a deadline is met to the tick."""
        waits = []

        def sleep(_requested):
            waits.append(seconds)
            self.world.clock.now += seconds

        self.world.clock.sleep = sleep
        return waits

    def test_reaching_the_caller_deadline_exactly_is_already_too_late(self):
        waits = self.steps_of(960.0)
        self.world.publish_at = float("inf")
        self.failed("did not publish a terminal receipt")
        self.assertEqual(len(waits), 2)

    def test_the_cleanup_stops_waiting_exactly_at_its_deadline(self):
        waits = self.steps_of(60.0)
        answers = iter([[]])
        self.world.survivors = lambda: next(answers, [7])
        self.refused("cleanup remains unsettled")
        # One wait for the caller's receipt, one for the surviving helper.
        self.assertEqual(len(waits), 2)

    def test_a_refusing_caller_receipt_is_kept_in_the_evidence(self):
        self.world.during = lambda: setattr(cold, "validate", mock.Mock(side_effect=KeyError("x")))
        original = cold.validate
        self.addCleanup(setattr, cold, "validate", original)
        with self.assertRaises(KeyError):
            self.world.receive()
        self.assertEqual(self.world.receipt()["caller"], self.world.result)

    def test_a_python_of_another_version_fails(self):
        self.world.python_version = "3.11.8\n"
        self.failed("^Cold managed Python version differs from pinned download$")

    def test_a_fingerprint_of_other_inputs_fails(self):
        self.world.sync_hash = "0:0"
        self.failed("^Cold published fingerprint differs from real locked inputs$")

    def test_a_child_that_survives_the_receipt_fails_and_is_terminated(self):
        self.world.survivors = lambda: [7] if self.world.clock.now < 1.0 else []
        report = self.failed("^Cold native helper processes remain after terminal receipt$")
        helper = self.world.output / f"{APP}.app/Contents/MacOS/{APP}"
        self.assertEqual(self.world.signals, [(7, helper, signal.SIGTERM)])
        self.assertIs(report["cleanup"], True)
        self.assertGreaterEqual(self.world.clock.now, 1.0)
        self.assertLess(self.world.clock.now, 2.0)

    def test_a_child_that_never_exits_leaves_an_unsettled_cleanup(self):
        answers = iter([[]])
        self.world.survivors = lambda: next(answers, [7])
        self.refused("^Cold native helper cleanup remains unsettled$")
        self.assertIs(self.world.receipt()["cleanup"], False)
        self.assertEqual(set(self.world.clock.sleeps), {0.2})
        self.assertGreaterEqual(self.world.clock.now, 60)
        self.assertLess(self.world.clock.now, 60.6)

    def changed(self, message, change):
        self.world.during = change
        self.refused(message)
        self.assertFalse((self.world.output / "receipt.json").exists())

    def test_a_stock_runtime_changed_during_receiving_is_reported(self):
        self.changed(
            "^Stock runtime changed during cold receiving$",
            lambda: self.world.runtime.write_bytes(b"other runtime"),
        )

    def test_a_repository_source_changed_during_receiving_is_reported(self):
        relative = cold.SOURCE_PATHS[0]

        def change():
            (self.world.repo / cold.PREFIX / relative).write_text("new")
            copied = self.world.output / f"{APP}.app/Contents/Resources"
            (copied / cold.PREFIX / relative).write_text("new")

        self.changed("^Cold repository source changed during receiving$", change)

    def test_a_diagnostic_changed_during_receiving_is_reported(self):
        lua = (
            self.world.repo / f"{rel('tools', 'diagnostics')}/macos/launch/macos_cold_bootstrap.lua"
        )
        self.changed(
            "^Cold diagnostic source changed during receiving$",
            lambda: lua.write_text("new"),
        )


class Entry(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def command(self, *arguments):
        script = DIAGNOSTICS / "macos/launch/macos_cold_bootstrap.py"
        environment = dict(os.environ, GITHUB_SHA="")
        return subprocess.run(
            [sys.executable, str(script), *arguments],
            capture_output=True,
            text=True,
            env=environment,
            cwd=self.root,
            timeout=60,
        )

    def test_both_paths_are_required_and_a_refusal_fails_the_command(self):
        for arguments in (["--app", "a"], ["--output", "o"]):
            result = self.command(*arguments)
            self.assertEqual(result.returncode, 2)
            self.assertIn("required", result.stderr)
        result = self.command("--app", "absent.app", "--output", "evidence")
        self.assertEqual(result.returncode, 1)
        self.assertFalse((self.root / "evidence").exists())

    def receive(self, app, output):
        calls = []
        with (
            mock.patch.object(cold.sys, "platform", "darwin"),
            mock.patch.object(cold.platform, "machine", lambda: "arm64"),
            mock.patch.dict(os.environ, {"GITHUB_SHA": SHA}),
            mock.patch.object(cold, "receive_owned", lambda *values: calls.append(values)),
        ):
            cold.receive(app, output)
        return calls

    def test_relative_paths_are_made_absolute_and_a_missing_app_creates_nothing(self):
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        with self.assertRaises(FileNotFoundError):
            self.receive(Path("absent.app"), Path("evidence"))
        self.assertFalse(Path("evidence").exists())
        Path("built.app").mkdir()
        calls = self.receive(Path("built.app"), Path("evidence"))
        root = Path.cwd()
        self.assertEqual(calls, [(root / "built.app", root / "evidence", SHA)])


if __name__ == "__main__":
    unittest.main()
