# tools/build/remap-runtime/tests/build/survivors/remap_runtime_build_survivors_refuted_mutation_test.py
"""Checks once judged redundant, each shown to leave its own observable trace.

Every case here answers a claim that a call or a bound could be dropped
without effect: the owner check of the export sink runs before its refusing
source read, an unprepared signing run is refused for its owner, the public
leaf is refused by its own bounded read, and every coordinator check writes
its own spans to the boundary journal.

Covers: SinkOwner, LeafBound, CoordinatorJournal.
"""

import hashlib
import json
import linecache
import re
import time
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import remap_runtime_build_images_mutation_test as images
from remap_runtime_build_compile_mutation_support import CompileCase
from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import REPOSITORY, SigningCase, put

JOURNAL = "owned-compilation-boundaries.jsonl"
CREDENTIALS = ("A" * 40, "/k", "/p")
LEAF_LIMIT = 1024 * 1024


class SinkOwner(OwnedCase):
    def test_the_export_sink_judges_its_owner_before_its_own_source(self):
        # The export source is untracked, so its read refuses with
        # unsafe_path; the owner comparison of the parent sinks must come first.
        self.refused(
            "owner_identity",
            lambda: BUILD._DistributionSink(
                REPOSITORY, self.owner, time.monotonic() + 60, None, *CREDENTIALS
            ),
            "The original compile owner changed before artifact admission",
        )


class UnpreparedSigning(CompileCase):
    def setUp(self):
        super().setUp()
        # The sinks read the pinned artifact custody from the real checkout.
        self.repository = REPOSITORY

    def test_signing_without_preparation_holds_no_owner_identity(self):
        # Without prepare the owner is never stamped, so a signing sink built
        # anyway must refuse it before any source or tool is touched.
        self.refused(
            "owner_identity",
            lambda: self.compile(signing=CREDENTIALS),
            "The original compile owner changed before artifact admission",
        )
        self.assertEqual((self.factory.calls, self.events), ([], []))


class LeafBound(SigningCase):
    def test_a_leaf_past_one_mebibyte_is_refused_by_its_bounded_read(self):
        # The later length check would refuse it with the same code, but from
        # the custody module's own require; the log names which one answered.
        put(self.public_leaf, b"x" * (LEAF_LIMIT + 1), 0o644)
        self.identity = hashlib.sha1(self.public_leaf.read_bytes()).hexdigest().upper()
        self.refused("signing_credentials")
        found = re.search(
            r"signing refused by ArtifactRefusal signing_credentials at line (\d+) "
            r"\(prepare\): signing_credentials\n",
            self.log,
        )
        self.assertIsNotNone(found, self.log)
        self.assertEqual(
            linecache.getline(BUILD.__file__, int(found.group(1))).strip(),
            'raise self.module.ArtifactRefusal("signing_credentials") from error',
        )


class CoordinatorJournal(images.Coordinated):
    def segments(self):
        """Top-level input and product spans counted between two native commands."""
        rows = [json.loads(line) for line in (self.owner / JOURNAL).read_text().splitlines()]
        self.assertEqual(rows[-1]["event"], "writer_end")
        self.assertNotIn("overflow", [row["event"] for row in rows])
        table, counts = [], {"inputs": 0, "products": 0}
        for row in rows:
            if row["event"] != "enter" or row["parent"] != 0:
                continue
            if row["stage"] == "native_dispatch":
                table.append((row["phase"], counts["inputs"], counts["products"]))
                counts = dict.fromkeys(counts, 0)
            elif row["stage"] in counts:
                counts[row["stage"]] += 1
        return table + [("end", counts["inputs"], counts["products"])]

    def test_every_coordinator_check_writes_its_own_spans(self):
        # Two checks in a row compare the same state, but each one is a
        # recorded boundary: the whole run must fit in the journal so that
        # dropping any of them shows up as a missing span.
        with (
            patch.object(BUILD._BoundaryJournal, "MAX_EVENTS", 10**5),
            patch.object(BUILD._BoundaryJournal, "MAX_BYTES", 64 << 20),
            BUILD._observe_compilation(self.owner),
        ):
            self.images(images.Sink(self.events))
        self.assertEqual(
            self.segments(),
            [
                ("duktape_generate", 3, 0),
                ("duktape_build", 3, 4),
                ("duktape_architectures", 3, 8),
                ("core_generate", 4, 18),
                ("console_generate", 3, 22),
                ("cli_generate", 3, 28),
                ("core_build", 4, 46),
                ("core_architectures", 3, 38),
                ("console_build", 7, 90),
                ("console_architectures", 3, 56),
                ("cli_build", 7, 120),
                ("cli_architectures", 3, 74),
                ("end", 6, 126),
            ],
        )


if __name__ == "__main__":
    unittest.main()
