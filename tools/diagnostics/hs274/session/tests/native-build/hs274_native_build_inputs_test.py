# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_inputs_test.py
"""Admission of the owned directory, input files, pinned tool identity and candidate seal."""

import json
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "native"))
if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

GOOD = "a" * 64


class Refusals(unittest.TestCase):
    """Base fixture: a private owned directory and a refusal assertion."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.root.chmod(0o700)

    def refused(self, code, message, function, *args, **kwargs):
        with self.assertRaises(build.NativeBuildError) as caught:
            function(*args, **kwargs)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        return caught.exception


class Budget(Refusals):
    def test_accepts_the_whole_integer_range(self):
        self.assertEqual(build.validate_budget(1), 1)
        self.assertEqual(build.validate_budget(300), 300)

    def test_refuses_values_outside_the_range_or_not_integers(self):
        for value in (0, -1, 301, 1.0, True, None, "5"):
            with self.subTest(value=value):
                self.refused(
                    "invalid_budget",
                    "Calibration deadline must be an integer in 1..300",
                    build.validate_budget,
                    value,
                )


class OwnerRoot(Refusals):
    def test_private_directory_is_returned_as_a_path(self):
        self.assertEqual(build.validate_owner_root(str(self.root)), self.root)

    def test_relative_directory_is_refused(self):
        self.refused(
            "owner_path", "Owned directory must be absolute", build.validate_owner_root, "owned"
        )

    def test_missing_directory_is_refused(self):
        self.refused(
            "owner_path",
            "Owned directory is unavailable",
            build.validate_owner_root,
            self.root / "missing",
        )

    def test_redirected_or_non_directory_is_refused(self):
        real = self.root / "real"
        real.mkdir(mode=0o700)
        link = self.root / "link"
        link.symlink_to(real)
        plain = self.root / "plain"
        plain.write_bytes(b"")
        plain.chmod(0o700)
        nested = real / "inner"
        nested.mkdir(mode=0o700)
        for path in (link, plain, link / "inner"):
            with self.subTest(path=path):
                self.refused(
                    "owner_path",
                    "Owned directory may not redirect through a symlink",
                    build.validate_owner_root,
                    path,
                )

    def test_wider_or_narrower_mode_is_refused(self):
        for mode in (0o755, 0o500, 0o770):
            self.root.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.refused(
                    "owner_mode",
                    "Owned directory must have mode 0700",
                    build.validate_owner_root,
                    self.root,
                )
        self.root.chmod(0o700)

    def test_directory_of_another_user_is_refused(self):
        with patch.object(build.os, "getuid", return_value=os.getuid() + 1):
            self.refused(
                "owner_identity",
                "Owned directory belongs to another UID",
                build.validate_owner_root,
                self.root,
            )


class RegularFiles(Refusals):
    def test_reads_the_exact_bytes_up_to_the_bound(self):
        path = self.root / "input"
        path.write_bytes(b"abcd")
        self.assertEqual(build.read_regular(path, 4), b"abcd")
        path.write_bytes(b"")
        self.assertEqual(build.read_regular(str(path)), b"")

    def test_default_bound_is_two_mebibytes(self):
        path = self.root / "big"
        path.write_bytes(b"x" * (2 * 1024 * 1024))
        self.assertEqual(len(build.read_regular(path)), 2 * 1024 * 1024)
        path.write_bytes(b"x" * (2 * 1024 * 1024 + 1))
        self.refused(
            "unsafe_path",
            "Input exceeds its bounded file size: big",
            build.read_regular,
            path,
        )

    def test_oversize_uses_the_requested_code(self):
        path = self.root / "input"
        path.write_bytes(b"abcd")
        self.refused(
            "invalid_seal",
            "Input exceeds its bounded file size: input",
            build.read_regular,
            path,
            3,
            "invalid_seal",
        )

    def test_missing_redirected_and_special_files_are_refused(self):
        target = self.root / "target"
        target.write_bytes(b"a")
        link = self.root / "link"
        link.symlink_to(target)
        for path in (link, self.root / "absent"):
            with self.subTest(path=path.name):
                self.refused(
                    "unsafe_path",
                    "Input is unavailable or redirected: " + path.name,
                    build.read_regular,
                    path,
                )
        fifo = self.root / "fifo"
        os.mkfifo(fifo)
        self.refused("unsafe_path", "Input is not an ordinary file: fifo", build.read_regular, fifo)

    def test_a_file_that_grows_while_read_is_refused(self):
        path = self.root / "input"
        path.write_bytes(b"abcd")
        real = os.fstat

        def shorter(descriptor):
            fields = list(real(descriptor))
            fields[stat.ST_SIZE] -= 1
            return os.stat_result(fields)

        with patch.object(build.os, "fstat", shorter):
            self.refused(
                "unsafe_path", "Input changed while reading: input", build.read_regular, path
            )


class ExclusiveEvidence(Refusals):
    def test_writes_a_new_private_file(self):
        path = self.root / "evidence"
        previous = os.umask(0)
        try:
            build.write_exclusive(path, b"data")
        finally:
            os.umask(previous)
        self.assertEqual(path.read_bytes(), b"data")
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)

    def test_never_replaces_or_follows_an_existing_path(self):
        existing = self.root / "existing"
        existing.write_bytes(b"old")
        link = self.root / "link"
        link.symlink_to(self.root / "elsewhere")
        for path in (existing, link, self.root / "missing/evidence"):
            with self.subTest(path=path.name):
                self.refused(
                    "unsafe_path",
                    "Exclusive evidence path is unavailable",
                    build.write_exclusive,
                    path,
                    b"new",
                )
        self.assertEqual(existing.read_bytes(), b"old")
        self.assertFalse((self.root / "elsewhere").exists())

    def test_json_record_is_sorted_and_line_terminated(self):
        path = self.root / "record.json"
        build.write_json(path, {"b": 1, "a": "é"})
        self.assertEqual(path.read_bytes(), b'{"a": "\\u00e9", "b": 1}\n')
        with self.assertRaises(ValueError):
            build.write_json(self.root / "nan.json", {"a": float("nan")})

    def test_digest_is_sha256(self):
        self.assertEqual(
            build.digest(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        )


class ToolIdentity(Refusals):
    METADATA = {
        "id": 478866069,
        "name": "xcodegen.zip",
        "size": 4278764,
        "digest": "sha256:4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806",
        "browser_download_url": (
            "https://github.com/yonaskolb/XcodeGen/releases/download/2.46.0/xcodegen.zip"
        ),
    }

    def test_pinned_metadata_is_reduced_to_its_identity_fields(self):
        response = {**self.METADATA, "download_count": 12}
        self.assertEqual(build.verify_xcodegen_metadata(response), self.METADATA)

    def test_foreign_metadata_is_refused(self):
        differs = "Official tool metadata differs from the pinned asset"
        for key, value in self.METADATA.items():
            wrong = value + 1 if isinstance(value, int) else value + "x"
            for response in (
                {**self.METADATA, key: wrong},
                {k: v for k, v in self.METADATA.items() if k != key},
            ):
                with self.subTest(response=response):
                    self.refused(
                        "xcodegen_metadata", differs, build.verify_xcodegen_metadata, response
                    )
        self.refused(
            "xcodegen_metadata",
            differs,
            build.verify_xcodegen_metadata,
            {**self.METADATA, "size": float(self.METADATA["size"])},
        )
        self.refused(
            "xcodegen_metadata",
            "Official tool metadata is not an object",
            build.verify_xcodegen_metadata,
            [],
        )

    def test_archive_needs_the_exact_size_then_digest(self):
        size = "Official tool archive does not have its exact pinned byte size"
        for data in (b"", b"x" * 4278763, b"x" * 4278765, bytearray(4278764)):
            self.refused("xcodegen_size", size, build.verify_xcodegen_archive, data)
        self.refused(
            "xcodegen_digest",
            "Official tool archive does not match its authoritative digest",
            build.verify_xcodegen_archive,
            b"x" * 4278764,
        )

    def test_admitted_archive_reports_its_identity(self):
        data = b"x" * 4278764
        with patch.object(build, "XCODEGEN_ARCHIVE_SHA256", build.digest(data)):
            self.assertEqual(
                build.verify_xcodegen_archive(data),
                {"bytes": 4278764, "sha256": build.digest(data)},
            )


class CandidateScope(Refusals):
    def test_only_diagnostic_compilation_inputs_are_candidates(self):
        for name in ("hs274-a.hpp", "hs274-A_1.cpp", "hs274_raw_patch.py"):
            self.assertIs(build.candidate_path(name), True, name)
        self.assertIs(build.candidate_path("hs274_stream_patch.py"), True)
        for name in (
            "hs274-.hpp",
            "hs274-a.h",
            "x/hs274-a.hpp",
            "hs274-a.hpp.bak",
            "hs274_native_build.py",
            None,
        ):
            self.assertIs(build.candidate_path(name), False, name)

    def test_digest_text_is_64_lowercase_hex_digits(self):
        self.assertIs(build.valid_digest("0123456789abcdef" * 4), True)
        for value in ("a" * 63, "a" * 65, "A" * 64, "g" * 64, None, b"a" * 64):
            self.assertIs(build.valid_digest(value), False, value)


class CandidateSeal(Refusals):
    def seal(self, **changes):
        value = {
            "schema": 1,
            "purpose": "inactive-native-compilation-only",
            "patch_file": "change.patch",
            "patch_sha256": GOOD,
            "files": [{"path": "hs274-a.hpp", "preimage_sha256": None, "candidate_sha256": GOOD}],
        }
        value.update(changes)
        return value

    def load(self, value):
        path = self.root / "seal.json"
        path.write_text(value if isinstance(value, str) else json.dumps(value), encoding="utf-8")
        return build.load_candidate_seal(path)

    def refused_seal(self, code, message, value):
        self.refused(code, message, self.load, value)

    def test_exact_seal_is_returned(self):
        self.assertEqual(self.load(self.seal()), self.seal())
        rows = [
            {"path": "hs274-a%d.hpp" % i, "preimage_sha256": GOOD, "candidate_sha256": GOOD}
            for i in range(64)
        ]
        self.assertEqual(len(self.load(self.seal(files=rows))["files"]), 64)

    def test_truncated_or_repeated_json_is_refused(self):
        self.refused_seal(
            "invalid_seal", "Candidate seal is not complete ordinary JSON", '{"schema": 1'
        )
        self.refused_seal(
            "duplicate_key", "Candidate seal repeats a JSON key", '{"schema": 1, "schema": 1}'
        )

    def test_oversized_seal_is_refused(self):
        path = self.root / "seal.json"
        padding = json.dumps(self.seal())
        path.write_text(padding + " " * (65536 - len(padding)), encoding="utf-8")
        self.assertEqual(build.load_candidate_seal(path), self.seal())
        path.write_text(padding + " " * (65537 - len(padding)), encoding="utf-8")
        self.refused(
            "invalid_seal",
            "Input exceeds its bounded file size: seal.json",
            build.load_candidate_seal,
            path,
        )

    def test_foreign_seal_fields_are_refused(self):
        extra = {**self.seal(), "extra": 1}
        missing = self.seal()
        del missing["files"]
        for value in (extra, missing, "[]"):
            self.refused_seal("invalid_seal", "Candidate seal fields are not exact", value)
        for changes in ({"schema": 2}, {"schema": True}, {"purpose": "activation"}):
            self.refused_seal(
                "invalid_seal",
                "Candidate seal does not name inactive compilation",
                self.seal(**changes),
            )

    def test_patch_reference_and_digest_are_bounded(self):
        for name in ("../a.patch", "a.diff", ".patch", 3):
            self.refused_seal(
                "unsafe_path",
                "Candidate patch must be an ordinary sibling basename",
                self.seal(patch_file=name),
            )
        self.refused_seal(
            "invalid_digest", "Candidate patch digest is invalid", self.seal(patch_sha256="x")
        )

    def test_file_inventory_is_bounded_and_nonempty(self):
        row = {"path": "hs274-a.hpp", "preimage_sha256": None, "candidate_sha256": GOOD}
        for files in ([], {}, [row] * 65):
            self.refused_seal(
                "invalid_seal",
                "Candidate seal needs a bounded nonempty file inventory",
                self.seal(files=files),
            )

    def test_each_row_is_exact_unique_and_scoped(self):
        row = {"path": "hs274-a.hpp", "preimage_sha256": None, "candidate_sha256": GOOD}
        cases = (
            ("invalid_seal", "Candidate file fields are not exact", [{**row, "x": 1}]),
            ("invalid_seal", "Candidate file fields are not exact", ["hs274-a.hpp"]),
            (
                "candidate_path",
                "Candidate file escapes diagnostic source scope",
                [{**row, "path": "../hs274-a.hpp"}],
            ),
            (
                "duplicate_candidate_path",
                "Candidate file inventory repeats a path",
                [row, dict(row)],
            ),
            (
                "invalid_digest",
                "Candidate preimage digest is invalid",
                [{**row, "preimage_sha256": "x"}],
            ),
            (
                "invalid_digest",
                "Candidate postimage digest is invalid",
                [{**row, "candidate_sha256": None}],
            ),
        )
        for code, message, files in cases:
            with self.subTest(message=message, files=files):
                self.refused_seal(code, message, self.seal(files=files))


if __name__ == "__main__":
    unittest.main()
