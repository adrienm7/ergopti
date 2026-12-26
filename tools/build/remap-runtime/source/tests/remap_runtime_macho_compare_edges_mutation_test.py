# tools/build/remap-runtime/source/tests/remap_runtime_macho_compare_edges_mutation_test.py
"""Behavioural boundaries of the bounded Mach-O signing-shape comparison.

Covers: CompareEdges, Linkedit, Compare.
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
    adhoc,
    build,
    command,
    command_position,
    fat,
    patched,
    signed,
    thin_fields,
    unsigned,
)


class CompareEdges(Base):
    def test_linkedit_vmsize_is_the_excluded_field(self):
        for vm in (0x41, 1 << 60):
            with self.subTest(vm=vm):
                self.assertEqual(self.compare(unsigned(link_vm=vm), signed()), ("arm64",))

    def test_neighbours_of_the_excluded_fields_are_preserved(self):
        base = signed()
        link = command_position(base, 0x19, 1)
        tampered = bytearray(base)
        tampered[link + 31] ^= 1
        self.refused("content", lambda: self.compare(unsigned(), bytes(tampered)))
        size = struct.unpack_from("<Q", base, link + 48)[0]
        moved = patched(base, link + 40, "<QQ", LINK_AT + 8, size - 8)
        self.refused("content", lambda: self.compare(unsigned(), moved))

    def test_replaced_signature_command_excludes_sixteen_bytes(self):
        base = signed()
        end = command_position(base, 0x1D) + 16
        for offset in (end, LINK_AT + 5):
            tampered = bytearray(base)
            tampered[offset] ^= 1
            with self.subTest(offset=offset):
                self.refused("content", lambda: self.compare(adhoc(), bytes(tampered)))

    def test_mismatched_cpu_is_refused_before_the_signature(self):
        self.refused("content", lambda: self.compare(unsigned(), unsigned(cpu=X86_64)))

    def test_an_additional_command_is_refused(self):
        before = SUBJECT._thin(memoryview(unsigned()), None, FUTURE)
        parsed = SUBJECT._thin(memoryview(signed()), None, FUTURE)
        fields = thin_fields(parsed)
        fields["commands"] = parsed.commands + ((0x1B, 4000, 24),)
        self.refused("content", lambda: SUBJECT._compare(before, SUBJECT._Thin(**fields), FUTURE))

    def test_comparison_reads_the_clock_between_every_step(self):
        before = SUBJECT._thin(memoryview(unsigned()), None, FUTURE)
        after = SUBJECT._thin(memoryview(signed()), None, FUTURE)
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            SUBJECT._compare(before, after, 1.0)
        # signature: 3 entries, 3 ranges, 3 slots; 2 commands; 1 command chunk;
        # 1 zero chunk over the added command; 5 preserved spans.
        self.assertEqual(clock.reads, 18)

    def test_expiry_between_parsing_and_after_comparison(self):
        def expiring(name, argument_count):
            now = [0.0]
            actual = getattr(SUBJECT, name)

            def wrapper(*arguments):
                result = actual(*arguments)
                now[0] += 1.0 / argument_count
                return result

            return (
                patch.object(SUBJECT, name, wrapper),
                patch.object(SUBJECT.time, "monotonic", lambda: now[0]),
            )

        parsing, clock = expiring("_images", 2)
        with parsing, clock:
            self.refused(
                "deadline",
                lambda: SUBJECT.compare_macho(unsigned(), signed(cpu=X86_64), 1.0),
            )
        comparing, clock = expiring("_compare", 1)
        with comparing, clock:
            self.refused("deadline", lambda: SUBJECT.compare_macho(unsigned(), signed(), 1.0))

    def test_integer_deadline_too_large_for_a_float(self):
        self.assertEqual(SUBJECT.compare_macho(unsigned(), signed(), 10**400), ("arm64",))

    def test_command_bytes_above_sixteen_mebibytes(self):
        # sizeofcmds then differs in its highest byte, inside the excluded field.
        size = 0x1000000 - 8 - 144
        string = struct.pack("<II", 0xE, size) + struct.pack("<I", 12) + bytes(size - 12)
        with patch(build.__module__ + ".LINK_AT", 0x1000100):
            self.assertEqual(
                self.compare(unsigned(extra=[string]), signed(extra=[string])), ("arm64",)
            )


class Linkedit(Base):
    def test_admitted_vm_sizes(self):
        admitted = SUBJECT._linkedit_vm_admitted
        self.assertTrue(admitted(X86_64, 0, 5000, 8192))
        self.assertTrue(admitted(X86_64, 0, 5000, 16384))
        self.assertTrue(admitted(ARM64, 0, 5000, 16384))
        self.assertFalse(admitted(ARM64, 0, 5000, 8192))
        for page in (4096, 16384):
            self.assertTrue(admitted(X86_64, 0, page, page))
        self.assertTrue(admitted(ARM64, 0, 16384, 16384))
        self.assertTrue(admitted(ARM64, 0, 16385, 32768))
        self.assertFalse(admitted(ARM64, 0, 16385, 16384))
        self.assertFalse(admitted(X86_64, 0, 4097, 4096))
        # An unchanged vmsize is admitted only while it still covers the file.
        self.assertTrue(admitted(ARM64, 100, 100, 100))
        self.assertFalse(admitted(ARM64, 99, 100, 99))
        self.assertFalse(admitted(ARM64, 100, 50, 101))


class Compare(Base):
    def test_unsigned_and_linker_signed_originals(self):
        self.assertEqual(self.compare(unsigned(), signed()), ("arm64",))
        self.assertEqual(self.compare(unsigned(cpu=X86_64), signed(cpu=X86_64)), ("x86_64",))
        self.assertEqual(self.compare(adhoc(), signed()), ("arm64",))
        result = self.compare(
            fat([unsigned(cpu=X86_64), adhoc()], alignments=[12, 14]),
            fat([signed(cpu=X86_64), signed()], alignments=[14, 12]),
        )
        self.assertEqual(result, ("x86_64", "arm64"))

    def test_identity_and_alignment(self):
        self.refused("content", lambda: self.compare(unsigned(), signed(cpu=X86_64)))
        self.refused("content", lambda: self.compare(unsigned(), signed(subtype=1)))
        for left, right in ((13, 14), (14, 13), (12, 16)):
            with self.subTest(pair=(left, right)):
                self.refused(
                    "content",
                    lambda: self.compare(
                        fat([unsigned()], alignments=[left]), fat([signed()], alignments=[right])
                    ),
                )
        self.refused("content", lambda: self.compare(unsigned(), fat([signed()])))
        self.refused("content", lambda: self.compare(fat([unsigned()]), signed()))

    def test_slice_counts_must_match(self):
        both = fat([signed(cpu=X86_64), signed()])
        self.refused("content", lambda: self.compare(fat([unsigned(cpu=X86_64)]), both))

    def test_signatures_are_validated(self):
        self.refused("signature", lambda: self.compare(unsigned(), unsigned()))
        self.refused("signature", lambda: self.compare(unsigned(), adhoc()))
        self.refused("signature", lambda: self.compare(signed(), signed()))
        self.refused("shape", lambda: self.compare(adhoc(cpu=X86_64), signed(cpu=X86_64)))

    def test_added_and_changed_commands(self):
        uuid = command(0x1B, b"A" * 16)
        other = command(0x1B, b"B" * 16)
        source = command(0x2A, bytes(8))
        self.compare(unsigned(extra=[uuid]), signed(extra=[uuid]))
        self.refused("content", lambda: self.compare(unsigned(extra=[uuid]), signed(extra=[other])))
        self.refused("content", lambda: self.compare(unsigned(), signed(extra=[uuid])))
        self.refused(
            "content", lambda: self.compare(unsigned(extra=[uuid]), signed(extra=[source]))
        )
        self.refused(
            "content",
            lambda: self.compare(unsigned(extra=[uuid, source]), signed(extra=[source, uuid])),
        )

    def test_payload_bytes_are_preserved(self):
        base = signed()
        for offset in (24, LINK_AT - 1, LINK_AT, LINK_AT + 63):
            with self.subTest(offset=offset):
                tampered = bytearray(base)
                tampered[offset] ^= 1
                self.refused("content", lambda: self.compare(unsigned(), bytes(tampered)))
        self.refused("content", lambda: self.compare(unsigned(), signed(fill=b"\x5a")))

    def test_linkedit_fields_that_may_change(self):
        # Only vmsize and filesize of __LINKEDIT may move.
        base = signed()
        link = command_position(base, 0x19, 1)
        for field in (24, 56, 68):
            with self.subTest(field=field):
                tampered = bytearray(base)
                tampered[link + field] ^= 1
                self.refused("content", lambda: self.compare(unsigned(), bytes(tampered)))
        self.refused("shape", lambda: self.compare(unsigned(), signed(link_vm=0x8000)))

    def test_linkedit_command_must_stay_in_place(self):
        uuid = command(0x1B, b"A" * 16)
        original = unsigned(extra=[uuid])
        after = signed(extra=[uuid])
        parsed = SUBJECT._thin(memoryview(after), None, FUTURE)
        moved = SUBJECT._Thin(
            **{
                **{name: getattr(parsed, name) for name in SUBJECT._Thin.__dataclass_fields__},
                "link_command": parsed.link_command + 8,
            }
        )
        before = SUBJECT._thin(memoryview(original), None, FUTURE)
        self.refused("content", lambda: SUBJECT._compare(before, moved, FUTURE))

    def test_alignment_padding_before_the_signature(self):
        self.compare(unsigned(), signed(padding=15))
        self.refused("shape", lambda: self.compare(unsigned(), signed(padding=16)))
        dirty = bytearray(signed(padding=8))
        dirty[LINK_AT + 64] = 1
        self.refused("shape", lambda: self.compare(unsigned(), bytes(dirty)))
        short = signed(link_payload=56)
        self.refused("shape", lambda: self.compare(unsigned(), short))

    def test_command_region_of_an_unsigned_original(self):
        base = unsigned()
        end = 32 + struct.unpack_from("<I", base, 20)[0]
        dirty = bytearray(base)
        dirty[end + 15] = 1
        self.refused("shape", lambda: self.compare(bytes(dirty), signed()))
        # The byte after the new signature command is ordinary content.
        dirty = bytearray(base)
        dirty[end + 16] = 1
        self.refused("content", lambda: self.compare(bytes(dirty), signed()))
        after = bytearray(signed())
        struct.pack_into("<I", after, 24, 1)  # header flags are preserved
        self.refused("content", lambda: self.compare(base, bytes(after)))

    def test_replaced_signature_must_stay_at_its_command(self):
        uuid = command(0x1B, b"A" * 16)
        original = adhoc(extra=[uuid])
        after = signed(extra=[uuid])
        before = SUBJECT._thin(memoryview(original), None, FUTURE)
        parsed = SUBJECT._thin(memoryview(after), None, FUTURE)
        fields = {name: getattr(parsed, name) for name in SUBJECT._Thin.__dataclass_fields__}
        moved = dict(fields, signature=(parsed.signature[0] + 8,) + parsed.signature[1:])
        self.refused("content", lambda: SUBJECT._compare(before, SUBJECT._Thin(**moved), FUTURE))
        grown = dict(fields, commands_end=parsed.commands_end + 8)
        self.refused("content", lambda: SUBJECT._compare(before, SUBJECT._Thin(**grown), FUTURE))
        plain = SUBJECT._thin(memoryview(unsigned(extra=[uuid])), None, FUTURE)
        self.refused("content", lambda: SUBJECT._compare(plain, SUBJECT._Thin(**moved), FUTURE))
        self.refused("content", lambda: SUBJECT._compare(plain, SUBJECT._Thin(**grown), FUTURE))

    def test_new_command_counts_in_the_header(self):
        base = signed()
        tampered = patched(base, 16, "<I", struct.unpack_from("<I", base, 16)[0])
        self.assertEqual(self.compare(unsigned(), tampered), ("arm64",))

    def test_deadline_type_and_expiry(self):
        for value in (True, "1", None, float("nan"), float("inf")):
            with self.subTest(value=value):
                self.refused("deadline", lambda: SUBJECT.compare_macho(unsigned(), signed(), value))
        self.assertEqual(SUBJECT.compare_macho(unsigned(), signed(), 10**12), ("arm64",))
        self.refused("deadline", lambda: SUBJECT.compare_macho(unsigned(), signed(), 0))

    def test_expiry_at_any_step_refuses(self):
        clock = Clock()
        with patch.object(SUBJECT.time, "monotonic", clock):
            SUBJECT.compare_macho(unsigned(), signed(), 1.0)
        total = clock.reads
        for read in range(1, total + 1):
            with self.subTest(read=read), patch.object(SUBJECT.time, "monotonic", Clock(read)):
                self.refused("deadline", lambda: SUBJECT.compare_macho(unsigned(), signed(), 1.0))


if __name__ == "__main__":
    unittest.main()
