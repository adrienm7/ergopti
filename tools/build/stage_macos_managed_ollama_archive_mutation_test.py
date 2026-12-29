"""What the catalogue owner reads in an archive, without ever extracting it."""

import io
import os
import tarfile
import unittest
from types import SimpleNamespace
from unittest import mock

from stage_macos_managed_ollama_catalogue_mutation_support import (
    CAPABILITY,
    CATALOGUE,
    Case,
    binary_for,
    directory,
    entry,
    sha,
    write_archive,
)

PATH = "An archive/source path was refused"
DUPLICATE = "A duplicate native archive member was refused"
EXTERNAL = "An external archive link was refused"
LINK = "An archive link was refused"
MARKER = "The native HTTP capability marker is missing"
MISSING = "The native CLI is missing"
UP = os.pardir
PLATFORM = "The actual CLI platform/architecture differs"


def symlink(name, target, mode=0o777):
    return entry(name, kind=tarfile.SYMTYPE, mode=mode, link=target)


def hardlink(name, target):
    return entry(name, kind=tarfile.LNKTYPE, link=target)


class Snapshot(Case):
    def snapshot(self, entries, **keywords):
        path = self.tmp / "archive.tgz"
        write_archive(path, entries)
        return CATALOGUE.archive_snapshot(path, **keywords)

    def test_files_directories_and_links_are_recorded_exactly(self):
        records, binary = self.snapshot(
            [
                directory("./"),
                directory("./lib", 0o750),
                entry("./././lib/a", b"data", 0o640),
                entry("empty", b""),
                symlink("lib/s", "a"),
                hardlink("lib/h", "lib/a"),
            ]
        )
        self.assertIsNone(binary)
        self.assertEqual(
            records,
            {
                "lib": {"kind": "directory", "mode": 0o750},
                "lib/a": {"kind": "file", "mode": 0o640, "bytes": 4, "sha256": sha(b"data")},
                "empty": {"kind": "file", "mode": 0o644, "bytes": 0, "sha256": sha(b"")},
                "lib/s": {"kind": "symlink", "mode": 0o777, "target": "a", "resolved": "lib/a"},
                "lib/h": {
                    "kind": "hardlink",
                    "mode": 0o644,
                    "target": "lib/a",
                    "resolved": "lib/a",
                },
            },
        )

    def test_only_the_named_binary_is_returned_whole(self):
        long = bytes(range(251)) * 9000
        records, binary = self.snapshot(
            [entry("other", b"other"), entry("ollama", long, 0o755)], binary_path="ollama"
        )
        self.assertEqual(binary, long)
        self.assertEqual(records["ollama"]["sha256"], sha(long))
        self.assertEqual(records["ollama"]["bytes"], len(long))

    def test_the_archive_root_entry_under_an_empty_name_is_skipped(self):
        records, _ = self.snapshot([directory(""), entry("a")])
        self.assertEqual(list(records), ["a"])

    def test_a_long_folder_name_keeps_no_trailing_separator(self):
        # The reader strips only one separator of a long GNU name.
        name = "folder" * 20
        path = self.tmp / "long.tgz"
        with tarfile.open(path, "w:gz", format=tarfile.GNU_FORMAT) as stream:
            stream.addfile(directory(name + "//")[0])
        self.assertEqual(list(CATALOGUE.archive_snapshot(path)[0]), [name])

    def test_two_members_of_one_name_are_refused(self):
        for first, second in (("a", "a"), ("a", "./a"), ("Lib", "lib"), ("a", "A")):
            with self.subTest(first=first, second=second):
                self.refused(DUPLICATE, self.snapshot, [entry(first), entry(second)])

    def test_member_names_cannot_escape(self):
        for name in ("../a", "a/../b", "/a", "a\\b", "a\nb", ".//a"):
            with self.subTest(name=name):
                self.refused(PATH, self.snapshot, [entry(name)])

    def test_only_a_directory_name_may_carry_a_separator_or_be_the_root(self):
        self.refused(PATH, self.snapshot, [entry("file/", b"x")])
        records, _ = self.snapshot([entry(".", b"x")])
        self.assertEqual(list(records), ["."])

    def test_a_link_stays_inside_the_archive(self):
        records, _ = self.snapshot(
            [
                symlink("d/e/up", f"{UP}/{UP}/top"),
                symlink("d/e/dot", "./x/./y"),
                symlink("d/e/back", "x/../y"),
                symlink("space", "a b"),
                hardlink("d/e/h", "x/../y"),
            ]
        )
        self.assertEqual(
            {name: record["resolved"] for name, record in records.items()},
            {
                "d/e/up": "top",
                "d/e/dot": "d/e/x/y",
                "d/e/back": "d/e/y",
                "space": "a b",
                "d/e/h": "y",
            },
        )
        for member in (
            symlink("a", "/etc/passwd"),
            symlink("a", "../b"),
            symlink("d/a", f"{UP}/{UP}/b"),
            symlink("a", f"x/{UP}/{UP}/b"),
            hardlink("d/a", "../b"),
        ):
            with self.subTest(name=member[0].name, target=member[0].linkname):
                self.refused(EXTERNAL, self.snapshot, [member])
        self.refused(PATH, self.snapshot, [symlink("a", ".")])
        for target in ("a\\b", "a\x1fb", "a\nb"):
            with self.subTest(target=target):
                self.refused(LINK, self.snapshot, [symlink("a", target)])

    def test_devices_and_pipes_are_refused(self):
        for kind in (tarfile.FIFOTYPE, tarfile.CHRTYPE, tarfile.BLKTYPE):
            with self.subTest(kind=kind):
                self.refused(
                    "A special native archive member was refused",
                    self.snapshot,
                    [entry("x", kind=kind)],
                )

    def test_an_uncompressed_archive_is_refused(self):
        path = self.tmp / "plain.tgz"
        with tarfile.open(path, "w") as stream:
            stream.addfile(tarfile.TarInfo("a"))
        with self.assertRaises(tarfile.ReadError):
            CATALOGUE.archive_snapshot(path)

    def test_a_linked_archive_is_refused_before_it_is_opened(self):
        path = self.tmp / "real.tgz"
        write_archive(path, [entry("a")])
        link = self.tmp / "link.tgz"
        link.symlink_to(path)
        self.refused("An ordinary input file is required", CATALOGUE.archive_snapshot, link)

    def modeled(self, member):
        """Reads one member a real archive cannot hold, through a modeled reader."""
        stream = mock.MagicMock()
        stream.__enter__.return_value = stream
        stream.__iter__.return_value = iter([member])
        stream.extractfile.return_value = io.BytesIO(b"")
        port = SimpleNamespace(open=lambda *_: stream)
        write_archive(self.tmp / "any.tgz", [])
        with mock.patch.object(CATALOGUE, "tarfile", port):
            return CATALOGUE.archive_snapshot(self.tmp / "any.tgz")

    def test_a_member_is_bounded_to_two_gibibytes(self):
        member = tarfile.TarInfo("big")
        for size in (0, 2 * 1024**3):
            member.size = size
            self.assertEqual(self.modeled(member)[0]["big"]["bytes"], size)
        for size in (2 * 1024**3 + 1, -1):
            member.size = size
            with self.subTest(size=size):
                self.refused("A native archive member size was refused", self.modeled, member)

    def test_a_link_without_text_is_refused(self):
        member = tarfile.TarInfo("a")
        member.type = tarfile.SYMTYPE
        member.linkname = None
        self.refused(LINK, self.modeled, member)


