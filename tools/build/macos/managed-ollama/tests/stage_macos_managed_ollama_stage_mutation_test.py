"""A whole catalogue generation, its refusals and its command line."""

import contextlib
import io
import json
import os
import runpy
import shutil
import stat
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import ROOT
from stage_macos_managed_ollama_catalogue_mutation_support import (
    CATALOGUE,
    CAPABILITY,
    CONTRACT_PATH,
    IDENTIFIERS_PATH,
    TOOL,
    VERSION,
    World,
    WorldCase,
    commit,
    directory,
    entry,
    official_entries,
    sha,
    write,
    write_archive,
)

OFFICIAL = "The canonical official runtime archive differs"
LAYOUT = "The official runtime root layout changed"
RECEIPTS = "Each actual native archive requires its actual producer receipt"
MOVED = "An admitted source checkout changed during catalogue generation"
CHANGED = "An input changed during admission"


class Stage(WorldCase):
    def refused_without_output(self, reason, options):
        self.refused(reason, CATALOGUE.stage, options)
        self.assertFalse(self.world.output.exists())

    def test_the_whole_catalogue_of_an_unpublished_build(self):
        options = self.world.options()
        self.assertEqual(CATALOGUE.stage(options), self.world.output)
        text = self.world.output.read_text(encoding="utf-8")
        catalogue = json.loads(text)
        self.assertEqual(text, json.dumps(catalogue, indent="\t", sort_keys=True) + "\n")
        self.assertEqual(stat.S_IMODE(self.world.output.stat().st_mode), 0o644)
        self.assertEqual(list(self.world.output.parent.iterdir()), [self.world.output])
        assets = catalogue.pop("assets")
        self.assertEqual(
            catalogue,
            {
                "schema_version": 1,
                "version": VERSION,
                "source_commit": self.world.source_commit,
                "capability": CAPABILITY,
                "native_http_capability": 1,
                "runtime_contract_sha256": sha(
                    (self.world.repository / CONTRACT_PATH).read_bytes()
                ),
                "repository_commit": self.world.commit,
                "repository_source_sha256": self.world.fingerprint(),
                "publication": {
                    "mode": "unpublished-ci",
                    "tag": "",
                    "version": "",
                    "channel": "dev",
                    "repository": "own/repo",
                },
            },
        )
        self.assertEqual(sorted(assets), ["macos-amd64", "macos-arm64"])
        for host, asset in assets.items():
            self.assertEqual(asset["url"], "", host)

    def test_a_release_names_its_download_of_each_asset(self):
        options = self.world.options(
            release=True, release_tag="v1.0.0", release_version="1.0.0", release_channel="main"
        )
        assets = json.loads(CATALOGUE.stage(options).read_text())["assets"]
        for host in ("arm64", "amd64"):
            self.assertEqual(
                assets["macos-" + host]["url"],
                f"https://example.invalid/own/repo/releases/download/v1.0.0/ollama-{host}.tgz",
            )

    def test_one_host_and_a_missing_parent_folder(self):
        options = self.world.options(
            ("amd64",), output=self.tmp / "a/b/managed_ollama_release.json"
        )
        output = CATALOGUE.stage(options)
        self.assertEqual(list(json.loads(output.read_text())["assets"]), ["macos-amd64"])

    def test_an_existing_output_folder_is_used(self):
        self.world.output.parent.mkdir()
        CATALOGUE.stage(self.world.options(("arm64",)))
        self.assertTrue(self.world.output.is_file())

    def test_the_whole_catalogue_is_synced_from_a_hidden_file_beside_it(self):
        seen = []
        real = os.fsync

        def fsync(descriptor):
            names = [path.name for path in self.world.output.parent.iterdir()]
            seen.append((names, os.fstat(descriptor).st_size))
            real(descriptor)

        with mock.patch.object(CATALOGUE.os, "fsync", fsync):
            CATALOGUE.stage(self.world.options(("arm64",)))
        [([name], size)] = seen
        self.assertTrue(name.startswith(".managed-ollama-catalogue-"), name)
        self.assertEqual(size, self.world.output.stat().st_size)

    def test_the_path_projection_wins_over_a_module_of_the_same_name(self):
        write(self.tmp / "decoy" / "repo_paths.py", "raise SystemExit('decoy imported')\n")
        code = (
            "import runpy, sys; sys.path.insert(0, sys.argv[1]); "
            "runpy.run_path(sys.argv[2], run_name='loaded')"
        )
        done = subprocess.run(
            [sys.executable, "-I", "-c", code, str(self.tmp / "decoy"), str(TOOL)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_the_named_commit_of_a_reused_archive_is_admitted(self):
        archive, receipt = self.world.pair("arm64", {"repository_commit": "a" * 40})
        options = self.world.options(
            (), archive=[archive], producer_receipt=[receipt], reused_arm64_commit="a" * 40
        )
        CATALOGUE.stage(options)

    def test_relative_receipts_and_archives_are_admitted(self):
        options = self.world.options()
        options.archive = [Path(os.path.relpath(path)) for path in options.archive]
        options.producer_receipt = [Path(os.path.relpath(p)) for p in options.producer_receipt]
        options.official_archive = Path(os.path.relpath(options.official_archive))
        CATALOGUE.stage(options)

    def test_another_official_archive_is_refused(self):
        options = self.world.options()
        data = self.world.official.read_bytes()
        for other in (data + b"x", data[:-1] + bytes([data[-1] ^ 1])):
            with self.subTest(size=len(other)):
                self.world.official.write_bytes(other)
                self.refused_without_output(OFFICIAL, options)

    def test_the_official_layout_is_a_binary_and_no_license(self):
        for entries in (
            official_entries() + [entry("LICENSE.ollama", b"x")],
            [directory("lib"), entry("lib/a.dylib", b"x")],
        ):
            write_archive(self.world.official, entries)
            self.world.release["assets"]["universal"] = self.world.identity(self.world.official)
            self.world.save()
            self.refused_without_output(LAYOUT, self.world.options())

    def test_a_repository_of_another_hash_format_is_refused(self):
        shutil.rmtree(self.world.repository / ".git")
        commit(self.world.repository, "--object-format=sha256")
        self.refused_without_output(
            "The source repository commit is unavailable", self.world.options()
        )

    def test_each_archive_has_one_receipt(self):
        options = self.world.options()
        options.producer_receipt = options.producer_receipt[:1]
        self.refused_without_output(RECEIPTS, options)
        for empty in ([], None):
            options = self.world.options()
            options.producer_receipt = empty
            options.archive = []
            self.refused_without_output(RECEIPTS, options)

    def test_one_host_is_published_once(self):
        options = self.world.options(("arm64", "arm64"))
        self.refused_without_output("A duplicate native host asset was refused", options)

    def test_the_download_host_comes_from_the_identifiers(self):
        write(self.world.repository / IDENTIFIERS_PATH, {"hosts": {}})
        with self.assertRaises(KeyError):
            CATALOGUE.stage(self.world.options())

    def after_admission(self, change):
        """Stages while the change happens once the last asset has been admitted."""
        options = self.world.options(("arm64",))
        real = CATALOGUE.admit_asset

        def admit(*arguments):
            result = real(*arguments)
            change()
            return result

        with mock.patch.object(CATALOGUE, "admit_asset", admit):
            self.refused_without_output(self.reason, options)

    def test_a_checkout_that_moves_during_generation_is_refused(self):
        self.reason = MOVED
        for name, change in (
            ("repository", lambda: commit(self.world.repository)),
            ("source", lambda: commit(self.world.source)),
            ("dirty", lambda: write(self.world.source / "untracked", b"x")),
        ):
            with self.subTest(change=name):
                self.world = World(self.tmp / name)
                self.after_admission(change)

    def test_an_input_that_changes_during_generation_is_refused(self):
        self.reason = CHANGED
        self.after_admission(lambda: write(self.world.official, b"changed"))

    def test_an_edited_source_is_reported_as_the_changed_input(self):
        self.reason = CHANGED
        self.after_admission(lambda: write(self.world.source / "go.mod", b"edited\n"))

    def test_an_input_that_changes_while_writing_is_refused(self):
        options = self.world.options(("arm64",))
        real = os.fsync

        def fsync(descriptor):
            real(descriptor)
            write(self.world.official, b"changed")

        with mock.patch.object(CATALOGUE.os, "fsync", fsync):
            self.refused_without_output(CHANGED, options)
        self.assertEqual(list(self.world.output.parent.iterdir()), [])

    def test_an_output_taken_while_writing_is_not_replaced(self):
        options = self.world.options(("arm64",))
        real = os.fsync

        def fsync(descriptor):
            real(descriptor)
            write(self.world.output, b"other writer")

        with mock.patch.object(CATALOGUE.os, "fsync", fsync):
            with self.assertRaises(FileExistsError):
                CATALOGUE.stage(options)
        self.assertEqual(self.world.output.read_bytes(), b"other writer")


class CommandLine(unittest.TestCase):
    REQUIRED = [
        ("--source", "/s"),
        ("--official-archive", "/o.tgz"),
        ("--producer-receipt", "/r1"),
        ("--archive", "/a1"),
        ("--go", "/go"),
        ("--release", "true"),
        ("--release-channel", "main"),
        ("--output", "/out"),
    ]

    def parse(self, pairs):
        seen = []
        out = io.StringIO()
        arguments = [str(TOOL), *(item for pair in pairs for item in pair)]
        with (
            mock.patch.object(sys, "argv", arguments),
            mock.patch.object(CATALOGUE, "stage", lambda o: seen.append(o) or "written"),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            CATALOGUE.main()
        return seen[0], out.getvalue()

    def test_options_defaults_and_repeated_pairs(self):
        options, printed = self.parse(
            self.REQUIRED + [("--producer-receipt", "/r2"), ("--archive", "/a2")]
        )
        self.assertEqual(printed, "written\n")
        self.assertEqual(options.producer_receipt, [Path("/r1"), Path("/r2")])
        self.assertEqual(options.archive, [Path("/a1"), Path("/a2")])
        self.assertEqual(
            (options.source, options.official_archive, options.go, options.output),
            (Path("/s"), Path("/o.tgz"), Path("/go"), Path("/out")),
        )
        self.assertEqual(
            (options.repository, options.node, options.release_tag, options.release_version),
            (ROOT, "node", "", ""),
        )
        self.assertEqual((options.reused_arm64_commit, options.release_channel), ("", "main"))
        self.assertIs(options.release, True)

    def test_release_is_true_or_false_only(self):
        pairs = dict(self.REQUIRED)
        pairs["--release"] = "false"
        self.assertIs(self.parse(pairs.items())[0].release, False)
        pairs["--release"] = "yes"
        with self.assertRaises(SystemExit):
            self.parse(pairs.items())

    def test_every_required_option_is_required(self):
        for index in range(len(self.REQUIRED)):
            with self.subTest(option=self.REQUIRED[index][0]), self.assertRaises(SystemExit):
                self.parse(self.REQUIRED[:index] + self.REQUIRED[index + 1 :])

    def test_the_script_describes_itself_from_a_bare_interpreter(self):
        done = subprocess.run(
            [sys.executable, "-I", str(TOOL), "--help"], capture_output=True, text=True, timeout=60
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("generate a build-only catalogue", done.stdout)

    def test_the_script_runs_main(self):
        with mock.patch.object(sys, "argv", [str(TOOL)]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as stop:
                runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
