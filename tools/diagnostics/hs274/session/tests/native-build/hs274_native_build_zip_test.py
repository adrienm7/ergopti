# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_zip_test.py
"""The pinned tool ZIP is validated whole before any member reaches the disk."""

import io
from pathlib import Path
import stat
import tempfile
import os
import unittest
from unittest.mock import patch
import warnings
import zipfile
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

BINARY = "xcodegen/bin/xcodegen"


def archive(members, *, edit=None, compression=zipfile.ZIP_STORED):
    """Build a ZIP from (name, payload, unix_mode) rows."""
    buffer = io.BytesIO()
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with zipfile.ZipFile(buffer, "w", compression) as handle:
            for name, payload, mode in members:
                info = zipfile.ZipInfo(name)
                info.compress_type = compression
                info.external_attr = mode << 16
                handle.writestr(info, payload)
            if edit:
                edit(handle)
    return buffer.getvalue()


def ordinary(*extra):
    return [
        ("xcodegen/", b"", stat.S_IFDIR | 0o755),
        (BINARY, b"binary", stat.S_IFREG | 0o755),
        *extra,
    ]


class Members(unittest.TestCase):
    def refused(self, code, message, data):
        with self.assertRaises(build.NativeBuildError) as caught:
            build._xcodegen_members(data)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))

    def test_ordinary_members_are_returned_with_their_bytes(self):
        data = archive(ordinary(("xcodegen/share/a.txt", b"", 0)))
        self.assertEqual(
            build._xcodegen_members(data),
            [
                ("xcodegen", True, b""),
                (BINARY, False, b"binary"),
                ("xcodegen/share/a.txt", False, b""),
            ],
        )

    def test_only_bytes_within_the_structural_bound_are_opened(self):
        self.refused("xcodegen_archive", "Tool archive is not ordinary bytes", bytearray())
        self.refused(
            "xcodegen_limit",
            "Tool ZIP exceeds its structural bound",
            b"x" * (8 * 1024 * 1024 + 1),
        )
        self.refused(
            "xcodegen_archive",
            "Tool ZIP is malformed or failed CRC validation",
            b"x" * (8 * 1024 * 1024),
        )

    def test_member_count_is_bounded(self):
        message = "Tool ZIP member count exceeds its bound"
        self.refused("xcodegen_limit", message, archive([]))
        extra = [("xcodegen/f%d" % i, b"", 0) for i in range(126)]
        self.assertEqual(len(build._xcodegen_members(archive(ordinary(*extra)))), 128)
        extra.append(("xcodegen/one-more", b"", 0))
        self.refused("xcodegen_limit", message, archive(ordinary(*extra)))

    def test_expansion_is_bounded_per_member_and_in_total(self):
        message = "Tool ZIP expansion exceeds its bound"
        mebibyte = 1024 * 1024
        deflated = zipfile.ZIP_DEFLATED
        big = b"0" * (16 * mebibyte)
        fits = ordinary(("xcodegen/a", big, 0), ("xcodegen/b", big[:-6], 0))
        self.assertEqual(len(build._xcodegen_members(archive(fits, compression=deflated))), 4)
        total = ordinary(("xcodegen/a", big, 0), ("xcodegen/b", big[:-5], 0))
        self.refused("xcodegen_limit", message, archive(total, compression=deflated))
        one = ordinary(("xcodegen/a", big + b"0", 0))
        self.refused("xcodegen_limit", message, archive(one, compression=deflated))

    def test_member_paths_stay_canonical_under_the_root(self):
        message = "Tool ZIP member path is not canonical within its root"
        longest = "xcodegen/" + "a" * 503
        self.assertEqual(len(build._xcodegen_members(archive(ordinary((longest, b"", 0))))), 3)
        deepest = "xcodegen/" + "/".join("a" * 15)
        self.assertEqual(len(build._xcodegen_members(archive(ordinary((deepest, b"", 0))))), 3)
        for name in (
            longest + "a",
            deepest + "/a",
            "other/file",
            "/xcodegen/file",
            "xcodegen/../file",
            "xcodegen/./file",
            "xcodegen//file",
            "xcodegen/a b",
            "xcodegen/nul\0suffix",
        ):
            with self.subTest(name=name):
                data = archive(ordinary((name, b"", 0)))
                if "\0" in name:
                    # The writer truncates at NUL, so put it back into both headers.
                    data = archive(ordinary(("xcodegen/nulXsuffix", b"", 0))).replace(
                        b"nulXsuffix", b"nul\0suffix"
                    )
                self.refused("xcodegen_member", message, data)

    def test_links_special_and_encrypted_members_are_refused(self):
        message = "Tool ZIP member is encrypted or not ordinary"
        for name, payload, mode in (
            ("xcodegen/link", b"x", stat.S_IFLNK),
            ("xcodegen/fifo", b"", stat.S_IFIFO),
            ("xcodegen/dir", b"", stat.S_IFDIR),
            ("xcodegen/file/", b"", stat.S_IFREG),
            ("xcodegen/full/", b"x", stat.S_IFDIR),
        ):
            with self.subTest(name=name):
                self.refused("xcodegen_member", message, archive(ordinary((name, payload, mode))))

        def encrypt(handle):
            handle.filelist[-1].flag_bits |= 1

        self.refused("xcodegen_member", message, archive(ordinary(), edit=encrypt))

    def test_repeated_and_shadowing_members_are_refused(self):
        self.refused(
            "xcodegen_member",
            "Tool ZIP repeats a member path",
            archive(ordinary((BINARY, b"again", 0))),
        )
        self.refused(
            "xcodegen_member",
            "Tool ZIP file shadows a parent directory",
            archive(ordinary(("xcodegen/bin", b"file", 0))),
        )

    def test_the_expected_binary_must_be_a_nonempty_file(self):
        message = "Tool ZIP lacks its nonempty expected binary"
        for members in (
            [("xcodegen/other", b"x", 0)],
            [(BINARY, b"", 0)],
            [(BINARY + "/", b"", stat.S_IFDIR)],
        ):
            with self.subTest(members=members):
                self.refused("xcodegen_binary", message, archive(members))
        self.assertEqual(
            build._xcodegen_members(archive([(BINARY, b"x", 0)])), [(BINARY, False, b"x")]
        )

    def test_corrupt_payload_fails_its_crc(self):
        data = archive(ordinary()).replace(b"binary", b"binarx")
        self.refused("xcodegen_archive", "Tool ZIP is malformed or failed CRC validation", data)

    def test_incomplete_member_is_refused(self):
        with patch.object(zipfile.ZipFile, "read", return_value=b"bin"):
            self.refused("xcodegen_archive", "Tool ZIP member is incomplete", archive(ordinary()))


