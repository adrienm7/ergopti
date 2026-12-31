# tools/build/remap-runtime/source/tests/remap_runtime_macho_constants_mutation_test.py
"""Behavioural boundaries of the bounded Mach-O signing-shape comparison.

Covers: Constants, Primitives, Signature, CommandShape.
"""

import struct
import unittest
from unittest.mock import patch
from remap_runtime_macho_mutation_support import (
    Base,
    Clock,
    FUTURE,
    SUBJECT,
    blob,
    code_directory,
    command,
    patched,
    segment,
    signed_entries,
    superblob,
)


class Constants(Base):
    def test_closed_limits_and_roster(self):
        self.assertEqual(SUBJECT.MAX_FILE, 134217728)
        self.assertEqual(SUBJECT.MAX_SIGNATURE, 2097152)
        self.assertEqual(SUBJECT.MAX_COMMANDS, 128)
        self.assertEqual(SUBJECT._CPUS, {16777223: "x86_64", 16777228: "arm64"})
        # <mach-o/loader.h> load commands admitted in a signed helper.
        self.assertEqual(
            sorted(SUBJECT._COMMANDS),
            [0x2, 0xB, 0xC, 0xE, 0x19, 0x1B, 0x1D, 0x26, 0x29, 0x2A, 0x32]
            + [0x80000018, 0x8000001C, 0x80000028, 0x80000033, 0x80000034],
        )
        self.assertEqual(SUBJECT._LINK_DATA, {0x26, 0x29, 0x80000033, 0x80000034})
        self.assertEqual(SUBJECT._PAGE_ALIGNMENTS, {12, 14})


class Primitives(Base):
    def test_require_and_tick(self):
        SUBJECT._require(True, "kept")
        self.refused("kept", lambda: SUBJECT._require(False, "kept"))
        with patch.object(SUBJECT.time, "monotonic", return_value=5.0):
            SUBJECT._tick(5.5)
            self.refused("deadline", lambda: SUBJECT._tick(5.0))

    def test_extent_edges(self):
        for good in ((0, 0, 0), (10, 0, 10), (0, 10, 10), (4, 6, 10)):
            SUBJECT._extent(*good)
        for bad in ((-1, 1, 10), (11, 0, 10), (0, -1, 10), (0, 11, 10), (4, 7, 10)):
            with self.subTest(bad=bad):
                self.refused("bounds", lambda: SUBJECT._extent(*bad))

    def test_zero_covers_every_chunk_and_only_its_range(self):
        size = 65536 * 2 + 3
        data = bytearray(size)
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            SUBJECT._zero(data, 0, size, 1.0)
        self.assertEqual(clock.reads, 3)
        aligned = Clock()
        with patch.object(SUBJECT.time, "monotonic", aligned):
            SUBJECT._zero(data, 0, 131072, 1.0)
            SUBJECT._equal(data, data, 0, 131072, 1.0)
        self.assertEqual(aligned.reads, 4)
        for index in (0, 65535, 65536, size - 1):
            dirty = bytearray(size)
            dirty[index] = 1
            with self.subTest(index=index):
                self.refused("shape", lambda: SUBJECT._zero(dirty, 0, size, FUTURE))
        outside = bytearray(b"\x01\0\0\x01")
        SUBJECT._zero(outside, 1, 3, FUTURE)
        self.refused("bounds", lambda: SUBJECT._zero(outside, 2, 5, FUTURE))

    def test_equal_covers_every_chunk_and_only_its_range(self):
        size = 65536 + 5
        left = bytes(size)
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            SUBJECT._equal(left, bytes(size), 0, size, 1.0)
        self.assertEqual(clock.reads, 2)
        for index in (0, 65535, 65536, size - 1):
            right = bytearray(size)
            right[index] = 1
            with self.subTest(index=index):
                self.refused("content", lambda: SUBJECT._equal(left, right, 0, size, FUTURE))
        SUBJECT._equal(b"a__b", b"c__d", 1, 3, FUTURE)


