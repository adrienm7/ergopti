# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_candidate_test.py
"""Private staging of the diagnostic inputs and the sealed inactive candidate patch."""

import difflib
import json
from pathlib import Path
import tempfile
import os
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "native"))
if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

REQUIRED = ("hs274_raw_patch.py", "hs274_stream_patch.py", "hs274-stream-source.hpp")


class Owned(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.root.chmod(0o700)
        self.source = self.root / "source"
        self.source.mkdir()
        for name in REQUIRED:
            (self.source / name).write_bytes(name.encode() + b"\n")
        (self.source / "hs274-remap.py").write_bytes(b"not an input")

    def refused(self, code, message, function, *args):
        with self.assertRaises(build.NativeBuildError) as caught:
            function(*args)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))


class Staging(Owned):
    def test_only_diagnostic_inputs_are_copied_in_name_order(self):
        destination = self.root / "staged"
        result = build.stage_diagnostics(str(self.source), str(destination))
        self.assertEqual(
            result,
            {
                "files": [
                    {"path": name, "sha256": build.digest(name.encode() + b"\n")}
                    for name in sorted(REQUIRED)
                ]
            },
        )
        self.assertEqual(sorted(p.name for p in destination.iterdir()), sorted(REQUIRED))
        self.assertEqual(destination.stat().st_mode & 0o777, 0o700)

    def test_source_must_be_an_ordinary_canonical_directory(self):
        message = "Diagnostic source directory is not ordinary and canonical"
        link = self.root / "link"
        link.symlink_to(self.source)
        missing = self.root / "missing"
        for source in (link, self.source / REQUIRED[0], Path("relative"), missing):
            with self.subTest(source=source):
                self.refused(
                    "unsafe_path", message, build.stage_diagnostics, source, self.root / "out"
                )

    def test_existing_or_redirected_destination_is_refused(self):
        existing = self.root / "existing"
        existing.mkdir()
        dangling = self.root / "dangling"
        dangling.symlink_to(self.root / "nowhere")
        for destination in (existing, dangling):
            self.refused(
                "unsafe_path",
                "Diagnostic staging directory already exists",
                build.stage_diagnostics,
                self.source,
                destination,
            )

    def test_staging_never_overlaps_its_source(self):
        message = "Diagnostic staging must be separate from source inputs"
        self.source.chmod(0o700)
        self.refused(
            "unsafe_path",
            message,
            build.stage_diagnostics,
            self.source,
            self.source / "inside",
        )
        self.assertFalse((self.source / "inside").exists())

    def test_missing_generator_or_header_refuses_before_creating_anything(self):
        for name in REQUIRED:
            path = self.source / name
            data = path.read_bytes()
            path.unlink()
            self.refused(
                "unsafe_path",
                "Diagnostic staging lacks actual generators or source headers",
                build.stage_diagnostics,
                self.source,
                self.root / "out",
            )
            self.assertFalse((self.root / "out").exists())
            path.write_bytes(data)


def diff(name, before, after):
    """A git-style patch of one file; before is None for a new file."""
    lines = difflib.unified_diff(
        [] if before is None else before.splitlines(True),
        after.splitlines(True),
        "/dev/null" if before is None else "a/" + name,
        "b/" + name,
    )
    header = "diff --git a/%s b/%s\n" % (name, name)
    if before is None:
        header += "new file mode 100644\n"
    return header + "".join(lines)


