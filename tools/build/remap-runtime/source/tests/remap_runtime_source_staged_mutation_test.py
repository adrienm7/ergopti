# tools/build/remap-runtime/source/tests/remap_runtime_source_staged_mutation_test.py
"""Decision logic of the owned source projection over a synthetic pinned factory.

Covers: Staged, StagedSDK, Payload.
"""

import dataclasses
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import (
    Base,
    CORE,
    CUS,
    EXECUTABLE,
    LINKS,
    REAL,
    RECIPE_NAMES,
    SRC,
    SUBJECT,
    TEMPLATES,
    sha,
    write,
)
from remap_runtime_source_mutation_fixtures import stage
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401


class Staged(Base):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.root = Path(cls.temporary.name).resolve() / "stage"
        stage(cls.root, S.PROJECTION)
        cls.image = SUBJECT.validate_staged_source(S.PROJECTION, cls.root, S.WORLD.deadline)

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def validate(self, root=None, projection=None):
        return SUBJECT.validate_staged_source(
            projection or S.PROJECTION, str(root or self.root), S.WORLD.deadline
        )

    def current(self, image=None):
        SUBJECT.current_staged_source(image or self.image, S.WORLD.deadline)

    def test_image_retains_every_leaf(self):
        self.assertEqual(self.image.projection, S.PROJECTION)
        self.assertEqual(self.image.root, self.root)
        self.assertEqual(self.image.root_identity, SUBJECT.root_identity(self.root))
        self.assertEqual(len(self.image.files), 4529)
        self.assertEqual([row.path for row in self.image.links], sorted(LINKS))
        paths = [row.path for row in self.image.files]
        self.assertEqual(paths, sorted(paths))
        with self.assertRaises(dataclasses.FrozenInstanceError):
            self.image.root = None
        self.assertFalse(hasattr(self.image, "__dict__"))

    def test_staging_root_must_be_separate(self):
        separate = "Staging must preserve the separate pristine upstream"
        self.refused("unsafe_path", separate, lambda: self.validate(S.WORLD.upstream))
        self.refused("unsafe_path", separate, lambda: self.validate(S.WORLD.upstream / "src"))

    def test_missing_or_extra_leaf(self):
        extra = self.keep(self.root / "extra")
        write(extra, b"x")
        self.refused("inventory", "Staged tree contains missing or extra leaves", self.validate)

    def test_wrong_mode_and_bytes(self):
        tool = self.keep(self.root / EXECUTABLE)
        tool.chmod(0o644)
        self.refused("source_changed", "Actual executable source mode differs", self.validate)
        tool.chmod(0o755)
        plain = self.keep(self.root / "version")
        data = plain.read_bytes()
        plain.chmod(0o744)
        self.refused("source_changed", "Actual executable source mode differs", self.validate)
        plain.chmod(0o644)
        plain.write_bytes(b"other")
        self.refused("source_changed", "Actual full staged source bytes differ", self.validate)
        plain.write_bytes(data)

    def test_unknown_mode(self):
        actual = SUBJECT._staged_expectations

        def odd(projection, deadline=None):
            rows = actual(projection, deadline)
            rows["version"] = ("100600", rows["version"][1])
            return rows

        with patch.object(SUBJECT, "_staged_expectations", odd):
            self.refused("inventory", "Unknown staged source mode", self.validate)

    def test_current_type_owner_and_retained_rows(self):
        self.refused(
            "source_changed",
            "Actual staged image type differs",
            lambda: self.current(S.PROJECTION),
        )
        self.refused(
            "source_changed",
            "Actual staged image type differs",
            lambda: SUBJECT.expected_generated_outputs(S.PROJECTION),
        )
        image = self.image
        self.refused(
            "source_changed",
            "Actual staged source root changed",
            lambda: self.current(dataclasses.replace(image, root_identity=())),
        )
        differs = "Caller staged image inventory differs from genuine source"
        other_file = dataclasses.replace(image.files[0], path="other")
        other_link = dataclasses.replace(image.links[0], path="other")
        for changes in (
            {"files": image.files[1:]},
            {"files": image.files + image.files[:1]},
            {"files": image.files[1:] + (other_file,)},
            {"links": image.links[1:]},
            {"links": image.links + image.links[:1]},
            {"links": image.links[1:] + (other_link,)},
        ):
            self.refused(
                "inventory",
                differs,
                lambda: self.current(dataclasses.replace(image, **changes)),
            )
        changed = "Retained staged descriptor or source bytes changed"
        index = [row.path for row in image.files].index("version")
        row = image.files[index]
        for bad in (
            dataclasses.replace(row, data=b"other"),
            dataclasses.replace(row, identity=row.identity[:3] + (row.identity[3] | 1,)),
            dataclasses.replace(row, identity=row.identity[:-1] + (0,)),
        ):
            files = image.files[:index] + (bad,) + image.files[index + 1 :]
            self.refused(
                "source_changed",
                changed,
                lambda: self.current(dataclasses.replace(image, files=files)),
            )
        link_changed = "Retained staged source link changed"
        first = image.links[0]
        for bad in (
            dataclasses.replace(first, data=b"other"),
            dataclasses.replace(first, identity=()),
        ):
            self.refused(
                "source_changed",
                link_changed,
                lambda: self.current(dataclasses.replace(image, links=(bad,) + image.links[1:])),
            )

    def test_detached_link_bytes_refuse_even_with_current_observation(self):
        first = dataclasses.replace(self.image.links[0], data=b"other")
        image = dataclasses.replace(self.image, links=(first,) + self.image.links[1:])
        actual = SUBJECT._staged_link

        def observe(root, relative, deadline):
            return first if relative == first.path else actual(root, relative, deadline)

        with patch.object(SUBJECT, "_staged_link", observe):
            self.refused(
                "source_changed", "Retained staged source link changed", lambda: self.current(image)
            )

    def test_retained_bytes_must_match_even_when_reread_agrees(self):
        index = [row.path for row in self.image.files].index("version")
        bad = dataclasses.replace(self.image.files[index], data=b"other")
        files = self.image.files[:index] + (bad,) + self.image.files[index + 1 :]
        image = dataclasses.replace(self.image, files=files)
        actual = SUBJECT.read_input

        def read(root, relative, limit, deadline):
            if root == self.root and relative == "version":
                return bad
            return actual(root, relative, limit, deadline)

        with patch.object(SUBJECT, "read_input", read):
            self.refused(
                "source_changed",
                "Retained staged descriptor or source bytes changed",
                lambda: self.current(image),
            )

    def test_root_replaced_during_the_check(self):
        actual = SUBJECT.root_identity
        calls = []

        def identity_(root):
            if root == self.root:
                calls.append(root)
                if len(calls) == 2:
                    return ()
            return actual(root)

        with patch.object(SUBJECT, "root_identity", identity_):
            self.refused(
                "source_changed", "Staged owner changed during currentness check", self.current
            )

    def test_generated_outputs(self):
        generated = dict(SUBJECT.expected_generated_outputs(self.image))
        self.assertEqual(
            generated,
            {path[:-3]: ("template " + path + " 16.3.0").encode() for path in TEMPLATES},
        )
        self.assertEqual(
            [p for p, _ in SUBJECT.expected_generated_outputs(self.image)], sorted(generated)
        )
        directories, _ = SUBJECT._staged_generator_outputs(self.image)
        expected = set()
        for recipe, name in RECIPE_NAMES.items():
            parent = Path(recipe).parent
            expected.update((str(parent / "build"), str(parent / (name + ".xcodeproj"))))
        self.assertEqual(directories, expected)

    def test_owned_outputs_and_build_directories_are_admitted(self):
        path, data = SUBJECT.expected_generated_outputs(self.image)[0]
        output = self.keep(self.root / path)
        write(output, data)
        build = self.root / (str(Path(CUS)) + "/Console.xcodeproj")
        self.addCleanup(shutil.rmtree, build)
        write(build / "project.pbxproj", b"x")
        self.current()
        output.write_bytes(b"other")
        self.refused("source_changed", "Actual version-generated source differs", self.current)

    def test_unowned_and_missing_leaves(self):
        gained = "Actual staged tree gained an unowned source leaf"
        extra = self.keep(self.root / "extra")
        write(extra, b"x")
        self.refused("inventory", gained, self.current)
        extra.unlink()
        actual = SUBJECT._staged_inventory
        with patch.object(
            SUBJECT,
            "_staged_inventory",
            lambda *args: actual(*args) - {"version"},
        ):
            self.refused("inventory", gained, self.current)

    def test_deadline(self):
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT.current_staged_source(self.image, 1),
        )

    def test_recipe_and_template_refusals(self):
        def outputs(changes=None, replacements=None, files=None):
            rows = []
            for row in self.image.files:
                if changes and row.path in changes:
                    if changes[row.path] is None:
                        continue
                    row = dataclasses.replace(row, data=changes[row.path])
                rows.append(row)
            projection = S.PROJECTION
            if replacements is not None:
                projection = dataclasses.replace(S.PROJECTION, replacements=replacements)
            return SUBJECT._staged_generator_outputs(
                dataclasses.replace(self.image, files=tuple(rows), projection=projection)
            )

        recipe = CUS + "project.yml"
        self.refused(
            "inventory",
            "Actual native recipe inventory differs",
            lambda: outputs(replacements=()),
        )
        missing = "Actual native recipe name is missing"
        for data in (b"", b"other: x\n", b"name:x"):
            self.refused("inventory", missing, lambda: outputs({recipe: data}))
        malformed = "Actual native recipe name is malformed"
        for data in (b"name: \n", b"name: a b\n", b"name: a/b\n", "name: é\n".encode()):
            self.refused("inventory", malformed, lambda: outputs({recipe: data}))
        self.refused(
            "inventory",
            "Actual version template inventory differs",
            lambda: outputs({TEMPLATES[0]: None}),
        )


