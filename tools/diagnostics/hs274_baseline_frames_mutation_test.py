"""Pin every bound and refusal of the paged baseline decoder."""

import unittest

from hs274_baseline_frames import BaselineFrames

ENVELOPE = {"kind"}
U32 = (1 << 32) - 1


def descriptor(rows=2, version=2, boundary="100"):
    return {"version": version, "boundary": boundary, "rows": rows}


def device(identity="1", keyboard=True, elements=1, keyboard_type="iso", **extra):
    row = {"kind": "device", "device": identity, "keyboard": keyboard, "elements": elements}
    if keyboard_type is not None:
        row["keyboard_type"] = keyboard_type
    row.update(extra)
    return row


def key(identity="1", usage=44, cookie=1, page=7, timestamp="50", down=False, **extra):
    row = {
        "kind": "key",
        "device": identity,
        "usage": usage,
        "cookie": cookie,
        "timestamp": timestamp,
        "down": down,
    }
    if page is not None:
        row["page"] = page
    row.update(extra)
    return row


def page(rows, offset=0, total=None, **changes):
    total = offset + len(rows) if total is None else total
    value = {
        "kind": "baseline",
        "boundary": "100",
        "offset": offset,
        "next": offset + len(rows),
        "total": total,
        "complete": offset + len(rows) == total,
        "rows": rows,
    }
    value.update(changes)
    return value


class FrameCase(unittest.TestCase):
    def refused(self, message, call):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            call()

    def accept(self, rows, total=None, version=2):
        frames = BaselineFrames(
            descriptor(total or len(rows), version), historical_replay=version == 1
        )
        frames.accept(page(rows, total=total), ENVELOPE)
        return frames

    def finish(self, frames):
        frames.accept({"kind": "baseline_ready"}, ENVELOPE)
        return frames.result()


class DescriptorMutationTests(FrameCase):
    def test_initial_state(self):
        frames = BaselineFrames(descriptor())
        self.assertEqual(
            frames.result(),
            {"boundary": 100, "complete": False, "received_rows": 0, "devices": {}},
        )
        self.assertEqual((frames.version, frames.total), (2, 2))

    def test_shape_and_mode(self):
        for value in (list(descriptor()), dict(descriptor(), extra=1), 4):
            with self.subTest(value):
                self.refused("Invalid baseline descriptor", lambda: BaselineFrames(value))
        self.refused(
            "Invalid historical replay mode",
            lambda: BaselineFrames(descriptor(), historical_replay=1),
        )

    def test_version_and_row_bounds(self):
        for version in (1, 3):
            self.refused(
                "Invalid capture integer: baseline version",
                lambda: BaselineFrames(descriptor(version=version)),
            )
        for version in (1, 2):
            BaselineFrames(descriptor(version=version), historical_replay=True)
        for version in (0, 3):
            self.refused(
                "Invalid capture integer: historical baseline version",
                lambda: BaselineFrames(descriptor(version=version), historical_replay=True),
            )
        BaselineFrames(descriptor(rows=1))
        BaselineFrames(descriptor(rows=64 * 1025))
        for rows in (0, 64 * 1025 + 1):
            self.refused(
                "Invalid capture integer: baseline rows",
                lambda: BaselineFrames(descriptor(rows=rows)),
            )


