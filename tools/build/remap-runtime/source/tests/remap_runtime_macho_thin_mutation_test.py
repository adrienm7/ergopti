# tools/build/remap-runtime/source/tests/remap_runtime_macho_thin_mutation_test.py
"""Behavioural boundaries of the bounded Mach-O signing-shape comparison.

Covers: Thin, Images, SignatureEdges, CommandEdges, ThinEdges, FatEdges.
"""

import struct
import unittest
from unittest.mock import patch
from remap_runtime_macho_mutation_support import (
    ARM64,
    Base,
    Clock,
    FUTURE,
    LINK_AT,
    SUBJECT,
    X86_64,
    bare,
    blob,
    build,
    code_directory,
    command,
    command_position,
    fat,
    fat_header_alignment,
    patched,
    segment,
    signature_command,
    signed,
    signed_entries,
    superblob,
    unsigned,
)


class Thin(Base):
    def parse(self, data, alignment=None, deadline=FUTURE):
        return SUBJECT._thin(memoryview(data), alignment, deadline)

    def test_returns_the_exact_shape(self):
        data = signed()
        parsed = self.parse(data, 14)
        link = command_position(data, 0x19, 1)
        sealed = command_position(data, 0x1D)
        offset, length = struct.unpack_from("<II", data, sealed + 8)
        self.assertEqual((parsed.cpu, parsed.subtype, parsed.alignment), (ARM64, 0, 14))
        self.assertEqual(parsed.commands_end, sealed + 16)
        self.assertEqual(parsed.commands, ((0x19, 32, 72), (0x19, link, 72), (0x1D, sealed, 16)))
        self.assertEqual(parsed.link_command, link)
        self.assertEqual(parsed.link_size, len(data) - LINK_AT)
        self.assertEqual(parsed.link_vm, 0x4000)
        self.assertEqual(parsed.signature, (sealed, offset, length))
        self.assertEqual(parsed.payload_end, offset)
        self.assertEqual(bytes(parsed.data), data)
        plain = self.parse(unsigned())
        self.assertEqual((plain.signature, plain.payload_end), (None, LINK_AT + 64))

    def test_header_refusals(self):
        self.refused("shape", lambda: self.parse(b"\xcf\xfa\xed\xfe" + bytes(27)))
        self.refused("shape", lambda: self.parse(build(magic=b"\xce\xfa\xed\xfe")))
        self.refused("shape", lambda: self.parse(build(cpu=7)))
        self.refused("shape", lambda: self.parse(build(filetype=6)))
        self.parse(build(cpu=X86_64))
        self.refused("bounds", lambda: self.parse(patched(unsigned(), 16, "<I", 0)))
        self.refused("bounds", lambda: self.parse(patched(unsigned(), 16, "<I", 129)))
        data = unsigned()
        with patch.object(SUBJECT, "MAX_FILE", struct.unpack_from("<I", data, 20)[0]):
            self.parse(data)
        with patch.object(SUBJECT, "MAX_FILE", struct.unpack_from("<I", data, 20)[0] - 1):
            self.refused("bounds", lambda: self.parse(data))
        self.refused("bounds", lambda: self.parse(patched(data, 20, "<I", len(data))))
        # A bare header reaches the command walk; 32 bytes is long enough.
        bare = b"\xcf\xfa\xed\xfe" + struct.pack("<7I", ARM64, 0, 2, 1, 0, 0, 0)
        self.refused("bounds", lambda: self.parse(bare))

    def test_command_count_limit_is_inclusive(self):
        uuid = command(0x1B, bytes(16))
        self.parse(build(extra=[uuid] * 126))
        self.refused("bounds", lambda: self.parse(build(extra=[uuid] * 127)))

    def test_command_walk_refusals(self):
        data = unsigned(extra=[command(0x1B, bytes(16))])
        at = command_position(data, 0x1B)
        self.refused("bounds", lambda: self.parse(patched(data, at + 4, "<I", 28)))
        self.refused("bounds", lambda: self.parse(patched(data, at + 4, "<I", 0)))
        self.refused("bounds", lambda: self.parse(patched(data, at + 4, "<I", 4096)))
        self.refused("shape", lambda: self.parse(patched(data, at, "<I", 0x5)))
        # An eight byte command is the smallest one; it reaches the shape check.
        eight = unsigned(extra=[struct.pack("<II", 0x1B, 8)])
        self.refused("shape", lambda: self.parse(eight))
        # Declared command bytes beyond the walked commands are refused.
        total = struct.unpack_from("<I", data, 20)[0]
        self.refused("shape", lambda: self.parse(patched(data, 20, "<I", total + 8)))

    def test_segment_extents(self):
        def extra(vm, vm_size, offset, size):
            return unsigned(extra=[segment(b"__DATA", vm, vm_size, offset, size)])

        self.parse(extra(0, 0, 0, 0))
        self.parse(extra((1 << 64) - 17, 16, 0, 0))
        self.refused("bounds", lambda: self.parse(extra((1 << 64) - 16, 16, 0, 0)))
        self.refused("bounds", lambda: self.parse(extra(0, 7, LINK_AT - 8, 8)))
        self.refused("bounds", lambda: self.parse(extra(0, 8, 1 << 20, 8)))
        # Overlap with __TEXT is refused; an empty segment may sit anywhere.
        self.refused("shape", lambda: self.parse(extra(0, 16, LINK_AT - 1, 1)))
        self.parse(extra(0, 0, 10, 0))

    def test_adjacent_segments_are_not_overlapping(self):
        data = unsigned()
        at = command_position(data, 0x19)
        split = unsigned(extra=[segment(b"__DATA", 0, 0x800, 0x800, 0x800)])
        split = patched(split, at + 48, "<Q", 0x800)
        self.parse(split)
        self.refused("shape", lambda: self.parse(patched(split, at + 48, "<Q", 0x801)))

    def test_linkedit_rules(self):
        self.refused("shape", lambda: self.parse(unsigned(link_prot=(5, 1))))
        self.refused("shape", lambda: self.parse(unsigned(link_prot=(1, 5))))
        self.parse(unsigned(link_prot=(3, 3)))
        data = unsigned()
        at = command_position(data, 0x19, 1)
        self.refused(
            "shape", lambda: self.parse(patched(data, at + 48, "<Q", len(data) - LINK_AT - 1))
        )
        renamed = bytearray(data)
        renamed[at + 8 : at + 18] = b"__OTHEREDI"
        self.refused("shape", lambda: self.parse(bytes(renamed)))
        second = segment(b"__LINKEDIT", 0, 0, 0, 0, 1, 1)
        self.refused("shape", lambda: self.parse(unsigned(extra=[second])))
        sectioned = segment(b"__LINKEDIT", 0, 64, LINK_AT, 64, 1, 1, sections=[(0, 0, 0, 0)])
        with_sections = bytearray(unsigned(extra=[sectioned]))
        own = command_position(bytes(with_sections), 0x19, 2)
        with_sections[own + 8 : own + 18] = b"__ORIGINAL"
        self.refused("shape", lambda: self.parse(bytes(with_sections)))

    def test_linkedit_may_not_start_inside_the_commands(self):
        data = bytearray(unsigned(extra=[command(0x1B, bytes(16))]))
        text = command_position(bytes(data), 0x19)
        link = command_position(bytes(data), 0x19, 1)
        struct.pack_into("<Q", data, text + 48, 0)  # drop the __TEXT file extent
        end = 32 + struct.unpack_from("<I", data, 20)[0]
        for start, accepted in ((end, True), (end - 1, False)):
            struct.pack_into("<QQ", data, link + 40, start, len(data) - start)
            with self.subTest(start=start):
                if accepted:
                    self.parse(bytes(data))
                else:
                    self.refused("shape", lambda: self.parse(bytes(data)))

    def test_signature_command_rules(self):
        data = signed()
        at = command_position(data, 0x1D)
        offset, length = struct.unpack_from("<II", data, at + 8)
        self.refused("shape", lambda: self.parse(patched(data, at + 12, "<I", length - 1)))
        self.refused("bounds", lambda: self.parse(patched(data, at + 8, "<II", len(data), 0)))
        with patch.object(SUBJECT, "MAX_SIGNATURE", length):
            self.parse(data)
        with patch.object(SUBJECT, "MAX_SIGNATURE", length - 1):
            self.refused("bounds", lambda: self.parse(data))
        self.refused("bounds", lambda: self.parse(patched(data, at + 8, "<II", offset, length + 1)))
        # The signature command must be the last one.
        reordered = bytearray(data)
        link = command_position(data, 0x19, 1)
        reordered[link : link + 88] = data[at : at + 16] + data[link : link + 72]
        self.refused("shape", lambda: self.parse(bytes(reordered)))

    def test_signature_offset_edges(self):
        data = signed()
        at = command_position(data, 0x1D)
        end = at + 16
        inside = patched(data, at + 8, "<II", end - 1, len(data) - end + 1)
        self.refused("shape", lambda: self.parse(inside))
        # A signature before __LINKEDIT leaves no payload inside it.
        early = patched(data, at + 8, "<II", end, len(data) - end)
        self.refused("shape", lambda: self.parse(early))
        boundary = patched(data, at + 8, "<II", LINK_AT, len(data) - LINK_AT)
        self.assertEqual(self.parse(boundary).payload_end, LINK_AT)

    def test_exactly_one_signature(self):
        data = signed(extra=[signature_command(0, 0)])
        self.refused("shape", lambda: self.parse(data))

    def test_linkedit_is_required(self):
        data = bytearray(unsigned())
        at = command_position(bytes(data), 0x19, 1)
        data[at + 8 : at + 24] = b"__DATA".ljust(16, b"\0")
        self.refused("shape", lambda: self.parse(bytes(data)))

    def test_each_loop_observes_the_deadline(self):
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            self.parse(unsigned(), deadline=1.0)
        # entry, two commands, two file segments
        self.assertEqual(clock.reads, 5)
        for read in range(1, 6):
            with self.subTest(read=read), patch.object(SUBJECT.time, "monotonic", Clock(read)):
                self.refused("deadline", lambda: self.parse(unsigned(), deadline=1.0))