class StagedSDK(Base):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.root = Path(cls.temporary.name).resolve() / "stage"
        stage(cls.root, S.SDK_PROJECTION)
        write(cls.root / (SRC + "/apps/CoreService/observer-project.yml"), b"name: observer\n")

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def setUp(self):
        self.observer = CORE + "observer-project.yml"
        self.resources = []
        rows = []
        for relative, name, _, _ in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]:
            data = ("resource " + relative).encode()
            rows.append((relative, name, sha(data), len(data)))
            self.resources.append((name, data))
        patcher = patch.object(SUBJECT, "VIRTUAL_HID_DRIVER_RESOURCES", tuple(rows))
        patcher.start()
        self.addCleanup(patcher.stop)

    def image(self):
        files, links = [], []
        rows = SUBJECT._staged_expectations(S.SDK_PROJECTION, S.WORLD.deadline)
        for path, (mode, _) in sorted(rows.items()):
            if mode == "120000":
                links.append(SUBJECT._staged_link(self.root, path, S.WORLD.deadline))
            else:
                files.append(SUBJECT.read_input(self.root, path, 8 << 20, S.WORLD.deadline))
        return SUBJECT.StagedSource(
            S.SDK_PROJECTION,
            self.root,
            SUBJECT.root_identity(self.root),
            tuple(files),
            tuple(links),
        )

    def test_sdk_recipes_need_the_observer_recipe(self):
        rows = self.image()
        observer = dataclasses.replace(rows.files[0], path=self.observer, data=b"name: observer\n")
        kept = tuple(r for r in rows.files if r.path != self.observer)
        with_observer = dataclasses.replace(rows, files=kept + (observer,))
        directories, _ = SUBJECT._staged_generator_outputs(with_observer)
        self.assertIn(CORE + "observer.xcodeproj", directories)
        self.refused(
            "inventory",
            "Fixed SDK observer recipe is absent",
            lambda: SUBJECT._staged_generator_outputs(dataclasses.replace(rows, files=kept)),
        )