class PageMutationTests(FrameCase):
    def test_completion(self):
        frames = self.accept([device(), key()])
        self.assertTrue(self.finish(frames)["complete"])
        self.refused("Baseline is already complete", lambda: self.finish(frames))
        early = self.accept([device()], total=2)
        self.refused("Premature baseline completion", lambda: self.finish(early))
        padded = self.accept([device(), key()])
        self.refused(
            "Premature baseline completion",
            lambda: padded.accept({"kind": "baseline_ready", "x": 1}, ENVELOPE),
        )
        short = self.accept([device(elements=2), key()])
        self.refused("Incomplete baseline device inventory", lambda: self.finish(short))

    def test_frame_identity(self):
        rows = [device(), key()]
        for message, frame in (
            ("Unexpected baseline frame", dict(page(rows), kind="other")),
            ("Unexpected baseline frame", dict(page(rows), extra=1)),
            ("Baseline opening boundary changed", page(rows, boundary="99")),
            ("Baseline cursor skipped or repeated rows", page(rows, offset=1, total=2, next=2)),
            ("Baseline row count changed", page(rows, total=3)),
            ("Invalid capture integer: baseline offset", page(rows, offset=0.0)),
            ("Invalid capture integer: baseline total", page(rows, total=2.0)),
            ("Invalid capture integer: baseline next", page(rows, next=0)),
            ("Invalid capture integer: baseline next", page(rows, next=3)),
        ):
            with self.subTest(message=message, frame=frame):
                frames = BaselineFrames(descriptor())
                self.refused(message, lambda: frames.accept(frame, ENVELOPE))

    def test_single_row_pages_advance_by_one(self):
        frames = BaselineFrames(descriptor())
        frames.accept(page([device()], total=2), ENVELOPE)
        self.assertEqual(frames.result()["received_rows"], 1)
        frames.accept(page([key()], offset=1, total=2), ENVELOPE)
        self.assertEqual(frames.result()["received_rows"], 2)

    def test_page_size(self):
        full = [device(elements=63)] + [key(cookie=number) for number in range(63)]
        self.assertEqual(self.accept(full).result()["received_rows"], 64)
        oversized = [device(elements=64)] + [key(cookie=number) for number in range(64)]
        message = "Invalid baseline page size"
        self.refused(message, lambda: self.accept(oversized))
        for frame in (
            dict(page([device(), key()]), rows=(device(), key())),
            page([device(), key()], next=1),
            page([], total=2, next=1),
        ):
            frames = BaselineFrames(descriptor())
            self.refused(message, lambda: frames.accept(frame, ENVELOPE))

    def test_page_completion_flag(self):
        for frame in (
            page([device(), key()], complete=False),
            page([device(), key()], complete=1),
            page([device()], total=2, complete=True),
        ):
            frames = BaselineFrames(descriptor())
            self.refused("Invalid baseline page completion", lambda: frames.accept(frame, ENVELOPE))

    def test_rows(self):
        self.refused("Invalid baseline row", lambda: self.accept([["device"]]))
        self.refused(
            "Invalid capture integer: stream decimal", lambda: self.accept([device(identity="0")])
        )
        self.refused("Unknown baseline row kind", lambda: self.accept([{"device": "1"}]))


class DeviceMutationTests(FrameCase):
    def test_marker_fields(self):
        message = "Invalid baseline device marker"
        for row in (device(keyboard=1), device(extra=1), device(keyboard_type=None)):
            with self.subTest(row):
                self.refused(message, lambda: self.accept([row]))
        self.refused(message, lambda: self.accept([device()], version=1))

    def test_duplicates_and_device_limit(self):
        message = "Duplicated or excessive baseline devices"
        empty = [device(str(n), False, 0, "none") for n in range(1, 65)]
        self.assertEqual(len(self.accept(empty).result()["devices"]), 64)
        self.refused(message, lambda: self.accept([empty[0], empty[0]]))
        frames = self.accept(empty, total=65)
        extra = page([device("65", False, 0, "none")], offset=64, total=65)
        self.refused(message, lambda: frames.accept(extra, ENVELOPE))

    def test_element_bounds(self):
        message = "Invalid capture integer: baseline elements"
        for row in (
            device(elements=1),
            device(elements=1024),
            device(keyboard=False, elements=0, keyboard_type="none"),
            device(keyboard=False, elements=1024, keyboard_type="none"),
        ):
            self.accept([row])
        for row in (
            device(elements=0),
            device(elements=1025),
            device(keyboard=False, elements=1025, keyboard_type="none"),
            device(keyboard=False, elements=-1, keyboard_type="none"),
        ):
            with self.subTest(row):
                self.refused(message, lambda: self.accept([row]))

    def test_historical_element_bounds(self):
        legacy = lambda **values: self.accept([device(keyboard_type=None, **values)], version=1)
        legacy(elements=1024)
        legacy(keyboard=False, elements=0)
        message = "Invalid capture integer: baseline elements"
        self.refused(message, lambda: legacy(keyboard=False, elements=1))

    def test_keyboard_types(self):
        for name in ("ansi", "iso", "jis"):
            self.assertEqual(
                self.accept([device(keyboard_type=name)]).devices[1]["keyboard_type"], name
            )
        for row in (
            device(keyboard_type="none"),
            device(keyboard_type=["iso"]),
            device(keyboard=False, elements=0, keyboard_type="iso"),
        ):
            with self.subTest(row):
                self.refused("Invalid baseline keyboard type", lambda: self.accept([row]))

    def test_keyboard_flag_matches_inventory(self):
        frames = self.accept([device(), key(page=12)])
        self.refused(
            "Baseline keyboard flag differs from its inventory", lambda: self.finish(frames)
        )