class Candidate(Owned):
    def setUp(self):
        super().setUp()
        self.staged = self.root / "staged"
        build.stage_diagnostics(self.source, self.staged)
        self.sealed = self.root / "sealed"
        self.sealed.mkdir()
        self.old = "one\ntwo\n"
        (self.staged / "hs274-a.hpp").write_text(self.old, encoding="utf-8")

    def seal(self, patch_text, rows=None, patch_digest=None):
        data = patch_text.encode()
        (self.sealed / "c.patch").write_bytes(data)
        if rows is None:
            rows = [
                ("hs274-a.hpp", self.old, "one\nthree\n"),
                ("hs274-new.cpp", None, "new\n"),
            ]
        seal = {
            "schema": 1,
            "purpose": "inactive-native-compilation-only",
            "patch_file": "c.patch",
            "patch_sha256": patch_digest or build.digest(data),
            "files": [
                {
                    "path": name,
                    "preimage_sha256": None if before is None else build.digest(before.encode()),
                    "candidate_sha256": build.digest(after.encode()),
                }
                for name, before, after in rows
            ],
        }
        path = self.sealed / "seal.json"
        path.write_text(json.dumps(seal), encoding="utf-8")
        return path

    def good_patch(self):
        return diff("hs274-a.hpp", self.old, "one\nthree\n") + diff("hs274-new.cpp", None, "new\n")

    def apply(self, seal):
        return build.apply_candidate_patch(str(self.staged), str(seal))

    def test_sealed_patch_changes_exactly_its_files(self):
        seal = self.seal(self.good_patch())
        result = self.apply(seal)
        self.assertEqual(result["seal_sha256"], build.digest(seal.read_bytes()))
        self.assertEqual(result["patch_sha256"], build.digest(self.good_patch().encode()))
        self.assertEqual([row["path"] for row in result["files"]], ["hs274-a.hpp", "hs274-new.cpp"])
        self.assertEqual((self.staged / "hs274-a.hpp").read_text(), "one\nthree\n")
        self.assertEqual((self.staged / "hs274-new.cpp").read_text(), "new\n")
        retained = self.root / "inactive-candidate-input.patch"
        self.assertEqual(retained.read_text(), self.good_patch())

    def refused_apply(self, code, message, seal):
        self.refused(code, message, self.apply, seal)
        self.assertEqual((self.staged / "hs274-a.hpp").read_text(), self.old)

    def test_changed_patch_bytes_are_refused(self):
        self.refused_apply(
            "patch_hash",
            "Inactive candidate patch digest changed",
            self.seal(self.good_patch(), patch_digest="0" * 64),
        )

    def test_carriage_returns_are_refused(self):
        self.refused_apply(
            "patch_rejected",
            "Inactive candidate patch must use LF",
            self.seal(self.good_patch().replace("\n", "\r\n")),
        )

    def test_preimages_must_match_before_anything_runs(self):
        new = self.staged / "hs274-new.cpp"
        new.symlink_to(self.root / "nowhere")
        self.refused_apply(
            "preimage_hash",
            "Inactive candidate new path already exists",
            self.seal(self.good_patch()),
        )
        new.unlink()
        rows = [("hs274-a.hpp", "other\n", "one\nthree\n")]
        self.refused_apply(
            "preimage_hash",
            "Inactive candidate preimage changed: hs274-a.hpp",
            self.seal(diff("hs274-a.hpp", self.old, "one\nthree\n"), rows),
        )
        self.assertFalse((self.root / "inactive-candidate-input.patch").exists())

    def test_unreadable_patch_is_refused(self):
        self.refused_apply(
            "patch_rejected",
            "Inactive candidate patch inventory cannot be read",
            self.seal("not a patch\n"),
        )

    def test_patch_must_touch_the_sealed_paths_only(self):
        message = "Inactive candidate mutation paths differ from its seal"
        rows = [("hs274-a.hpp", self.old, "one\nthree\n")]
        self.refused_apply("patch_scope", message, self.seal(self.good_patch(), rows))
        for path in self.root.glob("*.patch"):
            path.unlink()
        twice = diff("hs274-a.hpp", self.old, "one\nthree\n") * 2
        self.refused_apply("patch_scope", message, self.seal(twice, rows))

    def test_binary_mutation_is_refused(self):
        binary = (
            "diff --git a/hs274-new.cpp b/hs274-new.cpp\nnew file mode 100644\n"
            "index 0000000..e69de29\nBinary files /dev/null and b/hs274-new.cpp differ\n"
        )
        self.refused_apply(
            "patch_scope",
            "Binary candidate mutation refused",
            self.seal(binary, [("hs274-new.cpp", None, "new\n")]),
        )

    def test_unparsable_inventory_is_refused(self):
        real = build.subprocess.run

        def numstat(args, **options):
            if "--numstat" in args:
                return build.subprocess.CompletedProcess(args, 0, stdout=b"one-field\0")
            return real(args, **options)

        with patch.object(build.subprocess, "run", numstat):
            self.refused_apply(
                "patch_scope",
                "Inactive candidate patch paths are not ordinary",
                self.seal(self.good_patch()),
            )

    def test_whitespace_errors_and_stale_context_are_refused(self):
        message = "Inactive candidate application refused"
        rows = [("hs274-a.hpp", self.old, "one\nthree \n")]
        self.refused_apply(
            "patch_rejected",
            message,
            self.seal(diff("hs274-a.hpp", self.old, "one\nthree \n"), rows),
        )
        (self.root / "inactive-candidate-input.patch").unlink()
        stale = diff("hs274-a.hpp", "zero\ntwo\n", "zero\nthree\n")
        self.refused_apply("patch_rejected", message, self.seal(stale, rows))

    def test_result_must_match_the_sealed_postimage(self):
        rows = [("hs274-a.hpp", self.old, "another\n")]
        seal = self.seal(diff("hs274-a.hpp", self.old, "one\nthree\n"), rows)
        self.refused(
            "postimage_hash",
            "Inactive candidate postimage differs from its seal",
            self.apply,
            seal,
        )


class Pins(Owned):
    def test_exact_tuple_is_returned(self):
        observed = {"upstream": build.UPSTREAM, "cpm": build.CPM, "vhd": build.VIRTUAL_HID}
        self.assertEqual(build.verify_pins(observed), observed)

    def test_foreign_or_incomplete_tuple_is_refused(self):
        observed = {"upstream": build.UPSTREAM, "cpm": build.CPM, "vhd": build.VIRTUAL_HID}
        cases = [{**observed, key: "0" * 40} for key in observed]
        cases += [{}, {**observed, "extra": "1"}]
        for value in cases:
            self.refused(
                "invalid_seal",
                "Acquired source/submodule tuple differs from exact pins",
                build.verify_pins,
                value,
            )


if __name__ == "__main__":
    unittest.main()
