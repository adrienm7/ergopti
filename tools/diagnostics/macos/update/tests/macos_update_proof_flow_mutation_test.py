#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_update_proof_flow_mutation_test.py
"""Pin the installation, the whole update and the command line of the proof."""

import contextlib
import functools
import io
import json
import os
import plistlib
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from macos_update_proof_mutation_test import (
    APP,
    Temporary,
    done,
    proof,
)

# When the new engine started, and what its driver log says from then on.
STARTED = "Mon Jan  1 10:00:00 2024"
ASKS = "2024-01-01 10:00:05:000 Onboarding wizard opened."
EARLIER = "2024-01-01 09:59:59:000 Onboarding wizard opened."


class Installation(Temporary):
    def install(self, bundles=(f"{APP}.app",)):
        applications = self.root / "Applications"
        applications.mkdir(exist_ok=True)
        calls, sealed = [], []

        def command(*arguments):
            calls.append(arguments)
            if arguments[1] == "-x":
                for name in bundles:
                    (Path(arguments[-1]) / name).mkdir()
            else:
                (Path(arguments[2]) / "Contents").mkdir(parents=True)
                (Path(arguments[2]) / "Contents/Info.plist").write_bytes(plistlib.dumps({"k": "v"}))

        keychain = SimpleNamespace(seal=sealed.append)
        with (
            mock.patch.object(proof, "command", command),
            mock.patch.object(proof, "APPLICATIONS", applications),
        ):
            app = proof.install_published(Path("/a.zip"), "key", "http://x", keychain)
        return app, calls, sealed

    def test_unpacks_points_and_seals(self):
        app, calls, sealed = self.install()
        self.assertEqual(app, self.root / f"Applications/{APP}.app")
        self.assertEqual(calls[0][:4], ("ditto", "-x", "-k", "/a.zip"))
        self.assertEqual(calls[1][2], str(app))
        self.assertEqual(sealed, [app])
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        self.assertEqual(info["SUFeedURL"], "http://x/appcast.xml")
        self.assertEqual(info["SUPublicEDKey"], "key")
        with self.assertRaisesRegex(
            RuntimeError,
            f"^The proof needs a fresh machine: \\['{APP}.app'\\] already installed.$",
        ):
            self.install()

    def test_one_application_per_archive(self):
        for bundles in ((), ("a.app", "b.app")):
            with self.assertRaisesRegex(
                RuntimeError, f"^/a.zip holds {len(bundles)} applications.$"
            ):
                self.install(bundles)


class FakeKeychain:
    """Records when the throwaway keychain is opened and closed."""

    certificate = "CERT"

    def __init__(self, events, identity):
        self.events = events
        events.append(("keychain", identity))

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.events.append(("closed",))


