#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_app_relocation_vanished_test.py
"""leave() finishes its cleanup when the moved bundle vanished during a scenario.

mount and xattr are the strict fakes of the neighboring suite.
"""

import shutil
import unittest

from macos_app_relocation_mutation_test import Base


class Vanished(Base):
    def test_a_bundle_gone_from_the_mount_source_is_not_unquarantined(self):
        moved = self.make("translocated")
        moved.enter()
        shutil.rmtree(moved.moved)
        # xattr refuses a path that does not exist.
        self.tools.refused = "xattr"
        moved.leave()
        self.assertFalse(moved.folder.exists())


if __name__ == "__main__":
    unittest.main()
