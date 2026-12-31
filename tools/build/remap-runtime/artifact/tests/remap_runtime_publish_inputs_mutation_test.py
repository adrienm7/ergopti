# tools/build/remap-runtime/artifact/tests/remap_runtime_publish_inputs_mutation_test.py
"""Owned runtime packager: text paths, ordering, self verification and script entry."""

import contextlib
import io
import json
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import patch

from remap_runtime_publish_mutation_test import (
    MEMBERS,
    SUBJECT,
    TOP,
    Base,
    make_tree,
    pin_of,
    tar_of,
)

SCRIPT = Path(__file__).parents[1] / "remap_runtime_publish.py"


class TextPaths(Base):
    def test_every_path_may_be_text(self):
        tree = make_tree(self.base / "tree")
        self.assertEqual(SUBJECT.inventory(str(tree)), SUBJECT.inventory(tree))
        self.assertEqual(SUBJECT.archive_bytes(str(tree)), SUBJECT.archive_bytes(tree))
        output = self.base / "out"
        pin = SUBJECT.package(str(tree), str(output), "owner/name", "1.0.0")
        self.assertTrue((output / pin["file_name"]).is_file())
        manifest = self.base / "manifest.json"
        manifest.write_text('{"schema": 1, "runtime": {}}', encoding="utf-8")
        SUBJECT.apply_pin(str(manifest), pin)
        self.assertEqual(json.loads(manifest.read_text("utf-8"))["runtime"], pin)


class Walk(Base):
    def test_rows_are_ordered_by_their_published_name(self):
        # "x-y" comes before "x/z" as text, after it as a list of folders.
        tree = make_tree(self.base)
        folder = tree / TOP / "x"
        folder.mkdir(mode=0o755)
        for path in (folder / "z", tree / TOP / "x-y"):
            path.write_bytes(b"1")
            path.chmod(0o644)
        folder.chmod(0o755)
        names = [row[0] for row in SUBJECT.inventory(tree)]
        self.assertLess(names.index(TOP + "/x-y"), names.index(TOP + "/x/z"))

    def test_a_folder_swapped_for_a_file_during_the_walk_is_refused(self):
        tree = make_tree(self.base)
        early, late = tree / TOP / "aa", tree / TOP / "zz"
        for folder in (early, late):
            folder.mkdir(mode=0o755)
            folder.chmod(0o755)
        listing = Path.iterdir

        def swapping(path):
            if path == late:
                early.rmdir()
                early.write_bytes(b"not a folder")
                early.chmod(0o644)
            return listing(path)

        with patch.object(Path, "iterdir", swapping):
            self.refused("not a directory: " + str(early), lambda: SUBJECT.inventory(tree))


class Verification(Base):
    def test_a_foreign_member_is_named_in_full(self):
        data = tar_of([(TOP, b"5"), ("Other.app/x", b"0")])
        self.refused(
            "member outside " + TOP + ": Other.app/x",
            lambda: SUBJECT.verify_archive(data, pin_of(data)),
        )

    def test_package_checks_what_it_built_before_writing(self):
        data = tar_of([(name, b"0") for name in MEMBERS[1:]])
        output = self.base / "out"
        with patch.object(SUBJECT, "archive_bytes", lambda root: data):
            self.refused(
                "missing signed product: " + MEMBERS[0],
                lambda: SUBJECT.package(self.base, output),
            )
        self.assertFalse(output.exists())


class Script(Base):
    def test_run_as_a_script_it_exits_with_the_command_status(self):
        out, err = io.StringIO(), io.StringIO()
        arguments = [str(SCRIPT), "package", str(self.base), str(self.base / "out")]
        with (
            patch.object(sys, "argv", arguments),
            patch.object(sys, "path", list(sys.path)),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(SCRIPT), run_name="__main__")
        self.assertEqual(stop.exception.code, 1)
        self.assertEqual(
            err.getvalue(),
            "Owned runtime publication refused: the signed tree has no " + TOP + "\n",
        )


if __name__ == "__main__":
    unittest.main()