class Signature(Base):
    LIMIT = 8192

    def check(self, blob_bytes, *, is_signed=True, size=None, prefix=None, deadline=FUTURE):
        limit = self.LIMIT if prefix is None else prefix
        data = bytes(limit) + blob_bytes
        return SUBJECT._signature(
            data, limit, len(blob_bytes) if size is None else size, is_signed, deadline
        )

    def sealed(self, **kwargs):
        return superblob(signed_entries(self.LIMIT, **kwargs))

    def linker(self, **kwargs):
        kwargs.setdefault("flags", 2)
        return superblob([(0, code_directory(self.LIMIT, **kwargs))])

    def test_accepts_both_kinds(self):
        self.check(self.sealed())
        self.check(self.linker(), is_signed=False)

    def test_zero_slack_policy(self):
        tight = self.linker()
        self.check(tight + bytes(15), is_signed=False)
        self.refused("signature", lambda: self.check(tight + bytes(16), is_signed=False))
        self.check(self.sealed() + bytes(5000))
        self.refused("shape", lambda: self.check(self.sealed() + bytes(20) + b"\x01"))

    def test_container_bounds(self):
        self.refused("bounds", lambda: self.check(self.sealed(), size=11))
        data = self.sealed()
        with patch.object(SUBJECT, "MAX_SIGNATURE", len(data)):
            self.check(data)
        with patch.object(SUBJECT, "MAX_SIGNATURE", len(data) - 1):
            self.refused("bounds", lambda: self.check(data))
        self.refused("bounds", lambda: self.check(data, size=len(data) + 1))
        self.refused("signature", lambda: self.check(superblob([], magic=0xFADE0CC1)))
        # A twelve byte container is the smallest readable one: it has no directory.
        self.refused("signature", lambda: self.check(superblob([])))
        self.refused("bounds", lambda: self.check(superblob([], length=11)))
        self.refused("bounds", lambda: self.check(patched(data, 4, ">I", len(data) + 1)))
        self.refused("bounds", lambda: self.check(patched(data, 8, ">I", 33)))
        self.refused("bounds", lambda: self.check(superblob([], count=1)))

    def test_slot_count_limit_is_thirty_two(self):
        # 32 entries pass the count limit and then fail on the unknown slot.
        rows = [(99, blob(0xFADE0C01))] * 32
        self.refused("signature", lambda: self.check(superblob(rows)))
        rows.append(rows[0])
        self.refused("bounds", lambda: self.check(superblob(rows)))

    def test_slot_roster_and_duplicates(self):
        directory = code_directory(self.LIMIT)
        known = {5: 0xFADE7171, 7: 0xFADE7172}
        extra = [(slot, blob(magic)) for slot, magic in known.items()]
        alternates = [(slot, directory) for slot in range(0x1000, 0x1006)]
        self.check(superblob(signed_entries(self.LIMIT) + extra + alternates))
        for slot in (1, 3, 0x0FFF, 0x1006):
            with self.subTest(slot=slot):
                rows = signed_entries(self.LIMIT) + [(slot, directory)]
                self.refused("signature", lambda: self.check(superblob(rows)))
        rows = signed_entries(self.LIMIT)
        self.refused("signature", lambda: self.check(superblob(rows + [rows[1]])))

    def test_alternate_directory_is_validated_as_a_directory(self):
        for slot in (0x1000, 0x1005):
            rows = signed_entries(self.LIMIT) + [(slot, code_directory(self.LIMIT, version=1))]
            with self.subTest(slot=slot):
                self.refused("signature", lambda: self.check(superblob(rows)))

    def test_blob_magics_and_minimum_sizes(self):
        for slot, magic in (
            (2, 0xFADE0C01),
            (5, 0xFADE7171),
            (7, 0xFADE7172),
            (0x10000, 0xFADE0B01),
        ):
            base = [row for row in signed_entries(self.LIMIT) if row[0] != slot]
            self.check(superblob(base + [(slot, blob(magic, b"y"))]))
            with self.subTest(slot=slot):
                wrong = superblob(base + [(slot, blob(magic + 1, b"y"))])
                self.refused("signature", lambda: self.check(wrong))
                empty = superblob(base + [(slot, blob(magic, b""))])
                self.refused("signature", lambda: self.check(empty))

    def test_blob_placement(self):
        data = self.sealed()
        table = 12 + 3 * 8
        self.refused("bounds", lambda: self.check(patched(data, 16, ">I", table - 1)))
        self.refused("bounds", lambda: self.check(patched(data, 16, ">I", len(data) - 7)))
        second = struct.unpack_from(">I", data, 24)[0]
        self.refused("bounds", lambda: self.check(patched(data, second + 4, ">I", 7)))
        self.refused("bounds", lambda: self.check(patched(data, second + 4, ">I", len(data))))
        # Two slots sharing bytes overlap.
        self.refused("bounds", lambda: self.check(patched(data, 24, ">I", table)))

    def test_eight_byte_blob_is_readable(self):
        rows = [(0, code_directory(self.LIMIT)), (2, blob(0xFADE0C01)), (0x10000, blob(0, b""))]
        rows[2] = (0x10000, blob(0xFADE0B01, b""))
        self.refused("signature", lambda: self.check(superblob(rows)))

    def test_signed_requires_requirements_and_cms(self):
        rows = signed_entries(self.LIMIT)
        for missing in (2, 0x10000):
            with self.subTest(missing=missing):
                kept = [row for row in rows if row[0] != missing]
                self.refused("signature", lambda: self.check(superblob(kept)))
        self.refused("signature", lambda: self.check(superblob(rows[1:])))

    def test_linker_signature_is_the_directory_alone(self):
        rows = [(0, code_directory(self.LIMIT, flags=2)), (5, blob(0xFADE7171))]
        self.refused("signature", lambda: self.check(superblob(rows), is_signed=False))

    def test_adhoc_flag_must_match_the_kind(self):
        self.refused("signature", lambda: self.check(self.sealed(flags=2)))
        self.refused("signature", lambda: self.check(self.linker(flags=0), is_signed=False))
        self.check(self.sealed(flags=1))
        self.check(self.linker(flags=3), is_signed=False)

    def test_directory_version_range(self):
        self.check(self.sealed(version=0x20001))
        self.check(self.sealed(version=0x20600))
        for version in (0x20000, 0x20601):
            with self.subTest(version=version):
                self.refused("signature", lambda: self.check(self.sealed(version=version)))

    def test_directory_length_magic(self):
        self.refused("signature", lambda: self.check(self.sealed(magic=0xFADE0C03)))
        rows = signed_entries(self.LIMIT)
        rows[0] = (0, blob(0xFADE0C02, bytes(35)))  # 43 bytes: shorter than the header
        self.refused("signature", lambda: self.check(superblob(rows)))

    def test_header_only_directory_is_long_enough(self):
        header = code_directory(0, pages=0, name=b"", identifier=44, hashes=44)
        self.assertEqual(len(header), 44)
        with patch.object(self, "LIMIT", 0):
            rows = signed_entries(0)
            rows[0] = (0, header)
            data = superblob(rows)
            # 44 bytes passes the length guard and fails on the identifier range.
            self.refused("bounds", lambda: self.check(data))

    def test_code_limit_page_shift_and_page_count(self):
        data = self.sealed()
        directory = struct.unpack_from(">I", data, 16)[0]
        self.refused("signature", lambda: self.check(patched(data, directory + 32, ">I", 8191)))
        self.check(self.sealed(page_shift=16))
        self.refused("signature", lambda: self.check(self.sealed(page_shift=17)))
        self.refused("signature", lambda: self.check(self.sealed(pages=1)))
        self.refused("signature", lambda: self.check(self.sealed(pages=3)))

    def test_partial_page_rounds_up(self):
        with patch.object(self, "LIMIT", 8193):
            self.check(self.sealed(pages=3))
            self.refused("signature", lambda: self.check(self.sealed(pages=2)))

    def test_hash_kinds_and_platform(self):
        for hash_type, hash_size in ((1, 20), (2, 32), (3, 20), (4, 48)):
            self.check(self.sealed(hash_type=hash_type, hash_size=hash_size))
        for hash_type, hash_size in ((1, 32), (2, 20), (3, 32), (4, 32), (5, 48), (0, 20)):
            with self.subTest(kind=(hash_type, hash_size)):
                bad = self.sealed(hash_type=hash_type, hash_size=hash_size)
                self.refused("signature", lambda: self.check(bad))
        self.check(self.sealed(platform=14))
        self.refused("signature", lambda: self.check(self.sealed(platform=15)))

    def test_hash_and_identifier_layout(self):
        # Two special slots sit below the hash origin and above the identifier.
        self.check(self.sealed(special=2))
        data = self.sealed(special=2)
        directory = struct.unpack_from(">I", data, 16)[0]
        hashes = struct.unpack_from(">I", data, directory + 16)[0]
        length = struct.unpack_from(">I", data, directory + 4)[0]
        self.assertEqual(length, hashes + 2 * 32)
        self.refused("bounds", lambda: self.check(patched(data, directory + 16, ">I", hashes + 1)))
        start = hashes - 2 * 32
        for identifier in (43, start):
            with self.subTest(identifier=identifier):
                bad = patched(data, directory + 20, ">I", identifier)
                self.refused("bounds", lambda: self.check(bad))
        self.check(patched(data, directory + 20, ">I", start - 1))
        # Special slots must fit between the fixed header and the hash origin.
        short = patched(data, directory + 24, ">I", 3)
        self.refused("bounds", lambda: self.check(short))

    def test_identifier_must_be_terminated_before_the_hashes(self):
        self.check(self.sealed(name=b"id\0"))
        bad = self.sealed(name=b"abc")
        self.refused("signature", lambda: self.check(bad))

    def test_special_slots_may_start_at_the_header_edge(self):
        # hashes == special * size + 44 is the tightest admitted origin, and it
        # leaves no identifier room.
        data = self.sealed(special=1, name=b"", hashes=76)
        self.refused("bounds", lambda: self.check(data))

    def test_each_loop_observes_the_deadline(self):
        data = self.linker()
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            self.check(data + bytes(1), is_signed=False, deadline=1.0)
        # one slack chunk, then one entry in each of the three slot walks
        self.assertEqual(clock.reads, 4)
        for read in range(1, 5):
            with self.subTest(read=read), patch.object(SUBJECT.time, "monotonic", Clock(read)):
                self.refused(
                    "deadline", lambda: self.check(data + bytes(1), is_signed=False, deadline=1.0)
                )