class Images(Base):
    def parse(self, image, deadline=FUTURE):
        return SUBJECT._images(image, deadline)

    def pair(self, **kwargs):
        return fat([unsigned(cpu=X86_64, subtype=3), unsigned()], **kwargs)

    def test_thin_and_universal(self):
        thin = self.parse(unsigned())
        self.assertEqual([(row.cpu, row.alignment) for row in thin], [(ARM64, None)])
        both = self.parse(self.pair())
        self.assertEqual(
            [(row.cpu, row.subtype, row.alignment) for row in both],
            [(X86_64, 3, 14), (ARM64, 0, 14)],
        )

    def test_input_kind_and_size(self):
        self.refused("shape", lambda: self.parse(bytearray(unsigned())))
        self.refused("shape", lambda: self.parse(b"abc"))
        self.refused("shape", lambda: self.parse(b"abcd"))
        self.refused("shape", lambda: self.parse(b"\xca\xfe\xba\xbe\0\0\0"))
        self.refused("bounds", lambda: self.parse(b"\xca\xfe\xba\xbe\0\0\0\0"))
        self.refused("shape", lambda: self.parse(self.pair(magic=b"\xca\xfe\xba\xbf")))
        data = unsigned()
        with patch.object(SUBJECT, "MAX_FILE", len(data)):
            self.parse(data)
        with patch.object(SUBJECT, "MAX_FILE", len(data) - 1):
            self.refused("shape", lambda: self.parse(data))

    def test_fat_table(self):
        three = fat([unsigned(cpu=X86_64), unsigned(), unsigned()])
        self.refused("bounds", lambda: self.parse(three))
        self.refused("bounds", lambda: self.parse(b"\xca\xfe\xba\xbe\0\0\0\x02" + bytes(39)))
        self.refused("shape", lambda: self.parse(fat([unsigned(), unsigned()])))
        self.refused("shape", lambda: self.parse(fat([unsigned()], cpus=[(7, 0)])))
        self.refused("shape", lambda: self.parse(fat([unsigned()], cpus=[(ARM64, 2)])))
        self.refused("shape", lambda: self.parse(fat([unsigned()], cpus=[(X86_64, 0)])))

    def test_alignment_and_offsets(self):
        self.parse(fat([unsigned()], alignments=[5]))
        self.refused("bounds", lambda: self.parse(fat_header_alignment(25)))
        # 2**24 is admitted as an alignment and then fails on the missing bytes.
        self.refused("shape", lambda: self.parse(fat_header_alignment(24)))
        data = fat([unsigned()], alignments=[14])
        self.refused("shape", lambda: self.parse(patched(data, 16, ">I", 0x4001)))
        self.refused("bounds", lambda: self.parse(patched(data, 20, ">I", len(unsigned()) + 1)))
        self.refused("shape", lambda: self.parse(self.pair(trailing=b"\0")))
        self.refused("shape", lambda: self.parse(self.pair(gap=b"\x01")))
        self.parse(self.pair())

    def test_offset_rounds_the_previous_end_up(self):
        # A table ending exactly on the unit is not pushed to the next unit.
        image = unsigned()
        data = fat([image], alignments=[2])
        self.assertEqual(struct.unpack_from(">I", data, 16)[0], 28)
        self.parse(data)
        four = patched(data, 24, ">I", 4)
        self.refused("shape", lambda: self.parse(four))

    def test_each_loop_observes_the_deadline(self):
        clock = Clock()
        data = fat([unsigned()], alignments=[2])
        with patch.object(SUBJECT.time, "monotonic", clock):
            self.parse(data, deadline=1.0)
        # entry, slice, then the five thin reads
        self.assertEqual(clock.reads, 7)
        for read in (1, 2):
            with self.subTest(read=read), patch.object(SUBJECT.time, "monotonic", Clock(read)):
                self.refused("deadline", lambda: self.parse(data, deadline=1.0))