class Payload(Base):
    """Resource selection over a staged image whose currentness is stubbed."""

    def setUp(self):
        rows, resources = [], []
        for relative, name, _, _ in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]:
            data = ("resource " + relative).encode()
            rows.append((relative, name, sha(data), len(data)))
            resources.append((name, data))
        self.pins = tuple(rows)
        self.resources = tuple(resources)
        self.members = tuple(
            SUBJECT.SealedInput(relative, (0, 0, 0, 0o100644), ("resource " + relative).encode())
            for relative, _, _, _ in rows
        )
        self.image = SUBJECT.StagedSource(S.SDK_PROJECTION, Path("/x"), (), self.members, ())
        self.checked = []
        for name, value in (
            ("VIRTUAL_HID_DRIVER_RESOURCES", self.pins),
            ("current_staged_source", lambda image, deadline: self.checked.append(image)),
        ):
            patcher = patch.object(SUBJECT, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def capture(self, image=None):
        return SUBJECT.capture_virtual_hid_driver_payload(image or self.image, S.WORLD.deadline)

    def current(self, payload):
        SUBJECT.current_virtual_hid_driver_payload(payload, S.WORLD.deadline)

    def test_selects_the_pinned_resources(self):
        payload = self.capture()
        self.assertIs(payload.image, self.image)
        self.assertEqual(payload.files, self.members)
        self.assertEqual(payload.resources, self.resources)
        self.assertEqual(len(self.checked), 2)
        with self.assertRaises(dataclasses.FrozenInstanceError):
            payload.files = ()
        self.assertFalse(hasattr(payload, "__dict__"))

    def test_capture_refusals(self):
        canonical = dataclasses.replace(self.image, projection=S.PROJECTION)
        self.refused("source_changed", "SDK payload source absent", lambda: self.capture(canonical))
        first = self.members[0]
        differs = "Fixed VirtualHID vendor resource differs"
        for bad in (
            None,
            dataclasses.replace(first, data=first.data + b"x"),
            dataclasses.replace(first, data=b"X" * len(first.data)),
            dataclasses.replace(first, identity=(0, 0, 0, 0o100755)),
            SUBJECT.SealedLink(first.path, first.identity, first.data),
        ):
            files = self.members[1:] + (() if bad is None else (bad,))
            image = dataclasses.replace(self.image, files=files)
            self.refused("source_changed", differs, lambda: self.capture(image))

    def test_size_is_checked_independently_of_the_digest(self):
        relative, name, digest, size = self.pins[0]
        with patch.object(
            SUBJECT,
            "VIRTUAL_HID_DRIVER_RESOURCES",
            ((relative, name, digest, size + 1),) + self.pins[1:],
        ):
            self.refused("source_changed", "Fixed VirtualHID vendor resource differs", self.capture)

    def test_currentness_refusals(self):
        payload = self.capture()
        self.current(payload)
        replace = dataclasses.replace
        self.refused("source_changed", "Payload issuer differs", lambda: self.current(object()))
        revoked = replace(payload, image=replace(self.image, projection=S.PROJECTION))
        self.refused("source_changed", "SDK payload revoked", lambda: self.current(revoked))
        roster = "Payload resource roster differs"
        for files in (list(payload.files), payload.files[:1]):
            self.refused(
                "source_changed", roster, lambda: self.current(replace(payload, files=files))
            )
        member = "Original payload member changed"
        equal_copy = replace(payload.files[0])
        for files in ((equal_copy, payload.files[1]), payload.files[::-1]):
            self.refused(
                "source_changed", member, lambda: self.current(replace(payload, files=files))
            )
        self.refused(
            "source_changed",
            "Payload bytes detached",
            lambda: self.current(replace(payload, resources=payload.resources[:1])),
        )
        relative, name, digest, size = self.pins[0]
        for pin in ((relative, name, digest, size + 1), (relative, name, "0" * 64, size)):
            with patch.object(SUBJECT, "VIRTUAL_HID_DRIVER_RESOURCES", (pin,) + self.pins[1:]):
                self.refused("source_changed", member, lambda: self.current(payload))

    def test_executable_or_foreign_member_refuses_after_capture(self):
        first = self.members[0]
        for bad in (
            dataclasses.replace(first, identity=(0, 0, 0, 0o100755)),
            SUBJECT.SealedLink(first.path, first.identity, first.data),
        ):
            files = (bad, self.members[1])
            payload = SUBJECT.StagedVirtualHIDDriverPayload(
                dataclasses.replace(self.image, files=files), files, self.resources
            )
            self.refused(
                "source_changed", "Original payload member changed", lambda: self.current(payload)
            )

    def test_real_resource_pins(self):
        self.assertEqual(
            [(name, size) for _, name, _, size in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]],
            [
                ("Karabiner-DriverKit-VirtualHIDDevice-8.5.0.pkg", 2089117),
                ("org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon.plist", 653),
            ],
        )


if __name__ == "__main__":
    unittest.main()
