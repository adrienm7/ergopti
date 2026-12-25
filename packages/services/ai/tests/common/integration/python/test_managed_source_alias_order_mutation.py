# packages/services/ai/tests/common/integration/python/test_managed_source_alias_order_mutation.py

"""Pin how early a managed source alias refuses, and what it keeps on exit."""

import os
import stat
import unittest
from unittest.mock import patch

from source_alias_support import (
    ALIASES,
    Layout,
    altered,
    buried_runtime,
    root_swapped_for_link,
)


class RefusalOrder(Layout):
    def refused_having_opened(self, names, **options):
        with self.opened() as records:
            self.refused(**options)
        self.assertEqual([path for path, _ in records], names)
        self.assert_all_closed(records)

    def reads(self):
        """Record which files were read, by inode."""
        actual = os.pread
        inodes = []

        def fake(descriptor, *arguments):
            inodes.append(os.fstat(descriptor).st_ino)
            return actual(descriptor, *arguments)

        return inodes, patch.object(os, "pread", fake)

    def test_a_root_replaced_by_a_link_opens_nothing_beneath_it(self):
        with root_swapped_for_link(self.root, self.anchor / "moved"):
            self.refused_having_opened([str(self.root)])

    def test_a_lease_open_to_others_refuses_before_the_binary_is_opened(self):
        self.lease.chmod(0o755)
        self.refused_having_opened([str(self.root), "..", self.lease.name])

    def test_a_foreign_marker_refuses_before_any_executable_is_read(self):
        self.marker.write_bytes(b"{}")
        inodes, control = self.reads()
        with control:
            self.refused()
        self.assertEqual(inodes, [self.marker.stat().st_ino])

    def test_a_binary_that_turns_foreign_is_never_read(self):
        inode = self.binary.stat().st_ino
        for changes in ({"st_uid": os.geteuid() + 1}, {"st_mode": stat.S_IFSOCK | 0o755}):
            with self.subTest(changes=changes):
                actual = os.fstat
                seen = []

                def fstat(descriptor, changes=changes):
                    value = actual(descriptor)
                    if value.st_ino != inode:
                        return value
                    seen.append(descriptor)
                    # The binary and the image are each inspected once at opening.
                    return altered(value, **changes) if len(seen) == 3 else value

                inodes, control = self.reads()
                with patch.object(os, "fstat", fstat), control:
                    self.refused()
                self.assertEqual(inodes.count(inode), 0)


class BoundedTraversal(Layout):
    def test_the_climb_to_the_anchor_is_bounded_by_the_named_path(self):
        # A link in the middle of the named path hides how deep the runtime is.
        root = buried_runtime(self.anchor)
        self.build(root)
        self.assertEqual(len(root.resolve().parts) - len(self.anchor.parts), len(root.parts) + 1)
        self.refused()


class ExitKeepsTheFirstFailure(Layout):
    def test_a_failing_body_stays_primary_when_closing_also_fails(self):
        context = ALIASES.AliasContext(
            self.root, self.proof, self.source, self.fingerprint, progress=lambda: None
        )
        actual = os.close

        def close(descriptor):
            actual(descriptor)
            raise OSError("close")

        body = KeyError("body")
        with self.assertRaises(ALIASES.AliasRefusal) as caught:
            with patch.object(os, "close", close), context:
                (self.lease / "stranger").mkdir()
                raise body
        self.assertEqual(str(caught.exception), "operation")
        self.assertIs(caught.exception.primary, body)


if __name__ == "__main__":
    unittest.main()