class SignatureEdges(Base):
    def check(self, data, limit, size, is_signed=True):
        SUBJECT._signature(data, limit, size, is_signed, FUTURE)

    def test_extent_and_magic_are_refused_before_contents(self):
        wrong = superblob(signed_entries(8192), magic=0xFADE0CC1)
        data = bytes(8192) + wrong
        self.refused("signature", lambda: self.check(data, 8192, len(wrong)))
        self.refused("bounds", lambda: self.check(data, 8192, len(wrong) + 1))
        self.refused("bounds", lambda: self.check(data, 8192, 11))

    def test_blob_inside_the_index_refuses_before_later_entries(self):
        directory = code_directory(8192)
        data = bytearray(superblob([(0, directory), (99, directory)]))
        # Slot 0 points into the index, where an eight byte blob can be read;
        # the unknown second slot must not be reached.
        struct.pack_into(">I", data, 16, 20)
        struct.pack_into(">II", data, 20, 99, 8)
        image = bytes(8192) + bytes(data)
        self.refused("bounds", lambda: self.check(image, 8192, len(data)))

    def test_no_blob_may_start_inside_the_table(self):
        directory = code_directory(8192)
        requirement, cms = blob(0xFADE0C01, b"r"), blob(0xFADE0B01, b"c")
        data = bytearray(400)
        # Slot 0 starts on the last table byte, which is the low byte (0xfa) of
        # the CMS offset 250, so its magic still reads fade0c02.
        struct.pack_into(">III", data, 0, 0xFADE0CC0, len(data), 3)
        struct.pack_into(">6I", data, 12, 0, 35, 2, 200, 0x10000, 250)
        data[36 : 35 + len(directory)] = directory[1:]
        data[200 : 200 + len(requirement)] = requirement
        data[250 : 250 + len(cms)] = cms
        self.assertEqual(data[35], 0xFA)
        image = bytes(8192) + bytes(data)
        self.refused("bounds", lambda: self.check(image, 8192, len(data)))

    def test_last_blob_may_not_run_past_the_container(self):
        data = bytearray(superblob(signed_entries(8192)))
        last = struct.unpack_from(">I", data, 32)[0]
        struct.pack_into(">I", data, last + 4, len(data) - last + 1)
        image = bytes(8192) + bytes(data) + bytes(8)
        self.refused("bounds", lambda: self.check(image, 8192, len(data)))

    def test_directory_shorter_than_its_header(self):
        header = bytearray(code_directory(0, pages=0, name=b"", hashes=44))
        struct.pack_into(">I", header, 4, 43)
        rows = signed_entries(0)
        rows[0] = (0, bytes(header[:43]))
        data = superblob(rows)
        self.refused("signature", lambda: self.check(data, 0, len(data)))


