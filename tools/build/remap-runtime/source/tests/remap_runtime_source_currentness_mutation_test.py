# tools/build/remap-runtime/source/tests/remap_runtime_source_currentness_mutation_test.py
"""A source changed, expired or replaced between capture and use is refused.

Covers: Publication, StagedImage, SDKImage, Payload, Walk.
"""

import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import Base, LIFECYCLE, REAL, SUBJECT, sha, write
from remap_runtime_source_mutation_fixtures import stage
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401


# The largest source leaf any capture accepts.
LIMIT = 8 * 1024 * 1024
BOUND = "Retained source descriptor differs or exceeds its bound"
EXPIRED = "The original absolute source deadline expired"
RETAINED = "Retained source input changed before publication"
GAINED = "Actual staged tree gained an unowned source leaf"


class Publication(Base):
    """The projection is rechecked after it is composed, before it is returned."""

    def drifting(self, name):
        """Touch one upstream input right after the named composition."""
        actual, done = getattr(SUBJECT, name), []
        path = self.keep(S.WORLD.upstream / LIFECYCLE)

        def compose(*args):
            result = actual(*args)
            if not done:
                done.append(True)
                os.utime(path, ns=(1, 1))
            return result

        return patch.object(SUBJECT, name, compose)

    def test_canonical_projection_drifted_while_composing(self):
        with self.drifting("_assemble_vhd_outputs"):
            self.refused(
                "source_changed",
                RETAINED,
                lambda: SUBJECT.prepare_owned_source(
                    S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline
                ),
            )

    def test_sdk_projection_drifted_while_composing(self):
        with self.drifting("_compose_sdk_outputs"):
            self.refused(
                "source_changed",
                RETAINED,
                lambda: SUBJECT.prepare_sdk_owned_source(
                    S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline
                ),
            )

    def test_expired_sdk_rows_compose_nothing(self):
        with patch.object(SUBJECT, "_assemble_vhd_outputs") as compose:
            self.refused(
                "deadline", EXPIRED, lambda: SUBJECT._staged_expectations(S.SDK_PROJECTION, 1)
            )
        compose.assert_not_called()


class StagedImage(Base):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.root = Path(cls.temporary.name).resolve() / "stage"
        stage(cls.root, S.PROJECTION)

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def validate(self):
        return SUBJECT.validate_staged_source(S.PROJECTION, self.root, S.WORLD.deadline)

    def current(self, image, deadline=None):
        SUBJECT.current_staged_source(image, deadline or S.WORLD.deadline)

    def grow(self, path):
        with open(path, "r+b") as stream:
            stream.truncate(LIMIT + 1)

    def extra(self):
        path = self.keep(self.root / "extra")
        write(path, b"x")
        return path

    def test_drifted_input_is_reported_before_the_tree(self):
        path = self.keep(S.WORLD.upstream / LIFECYCLE)
        os.utime(path, ns=(1, 1))
        self.extra()
        self.refused("source_changed", RETAINED, self.validate)

    def test_leaf_gained_while_validating(self):
        actual, done = SUBJECT._staged_inventory, []
        path = self.keep(self.root / "extra")

        def inventory(*args):
            result = actual(*args)
            if args[0] == self.root and not done:
                done.append(True)
                write(path, b"x")
            return result

        with patch.object(SUBJECT, "_staged_inventory", inventory):
            self.refused("inventory", GAINED, self.validate)

    def test_upstream_drifted_after_the_image(self):
        image = self.validate()
        os.utime(self.keep(S.WORLD.upstream / LIFECYCLE), ns=(1, 1))
        self.refused("source_changed", RETAINED, lambda: self.current(image))

    def test_expiry_after_the_last_read(self):
        image = self.validate()
        now = [0.0]
        actual = SUBJECT._staged_inventory

        def inventory(*args):
            result = actual(*args)
            if args[0] == self.root:
                now[0] = 100.0
            return result

        with patch.object(SUBJECT.time, "monotonic", lambda: now[0]):
            with patch.object(SUBJECT, "_staged_inventory", inventory):
                self.refused("deadline", EXPIRED, lambda: self.current(image, 50))

    def test_every_version_output_present(self):
        image = self.validate()
        for relative, data in SUBJECT.expected_generated_outputs(image):
            write(self.keep(self.root / relative), data)
        self.current(image)

    def test_write_bit_for_others_is_not_executable(self):
        path = self.keep(self.root / "version")
        path.chmod(0o646)
        self.current(self.validate())

    def test_oversized_staged_leaf(self):
        self.grow(self.keep(self.root / "version"))
        self.refused("source_changed", BOUND, self.validate)

    def test_staged_leaf_grown_after_the_image(self):
        image = self.validate()
        self.grow(self.keep(self.root / "version"))
        self.refused("source_changed", BOUND, lambda: self.current(image))

    def test_oversized_version_output(self):
        image = self.validate()
        relative, data = SUBJECT.expected_generated_outputs(image)[0]
        path = self.keep(self.root / relative)
        write(path, data)
        self.grow(path)
        self.refused("source_changed", BOUND, lambda: self.current(image))


