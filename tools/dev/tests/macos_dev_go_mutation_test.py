#!/usr/bin/env python3
# tools/dev/tests/macos_dev_go_mutation_test.py
"""Mutation-killing tests for macos_dev_go.py with curl and go faked."""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import os
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, ROOT, imports_alone, load_script, rel, run_script

SCRIPT = DEV / "run-app/macos_dev_go.py"
MODULE = load_script(SCRIPT, "macos_dev_go_m")

VERSION = "go1.2.3"


def go_archive(member="go/bin/go", payload=b"#!go\n"):
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as bundle:
        info = tarfile.TarInfo(member)
        info.size = len(payload)
        info.mode = 0o755
        bundle.addfile(info, io.BytesIO(payload))
    return buffer.getvalue()


class HelperTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)

    def test_regular_file_rejects_links_and_folders(self) -> None:
        (self.dir / "f").write_text("")
        (self.dir / "l").symlink_to(self.dir / "f")
        self.assertIs(MODULE.regular_file(self.dir / "f"), True)
        for name in ("l", "absent", "."):
            self.assertIs(MODULE.regular_file(self.dir / name), False, name)

    def test_digest_of_a_file_larger_than_one_chunk(self) -> None:
        data = os.urandom(1024 * 1024 * 2 + 5)
        (self.dir / "f").write_bytes(data)
        self.assertEqual(MODULE.sha256_file(self.dir / "f"), hashlib.sha256(data).hexdigest())

    def test_download_is_an_https_only_curl(self) -> None:
        with mock.patch.object(MODULE.subprocess, "run") as run:
            MODULE.download("https://x/y", self.dir / "d")
        run.assert_called_once_with(
            [
                "/usr/bin/curl",
                "--fail",
                "--show-error",
                "--location",
                "--proto",
                "=https",
                "--proto-redir",
                "=https",
                "--retry",
                "3",
                "--max-time",
                "1800",
                "--output",
                str(self.dir / "d"),
                "https://x/y",
            ],
            check=True,
        )

    def test_unpack_filters_when_the_interpreter_can(self) -> None:
        for has_filter, expected in ((True, {"filter": "data"}), (False, {})):
            bundle = mock.MagicMock()
            stand_in = mock.MagicMock(spec=["open", "data_filter"] if has_filter else ["open"])
            stand_in.open.return_value.__enter__.return_value = bundle
            with mock.patch.object(MODULE, "tarfile", stand_in):
                MODULE.unpack("a", "d")
            stand_in.open.assert_called_once_with("a")
            bundle.extractall.assert_called_once_with("d", **expected)

    def test_it_finds_its_own_imports(self) -> None:
        self.assertEqual(imports_alone(SCRIPT), (0, ""))

    def test_the_declared_paths(self) -> None:
        self.assertEqual(MODULE.ROOT, ROOT)
        self.assertEqual(MODULE.CONTRACT, rel("ai", "data", "managed_ollama_runtime.json"))
        self.assertEqual(MODULE.GO_ARCHIVES, rel("tools", "dev", "run-app/macos-dev-go.json"))
        self.assertEqual(MODULE.GO_STATE, "build/macos-dev-go")


