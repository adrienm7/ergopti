# tools/diagnostics/hs274/target/tests/hs274_hammerspoon_edges_test.py
"""Signed nanosecond bounds, an existing Applications folder and the launch deadline."""

from types import SimpleNamespace
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs274_hammerspoon as consumer
from hs274_hammerspoon_owner_test import World
from hs274_hammerspoon_verdicts_test import LAST, OVERFLOW, Refusal


class ClockBounds(Refusal):
    def test_each_timestamp_is_bounded_on_its_own(self):
        for start, original, observed in ((LAST + 1, 1, 1), (0, LAST + 1, 1)):
            result = {
                "clock": {
                    "version": 1,
                    "domain": "mach_absolute_time",
                    "numer": 1,
                    "denom": 1,
                },
                "capture_started_ns": str(start),
                "clock_samples": [{"original_ns": str(original), "observed_ns": str(observed)}],
            }
            with self.subTest(start=start, original=original):
                self.refused(OVERFLOW, consumer.validate_clock, result, [{"timestamp": original}])


class Launch(unittest.TestCase):
    def test_an_existing_applications_folder_is_reused(self):
        world = World(self)
        (world.root / "Applications").mkdir()
        (world.root / "Applications/kept").write_text("x")
        with world.capture():
            self.assertEqual(world.scratch.parent, world.root / "Applications")
        self.assertEqual((world.root / "Applications/kept").read_text(), "x")

    def test_the_launch_deadline_itself_is_too_late(self):
        world = World(self)
        world.stream_after, world.answer = 9, False
        polls, sleeps = [], []
        launch, advance = world.launch, world.sleep

        def counted(command, **options):
            launch(command, **options)
            return SimpleNamespace(poll=lambda: polls.append(world.now))

        def jump(seconds):
            sleeps.append(seconds)
            if len(sleeps) == 1:
                world.now = 100.0 + 15
            else:
                advance(seconds)

        world.launch, world.sleep = counted, jump
        with self.assertRaisesRegex(RuntimeError, "did not launch"):
            with world.capture():
                self.fail("admitted")
        self.assertEqual(polls, [100.0, 115.0])


if __name__ == "__main__":
    unittest.main()