class Update(Temporary):
    """The whole update against a fake machine."""

    driver_log = ASKS

    def setUp(self):
        super().setUp()
        self.applications = self.root / "Applications"
        self.current = self.applications / f"{APP}.app"
        self.identity = self.root / "identity"
        self.identity.mkdir()
        (self.identity / "sparkle-public-key").write_text("PUB")
        self.home = self.root / "home"
        self.output = self.root / "out/evidence"
        self.updates = True
        self.verify = done()
        self.buttons = "pressed\tUpdate\tInstall\nignored pressed\n"
        self.events, self.waits = [], []
        self.checks, self.executables = [], []

    def plist(self, app, **values):
        (app / "Contents").mkdir(parents=True, exist_ok=True)
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(values))

    def run_update(self):
        new_app = self.root / "New.app"
        self.plist(
            new_app, CFBundleVersion="999", CFBundleExecutable="New", CFBundleIdentifier="new.id"
        )
        published = self.applications / "Old.app"
        log = self.home / f"Library/Logs/{APP}/launcher.log"
        previous = self.applications / "Old.app.previous"

        def build_feed(app, identity, sign, folder):
            self.events.append(("feed", app, identity, sign, folder.name))
            folder.mkdir()
            self.work = folder.parent
            return 'url="https://h/r/App.zip"'

        server = SimpleNamespace(server_port=81, shutdown=lambda: self.events.append(("down",)))

        def serve(folder):
            self.served = folder
            return server, ["/appcast.xml"]

        def install(archive, key, address, keychain):
            self.events.append(("install", archive, key, address))
            self.plist(
                published,
                CFBundleIdentifier="old.id",
                CFBundleShortVersionString="1.0",
                CFBundleVersion="1",
                CFBundleExecutable="Old",
                CFBundleURLTypes=[{"CFBundleURLSchemes": ["ergo"]}],
            )
            return published

        self.drive(build_feed, serve, install, self.launcher(log, previous))
        return proof.update(Path("/a.zip"), new_app, self.identity, Path("/sign"), self.output)

    def launcher(self, log, previous):
        def popen(arguments, **options):
            self.launch = (arguments, options)
            (self.output / "buttons.log").write_text(self.buttons)
            log.parent.mkdir(parents=True)
            if self.updates:
                self.plist(self.current, CFBundleVersion="999")
                log.write_text(f"moved {previous} to the Trash\n")
            else:
                log.write_text("nothing\n")
            (log.parent / f"{APP}_2024.log").write_text(f"{EARLIER}\n{self.driver_log}\n")
            return SimpleNamespace(poll=lambda: 0)

        return popen

    def drive(self, build_feed, serve, install, popen):
        """Replace every collaborator of the update for the rest of the test."""

        def command(*arguments, environment=None):
            if arguments[0] != "ps":
                self.events.append(arguments)
                return ""
            self.asked_start = (arguments, environment)
            return STARTED + "\n"

        def running(executable):
            self.executables.append(executable)
            return [1] if self.updates else []

        def run(arguments, **options):
            self.events.append(tuple(arguments))
            self.checks.append(options)
            if arguments[0] == "codesign":
                return self.verify
            return done(stdout="nonce\n")

        for name, value in (
            ("APPLICATIONS", self.applications),
            ("CURRENT_APP", self.current),
            ("build_feed", build_feed),
            ("serve", serve),
            ("SigningKeychain", functools.partial(FakeKeychain, self.events)),
            ("install_published", install),
            ("command", command),
            ("build_button_library", lambda work: work / "b.dylib"),
            ("running", running),
            ("certificate_of", lambda app, work: "CERT"),
            ("wait_for", lambda condition, seconds: self.waits.append((condition(), seconds))),
        ):
            self.patch(proof, name, value)
        self.patch(proof.secrets, "token_hex", lambda size: "nonce" if size == 8 else "?")
        self.patch(proof.subprocess, "Popen", popen)
        self.patch(proof.subprocess, "run", run)
        patched = mock.patch.dict(os.environ, {"HOME": str(self.home)})
        patched.start()
        self.addCleanup(patched.stop)

    def patch(self, owner, name, value):
        patched = mock.patch.object(owner, name, value)
        patched.start()
        self.addCleanup(patched.stop)

    def test_a_successful_update_is_recorded(self):
        report = self.run_update()
        published = self.applications / "Old.app"
        previous = self.applications / "Old.app.previous"
        self.assertEqual(report["failures"], [])
        facts = dict(report["facts"])
        self.assertEqual(facts.pop("applications"), [f"{APP}.app"])
        self.assertEqual(
            facts,
            {
                "from": "1.0",
                "installed_as": "Old.app",
                "asked_paths": ["/appcast.xml"],
                "pressed": ["pressed\tUpdate\tInstall"],
                "published_launcher_exit": 0,
                "expected_build": "999",
                "installed_build": "999",
                "signature": "intact",
                "expected_certificate": "CERT",
                "certificate": "CERT",
                "launcher_runs": True,
                "engine_runs": True,
                "expected_preference": "nonce",
                "preference": "nonce",
                "permission": "asked",
                "engine": f"Contents/Frameworks/{APP}Engine.app",
                "previous_retired": True,
            },
        )
        self.assertTrue(self.work.name.startswith("ergopti-update-proof-run-"))
        self.assertEqual(self.served, self.work / "feed")
        self.assertEqual(
            (self.work / "feed/appcast.xml").read_text(), 'url="http://127.0.0.1:81/App.zip"'
        )
        self.assertEqual(
            self.events,
            [
                ("feed", self.root / "New.app", self.identity, Path("/sign"), "feed"),
                ("keychain", self.identity),
                ("install", Path("/a.zip"), "PUB", "http://127.0.0.1:81"),
                ("closed",),
                ("ditto", str(published), str(previous)),
                (
                    "defaults", "write", "old.id.hammerspoon", "ergopti.update_proof",
                    "-string", "nonce",
                ),
                ("codesign", "--verify", "--deep", "--strict", str(self.current)),
                ("defaults", "read", "new.id.hammerspoon", "ergopti.update_proof"),
                ("down",),
            ],
        )  # fmt: skip
        arguments, options = self.launch
        self.assertEqual(arguments, [str(published / "Contents/MacOS/Old")])
        environment = options["env"]
        self.assertEqual(environment["DYLD_INSERT_LIBRARIES"], str(self.work / "b.dylib"))
        self.assertEqual(environment["ERGOPTI_UPDATE_PROOF_DIRECTORY"], str(self.output))
        self.assertEqual(environment["ERGOPTI_UPDATE_PROOF_COMMAND"], "ergo://updater/check")
        self.assertIs(options["stderr"], subprocess.STDOUT)
        self.assertEqual(self.waits, [(True, 300), (True, 150), (True, 60)])
        arguments, environment = self.asked_start
        self.assertEqual(arguments, ("ps", "-o", "lstart=", "-p", "1"))
        self.assertEqual(environment["LC_ALL"], "C")
        answered = {"capture_output": True, "check": False, "text": True}
        self.assertEqual(self.checks, [answered, answered])
        engine = f"Contents/Frameworks/{APP}Engine.app/Contents/MacOS/{APP}Engine"
        self.assertEqual(
            set(self.executables), {self.current / "Contents/MacOS/New", self.current / engine}
        )
        self.assertEqual(
            (self.output / f"{APP}-launcher.log").read_text(),
            f"moved {previous} to the Trash\n",
        )
        self.assertEqual(
            (self.output / "report.json").read_text(), json.dumps(report, indent="\t") + "\n"
        )

    def test_a_missing_update_is_judged(self):
        self.updates = False
        self.verify = done(1, stderr=" no seal \n")
        report = self.run_update()
        facts = report["facts"]
        self.assertIsNone(facts["installed_build"])
        self.assertIsNone(facts["certificate"])
        self.assertEqual(facts["signature"], "no seal")
        self.assertIs(facts["previous_retired"], False)
        self.assertEqual(facts["permission"], "silent")
        self.assertEqual(self.waits, [(False, 300), (False, 0), (False, 0)])
        self.assertEqual(facts["applications"], [])

    def test_a_running_build_must_be_the_new_one_with_both_processes(self):
        self.updates = True
        self.buttons = ""
        real = self.plist

        def stale(app, **values):
            if app == self.current:
                values["CFBundleVersion"] = "1"
            real(app, **values)

        self.plist = stale
        report = self.run_update()
        self.assertEqual(self.waits[0], (False, 300))
        self.assertEqual([seconds for _, seconds in self.waits[1:]], [0, 0])
        self.assertEqual(report["facts"]["pressed"], [])
        self.assertIn("the installed build is 1, not 999", report["failures"])