class SDKImage(Base):
    def test_complete_sdk_tree_is_current(self):
        root = self.scratch() / "stage"
        stage(root, S.SDK_PROJECTION)
        rows = SUBJECT._staged_expectations(S.SDK_PROJECTION, S.WORLD.deadline)
        files, links = [], []
        for path, (mode, _) in sorted(rows.items()):
            if mode == "120000":
                links.append(SUBJECT._staged_link(root, path, S.WORLD.deadline))
            else:
                files.append(SUBJECT.read_input(root, path, LIMIT, S.WORLD.deadline))
        image = SUBJECT.StagedSource(
            S.SDK_PROJECTION,
            root,
            SUBJECT.root_identity(root),
            tuple(files),
            tuple(links),
        )
        with patch.object(SUBJECT, "_staged_generator_outputs", lambda image: (set(), {})):
            SUBJECT.current_staged_source(image, S.WORLD.deadline)


class Payload(Base):
    """Resource members of an image whose currentness is stubbed."""

    def setUp(self):
        pins, members = [], []
        for relative, name, _, _ in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]:
            data = ("resource " + relative).encode()
            pins.append((relative, name, sha(data), len(data)))
            members.append(SUBJECT.SealedInput(relative, (0, 0, 0, 0o100646), data))
        self.image = SUBJECT.StagedSource(S.SDK_PROJECTION, Path("/x"), (), tuple(members), ())
        for name, value in (
            ("VIRTUAL_HID_DRIVER_RESOURCES", tuple(pins)),
            ("current_staged_source", lambda image, deadline: None),
        ):
            patcher = patch.object(SUBJECT, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_write_bit_for_others_is_not_executable(self):
        payload = SUBJECT.capture_virtual_hid_driver_payload(self.image, S.WORLD.deadline)
        SUBJECT.current_virtual_hid_driver_payload(payload, S.WORLD.deadline)

    def test_expired_currentness_check(self):
        payload = SUBJECT.capture_virtual_hid_driver_payload(self.image, S.WORLD.deadline)
        self.refused(
            "deadline", EXPIRED, lambda: SUBJECT.current_virtual_hid_driver_payload(payload, 1)
        )


class Walk(Base):
    def test_a_sealed_link_carries_no_other_state(self):
        root = self.scratch()
        os.symlink("t", root / "l")
        row = SUBJECT._staged_link(root, "l", S.WORLD.deadline)
        self.assertFalse(hasattr(row, "__dict__"))

    def clock(self):
        now = [0.0]
        patcher = patch.object(SUBJECT.time, "monotonic", lambda: now[0])
        patcher.start()
        self.addCleanup(patcher.stop)
        return now

    def test_expired_link_observation(self):
        root = self.scratch()
        self.refused("deadline", EXPIRED, lambda: SUBJECT._staged_link(root, "absent", 1))

    def test_expiry_while_reading_a_link(self):
        root = self.scratch()
        os.symlink("t", root / "l")
        now, actual = self.clock(), os.readlink

        def readlink(path):
            now[0] = 100.0
            return actual(path)

        with patch.object(SUBJECT.os, "readlink", readlink):
            self.refused("deadline", EXPIRED, lambda: SUBJECT._staged_link(root, "l", 50))

    def test_expired_walk_of_an_empty_tree(self):
        root = self.scratch()
        self.refused("deadline", EXPIRED, lambda: SUBJECT._staged_inventory(root, 1))

    def test_expiry_between_two_entries(self):
        root = self.scratch()
        write(root / "a", b"x")
        now, actual = self.clock(), os.scandir

        def scandir(path):
            entries = actual(path)
            now[0] = 100.0
            return entries

        with patch.object(SUBJECT.os, "scandir", scandir):
            self.refused("deadline", EXPIRED, lambda: SUBJECT._staged_inventory(root, 50))


if __name__ == "__main__":
    unittest.main()