class Extraction(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.root.chmod(0o700)

    def test_writes_private_directories_and_one_executable(self):
        data = archive(
            ordinary(
                ("xcodegen/share/deep/er/a.txt", b"text", 0),
                ("xcodegen/empty/", b"", stat.S_IFDIR),
            )
        )
        binary = build.extract_xcodegen_zip(data, str(self.root / "package"))
        package = self.root / "package"
        self.assertEqual(binary, package / BINARY)
        self.assertEqual(binary.read_bytes(), b"binary")
        self.assertEqual(stat.S_IMODE(binary.stat().st_mode), 0o700)
        text = package / "xcodegen/share/deep/er/a.txt"
        self.assertEqual(text.read_bytes(), b"text")
        self.assertEqual(stat.S_IMODE(text.stat().st_mode), 0o600)
        for name in ("", "xcodegen", "xcodegen/share/deep", "xcodegen/empty"):
            self.assertEqual(stat.S_IMODE((package / name).stat().st_mode), 0o700, name)

    def test_existing_or_redirected_destination_is_refused(self):
        existing = self.root / "existing"
        existing.mkdir()
        dangling = self.root / "dangling"
        dangling.symlink_to(self.root / "nowhere")
        for destination in (existing, dangling):
            with self.assertRaises(build.NativeBuildError) as caught:
                build.extract_xcodegen_zip(archive(ordinary()), destination)
            self.assertEqual(
                (caught.exception.code, str(caught.exception)),
                ("unsafe_path", "Tool extraction destination already exists or redirects"),
            )
        self.assertFalse((self.root / "nowhere").exists())

    def test_invalid_archive_leaves_no_output(self):
        with self.assertRaises(build.NativeBuildError):
            build.extract_xcodegen_zip(b"junk", self.root / "package")
        self.assertEqual(list(self.root.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