class KeyMutationTests(FrameCase):
    def one(self, **values):
        return self.accept([device(), key(**values)]).devices[1]["keys"]

    def test_stored_key(self):
        self.assertEqual(
            self.one(cookie=0, down=True, timestamp="100"),
            {0: {"usage": 44, "timestamp": 100, "down": True, "page": 7}},
        )
        legacy = [device(keyboard_type=None), key(page=None)]
        self.assertEqual(
            self.accept(legacy, version=1).devices[1]["keys"],
            {1: {"usage": 44, "timestamp": 50, "down": False}},
        )

    def test_fields_and_owner(self):
        self.refused("Invalid baseline key fields", lambda: self.one(extra=1))
        self.refused("Invalid baseline key fields", lambda: self.one(page=None))
        message = "Baseline key has no current device marker"
        self.refused(message, lambda: self.accept([key()]))
        markers = [device(str(number), False, 0, "none") for number in (1, 2)]
        self.refused(message, lambda: self.accept([*markers, key("1")]))

    def test_numeric_bounds(self):
        self.one(cookie=U32)
        self.one(usage=1)
        self.one(usage=255)
        for number in (7, 12, 255, 65281):
            self.accept([device(keyboard=False, keyboard_type="none"), key(page=number)])
        self.accept([device(keyboard=False, keyboard_type="none"), key(page=12, usage=65535)])
        for message, values in (
            ("Invalid capture integer: baseline cookie", {"cookie": -1}),
            ("Invalid capture integer: baseline cookie", {"cookie": U32 + 1}),
            ("Invalid capture integer: baseline page", {"page": 0}),
            ("Invalid capture integer: baseline page", {"page": 65536}),
            ("Unsupported baseline key page", {"page": 1}),
            ("Unsupported baseline key page", {"page": 65535}),
            ("Invalid capture integer: baseline usage", {"usage": 0}),
            ("Invalid capture integer: baseline usage", {"usage": 256}),
            ("Invalid capture integer: baseline usage", {"usage": 65536, "page": 12}),
            ("Invalid capture integer: stream decimal", {"timestamp": "101"}),
        ):
            with self.subTest(values):
                self.refused(message, lambda: self.one(**values))

    def test_historical_keys_are_keyboard_usages(self):
        rows = [device(keyboard_type=None), key(page=None, usage=256)]
        self.refused(
            "Invalid capture integer: baseline usage", lambda: self.accept(rows, version=1)
        )

    def test_pressed_values(self):
        message = "Invalid baseline key value"
        self.refused(message, lambda: self.one(down=1))
        self.refused(message, lambda: self.one(usage=3, down=True))
        self.one(usage=4, down=True)
        self.one(usage=3, down=False)
        self.accept(
            [device(keyboard=False, keyboard_type="none"), key(page=12, usage=3, down=True)]
        )

    def test_duplicate_and_excess_keys(self):
        message = "Duplicated or excessive baseline elements"
        self.refused(message, lambda: self.accept([device(elements=2), key(), key()]))
        self.refused(message, lambda: self.accept([device(), key(), key(cookie=2)]))


if __name__ == "__main__":
    unittest.main()
