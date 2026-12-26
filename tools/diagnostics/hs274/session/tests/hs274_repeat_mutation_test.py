"""Pin every branch of the autorepeat output contract against mutation."""

import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hs274_repeat import validate_repeat_output


def event(kind, repeated, keycode=49):
    return {"type": kind, "keycode": keycode, "autorepeat": repeated}


def native(**changes):
    value = {
        "repeat_observed": True,
        "reports_queued": 4,
        "space_pair_observed": True,
        "events": [
            event(10, 0),
            event(11, 0),
            event(10, 0),
            event(10, 1),
            event(10, 1),
            event(11, 0),
        ],
    }
    value.update(changes)
    return value


class RepeatMutationTests(unittest.TestCase):
    def assert_rejected(self, value, message):
        with self.assertRaisesRegex(ValueError, "^Native autorepeat " + message + "$"):
            validate_repeat_output(value)

    def test_exact_minimum_and_longer_hold_are_accepted(self):
        self.assertIsNone(validate_repeat_output(native()))
        events = native()["events"]
        self.assertIsNone(
            validate_repeat_output(native(events=events[:3] + [event(10, 1)] * 5 + events[-1:]))
        )

    def test_stimulus_evidence_is_strict(self):
        for changes in (
            {"repeat_observed": 1},
            {"reports_queued": 3},
            {"reports_queued": 5},
            {"space_pair_observed": "yes"},
        ):
            with self.subTest(changes):
                self.assert_rejected(native(**changes), "stimulus did not complete")

    def test_incomplete_output(self):
        events = native()["events"]
        for value in (tuple(events), None, events[:3] + events[-2:]):
            with self.subTest(value):
                self.assert_rejected(native(events=value), "output is incomplete")

    def test_each_position_is_checked(self):
        for index in range(6):
            good = native()["events"][index]
            for field, wrong in (
                ("type", 12),
                ("keycode", 50),
                ("autorepeat", 2),
                ("autorepeat", bool(good["autorepeat"])),
            ):
                value = native()
                value["events"][index] = dict(good, **{field: wrong})
                with self.subTest(index=index, field=field, wrong=wrong):
                    self.assert_rejected(
                        value, "lost its original press, repeated output or release"
                    )


if __name__ == "__main__":
    unittest.main()
