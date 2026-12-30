"""Publisher refusals and receipts with Git, Swift, codesign and custody faked."""

import contextlib
import io
import os
import runpy
import sys
import unittest
from pathlib import Path
from unittest import mock

from automation_query_ci_publisher_mutation_support import (
    BUILDER,
    CENSUS,
    LAUNCHER,
    NATIVE,
    OBSERVER,
    SELF,
    SHA,
    TOOL,
    Base,
    P,
    sha,
)


class Small(Base):
    def test_digest_needs_a_plain_file(self):
        path = self.tmp / "f"
        path.write_bytes(b"x")
        self.assertEqual(P.digest(path), sha(b"x"))
        link = self.tmp / "l"
        link.symlink_to(path)
        for bad in (link, self.tmp, self.tmp / "absent"):
            self.refused("nonregular_input", P.digest, bad)

    def test_git_is_bounded(self):
        mock.patch.stopall()
        with mock.patch.object(P.subprocess, "check_output", return_value=b"o") as output:
            self.assertEqual(P.git(self.root, "a", "b"), b"o")
        output.assert_called_once_with(["git", "a", "b"], cwd=self.root, timeout=10)

    def test_context(self):
        self.assertEqual(P.context(self.root), (SHA, "77", "1"))
        for name, value, reason in (
            ("GITHUB_ACTIONS", "1", "not_hosted_ci"),
            ("GITHUB_SHA", "g" * 40, "invalid_ci_source"),
            ("GITHUB_SHA", SHA + "a", "invalid_ci_source"),
            ("GITHUB_RUN_ID", "0", "invalid_ci_run"),
            ("GITHUB_RUN_ID", "", "invalid_ci_run"),
            ("GITHUB_RUN_ATTEMPT", "x", "invalid_ci_run"),
        ):
            with mock.patch.dict(os.environ, {name: value}):
                self.refused(reason, P.context, self.root)
        self.head = "c" * 40
        self.refused("head_mismatch", P.context, self.root)


class Snapshot(Base):
    def test_hashes_exactly_the_observed_inputs(self):
        self.put(LAUNCHER + ".build/Generated.swift", b"ignored")
        self.put(LAUNCHER + "notes.md", b"ignored")
        hashes = P.snapshot(self.root, SHA)
        self.assertEqual(hashes, {name: sha(self.tracked[name]) for name in self.paths})
        self.assertIn(("show", f"{SHA}:{SELF}"), self.gits)
        self.assertIn(("show", f"{SHA}:{BUILDER}"), self.gits)

    def test_refusals(self):
        def changed(name, reason):
            original = (self.root / name).read_bytes()
            (self.root / name).write_bytes(original + b" ")
            self.refused(reason, P.snapshot, self.root, SHA)
            (self.root / name).write_bytes(original)

        changed(OBSERVER, "observer_source_mismatch")
        changed("other/data.txt", "tracked_input_mismatch")
        changed(SELF, "publisher_source_mismatch")
        changed(BUILDER, "publisher_source_mismatch")
        for name in (
            "Extra.swift",
            "Extra.c",
            "Extra.h",
            "sub/Package.swift",
            "sub/Package.resolved",
        ):
            self.put(LAUNCHER + name, b"x")
            self.refused(CENSUS, P.snapshot, self.root, SHA)
            (self.root / LAUNCHER / name).unlink()
        link = self.root / "other/data.txt"
        link.unlink()
        link.symlink_to(self.root / SELF)
        self.tracked["other/data.txt"] = self.tracked[SELF]
        self.refused("tracked_input_mismatch", P.snapshot, self.root, SHA)

    def test_linked_folders_and_empty_census(self):
        (self.root / LAUNCHER / "linked").symlink_to(self.root / "other")
        self.refused("linked_input_directory", P.snapshot, self.root, SHA)
        (self.root / LAUNCHER / "linked").unlink()
        for name in NATIVE:
            (self.root / LAUNCHER / name).unlink()
        self.put(OBSERVER, b"def source_paths(root, sha):\n    return ['other/data.txt']\n")
        self.refused(CENSUS, P.snapshot, self.root, SHA)

    def test_staged_copy(self):
        package = self.tmp / "package"
        hashes = {}
        for name in NATIVE:
            (package / name).parent.mkdir(parents=True, exist_ok=True)
            (package / name).write_bytes(name.encode())
            hashes[name] = sha(name.encode())
        (package / ".build").mkdir()
        (package / ".build/X.swift").write_text("")
        (package / "readme").write_text("")
        P.verify_staged(package, hashes)
        for name in ("A.swift", "A.c", "A.h", "s/Package.swift", "s/Package.resolved"):
            (package / name).parent.mkdir(exist_ok=True)
            (package / name).write_text("")
            self.refused("staged_census_changed", P.verify_staged, package, hashes)
            (package / name).unlink()
        (package / "Package.swift").write_text("changed")
        self.refused("compiler_input_changed", P.verify_staged, package, hashes)
        (package / "s/link").symlink_to(self.root)
        self.refused("linked_compiler_directory", P.verify_staged, package, hashes)


class Command(unittest.TestCase):
    def run_main(self, *arguments, platform="darwin", version=(3, 13, 0)):
        calls = []
        operations = {
            name: (lambda label: lambda *a: calls.append((label, *a)))(name)
            for name in ("compile_product", "copied", "seal", "verify_outer")
        }
        with (
            mock.patch.object(sys, "argv", ["p", *arguments]),
            mock.patch.object(P.sys, "platform", platform),
            mock.patch.object(P.sys, "version_info", version),
            mock.patch.multiple(P, **operations),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            P.main()
        return calls

    def test_each_operation_dispatches(self):
        root, directory = Path.cwd().resolve(), Path.cwd() / "d"
        base = ["--root", ".", "--directory", "d"]
        # The floor itself is admitted.
        for version in ((3, 13, 0), (3, 13)):
            self.assertEqual(
                self.run_main("compile", *base, version=version),
                [("compile_product", root, directory)],
            )
        for operation, function in (
            ("copied", "copied"),
            ("seal", "seal"),
            ("verify", "verify_outer"),
        ):
            self.assertEqual(
                self.run_main(operation, *base, "--app", "x.app"),
                [(function, root, directory, Path.cwd() / "x.app")],
            )

    def test_refusals(self):
        base = ["--root", ".", "--directory", "d"]
        for options in ({"platform": "linux"}, {"version": (3, 12, 0)}):
            with self.assertRaisesRegex(P.Refused, "^native_ci_required$"):
                self.run_main("compile", *base, **options)
        with self.assertRaisesRegex(P.Refused, "^app_missing$"):
            self.run_main("seal", *base)
        for arguments in (
            ("other", *base),
            ("compile", "--directory", "d"),
            ("compile", "--root", "."),
        ):
            with self.assertRaises(SystemExit):
                self.run_main(*arguments)

    def test_script_reports_refusals(self):
        error = io.StringIO()
        with (
            mock.patch.object(
                sys, "argv", [str(TOOL), "compile", "--root", ".", "--directory", "d"]
            ),
            mock.patch.object(sys, "platform", "linux"),
            contextlib.redirect_stderr(error),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 1)
        self.assertEqual(
            error.getvalue(), "Automation query publisher REFUSED: native_ci_required\n"
        )


if __name__ == "__main__":
    unittest.main()
