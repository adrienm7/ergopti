# tools/diagnostics/native_global_switcher/switcher_scope_support.py
"""The persistent native scope against a recorded owner and release inventory."""

import contextlib
import io
import json
import shutil
import signal
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_native_probe as subject

HERE = Path(subject.__file__).resolve().parent
SOURCES = (
    "GlobalSwitcherFixture.swift",
    "GlobalSwitcherHardware.swift",
    "global-switcher.lua",
    "run_native_probe.py",
    "run_ci_probe.py",
    "native_controller_owner.py",
    "probe_receipts.py",
)
PIDS = {"fixture_b": 21, "fixture_a": 22, "hammerspoon": 23, "build_tool": 9}


class Group:
    def __init__(self, role, returncode=0):
        self.process = SimpleNamespace(pid=PIDS[role], returncode=returncode)
        self.settled = True
        self.exit = None
        self.waits = []

    def wait_for_exit(self, timeout):
        self.waits.append(timeout)

    def settle(self):
        return self.settled

    def observe_exit(self):
        return self.exit


class Owner:
    """Stands for the controller owner: builds what each tool would build."""

    def __init__(self, test, native, ownership, scratch):
        self.test, self.scratch = test, Path(scratch)
        self.constructed = (native, ownership)
        self.capabilities, self.commands, self.cancels = [], [], []
        self.cancel_requested = self.qualification_refused = False
        self.hs = None
        self.external = object()

    def acquire_external(self, *arguments):
        return self.external

    def request_cancel(self, reason):
        self.cancels.append(reason)
        self.cancel_requested = True

    def receipts(self):
        return [{"role": role} for role, _ in self.capabilities]

    def acquire(self, role, arguments, stdout, stderr):
        self.test.assertIs(stdout, stderr)
        group = Group(role)
        self.commands.append((role, arguments, group))
        self.test.logs.append(stdout)
        if role == "build_tool":
            self.test.build(arguments, group)
        else:
            self.capabilities.append((role, group))
            if role.startswith("fixture_"):
                text = self.test.ready.get(role, "READY %d\n" % group.process.pid)
                stdout.write(text.encode())
                stdout.flush()
            else:
                self.hs = group
                self.test.launched(self, group)
        return group

    def retire_until_settled(self, receipt, current, publish, pause):
        self.retirement = {"receipt": receipt(), "current": current()}
        self.test.assertIs(pause, subject.time.sleep)
        publish({"pending": True})
        self.retirement["pending"] = json.loads((self.scratch / "report.json").read_text())


class Scope(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        self.scratch = self.base / "scratch"
        self.scratch.mkdir(mode=0o700)
        self.libraries = [self.base / "owner.py", self.base / "inventory.py"]
        for path in self.libraries:
            path.write_bytes(path.name.encode())
        self.app = self.base / "Hammerspoon.app"
        self.app.mkdir()
        (self.app / "hs").write_bytes(b"binary")
        self.archive = self.base / "a.zip"
        self.archive.write_bytes(b"zip")
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        self.logs, self.events, self.ready = [], [], {}
        self.owner = None
        self.payload = 5
        self.result = {"status": "observed"}
        self.on_launch = lambda owner, group: None
        self.clock = 100.0
        self.pauses = []
        self.qualified = True

    def build(self, arguments, group):
        program = arguments[0]
        if program == "/usr/bin/ditto" and arguments[1] != "-x":
            shutil.copytree(arguments[1], arguments[2])
        elif program == "/usr/bin/ditto":
            (Path(arguments[4]) / "Hammerspoon.app").mkdir()
            (Path(arguments[4]) / "Hammerspoon.app/hs").write_bytes(b"extracted")
        elif program == "/usr/bin/xcrun":
            Path(arguments[-1]).write_bytes(Path(arguments[-3]).name.encode())
        elif program == "/bin/cp":
            shutil.copyfile(arguments[1], arguments[2])

    def launched(self, owner, group):
        if self.result is not None:
            (self.scratch / "native-result.json").write_text(json.dumps(self.result))
        self.on_launch(owner, group)

    def sleep(self, seconds):
        self.pauses.append(seconds)
        self.clock += 4.0

    def inventory(self):
        def trusted_asset(scratch, *, metadata_token):
            self.events.append(("trusted", scratch, metadata_token))
            return {
                "size": 5,
                "digest": "sha256:" + "c" * 64,
                "browser_download_url": "https://x.invalid/a",
            }

        @contextlib.contextmanager
        def bootstrap_response(phase, request, *, timeout):
            self.events.append(("download", phase, request, timeout))
            yield io.BytesIO(b"y" * self.payload)

        def verify_bundle(app, archive, native, ownership):
            self.events.append(("bundle", app, archive, native, ownership))
            return app / "hs", "domain"

        return SimpleNamespace(
            ASSET="Asset.zip",
            validate_metadata_token=lambda token: token,
            trusted_asset=trusted_asset,
            bootstrap_response=bootstrap_response,
            verify_archive=lambda archive, asset: self.events.append(("zip", archive)),
            verify_bundle=verify_bundle,
        )

    def main(self, download=False):
        route = ["--download"] if download else []
        if not download:
            route = ["--hammerspoon-app", str(self.app)]
            route += ["--hammerspoon-archive", str(self.archive)]
        argv = route + ["--owner-library", str(self.libraries[0])]
        argv += ["--inventory-library", str(self.libraries[1]), "--scratch", str(self.scratch)]
        modules = {
            "ownership": SimpleNamespace(NativeProcessGroups=lambda: "native"),
            "inventory": self.inventory(),
        }
        self.loaded = []

        def pinned(path, kind):
            self.loaded.append((path, kind))
            return modules[kind]

        def construct(native, ownership, scratch):
            self.owner = Owner(self, native, ownership, scratch)
            return self.owner

        self.qualify = mock.Mock(side_effect=lambda *a: self.qualified)
        printed = io.StringIO()
        with (
            mock.patch.object(subject.sys, "platform", "darwin"),
            mock.patch.object(subject, "pinned_module", pinned),
            mock.patch.object(subject, "ProbeControllerOwner", construct),
            mock.patch.object(subject, "qualify", self.qualify),
            mock.patch.object(subject.time, "sleep", self.sleep),
            mock.patch.object(subject.time, "monotonic", lambda: self.clock),
            mock.patch.object(subject.uuid, "uuid4", lambda: SimpleNamespace(hex="n1")),
            mock.patch.dict(subject.os.environ, {"ERGOPTI_NATIVE_HS_METADATA_TOKEN": "tok"}),
            contextlib.redirect_stdout(printed),
        ):
            status = subject.main(argv)
        self.printed = json.loads(printed.getvalue())
        text = (self.scratch / "report.json").read_text()
        self.assertTrue(text.endswith("}\n"))
        self.assertTrue(text.startswith('{\n  "coverage"'), text[:40])
        self.report = json.loads(text)
        return status