class CommandLine(Temporary):
    def main(self, *arguments):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            code = proof.main(list(arguments))
        return code, output.getvalue()

    def test_releases(self):
        with (
            mock.patch.object(proof, "published_releases", return_value="all"),
            mock.patch.object(proof, "choose_releases", return_value=["v1"]) as choose,
        ):
            self.assertEqual(self.main("releases", "--except", "v0"), (0, '["v1"]\n'))
        choose.assert_called_once_with("all", proof.ARCHIVES, "v0")

    def test_build(self):
        with mock.patch.object(proof, "build_new_application") as build:
            self.assertEqual(self.main("build", "relative"), (0, ""))
        build.assert_called_once_with(Path("relative").resolve())

    def test_run_reports_each_failure(self):
        names = ["a", "b", "c", "d", "e"]
        for failures, code in (([], 0), (["x", "y"], 1)):
            report = {"facts": {"from": "1.0"}, "failures": failures}
            with mock.patch.object(proof, "update", return_value=report) as update:
                result, output = self.main("run", *names)
            update.assert_called_once_with(*[Path(n).resolve() for n in names])
            self.assertEqual(result, code)
            self.assertEqual(
                output,
                json.dumps(report, indent=2)
                + "\n"
                + "".join(f"::error title=Update from 1.0::{f}\n" for f in failures),
            )

    def test_usage_errors_and_help(self):
        for arguments in ((), ("build",), ("run", "a")):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                proof.main(list(arguments))
        output = io.StringIO()
        with contextlib.redirect_stdout(output), self.assertRaises(SystemExit):
            proof.main(["--help"])
        self.assertIn(
            "Update a published macOS application to the one this checkout builds, for real.",
            " ".join(output.getvalue().split()),
        )


if __name__ == "__main__":
    unittest.main()