class Resolution(Case):
    RECORDS = {
        "file": {"kind": "file", "sha256": "h"},
        "folder": {"kind": "directory"},
        "soft": {"kind": "symlink", "resolved": "hard"},
        "hard": {"kind": "hardlink", "resolved": "file"},
        "loop": {"kind": "symlink", "resolved": "back"},
        "back": {"kind": "hardlink", "resolved": "loop"},
        "lost": {"kind": "symlink", "resolved": "nowhere"},
    }

    def test_a_chain_of_links_reaches_its_target(self):
        self.assertIs(CATALOGUE.resolved_record(self.RECORDS, "soft"), self.RECORDS["file"])
        self.assertIs(CATALOGUE.resolved_record(self.RECORDS, "folder"), self.RECORDS["folder"])
        self.assertEqual(CATALOGUE.file_hash(self.RECORDS, "soft"), "h")

    def test_cycles_missing_targets_and_visited_names_are_refused(self):
        reason = "A missing or cyclic runtime link was refused"
        for name in ("loop", "back", "lost", "nowhere"):
            with self.subTest(name=name):
                self.refused(reason, CATALOGUE.resolved_record, self.RECORDS, name)
        self.refused(reason, CATALOGUE.resolved_record, self.RECORDS, "soft", {"file"})

    def test_a_folder_has_no_file_hash(self):
        self.refused(
            "A runtime library does not resolve to file bytes",
            CATALOGUE.file_hash,
            self.RECORDS,
            "folder",
        )


class MachO(Case):
    def test_both_architectures_and_byte_orders_are_admitted(self):
        for host in ("arm64", "amd64"):
            CATALOGUE.macho(binary_for(host), host, CAPABILITY)
        cpu = bytes.fromhex("0100000c")
        big = b"\xfe\xed\xfa\xcf" + cpu + bytes(4) + bytes.fromhex("00000002") + bytes(16)
        CATALOGUE.macho(big + CAPABILITY.encode(), "arm64", CAPABILITY)

    def test_a_header_needs_thirty_two_bytes(self):
        header = binary_for("arm64")[:32]
        short = header[:20] + b"CAP" + header[23:]
        CATALOGUE.macho(short, "arm64", "CAP")
        for value in (short[:31], b"", bytearray(binary_for("arm64")), None):
            with self.subTest(value=value):
                self.refused(MISSING, CATALOGUE.macho, value, "arm64", "CAP")

    def test_other_formats_platforms_and_kinds_are_refused(self):
        for magic in (b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\x7fELF"):
            with self.subTest(magic=magic):
                self.refused(
                    "The native CLI is not a thin 64-bit Mach-O",
                    CATALOGUE.macho,
                    binary_for("arm64", magic=magic),
                    "arm64",
                    CAPABILITY,
                )
        self.refused(PLATFORM, CATALOGUE.macho, binary_for("amd64"), "arm64", CAPABILITY)
        self.refused(PLATFORM, CATALOGUE.macho, binary_for("arm64"), "amd64", CAPABILITY)
        for kind in (1, 3, 6):
            with self.subTest(kind=kind):
                value = binary_for("arm64", file_type=kind)
                self.refused(PLATFORM, CATALOGUE.macho, value, "arm64", CAPABILITY)

    def test_the_capability_marker_is_required(self):
        value = binary_for("arm64")
        self.refused(MARKER, CATALOGUE.macho, value, "arm64", CAPABILITY + "9")


if __name__ == "__main__":
    unittest.main()