class CommandEdges(Base):
    def truncated(self, kind, size):
        raw = struct.pack("<II", kind, size) + bytes(size - 8)
        self.refused("bounds", lambda: SUBJECT._command_shape(raw, 0, kind, size, FUTURE))

    def test_short_commands_refuse_before_their_fields_are_read(self):
        self.truncated(0x32, 23)
        self.truncated(0x32, 16)
        self.truncated(0xE, 8)
        self.truncated(0xC, 8)
        self.truncated(0x19, 64)

    def test_every_section_uses_the_eighty_byte_stride(self):
        def check(second):
            raw = segment(b"__DATA", 0, 0, 0, 0, sections=[(0, 0, 0, 0), second])
            data = raw + bytes(4096 - len(raw))
            SUBJECT._command_shape(data, 0, 0x19, len(raw), FUTURE)

        check((1, 4095, 30, 0))
        self.refused("bounds", lambda: check((0, 5000, 0, 0)))

    def test_section_type_is_the_low_byte_of_the_flags(self):
        raw = segment(b"__DATA", 0, 0, 0, 0, sections=[(9999, 9999, 0, 0x100)])
        data = raw + bytes(4096 - len(raw))
        self.refused("bounds", lambda: SUBJECT._command_shape(data, 0, 0x19, len(raw), FUTURE))


