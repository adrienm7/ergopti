#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_guard_mutation_test.py
"""Drive the acceptance guards with hostile hosts and files.

Each case plants the input the guard exists for: a swapped staging file, a lax
TLS default, an existing retirement debt, a restrictive umask or a fixture
parent that does not exist. Nothing leaves this machine.
"""

import os
import ssl
import subprocess
import unittest
from types import SimpleNamespace
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
import macos_brew_archive_acceptance_observe_support as support
from macos_brew_archive_acceptance_mutation_support import Scripted, Temporary


class Evidence(Temporary):
    def test_a_staging_file_swapped_for_a_link_never_reaches_its_target(self):
        folder = self.root / "evidence"
        folder.mkdir(mode=0o700)
        foreign = self.root / "foreign"
        foreign.write_text("user data")
        evidence = probe.PhaseEvidence(folder)
        self.addCleanup(evidence.close)
        flush = os.fsync

        def swap(descriptor):
            flush(descriptor)
            (staged,) = folder.glob(".phase-*")
            staged.unlink()
            staged.symlink_to(foreign)

        with mock.patch.object(probe.os, "fsync", swap):
            evidence.record("sandbox.begin")
        self.assertEqual(foreign.stat().st_nlink, 1)
        self.assertTrue((folder / "phase-000.json").is_symlink())


class Debt(Temporary):
    def test_an_unsettled_group_adds_no_second_debt_for_the_same_process(self):
        with mock.patch.object(probe, "NativeProcessGroups"):
            children = probe.Children(self.root)
        process = mock.Mock(pid=7)
        children.groups[process] = SimpleNamespace(settle=lambda: False)
        children.debt.append({"kind": "process-retirement-error", "pid": 7})
        children.settle(process)
        self.assertEqual(children.debt, [{"kind": "process-retirement-error", "pid": 7}])


class Origin(Temporary):
    def test_a_host_offering_old_tls_by_default_is_still_refused_them(self):
        made = []

        class Lax(ssl.SSLContext):
            def __init__(self, _protocol):
                self.minimum_version = ssl.TLSVersion.MINIMUM_SUPPORTED
                made.append(self)

        def openssl(command, **_options):
            subprocess.run(command, check=True, capture_output=True)

        children = SimpleNamespace(run=openssl, debt=[], servers=[])
        lax = SimpleNamespace(
            SSLContext=Lax,
            PROTOCOL_TLS_SERVER=ssl.PROTOCOL_TLS_SERVER,
            TLSVersion=ssl.TLSVersion,
        )
        with mock.patch.object(probe, "ssl", lax):
            server = probe.Assets(self.root, children)
        self.addCleanup(server.close)
        self.assertEqual(made[0].minimum_version, ssl.TLSVersion.TLSv1_2)


class Ruby(Temporary):
    def test_a_report_without_a_ruby_runtime_is_refused_in_any_working_folder(self):
        # A file of the working folder must not stand for the missing runtime.
        folder = self.root / "cwd"
        folder.mkdir()
        (folder / "mutated").write_text("")
        source = self.root / "brew"
        source.write_text("entry")
        root = self.root / "root"
        prefix = root / "prefix"
        root.mkdir()

        def answer(arguments, _options):
            if arguments[1:2] == ["ruby"]:
                paths = {
                    "prefix": prefix,
                    "repository": prefix,
                    "library": prefix / "Library",
                    "caskroom": prefix / "Caskroom",
                    "appdir": root / "apps",
                    "cache": root / "cache",
                    "temp": root / "temp",
                    "home": root / "home",
                    "tap": prefix / "Library/Taps/ergopti/homebrew-acceptance",
                }
                for value in paths.values():
                    value.mkdir(parents=True, exist_ok=True)
                report = {key: str(value) for key, value in paths.items()}
                report["download_concurrency"] = 2
                return 0, probe.json.dumps(report), ""
            return 0, "", ""

        previous = os.getcwd()
        os.chdir(folder)
        self.addCleanup(os.chdir, previous)
        self.refuses(
            "Ruby runtime",
            probe.admit_brew,
            Scripted(root, answer),
            source,
            self.root / "host",
        )


class Fixture(Temporary):
    def test_a_missing_parent_is_refused_before_any_fixture_is_made(self):
        world = support.World(self.root)
        parent = world.parent
        world.parent = parent / "absent" / ".."
        with self.assertRaises(FileNotFoundError):
            world.run()
        self.assertEqual(list(parent.iterdir()), [])

    def test_the_fixture_stays_private_and_usable_under_a_strict_umask(self):
        world = support.World(self.root)
        modes = []
        children = world.children

        def looking(root, evidence=None):
            modes.append(root.stat().st_mode & 0o777)
            return children(root, evidence)

        world.children = looking
        previous = os.umask(0o100)
        self.addCleanup(os.umask, previous)
        try:
            world.run()
        except (probe.AdmissionError, OSError):
            pass  # The fakes cannot write under this umask; only the root matters.
        self.assertEqual(modes, [0o700])


if __name__ == "__main__":
    unittest.main()