class CommandShape(Base):
    def check(self, raw, *, data_size=4096, deadline=FUTURE):
        data = raw + bytes(data_size - len(raw))
        kind, size = struct.unpack_from("<II", raw)
        SUBJECT._command_shape(data, 0, kind, size, deadline)

    def test_fixed_sizes(self):
        fixed = {0x1B: 24, 0x1D: 16, 0x2: 24, 0xB: 80, 0x2A: 16, 0x80000028: 24}
        fixed.update({0x26: 16, 0x29: 16, 0x80000033: 16, 0x80000034: 16})
        for kind, size in fixed.items():
            with self.subTest(kind=kind):
                self.check(command(kind, bytes(size - 8)))
                self.refused("shape", lambda: self.check(command(kind, bytes(size))))

    def test_build_version_tools(self):
        def version(tools, rows):
            return command(0x32, struct.pack("<4I", 1, 0, 0, tools) + bytes(rows * 8))

        self.check(version(0, 0))
        self.check(version(2, 2))
        self.check(version(128, 128))
        self.refused("bounds", lambda: self.check(version(129, 129)))
        self.refused("bounds", lambda: self.check(version(2, 1)))
        self.refused("bounds", lambda: self.check(command(0x32, bytes(8))))

    def test_string_commands(self):
        for kind, minimum in ((0xC, 24), (0x80000018, 24), (0xE, 12), (0x8000001C, 12)):

            def raw(offset, size=minimum + 8, tail=b"a\0", kind=kind):
                body = bytearray(size - 8)
                struct.pack_into("<I", body, 0, offset)
                body[-len(tail) :] = tail
                body[0:4] = struct.pack("<I", offset)
                return command(kind, bytes(body))

            with self.subTest(kind=kind):
                self.check(raw(minimum))
                self.check(raw(minimum + 7))
                self.refused("bounds", lambda: self.check(raw(minimum - 1)))
                self.refused("bounds", lambda: self.check(raw(minimum + 8)))
                full = bytearray(command(kind, b"a" * minimum))
                struct.pack_into("<I", full, 8, minimum)
                self.refused("shape", lambda: self.check(bytes(full)))

    def test_string_command_below_minimum(self):
        for kind, size in ((0xC, 16), (0xE, 8)):
            raw = struct.pack("<II", kind, size) + bytes(size - 8)
            with self.subTest(kind=kind):
                self.refused("bounds", lambda: self.check(raw))

    def test_segment_sections(self):
        def make(sections, count=None):
            return segment(b"__DATA", 0, 0, 0, 0, sections=sections, count=count)

        self.check(make([]))
        self.check(make([(16, 100, 30, 0)]))
        self.check(make([(0, 0, 0, 0)] * 128), data_size=16384)
        self.refused("bounds", lambda: self.check(make([(0, 0, 0, 0)] * 129), data_size=16384))
        self.refused("bounds", lambda: self.check(make([(0, 0, 0, 0)], count=2)))
        self.refused("bounds", lambda: self.check(command(0x19, bytes(56))))
        self.refused("bounds", lambda: self.check(make([(16, 100, 31, 0)])))
        self.refused("bounds", lambda: self.check(make([(16, 4081, 0, 0)])))
        self.check(make([(16, 4080, 0, 0)]))

    def test_zero_fill_sections_have_no_file_extent(self):
        for kind in (1, 0xC, 0x12):
            with self.subTest(kind=kind):
                self.check(segment(b"__DATA", 0, 0, 0, 0, sections=[(9999, 9999, 0, kind | 0x100)]))
        for kind in (0, 2, 0xB, 0x11, 0x13):
            raw = segment(b"__DATA", 0, 0, 0, 0, sections=[(9999, 9999, 0, kind)])
            with self.subTest(kind=kind):
                self.refused("bounds", lambda: self.check(raw))

    def test_every_section_is_visited(self):
        raw = segment(b"__DATA", 0, 0, 0, 0, sections=[(0, 0, 0, 0), (0, 0, 31, 0)])
        self.refused("bounds", lambda: self.check(raw))
        clock = Clock()
        raw = segment(b"__DATA", 0, 0, 0, 0, sections=[(0, 0, 0, 0)] * 3)
        with patch.object(SUBJECT.time, "monotonic", clock):
            self.check(raw, deadline=1.0)
        self.assertEqual(clock.reads, 3)


if __name__ == "__main__":
    unittest.main()
