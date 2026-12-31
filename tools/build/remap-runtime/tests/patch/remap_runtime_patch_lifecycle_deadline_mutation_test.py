"""The lifecycle stage adds nothing once the caller's deadline has passed."""

from pathlib import Path
import sys
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_mutation_support import (  # noqa: E402
    Clock,
    SUBJECT,
    originals,
    owned_headers,
    pinned_to_fixtures,
)


class Composed(dict):
    """The parent composition, noting each source written into it afterwards."""

    def __init__(self, data, on_write):
        super().__init__(data)
        self.on_write, self.written = on_write, []

    def __setitem__(self, key, value):
        self.written.append(key)
        self.on_write()
        super().__setitem__(key, value)


class Lifecycle(unittest.TestCase):
    def setUp(self):
        pinned = pinned_to_fixtures()
        pinned.__enter__()
        self.addCleanup(pinned.__exit__, None, None, None)

    def stage(self, clock, on_composed, on_write):
        """Runs the stage and returns the parent composition it received."""
        inputs = originals((*SUBJECT.PARENT_PREIMAGES, SUBJECT.PARENT_LIFECYCLE_PREIMAGE))
        parent = SUBJECT.assemble_parent_namespace
        composed = []

        def composing(*arguments):
            composed.append(Composed(parent(*arguments), on_write))
            on_composed()
            return composed[0]

        headers = owned_headers()
        with clock.installed(), mock.patch.object(SUBJECT, "assemble_parent_namespace", composing):
            with self.assertRaises(SUBJECT.PatchRefusal) as caught:
                SUBJECT.assemble_parent_lifecycle_namespace(inputs, headers, clock.deadline)
        self.assertEqual(caught.exception.code, "deadline")
        return composed[0]

    def test_a_late_parent_composition_receives_no_lifecycle_source(self):
        clock = Clock()
        composed = self.stage(clock, clock.expire, lambda: None)
        self.assertEqual(composed.written, [])

    def test_a_deadline_passing_while_the_source_is_added_is_refused(self):
        clock = Clock()
        composed = self.stage(clock, lambda: None, clock.expire)
        self.assertEqual(composed.written, [SUBJECT.PARENT_LIFECYCLE_PREIMAGE[0]])


if __name__ == "__main__":
    unittest.main()
