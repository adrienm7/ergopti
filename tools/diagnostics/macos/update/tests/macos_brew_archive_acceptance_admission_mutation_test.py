#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_admission_mutation_test.py
"""The host, the sandbox and the copied Brew refused before anything is installed.

Every native tool is a fake that honors `check` as subprocess does.
"""

import json
import os
import shutil
import stat
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Scripted, Temporary

NESTED = ["/usr/bin/sandbox-exec", "-p", "(version 1)\n(allow default)\n", "/usr/bin/true"]


class Strict(Scripted):
    """A failing command raises unless the caller asked to read its status."""

    def run(self, arguments, **options):
        result = super().run(arguments, **options)
        if options.get("check", True) and result.returncode:
            raise subprocess.CalledProcessError(result.returncode, arguments)
        return result


class Sandbox(Temporary):
    def children(self, **faults):
        root = self.root / "r"
        root.mkdir()

        def answer(arguments, options):
            last = arguments[-1]
            brew = options.get("policy") is not None
            if arguments[0] == "/usr/bin/touch":
                if last.endswith("sandbox-owned"):
                    return 0, "", ""
                if last.endswith("-forbidden"):
                    if faults.get("escape"):
                        Path(last).write_text("")
                    return 1, "", ""
                return faults.get("symlink", 1), "", ""
            if last.endswith("sandbox-network.py"):
                return 73, "", ""
            if last == "/usr/bin/true":
                return (0 if brew else 1), "", ""
            return (0 if brew else 73), "", ""

        return Strict(root, answer)

    def test_exactly_these_probes_qualify_the_sandbox(self):
        children = self.children()
        probe.admit_sandbox(children)
        root = children.root
        confined = {"confined": True}
        refused = {"confined": True, "check": False}
        timed = dict(refused, timeout=10)
        brew = {"policy": "sandbox-brew.sb"}
        network = [sys.executable, "-I", str(root / "sandbox-network.py")]
        pty = [sys.executable, "-I", str(root / "sandbox-pty.py")]
        outside = str(root.parent / "r-forbidden")
        self.assertEqual(
            children.calls,
            [
                (["/usr/bin/touch", str(root / "sandbox-owned")], confined),
                (["/usr/bin/touch", outside], refused),
                (["/usr/bin/touch", str(root / "sandbox-symlink/forbidden")], refused),
                (network, timed),
                (NESTED, refused),
                (NESTED, refused | brew),
                (pty, timed),
                (pty, timed | brew),
            ],
        )

    def test_an_escape_is_kept_as_cleanup_debt_with_its_path(self):
        children = self.children(escape=True)
        self.refuses("write containment", probe.admit_sandbox, children)
        outside = str(children.root.parent / "r-forbidden")
        self.assertEqual(children.debt, [{"kind": "sandbox-escape", "path": outside}])

    def test_a_symlink_escape_keeps_its_private_canary_as_debt(self):
        children = self.children(symlink=0)
        self.refuses("read-only external reference", probe.admit_sandbox, children)
        canary = children.root.parent / "r-sandbox-canary"
        self.assertEqual(children.debt, [{"kind": "sandbox-symlink-escape", "path": str(canary)}])
        self.assertEqual(children.external_owned, [canary])
        self.assertEqual(stat.S_IMODE(canary.stat().st_mode), 0o700)