class ThinEdges(Base):
    def parse(self, data):
        return SUBJECT._thin(memoryview(data), None, FUTURE)

    def test_thin_records_are_frozen(self):
        parsed = self.parse(unsigned())
        with self.assertRaises(AttributeError):
            parsed.cpu = 0

    def test_command_region_must_fit_the_image(self):
        data = unsigned()
        self.refused("bounds", lambda: self.parse(patched(data, 20, "<I", len(data) - 31)))

    def test_command_header_reads_stay_inside_the_region(self):
        self.refused("bounds", lambda: self.parse(bare([bytes(7)], count=1)))
        self.refused("shape", lambda: self.parse(bare([struct.pack("<II", 0x1B, 8)])))

    def test_linkedit_alone_may_fill_the_whole_image(self):
        link = segment(b"__LINKEDIT", 0, 0, 104, 0, 1, 1)
        data = bare([link])
        self.assertEqual(len(data), 104)
        self.assertEqual(self.parse(data).commands, ((0x19, 32, 72),))

    def test_linkedit_name_is_exact(self):
        data = unsigned()
        at = command_position(data, 0x19, 1)
        for offset, value in ((18, b"X"), (23, b"A")):
            renamed = bytearray(data)
            renamed[at + offset : at + offset + 1] = value
            with self.subTest(offset=offset):
                self.refused("shape", lambda: self.parse(bytes(renamed)))

    def test_only_one_linkedit(self):
        end = len(unsigned()) + 72
        empty = segment(b"__LINKEDIT", 0, 0, end, 0, 1, 1)
        data = unsigned(extra=[empty])
        self.assertEqual(len(data), end - 72)
        empty = segment(b"__LINKEDIT", 0, 0, len(data), 0, 1, 1)
        self.refused("shape", lambda: self.parse(unsigned(extra=[empty])))

    def test_linkedit_carries_no_sections(self):
        link = segment(b"__LINKEDIT", 0, 0, 184, 0, 1, 1, sections=[(0, 0, 0, 0)])
        data = bare([link])
        self.assertEqual(len(data), 184)
        self.refused("shape", lambda: self.parse(data))

    def test_one_byte_signature_and_signature_at_the_command_end(self):
        data = signed()
        at = command_position(data, 0x1D)
        parsed = self.parse(patched(data, at + 8, "<II", len(data) - 1, 1))
        self.assertEqual(parsed.signature[2], 1)
        sealed = signature_command(32 + 88, 16)
        link = segment(b"__LINKEDIT", 0, 16, 32 + 88, 16, 1, 1)
        image = bare([link, sealed]) + bytes(16)
        self.assertEqual(self.parse(image).payload_end, 120)


class FatEdges(Base):
    def one(self, cpu=ARM64, offset=28, size=0, alignment=2):
        return b"\xca\xfe\xba\xbe" + struct.pack(">6I", 1, cpu, 0, offset, size, alignment)

    def test_table_only_image_reaches_the_slice_check(self):
        self.assertEqual(len(self.one()), 28)
        self.refused("shape", lambda: SUBJECT._images(self.one(), FUTURE))

    def test_unknown_cpu_is_refused_before_its_alignment(self):
        self.refused("shape", lambda: SUBJECT._images(self.one(cpu=7, alignment=25), FUTURE))

    def test_byte_alignment(self):
        rows = SUBJECT._images(fat([unsigned()], alignments=[0]), FUTURE)
        self.assertEqual(rows[0].alignment, 0)


if __name__ == "__main__":
    unittest.main()
