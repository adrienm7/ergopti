"""Release publication verification with the catalogue owner replaced.

The sealed app archives are real ZIP and TAR files; the assets are literal
bytes. Each refusal is provoked at one input.
"""

import contextlib
import copy
import hashlib
import io
import json
from pathlib import Path
import runpy
import stat
import sys
import tarfile
import unittest
from types import SimpleNamespace
from unittest import mock
import warnings
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE, ROOT, SHARED, TempCase, load

TOOL = HERE / "macos/managed-ollama/verify-macos-managed-ollama-publication.py"
VERIFY = load(TOOL, "publication_verifier")
IDENTITY = json.loads((ROOT / SHARED / "core/text/data/identifiers.json").read_text("utf-8"))
APP = IDENTITY["app"]["bundle"]
MEMBER = f"{APP}/Contents/Resources/{SHARED}/ai/data/managed_ollama_release.json"
BYTES = b'{"sealed": true}\n'
ZIP_REFUSED = "The signed ZIP catalogue differs from publication"
TAR_EXACT = "The signed TAR catalogue is not an ordinary exact file"
TAR_COUNT = "The signed TAR catalogue is missing or duplicated"
PLAN_REFUSED = "The actual native catalogue source or release plan differs"
ASSET_REFUSED = "A native release asset or its exact download URL differs"
HOSTS = ("macos-arm64", "macos-amd64")


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Archives(TempCase):
    def setUp(self):
        super().setUp()
        patcher = mock.patch.object(VERIFY, "OWNER", SimpleNamespace(ordinary=self.ordinary))
        patcher.start()
        self.addCleanup(patcher.stop)
        self.checked = []

    def ordinary(self, path):
        self.checked.append(path)

    def refused(self, path, reason, expected=BYTES):
        with self.assertRaises(ValueError) as caught:
            VERIFY.bound_catalogue(path, expected)
        self.assertEqual(str(caught.exception), reason)

    def zipped(self, entries, mode=stat.S_IFREG | 0o644):
        path = self.tmp / "a.zip"
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            with zipfile.ZipFile(path, "w") as archive:
                for name, data in entries:
                    info = zipfile.ZipInfo(name)
                    info.external_attr = mode << 16
                    archive.writestr(info, data)
        return path

    def tarred(self, entries, kind=tarfile.REGTYPE):
        path = self.tmp / "a.tar.xz"
        with tarfile.open(path, "w:xz") as archive:
            for name, data in entries:
                info = tarfile.TarInfo(name)
                info.type = kind
                info.size = len(data) if kind == tarfile.REGTYPE else 0
                archive.addfile(info, io.BytesIO(data) if info.size else None)
        return path

    def test_zip(self):
        self.assertEqual(MEMBER, VERIFY.BUNDLE_CATALOGUE)
        path = self.zipped([(MEMBER, BYTES), ("other", b"x")])
        VERIFY.bound_catalogue(path, BYTES)
        self.assertEqual(self.checked, [path])
        for entries in ([], [(MEMBER, BYTES), (MEMBER, BYTES)], [(MEMBER, BYTES[:-1])]):
            self.refused(self.zipped(entries), ZIP_REFUSED)
        self.refused(self.zipped([(MEMBER, BYTES.replace(b"t", b"T", 1))]), ZIP_REFUSED)
        self.refused(self.zipped([(MEMBER, BYTES)], stat.S_IFLNK | 0o644), ZIP_REFUSED)

    def test_tar(self):
        VERIFY.bound_catalogue(self.tarred([("x", b"1"), ("./" + MEMBER, BYTES)]), BYTES)
        self.refused(self.tarred([("x", b"1")]), TAR_COUNT)
        self.refused(self.tarred([(MEMBER, BYTES), ("./" + MEMBER, BYTES)]), TAR_COUNT)
        self.refused(self.tarred([(MEMBER, BYTES + b"x")]), TAR_EXACT)
        self.refused(self.tarred([(MEMBER, b"")], tarfile.DIRTYPE), TAR_EXACT, b"")
        self.refused(
            self.tarred([(MEMBER, b"y" * len(BYTES))]),
            "The signed TAR catalogue differs from publication",
        )