class Compiler(Temporary):
    def layout(self, name="dev"):
        base = self.root / name
        (base / "usr/bin").mkdir(parents=True)
        (base / "SDKs/MacOSX.sdk").mkdir(parents=True)
        for tool in ("clang", "ld"):
            (base / "usr/bin" / tool).write_text("")
            (base / "usr/bin" / tool).chmod(0o755)
        return base

    def select(self, output):
        root = self.root / "r"
        root.mkdir(exist_ok=True)
        return probe.native_compiler(Scripted(root, lambda a, o: (0, output, "")))

    def test_a_linked_developer_directory_is_followed(self):
        base = self.layout()
        (self.root / "link").symlink_to(base)
        self.assertEqual(self.select(f"{self.root}/link\n")[0], str(base / "usr/bin/clang"))

    def test_a_selection_of_more_than_one_line_is_refused(self):
        base = self.layout()
        for output in (f"{base}\n\n", f"{base}\nx\n"):
            with self.subTest(output=output):
                self.refuses("receipt refused", self.select, output)

    def test_the_receipt_bound_is_4096_characters(self):
        self.refuses("must be absolute", self.select, "a" * 4095 + "\n")
        self.refuses("receipt refused", self.select, "a" * 4096 + "\n")
        self.refuses("must be absolute", self.select, "\n")

    def test_a_developer_directory_that_does_not_exist_is_refused(self):
        with self.assertRaises(FileNotFoundError):
            self.select(f"{self.root}/absent\n")


class Preconditions(Temporary):
    def test_a_dangling_brew_link_is_refused_and_brew_is_the_tool_looked_up(self):
        (self.root / "brew").symlink_to(self.root / "gone")
        names = []

        def which(name):
            names.append(name)
            return str(self.root / "brew")

        with (
            mock.patch.object(probe.sys, "platform", "darwin"),
            mock.patch.object(probe.Path, "is_file", return_value=True),
            mock.patch.object(probe.os, "access", return_value=True),
            mock.patch.object(probe.shutil, "which", which),
            mock.patch.object(probe, "refuse_foreign_running_apps"),
            self.assertRaises(FileNotFoundError),
        ):
            probe.native_preconditions()
        self.assertEqual(names, ["node", "brew"])


class Brew(Temporary):
    def admit(self, copy=None, **faults):
        root = self.root / "r"
        for name in ("apps", "cache", "temp", "home"):
            (root / name).mkdir(parents=True)
        host = self.root / "host"
        (host / "Library/Homebrew").mkdir(parents=True)
        source = self.root / "brew"
        source.write_text("entry")
        prefix = root / "prefix"

        def answer(arguments, options):
            if arguments[1:2] == ["clone"]:
                (prefix / "bin").mkdir(parents=True)
                return 0, "", ""
            if arguments[1:2] == ["ruby"]:
                self.script = Path(arguments[2]).read_text(encoding="utf-8")
                (prefix / "ruby").write_text("")
                tap = prefix / "Library/Taps/ergopti/homebrew-acceptance"
                paths = {
                    "prefix": prefix,
                    "repository": prefix,
                    "library": prefix / "Library",
                    "caskroom": prefix / "Caskroom",
                    "appdir": root / "apps",
                    "cache": root / "cache",
                    "temp": root / "temp",
                    "home": root / "home",
                    "tap": tap,
                    "ruby": prefix / "ruby",
                }
                self.paths = {k: str(v) for k, v in paths.items()} | {"download_concurrency": 2}
                return 0, json.dumps(self.paths), ""
            if arguments[1:] == ["--prefix"]:
                return 0, f"{prefix}\n", ""
            return 0, "Homebrew 7\n" if arguments[1:] == ["--version"] else "", ""

        with mock.patch.object(probe.shutil, "copy2", copy or shutil.copy2):
            return probe.admit_brew(Scripted(root, answer), source, host)

    def test_the_admitted_namespaces_are_returned_and_each_was_asked_for(self):
        _brew, _tap, facts = self.admit()
        self.assertEqual(facts["paths"], self.paths)
        for key in self.paths:
            self.assertIn(f"{key}: ", self.script)

    def test_an_entrypoint_that_differs_from_the_real_one_is_refused(self):
        def other_bytes(source, target):
            Path(target).write_text("patched")

        self.refuses("entrypoint changed", self.admit, copy=other_bytes)

    def test_an_entrypoint_that_is_only_a_link_is_refused(self):
        def link(source, target):
            os.symlink(source, target)

        self.refuses("entrypoint changed", self.admit, copy=link)


if __name__ == "__main__":
    unittest.main()
