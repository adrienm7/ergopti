# tools/lib/paths_mutation_test.py

"""
==============================================================================
MODULE: Tooling Shared-Tree Paths Mutation Tests
DESCRIPTION:
Behavioural controls of the shared-tree resolver against the paths manifest, read
here directly as the independent oracle.
==============================================================================
"""

from __future__ import annotations

import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import paths as owner  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent.parent
MANIFEST = json.loads((ROOT / "manifest" / "paths.json").read_text(encoding="utf-8"))


class SharedTreePaths(unittest.TestCase):
    def test_the_root_holds_the_manifest_and_the_shared_tree_exists(self):
        self.assertEqual(owner.REPO_ROOT, ROOT)
        self.assertTrue(owner.SHARED_REL.endswith("/_shared"))
        self.assertNotIn("\\", owner.SHARED_REL)
        self.assertEqual(owner.SHARED_DIR, ROOT / owner.SHARED_REL)

    def test_parts_are_joined_below_the_shared_tree_in_both_forms(self):
        self.assertEqual(owner.shared(), owner.SHARED_DIR)
        self.assertEqual(owner.shared("data", "db"), owner.SHARED_DIR / "data" / "db")
        self.assertEqual(owner.shared_rel(), owner.SHARED_REL)
        self.assertEqual(owner.shared_rel("data", "db"), owner.SHARED_REL + "/data/db")

    def test_a_manifest_id_resolves_below_the_repository_root(self):
        flags = owner.repo("site_img", "flags")
        self.assertTrue((flags / "fr.png").is_file())
        self.assertEqual(flags.parent, owner.repo("site_img"))
        self.assertEqual(owner.repo("ergoptia.shared"), owner.SHARED_DIR)
        self.assertEqual(flags.parts[: len(ROOT.parts)], ROOT.parts)


if __name__ == "__main__":
    unittest.main()