class Fixture(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.data = go_archive()
        self.pins()
        contract = self.root / MODULE.CONTRACT
        contract.parent.mkdir(parents=True)
        contract.write_text(json.dumps({"go_version": VERSION}))
        self.fetched = []
        err = contextlib.redirect_stderr(io.StringIO())
        self.err = err.__enter__()
        self.addCleanup(err.__exit__, None, None, None)

    def pins(self, **changes):
        archive = {
            "filename": "go.tar.gz",
            "size": len(self.data),
            "sha256": hashlib.sha256(self.data).hexdigest(),
        }
        archive.update(changes)
        path = self.root / MODULE.GO_ARCHIVES
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(
            json.dumps(
                {"version": VERSION, "url": "https://h/{filename}", "archives": {"arm64": archive}}
            )
        )

    def fetch(self, url, destination):
        self.fetched.append((url, destination))
        destination.write_bytes(self.data)

    def go(self):
        return str(self.root / "build/macos-dev-go" / VERSION / "go/bin/go")

    def refusal(self, *args):
        with self.assertRaises(MODULE.GoRefusal) as caught:
            MODULE.bootstrap(*args)
        return str(caught.exception)

    def state(self):
        folder = self.root / "build/macos-dev-go"
        return sorted(p.name for p in folder.iterdir()) if folder.exists() else []


class BootstrapTests(Fixture):
    def test_downloads_admits_and_unpacks_once(self) -> None:
        self.assertEqual(MODULE.bootstrap(self.root, VERSION, "arm64", self.fetch), self.go())
        self.assertEqual(Path(self.go()).read_bytes(), b"#!go\n")
        url, destination = self.fetched[0]
        self.assertEqual(url, "https://h/go.tar.gz")
        self.assertEqual(destination.name, "go.tar.gz")
        # mkdtemp appends eight random characters to the prefix.
        self.assertEqual(destination.parent.name[:-8], "go-")
        self.assertEqual(destination.parent.parent, self.root / "build/macos-dev-go")
        self.assertEqual(self.state(), [VERSION])
        self.assertEqual(
            self.err.getvalue(), f"[macos-dev-go] Downloading {VERSION} for this clone...\n"
        )
        self.assertEqual(MODULE.bootstrap(self.root, VERSION, "arm64", self.fetch), self.go())
        self.assertEqual(len(self.fetched), 1)

    def test_a_stale_folder_and_an_existing_state_folder_are_replaced(self) -> None:
        home = self.root / "build/macos-dev-go" / VERSION
        home.mkdir(parents=True)
        (home / "junk").write_text("")
        MODULE.bootstrap(self.root, VERSION, "arm64", self.fetch)
        self.assertFalse((home / "junk").exists())

    def test_refusals(self) -> None:
        self.assertEqual(
            self.refusal(self.root, "go9", "arm64", self.fetch),
            f"{MODULE.GO_ARCHIVES} pins go1.2.3 but the contract builds with go9: copy the"
            " go9 darwin archive digests and sizes into it",
        )
        self.assertEqual(
            self.refusal(self.root, VERSION, "mips", self.fetch),
            f"{MODULE.GO_ARCHIVES} pins no Go archive for mips",
        )
        differs = f"the downloaded go.tar.gz differs from its pin in {MODULE.GO_ARCHIVES}"
        for change in ({"size": 1}, {"sha256": "0"}):
            self.pins(**change)
            self.assertEqual(self.refusal(self.root, VERSION, "arm64", self.fetch), differs)
            self.assertEqual(self.state(), [])
        self.data = go_archive("go/bin/other")
        self.pins()
        self.assertEqual(
            self.refusal(self.root, VERSION, "arm64", self.fetch), "go.tar.gz holds no go/bin/go"
        )
        self.assertEqual(self.state(), [])


class CleanupTests(Fixture):
    def test_cleaning_up_never_hides_the_failure(self) -> None:
        def fetch(url, destination):
            destination.parent.rmdir()
            raise OSError("the download failed")

        with self.assertRaisesRegex(OSError, "^the download failed$"):
            MODULE.bootstrap(self.root, VERSION, "arm64", fetch)


class ResolveTests(Fixture):
    def answers(self, versions):
        def run(command, **options):
            self.assertEqual(command[1:], ["env", "GOVERSION"])
            self.assertEqual(options["env"]["GOTOOLCHAIN"], "local")
            self.assertEqual(options["env"]["MARK"], "1")
            self.assertEqual(
                {k: v for k, v in options.items() if k != "env"},
                {"check": True, "text": True, "stdout": subprocess.PIPE},
            )
            answer = versions[command[0]]
            if isinstance(answer, Exception):
                raise answer
            return subprocess.CompletedProcess(command, 0, answer)

        patches = (
            mock.patch.object(MODULE.subprocess, "run", run),
            mock.patch.dict(os.environ, {"MARK": "1"}),
        )
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)

    def test_reports(self) -> None:
        self.answers(
            {
                "a": VERSION + "\n",
                "b": "go0\n",
                "c": OSError(),
                "d": subprocess.CalledProcessError(1, "d"),
            }
        )
        self.assertIs(MODULE.reports("a", VERSION), True)
        for go in "bcd":
            self.assertIs(MODULE.reports(go, VERSION), False, go)

    def resolve(self, on_path, versions):
        self.answers(versions)
        with mock.patch.object(MODULE.shutil, "which", return_value=on_path) as which:
            result = MODULE.resolve(self.root, "arm64", self.fetch)
        which.assert_called_once_with("go")
        return result

    def test_the_path_go_of_that_version_wins(self) -> None:
        self.assertEqual(self.resolve("/p/go", {"/p/go": VERSION}), "/p/go")
        self.assertEqual(self.fetched, [])

    def test_another_or_no_path_go_gives_the_private_copy(self) -> None:
        self.assertEqual(self.resolve("/p/go", {"/p/go": "go0", self.go(): VERSION}), self.go())
        self.assertEqual(self.resolve(None, {self.go(): VERSION}), self.go())

    def test_an_unpacked_go_of_another_version_is_refused(self) -> None:
        with self.assertRaises(MODULE.GoRefusal) as caught:
            self.resolve(None, {self.go(): "go0"})
        self.assertEqual(str(caught.exception), "the unpacked Go does not report go1.2.3")


class MainTests(unittest.TestCase):
    def call(self, **resolve):
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(MODULE, "resolve", **resolve) as fake,
            mock.patch.object(MODULE.platform, "machine", return_value="arm64"),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            status = MODULE.main()
        fake.assert_called_once_with(MODULE.ROOT, "arm64")
        return status, out.getvalue(), err.getvalue()

    def test_prints_the_go(self) -> None:
        self.assertEqual(self.call(return_value="/g"), (0, "/g\n", ""))

    def test_every_failure_is_one_line(self) -> None:
        for error in (
            MODULE.GoRefusal("why"),
            OSError("why"),
            ValueError("why"),
            KeyError("why"),
            subprocess.CalledProcessError(1, "why"),
        ):
            self.assertEqual(
                self.call(side_effect=error),
                (1, "", f"[macos-dev-go] ERROR: no Go toolchain: {error}.\n"),
            )

    def test_run_as_a_script(self) -> None:
        # The script's own resolve: a PATH go that reports the pinned version.
        contract = ROOT / MODULE.CONTRACT
        version = json.loads(contract.read_text(encoding="utf-8"))["go_version"]
        with (
            mock.patch("shutil.which", return_value="/p/go"),
            mock.patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0, version)),
        ):
            code, out, _ = run_script(SCRIPT)
        self.assertEqual((code, out), (0, "/p/go\n"))


if __name__ == "__main__":
    unittest.main()
