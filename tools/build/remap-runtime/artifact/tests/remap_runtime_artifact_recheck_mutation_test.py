# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_recheck_mutation_test.py
"""How often custody is re-proved, and what a roster or a budget edge refuses."""

import os
import unittest
from unittest.mock import patch

from remap_runtime_artifact_mutation_support import PRIMARY, SOURCES, SUBJECT, PrepareFixture


class Checks(PrepareFixture):
    def trace(self):
        """The order of custody looks and of the steps that change the output."""
        events, output = [], str(self.root())
        look, make = SUBJECT._current_owner, os.mkdir
        opening, writing, listing = os.open, os.write, os.scandir

        def looked(*arguments):
            events.append("look")
            return look(*arguments)

        def made(path, *rest, **options):
            if str(path).startswith(output):
                events.append("mkdir")
            return make(path, *rest, **options)

        def opened(path, flags, *rest, **options):
            if flags & os.O_EXCL:
                events.append("create")
            elif flags & os.O_DIRECTORY and str(path).startswith(output):
                # Pinning the directory just made is part of making it.
                if events[-1] != "mkdir":
                    events.append("pin")
            return opening(path, flags, *rest, **options)

        def written(*arguments):
            events.append("write")
            return writing(*arguments)

        def listed(path, *rest):
            if str(path) == output:
                events.append("inventory")
            return listing(path, *rest)

        with (
            patch.object(SUBJECT, "_current_owner", looked),
            patch.object(SUBJECT.os, "mkdir", made),
            patch.object(SUBJECT.os, "open", opened),
            patch.object(SUBJECT.os, "write", written),
            patch.object(SUBJECT.os, "scandir", listed),
        ):
            self.prepare()
        return events

    def test_each_step_is_proved_when_it_ends_and_again_before_the_next(self):
        steps, looks, gaps = [], 0, []
        for event in self.trace():
            if event == "look":
                looks += 1
            elif event == "inventory" and "inventory" in steps:
                break
            else:
                steps.append(event)
                gaps.append(looks)
                looks = 0
        # What precedes each step: how many looks separate it from the last one.
        between = {}
        for previous, step, count in zip(steps, steps[1:], gaps[1:]):
            between.setdefault((previous, step), set()).add(count)
        self.assertEqual(
            between,
            {
                ("mkdir", "mkdir"): {2},
                ("mkdir", "pin"): {2},
                ("pin", "create"): {1},
                ("create", "write"): {2},
                ("write", "pin"): {3},
                ("write", "inventory"): {3},
            },
        )


class Roster(PrepareFixture):
    def test_a_product_without_a_capture_stops_the_preparation(self):
        snapshots = self.snapshots()
        extra = ("probe", SOURCES["cli"], "Runtime/bin/probe", PRIMARY["cli"])
        with patch.object(SUBJECT, "_PRODUCTS", (*SUBJECT._PRODUCTS, extra)):
            with self.assertRaises(ValueError) as caught:
                self.prepare(snapshots)
        self.assertNotIsInstance(caught.exception, SUBJECT.ArtifactRefusal)
        self.assertEqual(os.listdir(self.root()), [])


class Budget(PrepareFixture):
    def test_empty_files_claim_no_byte_of_the_file_budget(self):
        for path in self.core.rglob("*"):
            if path.is_file():
                path.write_bytes(b"")
        with patch.object(SUBJECT, "MAX_FILE_BYTES", 0):
            captured = self.capture()
        self.assertEqual([file.data for file in captured.files], [b"", b""])

    def test_a_refusal_built_by_name_still_reads_as_its_code(self):
        refusal = SUBJECT.ArtifactRefusal(code="deadline")
        self.assertEqual((str(refusal), refusal.args), ("deadline", ("deadline",)))


if __name__ == "__main__":
    unittest.main()
