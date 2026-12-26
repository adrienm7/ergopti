#!/usr/bin/env python3
# tools/dev/tests/stage_macos_dev_ollama_catalogue_mutation_test.py
"""Mutation-killing tests for stage-macos-dev-ollama-catalogue.py.

A synthetic clone, a fake runtime policy and fake ports stand for the Mac, the
downloads, git, Go and the release tools; no command is run.
"""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, ROOT, load_script, rel

SCRIPT = DEV / "run-app/stage-macos-dev-ollama-catalogue.py"
MODULE = load_script(SCRIPT, "stage_catalogue_m")

Refusal = MODULE.StageRefusal
VERSION = "9.9.9"
COMMIT = "c" * 40


def digest(data):
    return hashlib.sha256(data).hexdigest()


class FakePolicy:
    DEVELOPER_ASSET_DIRECTORY = "build/state"

    class RuntimeRefusal(Exception):
        pass

    def __init__(self):
        self.refuse = False
        self.selected = []

    def select_asset(self, contract, catalogue, host):
        self.selected.append((contract, catalogue, host))
        if self.refuse:
            raise self.RuntimeRefusal("bad")
        return None, json.loads(catalogue)["asset"]

    def metadata_bytes(self, catalogue):
        return json.loads(catalogue)


class Fixture(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.official = b"official archive"
        self.native = b"native archive"
        self.contract = {
            "version": VERSION,
            "official_asset_key": "mac",
            "source_commit": COMMIT,
            "go_version": "go1.2.3",
            "source_fingerprint_paths": ["inputs/a", "inputs/b"],
            "assets": {
                "macos-arm64": {"filename": "arm.tgz"},
                "macos-amd64": {"filename": "amd.tgz"},
            },
        }
        self.write("inputs/a", "A")
        self.write("inputs/b", "B")
        self.release = {
            "version": VERSION,
            "assets": {
                "mac": {
                    "filename": "ollama.tgz",
                    "bytes": len(self.official),
                    "sha256": digest(self.official),
                }
            },
        }
        self.write(MODULE.CONTRACT, json.dumps(self.contract))
        self.write(MODULE.OFFICIAL_RELEASE, json.dumps(self.release))
        self.write(MODULE.IDENTIFIERS, json.dumps({"hosts": {"github": "gh.test"}}))
        self.write(MODULE.CHANNELS, json.dumps({"unreleased_build_channel": "nightly"}))
        self.policy = FakePolicy()
        out = contextlib.redirect_stdout(io.StringIO())
        self.out = out.__enter__()
        self.addCleanup(out.__exit__, None, None, None)

    def write(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text if isinstance(text, bytes) else text.encode())
        return path

    def pins(self, machine="arm64"):
        return MODULE.Pins(self.root, self.policy, machine)

    def catalogue(self, **changes):
        document = {
            "asset": {"url": None, "bytes": len(self.native), "sha256": digest(self.native)},
            "publication": {"mode": "unpublished-ci"},
            "repository_source_sha256": {"inputs/a": digest(b"A"), "inputs/b": digest(b"B")},
        }
        document.update(changes)
        return json.dumps(document).encode()


class DeclarationTests(unittest.TestCase):
    def test_declared_paths(self) -> None:
        self.assertEqual(MODULE.ROOT, ROOT)
        for name in ("CONTRACT", "OFFICIAL_RELEASE", "CHANNELS", "IDENTIFIERS", "POLICY_SOURCE"):
            self.assertTrue((MODULE.ROOT / getattr(MODULE, name)).is_file(), name)
        self.assertEqual(MODULE.OUTPUT, rel("ai", "data", "managed_ollama_release.json"))
        for name in ("PRODUCER", "GENERATOR"):
            self.assertTrue((MODULE.ROOT / getattr(MODULE, name)).is_file(), name)
        self.assertEqual(MODULE.HOSTS, {"arm64": "macos-arm64", "x86_64": "macos-amd64"})
        self.assertEqual(MODULE.CHECKSUM_BYPASS, ("GONOSUMDB", "GOINSECURE", "GOPRIVATE"))
        self.assertEqual(MODULE.CHECKSUM_DATABASE, "sum.golang.org")

    def test_the_policy_is_loaded_from_the_clone(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / MODULE.POLICY_SOURCE
            path.parent.mkdir(parents=True)
            path.write_text("MARK = 42\n")
            self.assertEqual(MODULE.load_policy(Path(temporary)).MARK, 42)


class FileTests(Fixture):
    def test_fingerprint_and_regular_file(self) -> None:
        self.assertEqual(
            MODULE.fingerprint(self.root, self.contract),
            {"inputs/a": digest(b"A"), "inputs/b": digest(b"B")},
        )
        (self.root / "link").symlink_to(self.root / "inputs/a")
        self.assertIs(MODULE.regular_file(self.root / "inputs/a"), True)
        self.assertIs(MODULE.regular_file(self.root / "link"), False)
        self.assertIs(MODULE.regular_file(self.root / "none"), False)

    def test_write_atomically(self) -> None:
        target = self.root / "out"
        names = []
        real = os.replace
        synced = []

        def replace(source, destination):
            names.append(Path(source))
            real(source, destination)

        with (
            mock.patch.object(MODULE.os, "replace", replace),
            mock.patch.object(MODULE.os, "fsync", lambda fd: synced.append(os.fstat(fd).st_size)),
        ):
            MODULE.write_atomically(target, b"data")
        self.assertEqual(target.read_bytes(), b"data")
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o644)
        self.assertEqual(names[0].parent, self.root)
        # mkstemp appends eight random characters to the prefix.
        self.assertEqual(names[0].name[:-8], ".catalogue-")
        self.assertEqual(synced, [4])

    def test_a_failed_write_leaves_nothing(self) -> None:
        before = sorted(os.listdir(self.root))
        for error in (OSError("x"), KeyboardInterrupt()):
            with mock.patch.object(MODULE.os, "replace", side_effect=error):
                with self.assertRaises(type(error)):
                    MODULE.write_atomically(self.root / "out", b"data")
            self.assertEqual(sorted(os.listdir(self.root)), before)

        def gone(source, destination):
            os.unlink(source)
            raise OSError("moved")

        with (
            mock.patch.object(MODULE.os, "replace", gone),
            self.assertRaisesRegex(OSError, "moved"),
        ):
            MODULE.write_atomically(self.root / "out", b"data")


class PinsTests(Fixture):
    def test_the_identities(self) -> None:
        pins = self.pins()
        self.assertEqual(pins.host, "macos-arm64")
        self.assertEqual(pins.contract, self.contract)
        self.assertEqual(pins.official, self.release["assets"]["mac"])
        self.assertEqual(
            pins.official_url,
            f"https://gh.test/ollama/ollama/releases/download/v{VERSION}/ollama.tgz",
        )
        self.assertEqual(pins.source_url, "https://gh.test/ollama/ollama.git")
        self.assertEqual(pins.channel, "nightly")
        self.assertEqual(pins.filename, "arm.tgz")
        self.assertEqual(pins.state, self.root / "build/state")
        self.assertEqual(pins.archive, self.root / "build/state/arm.tgz")
        self.assertEqual(pins.output, self.root / MODULE.OUTPUT)
        self.assertEqual(self.pins("x86_64").filename, "amd.tgz")

    def test_refusals(self) -> None:
        with self.assertRaises(Refusal) as caught:
            self.pins("ppc")
        self.assertEqual(str(caught.exception), "this Mac's architecture ppc has no managed Ollama")
        self.write(MODULE.OFFICIAL_RELEASE, json.dumps(dict(self.release, version="1")))
        with self.assertRaises(Refusal) as caught:
            self.pins()
        self.assertEqual(
            str(caught.exception), "ollama_release.json and the managed contract pin other versions"
        )

    def test_admission(self) -> None:
        pins = self.pins()
        archive = self.write("native", self.native)
        pins.admit(self.catalogue(), archive)
        self.assertEqual(self.policy.selected[-1][2], "macos-arm64")
        self.assertEqual(self.policy.selected[-1][0], (self.root / MODULE.CONTRACT).read_bytes())

        def why(data, path=archive):
            with self.assertRaises(Refusal) as caught:
                pins.admit(data, path)
            return str(caught.exception)

        unpublished = "the catalogue is not an unpublished build of this clone"
        self.assertEqual(why(self.catalogue(publication={})), unpublished)
        self.assertEqual(why(self.catalogue(publication={"mode": "ci"})), unpublished)
        asset = json.loads(self.catalogue())["asset"]
        self.assertEqual(why(self.catalogue(asset=dict(asset, url="u"))), unpublished)
        self.assertEqual(
            why(self.catalogue(repository_source_sha256={})),
            "the catalogue was built from other fingerprinted sources",
        )
        differs = "the native archive differs from the catalogue's pin"
        self.assertEqual(why(self.catalogue(), self.root / "absent"), differs)
        self.assertEqual(why(self.catalogue(asset=dict(asset, bytes=1))), differs)
        self.assertEqual(why(self.catalogue(asset=dict(asset, sha256="0"))), differs)
        self.policy.refuse = True
        self.assertEqual(why(self.catalogue()), "the runtime policy refuses the catalogue: bad")

    def test_staged_build_holds(self) -> None:
        pins = self.pins()
        self.assertIs(pins.staged_build_holds(), False)
        self.write(MODULE.OUTPUT, self.catalogue())
        self.assertIs(pins.staged_build_holds(), False)
        self.write("build/state/arm.tgz", self.native)
        self.assertIs(pins.staged_build_holds(), True)
        (self.root / MODULE.OUTPUT).unlink()
        real = self.write("real.json", self.catalogue())
        (self.root / MODULE.OUTPUT).symlink_to(real)
        self.assertIs(pins.staged_build_holds(), False)


if __name__ == "__main__":
    unittest.main()
