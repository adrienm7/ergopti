#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_observe_support.py
"""Every native owner of one acceptance run, faked over temporary files."""

import json
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe  # noqa: E402
from macos_brew_archive_acceptance_mutation_support import done  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]

SOURCES = (
    f"{rel('tools.build')}/macos/release/homebrew-cask.cjs",
    f"{rel('tools.build')}/macos/release/macos-release-archives.cjs",
    f"{rel('tools', 'diagnostics')}/macos/update/macos_brew_archive_acceptance.py",
    f"{rel('tools', 'diagnostics')}/macos/processes/macos_owned_process.py",
    f"{rel('tools', 'diagnostics')}/macos/apple-events/native_appleevent_probe_receiver.c",
    f"{rel('tools', 'diagnostics')}/macos/apple-events/native_appleevent_probe_sender.c",
    f"{rel('tools', 'diagnostics')}/macos/apple-events/native_appleevent_registration_test.m",
    f"{rel('tools', 'diagnostics')}/macos/apple-events/native_appleevent_probe_protocol.h",
    f"{rel('tools', 'diagnostics')}/macos/apple-events/native_appleevent_probe_pair.m",
)
A, B, C, D = probe.VERSIONS


class Evidence:
    failed = False
    ownership_closed = True

    def __init__(self):
        self.records = []
        self.closed = 0

    def record(self, phase, **facts):
        self.records.append((phase, facts))

    def close(self):
        self.closed += 1


class World:
    """Every native owner of one run, with one knob per refusal."""

    def __init__(self, root):
        self.root = root
        self.repository = root / "repository"
        for name in SOURCES:
            path = self.repository / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(name)
        self.parent = root / "fixtures"
        self.parent.mkdir()
        self.output = root / "receipt.json"
        self.evidence = Evidence()
        self.log = []
        self.host = ["same", "same"]
        self.signature_status = 1
        self.tar_bytes = None
        self.checksum = {}
        self.artifact = {}
        self.installed_after_refusal = {}
        self.retire = [True]
        self.debt = []
        self.during_retire = []
        self.server = SimpleNamespace(paths={}, requests=[], failures=[], add=self.add)
        self.fetch = lambda path: True
        self.boundary_error = None
        self.install_hook = lambda: None
        self.fixture = None

    def add(self, version, archive):
        path = "/" + version
        self.server.paths[path] = archive
        if self.fetch(path):
            self.server.requests.append(path)
        self.log.append(("serve", version, Path(archive).relative_to(self.fixture).as_posix()))
        return path

    def native_preconditions(self):
        return Path("/brew/bin/brew"), Path("/brew"), Path("/brew")

    def host_receipt(self, *_arguments):
        value = self.host.pop(0)
        if isinstance(value, BaseException):
            raise value
        return value

    def children(self, root, evidence=None):
        self.fixture = root
        return SimpleNamespace(
            run=self.run_child,
            retire=self.retire_children,
            active=["child"],
            groups={"child": "group"},
            debt=self.debt,
        )

    def retire_children(self):
        self.during_retire.append(
            json.loads(self.output.read_text()) if self.output.exists() else None
        )
        value = self.retire.pop(0)
        if isinstance(value, BaseException):
            raise value
        return value

    def run_child(self, command, **options):
        self.log.append(("run", command, options))
        if command[0] == "/usr/bin/codesign":
            corrupt = "corrupt" in command[-1]
            return done(command, self.signature_status if corrupt else 0, "", "")
        target = Path(command[2])
        source = Path(command[4]) / command[5]
        data = self.tar_bytes
        if data is None:
            data = b"tar of " + str(source.relative_to(self.fixture)).encode()
        target.write_bytes(data)
        return done(command, 0, "", "")

    def boundary(self, _children, repository):
        self.log.append(("boundary", repository))
        if self.boundary_error:
            raise self.boundary_error
        return {"boundary": 1}

    def brew(self, children, source, host):
        return Path("/copied/brew"), self.fixture / "tap", {"version": "Homebrew 1"}

    def signed_bundle(self, _children, version):
        app = self.fixture / ("source-" + version) / probe.BUNDLE
        (app / "Contents/_CodeSignature").mkdir(parents=True)
        (app / "Contents/_CodeSignature/CodeResources").write_text(version)
        return app

    def archives(self, _children, _repository, app):
        output = app.parent / "archives"
        output.mkdir()
        for suffix in (".zip", ".tar.xz"):
            (output / (probe.BUNDLE + suffix)).write_text(app.parent.name + suffix)
        return output

    def render(self, _children, _repository, tap, version, archive):
        self.log.append(("cask", version, archive.relative_to(self.fixture).as_posix()))
        return tap / "Casks/the-cask.rb"

    def invoke(self, _children, command, *, check=True):
        self.log.append(("brew", command[1], check))
        self.install_hook()
        if check:
            return done(command, 0, "", "")
        if "cask" not in self.checksum:
            good = probe.digest(self.fixture / ("source-" + C) / f"archives/{APP}.app.tar.xz")
            bad = probe.digest(self.fixture / f"corrupt/{APP}.app.tar.xz")
            values = {"code": 1, "marker": "SHA256 Mismatch", "good": good, "bad": bad}
            values.update(self.checksum)
            self.checksum["cask"] = True
            text = f"{values['marker']} {values['good']}"
            return done(command, values["code"], text, " " + values["bad"])
        values = {
            "code": 1,
            "a": "It seems the App source '",
            "b": f"{APP}.app",
            "c": "is not there.",
        }
        values.update(self.artifact)
        return done(command, values["code"], values["a"] + values["b"], "' " + values["c"])

    def verify(self, _children, version, source, cask):
        self.log.append(("verify", version, source.parent.name, cask))
        seen = sum(1 for entry in self.log if entry[:2] == ("verify", version))
        if seen > 1 and version in self.installed_after_refusal:
            return self.installed_after_refusal[version]
        return {"version": version}

    def run(self, **options):
        replaced = {
            "native_preconditions": self.native_preconditions,
            "host_receipt": self.host_receipt,
            "Children": self.children,
            "admit_sandbox": lambda children: self.log.append(("sandbox",)),
            "admit_appleevent_boundary": self.boundary,
            "admit_brew": self.brew,
            "Assets": lambda root, children: self.server,
            "signed_bundle": self.signed_bundle,
            "archives": self.archives,
            "render_cask": self.render,
            "invoke_brew": self.invoke,
            "verify_installed": self.verify,
        }
        with mock.patch.multiple(probe, **replaced):
            return probe._observe(
                self.repository,
                self.output,
                fixture_parent=self.parent,
                evidence=self.evidence,
                **options,
            )

    def receipt(self):
        return json.loads(self.output.read_text(encoding="utf-8"))