class Verification(Archives):
    """verify() with every owner answer scripted."""

    def setUp(self):
        super().setUp()
        self.repository = self.tmp / "repository"
        self.assets = self.tmp / "assets"
        self.assets.mkdir()
        self.events = []
        self.plan = {"repository": "o/r", "tag": "v1", "channel": "stable"}
        self.records = {
            host: {
                "filename": host + ".tgz",
                "url": f"https://{IDENTITY['hosts']['github']}/o/r/releases/download/v1/{host}.tgz",
                "bytes": 3,
                "sha256": sha(host.encode()[-3:]),
            }
            for host in HOSTS
        }
        for host in HOSTS:
            (self.assets / (host + ".tgz")).write_bytes(host.encode()[-3:])
        self.catalogue = {
            "publication": dict(self.plan),
            "repository_commit": "head",
            "assets": {host: {} for host in HOSTS},
            "repository_source_sha256": {"s.py": "sha-of-s.py"},
        }
        (self.assets / VERIFY.CATALOGUE).write_bytes(BYTES)
        (self.repository / "contract").parent.mkdir(exist_ok=True)
        (self.repository).mkdir(exist_ok=True)
        (self.repository / "contract").write_bytes(b"contract")
        self.zipped([(MEMBER, BYTES)]).rename(self.assets / (APP + ".zip"))
        self.tarred([(MEMBER, BYTES)]).rename(self.assets / (APP + ".tar.xz"))

    def owner(self):
        world = self

        class Inputs:
            def read_json(self, path):
                return world.catalogue

            def admit(self, path):
                world.events.append(("admit", path.name))
                if path.name.endswith(".tgz"):
                    return sha(path.read_bytes())
                return "sha-of-" + path.name

            def current(self):
                world.events.append(("current",))

        def publication(repository, inputs, **options):
            self.options_seen = options
            return dict(self.plan)

        return SimpleNamespace(
            ordinary=self.ordinary,
            physical_directory=lambda path: path,
            Inputs=Inputs,
            read_contract=lambda repository, inputs: (
                {"source_fingerprint_paths": ["s.py"]},
                None,
            ),
            source_file=lambda root, name: root / name,
            CONTRACT="contract",
            publication=publication,
            run=lambda argv: self.run_git(argv),
        )

    def run_git(self, argv):
        self.assertEqual(argv, ["git", "-C", str(self.repository), "rev-parse", "HEAD"])
        return "head"

    def verify(self):
        def module(name, path):
            self.policy_path = path

            def select(contract, catalogue, host):
                self.assertEqual((contract, catalogue), (b"contract", BYTES))
                return None, self.records[host]

            return SimpleNamespace(select_asset=select)

        options = SimpleNamespace(
            repository=self.repository,
            assets=self.assets,
            tag="v1",
            version="1",
            channel="stable",
            node="n",
        )
        with (
            mock.patch.object(VERIFY, "OWNER", self.owner()),
            mock.patch.object(VERIFY, "module", module),
        ):
            return VERIFY.verify(options)

    def mismatch(self, reason):
        with self.assertRaises(ValueError) as caught:
            self.verify()
        self.assertEqual(str(caught.exception), reason)

    def test_both_runtimes_and_both_apps_are_admitted(self):
        self.assertEqual(self.verify(), 2)
        self.assertEqual(
            self.options_seen,
            {"release": True, "tag": "v1", "version": "1", "channel": "stable", "node": "n"},
        )
        self.assertEqual(
            self.events,
            [("admit", "s.py")]
            + [("admit", h + ".tgz") for h in HOSTS]
            + [("admit", APP + ".zip"), ("admit", APP + ".tar.xz"), ("current",)],
        )
        self.assertEqual(self.policy_path.name, "managed_ollama_runtime.py")

    def test_catalogue_must_match_the_checkout_and_plan(self):
        original = copy.deepcopy(self.catalogue)
        for key, value in (
            ("publication", {}),
            ("repository_commit", "other"),
            ("assets", {"macos-arm64": {}}),
            ("repository_source_sha256", {}),
        ):
            self.catalogue = {**original, key: value}
            self.mismatch(PLAN_REFUSED)

    def test_each_asset_fact_is_checked(self):
        for key, value in (("url", "https://x/y"), ("bytes", 4), ("sha256", "0")):
            saved = self.records["macos-amd64"][key]
            self.records["macos-amd64"][key] = value
            self.mismatch(ASSET_REFUSED)
            self.records["macos-amd64"][key] = saved

    def test_each_sealed_app_is_checked(self):
        self.zipped([(MEMBER, b"other")]).replace(self.assets / (APP + ".zip"))
        self.mismatch(ZIP_REFUSED)
        self.zipped([(MEMBER, BYTES)]).replace(self.assets / (APP + ".zip"))
        self.tarred([]).replace(self.assets / (APP + ".tar.xz"))
        self.mismatch(TAR_COUNT)


class Command(unittest.TestCase):
    ARGUMENTS = ("--assets", "/a", "--tag", "t", "--version", "v", "--channel", "c")

    def parse(self, arguments):
        seen = []
        with (
            mock.patch.object(sys, "argv", ["v", *arguments]),
            mock.patch.object(VERIFY, "verify", lambda options: seen.append(options) or 2),
            contextlib.redirect_stdout(io.StringIO()) as out,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            VERIFY.main()
        return seen[0], out.getvalue()

    def test_options(self):
        options, printed = self.parse(self.ARGUMENTS)
        self.assertEqual(printed, "Verified actual managed native release assets: 2\n")
        self.assertEqual(
            (options.assets, options.repository, options.tag, options.version),
            (Path("/a"), ROOT, "t", "v"),
        )
        self.assertEqual((options.channel, options.node), ("c", "node"))
        for index in range(0, len(self.ARGUMENTS), 2):
            with self.assertRaises(SystemExit):
                self.parse(self.ARGUMENTS[:index] + self.ARGUMENTS[index + 2 :])

    def test_script_runs_main(self):
        with (
            mock.patch.object(sys, "argv", ["v"]),
            mock.patch.object(sys, "path", list(sys.path)),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
