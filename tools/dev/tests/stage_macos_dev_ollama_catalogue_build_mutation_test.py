#!/usr/bin/env python3
# tools/dev/tests/stage_macos_dev_ollama_catalogue_build_mutation_test.py
"""Downloads, source, build and entry of stage-macos-dev-ollama-catalogue.py, on fake ports."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import run_script
from stage_macos_dev_ollama_catalogue_mutation_test import (
    COMMIT,
    MODULE,
    SCRIPT,
    VERSION,
    Fixture,
    Refusal,
)  # noqa: E402


class Ports:
    def __init__(self, test):
        self.test = test
        self.downloads = []
        self.fetched = []
        self.head = None
        self.after_fetch = COMMIT
        self.payload = test.official
        self.calls = []
        self.generated = None

    def machine(self):
        return "arm64"

    def download(self, url, destination):
        self.downloads.append((url, destination))
        if self.payload is not None:
            destination.write_bytes(self.payload)

    def source_head(self, source):
        return self.head

    def fetch_source(self, source, url, commit):
        self.fetched.append((source, url, commit))
        source.mkdir()
        self.head = self.after_fetch

    def pinned_go(self, version):
        self.calls.append(("go", version))
        return "/go"

    def produce(self, root, source, official, go, output):
        self.calls.append(("produce", root, source, official, go, output))
        (output / "arm.tgz").write_bytes(self.test.native)

    def generate(self, root, source, official, go, receipt, archive, channel, output):
        self.calls.append(
            ("generate", root, source, official, go, receipt, archive, channel, output)
        )
        output.parent.mkdir()
        output.write_bytes(self.generated or self.test.catalogue())


class OfficialArchiveTests(Fixture):
    def path(self):
        return self.root / "build/state/official/ollama.tgz"

    def test_downloaded_once(self) -> None:
        pins, ports = self.pins(), Ports(self)
        self.assertEqual(MODULE.official_archive(pins, ports), self.path())
        self.assertEqual(self.path().read_bytes(), self.official)
        self.assertEqual(
            ports.downloads, [(pins.official_url, self.path().with_name(".ollama.tgz.partial"))]
        )
        self.assertEqual(
            self.out.getvalue(),
            f"[dev-ollama-catalogue] Downloading the official Ollama {VERSION} archive...\n",
        )
        self.assertEqual(MODULE.official_archive(pins, ports), self.path())
        self.assertEqual(len(ports.downloads), 1)

    def test_stale_files_and_links_are_removed_first(self) -> None:
        other = self.write("other", "keep")
        self.path().parent.mkdir(parents=True)
        self.path().symlink_to(other)
        self.path().with_name(".ollama.tgz.partial").symlink_to(self.root / "nowhere")
        MODULE.official_archive(self.pins(), Ports(self))
        self.assertEqual(other.read_text(), "keep")
        self.assertFalse(self.path().is_symlink())

    def test_a_leftover_partial_download_is_never_reused(self) -> None:
        self.path().parent.mkdir(parents=True)
        self.path().with_name(".ollama.tgz.partial").write_bytes(self.official)
        ports = Ports(self)
        ports.payload = None
        with self.assertRaises(Refusal):
            MODULE.official_archive(self.pins(), ports)

    def test_the_pinned_size_counts_beside_the_digest(self) -> None:
        self.release["assets"]["mac"]["bytes"] = 1
        self.write(MODULE.OFFICIAL_RELEASE, json.dumps(self.release))
        with self.assertRaises(Refusal):
            MODULE.official_archive(self.pins(), Ports(self))

    def test_a_wrong_download_is_refused_and_removed(self) -> None:
        for payload in (b"x", b"X" * len(self.official), None):
            ports = Ports(self)
            ports.payload = payload
            with self.assertRaises(Refusal) as caught:
                MODULE.official_archive(self.pins(), ports)
            self.assertEqual(
                str(caught.exception),
                "the downloaded ollama.tgz differs from the SHA-256 and size "
                f"{MODULE.OFFICIAL_RELEASE} pins",
            )
            self.assertEqual(os.listdir(self.path().parent), [])


class SourceTests(Fixture):
    def test_a_clean_checkout_of_the_commit_is_kept(self) -> None:
        pins, ports = self.pins(), Ports(self)
        source = self.root / "build/state/source"
        source.mkdir(parents=True)
        ports.head = COMMIT
        self.assertEqual(MODULE.upstream_source(pins, ports), source)
        self.assertEqual(ports.fetched, [])

    def test_another_checkout_is_fetched_again(self) -> None:
        pins, ports = self.pins(), Ports(self)
        source = self.write("build/state/source/junk", "x").parent
        ports.head = "d" * 40
        self.assertEqual(MODULE.upstream_source(pins, ports), source)
        self.assertEqual(ports.fetched, [(source, pins.source_url, COMMIT)])
        self.assertEqual(os.listdir(source), [])
        self.assertIn(f"Fetching the upstream Ollama source at {COMMIT}...\n", self.out.getvalue())

    def test_a_dangling_link_is_not_followed(self) -> None:
        pins, ports = self.pins(), Ports(self)
        pins.state.mkdir(parents=True)
        (pins.state / "source").symlink_to(self.root / "nowhere")
        with self.assertRaises(OSError):
            MODULE.upstream_source(pins, ports)
        self.assertEqual(ports.fetched, [])

    def test_a_wrong_fetch_is_refused(self) -> None:
        ports = Ports(self)
        ports.after_fetch = None
        self.pins().state.mkdir(parents=True)
        with self.assertRaises(Refusal) as caught:
            MODULE.upstream_source(self.pins(), ports)
        self.assertEqual(
            str(caught.exception), f"the fetched upstream source is not the clean commit {COMMIT}"
        )


class BuildTests(Fixture):
    def test_stage_builds_then_reuses(self) -> None:
        ports = Ports(self)
        synced = []
        stale = self.write(MODULE.OUTPUT, self.catalogue(publication={}))
        with (
            mock.patch.object(MODULE, "load_policy", return_value=self.policy) as load,
            mock.patch.object(MODULE.sys, "version_info", (3, 10)),
        ):
            self.assertEqual(MODULE.stage(self.root, ports), 0)
            state = self.root / "build/state"
            self.assertEqual(stale.read_bytes(), self.catalogue())
            self.assertEqual((state / "arm.tgz").read_bytes(), self.native)
            self.assertEqual(sorted(os.listdir(state)), ["arm.tgz", "official", "source"])
            go, produce, generate = ports.calls
            self.assertEqual(go, ("go", "go1.2.3"))
            work = produce[5].parent
            self.assertEqual(work.parent, state)
            self.assertEqual(work.name[:-8], "build-")
            official = state / "official/ollama.tgz"
            self.assertEqual(
                produce[1:], (self.root, state / "source", official, "/go", work / "assets")
            )
            self.assertEqual(
                generate[1:],
                (
                    self.root,
                    state / "source",
                    official,
                    "/go",
                    work / "assets/arm.tgz.provenance.json",
                    work / "assets/arm.tgz",
                    "nightly",
                    work / "catalogue/managed_ollama_release.json",
                ),
            )
            self.assertEqual(
                self.out.getvalue().splitlines()[-2:],
                [
                    f"[dev-ollama-catalogue] Building the managed Ollama {VERSION} for macos-arm64"
                    " (several minutes)...",
                    f"[dev-ollama-catalogue] Staged the managed Ollama {VERSION} built from this"
                    " clone's pinned sources.",
                ],
            )
            self.assertEqual(MODULE.stage(self.root, ports), 0)
        load.assert_called_with(self.root)
        self.assertEqual(len(ports.calls), 3)
        self.assertEqual(
            self.out.getvalue().splitlines()[-1],
            "[dev-ollama-catalogue] The managed Ollama built from this clone is staged.",
        )

    def test_a_failed_rebuild_leaves_no_catalogue_and_no_work_folder(self) -> None:
        ports = Ports(self)
        ports.generated = self.catalogue(publication={})
        link_target = self.write("real.json", "keep")
        output = self.root / MODULE.OUTPUT
        output.parent.mkdir(parents=True, exist_ok=True)
        output.symlink_to(self.root / "nowhere")
        with (
            mock.patch.object(MODULE, "load_policy", return_value=self.policy),
            self.assertRaises(Refusal),
        ):
            MODULE.stage(self.root, ports)
        self.assertFalse(output.is_symlink() or output.exists())
        self.assertEqual(link_target.read_text(), "keep")
        self.assertEqual(sorted(os.listdir(self.root / "build/state")), ["official", "source"])

    def test_the_moved_archive_is_admitted_again(self) -> None:
        pins, ports = self.pins(), Ports(self)
        pins.state.mkdir(parents=True)
        real = os.replace

        def lost(source, destination):
            if Path(destination) != pins.archive:
                real(source, destination)

        with (
            mock.patch.object(MODULE.os, "replace", lost),
            mock.patch.object(MODULE.sys, "version_info", (3, 12)),
            self.assertRaisesRegex(Refusal, "differs from the catalogue's pin"),
        ):
            MODULE.build(pins, ports)
        self.assertFalse(pins.output.exists())

    def test_a_stale_catalogue_is_removed_and_the_state_folder_made_first(self) -> None:
        output = self.write(MODULE.OUTPUT, self.catalogue(publication={}))
        with (
            mock.patch.object(MODULE, "load_policy", return_value=self.policy),
            mock.patch.object(MODULE.sys, "version_info", (3, 9, 0)),
            self.assertRaises(Refusal),
        ):
            MODULE.stage(self.root, Ports(self))
        self.assertFalse(output.exists())
        self.assertTrue((self.root / "build/state").is_dir())

    def test_an_old_interpreter_is_refused_before_anything(self) -> None:
        pins, ports = self.pins(), Ports(self)
        message = "the release tools need Python 3.11.4 or newer"
        with mock.patch.object(MODULE.sys, "version_info", (3, 9, 6)):
            with self.assertRaisesRegex(Refusal, message):
                MODULE.build(pins, ports)
        with mock.patch.object(MODULE, "tarfile", object()):
            with self.assertRaises(Refusal) as caught:
                MODULE.build(pins, ports)
        self.assertEqual(
            str(caught.exception),
            f"{message}, not {MODULE.platform.python_version()} at {sys.executable}; run this with"
            " one (for example `brew install python`)",
        )
        self.assertEqual(ports.downloads, [])


class ScriptTests(unittest.TestCase):
    def test_help(self) -> None:
        text = " ".join(run_script(SCRIPT, "-h")[1].split())
        self.assertIn("managed Ollama from this clone's pinned sources. options:", text)
        self.assertTrue(text.endswith("--go GO Go executable to start from (default: go on PATH)"))

    def test_a_refusal_exits_one_with_its_reason(self) -> None:
        with (
            mock.patch("platform.machine", return_value="ppc"),
            mock.patch("subprocess.run", side_effect=AssertionError("ran a command")),
        ):
            code, _, err = run_script(SCRIPT, "--go", "/g")
        self.assertEqual(code, 1)
        self.assertEqual(
            err,
            "[dev-ollama-catalogue] ERROR: this Mac's architecture ppc has no managed Ollama; the"
            " developer app's owned Ollama install refuses with OLLAMA_MANAGED_CATALOGUE_MISSING"
            " until this succeeds.\n",
        )


if __name__ == "__main__":
    unittest.main()
