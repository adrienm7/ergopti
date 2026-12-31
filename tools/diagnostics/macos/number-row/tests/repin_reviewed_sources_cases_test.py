#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/repin_reviewed_sources_cases_test.py
"""The diagnostic receivers pin their sources as they are, and can be pinned again."""

from __future__ import annotations

import contextlib
import io
import shutil
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import repin_reviewed_sources as subject

# The subject put the generated projection on the import path.
from repo_paths import rel

ROOT = subject.repo_root()
OPERATIONAL_CORE = rel("tools.build", "core_sdk/operational_core_source.py")
# A pinned source the chain does not order.
UNKNOWN = rel("tools", "new.py")


def run(root, *arguments):
    """Runs the command; returns its status and what it printed."""
    output = io.StringIO()
    with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
        status = subject.main(list(arguments), root)
    return status, output.getvalue()


class RepositoryTests(unittest.TestCase):
    def test_no_reviewed_source_has_a_stale_pin(self) -> None:
        stale, _ = subject.renew(ROOT)
        self.assertEqual(
            stale,
            [],
            "Review the change, then: repin_reviewed_sources.py --write",
        )


class RepinTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for pins, holders in subject.chains(ROOT):
            for path in {*pins, *holders}:
                (self.root / path).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / path, self.root / path)

    def edit(self, path) -> None:
        """Changes one source, as a commit that forgets its pins does."""
        with (self.root / path).open("ab") as handle:
            handle.write(b"\n")

    def test_a_change_goes_up_the_whole_chain(self) -> None:
        self.edit(subject.NUMBER_ROW_ORDER[0])
        self.edit(OPERATIONAL_CORE)
        before = {path: (self.root / path).read_bytes() for path in subject.NUMBER_ROW_ORDER}
        status, output = run(self.root)
        self.assertEqual(status, 1)
        self.assertIn("nothing written", output)
        for path, data in before.items():
            self.assertEqual((self.root / path).read_bytes(), data, path)
        self.assertEqual(run(self.root, "--write")[0], 0)
        self.assertEqual(run(self.root), (0, "[repin] 0 stale pin(s).\n"))
        for path in (subject.NETWORK, subject.CURRENT_TEST, subject.SOFTWARE_CONTROLS):
            self.assertNotEqual((self.root / path).read_bytes(), (ROOT / path).read_bytes(), path)

    def test_frozen_evidence_is_never_pinned_again(self) -> None:
        pins, _ = subject.chains(self.root)[0]
        frozen = next(path for path in pins if path.startswith(subject.FROZEN))
        self.edit(frozen)
        status, output = run(self.root, "--write")
        self.assertEqual(status, 1)
        self.assertIn(f"{frozen} is frozen evidence", output)

    def test_a_pin_the_order_does_not_know_is_refused(self) -> None:
        network = self.root / subject.NETWORK
        text = network.read_text(encoding="utf-8")
        network.write_text(
            text.replace(
                "FIXED_SOURCE_PINS = {\n", f'FIXED_SOURCE_PINS = {{\n    "{UNKNOWN}": "0",\n', 1
            ),
            encoding="utf-8",
        )
        status, output = run(self.root)
        self.assertEqual(status, 1)
        self.assertIn(UNKNOWN, output)


if __name__ == "__main__":
    unittest.main()
