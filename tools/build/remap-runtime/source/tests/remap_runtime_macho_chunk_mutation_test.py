# tools/build/remap-runtime/source/tests/remap_runtime_macho_chunk_mutation_test.py
"""Every byte of a long span is read, and the deadline is heeded between steps."""

import unittest
from unittest.mock import patch

from remap_runtime_macho_mutation_support import (
    FUTURE,
    SUBJECT,
    Base,
    Clock,
    patched,
    segment,
    signed,
    signed_entries,
    superblob,
    unsigned,
)

# One step of the bounded byte loops.
STEP = 65536
LONG = STEP + 4096


class LongSpans(Base):
    def test_the_reserved_signature_slack_is_zero_beyond_the_first_step(self):
        kept = []

        def reserving(limit):
            used = superblob(signed_entries(limit))
            kept.append(limit + len(used))
            return used + bytes(LONG)

        original = unsigned()
        result = signed(signature=reserving)
        self.compare(original, result)
        spoiled = patched(result, kept[0] + STEP, "B", 1)
        self.refused("shape", lambda: self.compare(original, spoiled))

    def test_the_payload_is_preserved_beyond_the_first_step(self):
        original = unsigned(link_payload=LONG)
        result = signed(link_payload=LONG)
        self.compare(original, result)
        # The last excluded range ends 16 bytes past the original commands,
        # where the comparison of the payload starts.
        start = 32 + int.from_bytes(original[20:24], "little") + 16
        spoiled = patched(result, start + STEP, "B", result[start + STEP] ^ 0xFF)
        self.refused("content", lambda: self.compare(original, spoiled))


class Deadline(Base):
    def test_one_step_reads_no_further_before_the_deadline_is_asked_again(self):
        data = bytearray(LONG)
        data[STEP] = 1
        for check, arguments in (
            (SUBJECT._zero, (data,)),
            (SUBJECT._equal, (bytes(LONG), bytes(data))),
        ):
            with self.subTest(check=check.__name__):
                with patch.object(SUBJECT.time, "monotonic", Clock(expire_at=2)):
                    self.refused("deadline", lambda: check(*arguments, 0, LONG, 50.0))

    def test_a_deadline_passing_after_entry_is_reported_before_the_input_is_judged(self):
        with patch.object(SUBJECT.time, "monotonic", Clock(expire_at=2)):
            self.refused("deadline", lambda: SUBJECT.compare_macho("text", "text", 50.0))

    def test_a_truncated_thin_image_reports_a_deadline_that_has_passed(self):
        magic = b"\xcf\xfa\xed\xfe"
        self.refused("shape", lambda: SUBJECT.compare_macho(magic, magic, FUTURE))
        with patch.object(SUBJECT.time, "monotonic", Clock(expire_at=3)):
            self.refused("deadline", lambda: SUBJECT.compare_macho(magic, magic, 50.0))


class Commands(Base):
    def test_no_command_byte_is_compared_once_the_command_list_differs(self):
        original = unsigned(extra=[segment(b"__DATA", 0x200000000, 0x1000, 0, 0)])
        result = signed(
            extra=[segment(b"__DATA", 0x200000000, 0x1000, 0, 0, sections=[(0, 0, 0, 1)])]
        )

        def comparing(*arguments):
            # The first command is identical in both and is compared as usual.
            left, _, start, end, _ = arguments
            self.assertEqual(start, 32, "bytes of a differing command were read")

        with patch.object(SUBJECT, "_equal", comparing):
            self.refused("content", lambda: self.compare(original, result))


if __name__ == "__main__":
    unittest.main()
