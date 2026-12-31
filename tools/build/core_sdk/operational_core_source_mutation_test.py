"""The fixed SDK source issuer, against a private stand-in build owner."""

import hashlib
import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import BUILD, HERE

CORE = HERE / "core_sdk"
SPEC = importlib.util.spec_from_file_location(
    "operational_source", CORE / "operational_core_source.py"
)
SOURCE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SOURCE)

OWNER_NAME = "fixed_sdk_source_original_build_owner"
STAND_IN = """
SOURCE_FACTORY_SHA256 = "factory-digest"
LOG = []
LOADS = []


class StagedSource:
    def __init__(self, repository):
        import types

        self.projection = types.SimpleNamespace(repository=repository)


class Factory:
    StagedSource = StagedSource
    dependencies = [("suppliers",)]

    def capture_sdk_dependencies(self, repository, deadline):
        LOG.append(("capture", repository, deadline))
        return self.dependencies.pop(0) if len(self.dependencies) > 1 else self.dependencies[0]

    def load_fixed(self, name, supplier):
        LOG.append(("load", name, supplier))
        import types

        return types.SimpleNamespace(ROWS=("row",))

    def prepare_sdk_owned_source(self, repository, pristine, deadline):
        LOG.append(("prepare", repository, pristine, deadline))
        return "projection"

    def current_staged_source(self, image, deadline):
        LOG.append(("current", image, deadline))

    def _staged_expectations(self, projection, deadline):
        LOG.append(("expectations", projection, deadline))
        return {"b": (0o644, "2"), "a": (0o755, "1")}


FACTORY = Factory()


def check_deadline(deadline):
    LOG.append(("deadline", deadline))


def _source_factory():
    return FACTORY


def materialize_owned_source(projection, owner, deadline):
    LOG.append(("materialize", projection, owner, deadline))
    return "image"
"""


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.repository = Path(owner.name).resolve()
        self.build = self.repository / f"{BUILD}/remap-runtime/remap_runtime_build.py"
        self.build.parent.mkdir(parents=True)
        self.write(STAND_IN)
        for name, value in (
            ("_BUILD", None),
            ("_BUILD_INPUT", None),
            ("FACTORY_SHA", "factory-digest"),
        ):
            patcher = mock.patch.object(SOURCE, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.addCleanup(sys.modules.pop, OWNER_NAME, None)

    def write(self, text):
        self.build.write_text(text)
        patcher = mock.patch.object(SOURCE, "BUILD_SHA", hashlib.sha256(text.encode()).hexdigest())
        patcher.start()
        self.addCleanup(patcher.stop)

    def refused(self, reason, call, *arguments):
        with self.assertRaises(RuntimeError) as caught:
            call(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Load(Base):
    def test_identity_fields(self):
        fact = self.build.lstat()
        self.assertEqual(
            SOURCE.input_identity(fact),
            (
                fact.st_dev,
                fact.st_ino,
                fact.st_uid,
                fact.st_mode,
                fact.st_nlink,
                fact.st_size,
                fact.st_mtime_ns,
                fact.st_ctime_ns,
            ),
        )
        self.assertEqual(SOURCE.digest(b"x"), hashlib.sha256(b"x").hexdigest())

    def test_one_issuer_is_loaded_and_cached(self):
        first = SOURCE._load_build(self.repository, 5.0)
        build, factory, path, before, data = first
        self.assertIs(build, sys.modules[OWNER_NAME])
        self.assertEqual(build.__file__, str(self.build))
        self.assertIs(factory, build.FACTORY)
        self.assertEqual((path, data), (self.build, self.build.read_bytes()))
        self.assertEqual(before.st_ino, self.build.lstat().st_ino)
        self.assertEqual(build.LOG, [("deadline", 5.0)])
        self.assertIs(SOURCE._load_build(str(self.repository), 6.0)[0], build)

    def test_a_replaced_owner_is_refused_after_caching(self):
        SOURCE._load_build(self.repository, 5.0)
        os.utime(self.build, ns=(1, 1))
        self.refused(
            "Original SDK build owner incarnation changed", SOURCE._load_build, self.repository, 5.0
        )

    def test_redirections_and_shapes(self):
        moved = self.build.with_name("real.py")
        self.build.rename(moved)
        with self.assertRaises(FileNotFoundError):
            SOURCE._load_build(self.repository, 1.0)
        self.build.symlink_to(moved)
        self.refused("Build owner redirects", SOURCE._load_build, self.repository, 1.0)
        self.build.unlink()
        self.build.mkdir()
        self.refused("Build owner redirects", SOURCE._load_build, self.repository, 1.0)
        self.build.rmdir()
        shape = "Build owner is not one ordinary owned input"
        moved.rename(self.build)
        os.link(self.build, moved)
        self.refused(shape, SOURCE._load_build, self.repository, 1.0)
        moved.unlink()
        with mock.patch.object(SOURCE.os, "getuid", return_value=os.getuid() + 1):
            self.refused(shape, SOURCE._load_build, self.repository, 1.0)
        self.write("")
        self.refused(shape, SOURCE._load_build, self.repository, 1.0)

    def test_size_bound_is_eight_mebibytes(self):
        padding = 8 * 1024 * 1024 - len(STAND_IN) - 1
        self.write(STAND_IN + "#" + "x" * padding)
        SOURCE._load_build(self.repository, 1.0)
        self.write(STAND_IN + "#" + "x" * (padding + 1))
        self.refused(
            "Build owner is not one ordinary owned input", SOURCE._load_build, self.repository, 1.0
        )

    def test_changed_bytes_and_factory_are_refused(self):
        self.build.write_text(STAND_IN + "\n")
        self.refused("Fixed SDK build owner changed", SOURCE._load_build, self.repository, 1.0)
        self.write(STAND_IN)
        with mock.patch.object(SOURCE, "FACTORY_SHA", "other"):
            self.refused(
                "Different fixed SDK source factory", SOURCE._load_build, self.repository, 1.0
            )

    def test_change_during_loading_is_refused(self):
        self.write(STAND_IN + f"\nimport os\nos.utime({str(self.build)!r}, ns=(1, 1))\n")
        self.refused(
            "SDK build owner changed while loading", SOURCE._load_build, self.repository, 1.0
        )


class Pins(unittest.TestCase):
    def test_the_pins_are_the_committed_owners(self):
        for name, pin in (
            ("remap-runtime/remap_runtime_build.py", SOURCE.BUILD_SHA),
            ("remap-runtime/source/remap_runtime_source.py", SOURCE.FACTORY_SHA),
        ):
            self.assertEqual(hashlib.sha256((HERE / name).read_bytes()).hexdigest(), pin, name)


class Races(Base):
    def test_a_touch_after_the_read_is_refused(self):
        real = Path.read_bytes

        def read(path):
            data = real(path)
            if path == self.build:
                os.utime(path, ns=(1, 1))
            return data

        with mock.patch.object(Path, "read_bytes", read):
            self.refused("Fixed SDK build owner changed", SOURCE._load_build, self.repository, 1.0)

    def test_other_bytes_with_the_same_identity_are_refused(self):
        real = Path.read_bytes
        reads = []

        def read(path):
            if path == self.build:
                reads.append(1)
                if len(reads) == 2:
                    return b"other"
            return real(path)

        with mock.patch.object(Path, "read_bytes", read):
            self.refused(
                "SDK build owner changed while loading", SOURCE._load_build, self.repository, 1.0
            )

    def test_a_one_byte_owner_has_an_ordinary_shape(self):
        self.write("1")
        with self.assertRaises(AttributeError):
            SOURCE._load_build(self.repository, 1.0)


class Issue(Base):
    def test_rows_come_from_the_sealed_supplier(self):
        self.assertEqual(SOURCE.rows(self.repository, 9.0), ("row",))
        build = sys.modules[OWNER_NAME]
        self.assertEqual(
            build.LOG,
            [
                ("deadline", 9.0),
                ("capture", self.repository, 9.0),
                ("load", "fixed_sdk_receiving_source_roster", "suppliers"),
                ("capture", self.repository, 9.0),
                ("deadline", 9.0),
            ],
        )
        build.FACTORY.dependencies = [("first",), ("second",)]
        self.refused(
            "Fixed SDK source supplier changed while loading", SOURCE.rows, self.repository, 9.0
        )

    def test_prepare_materializes_the_factory_projection(self):
        image = SOURCE.prepare(str(self.repository), "/pristine", "/owner", 3.0)
        self.assertEqual(image, "image")
        self.assertEqual(
            sys.modules[OWNER_NAME].LOG[1:],
            [
                ("prepare", self.repository, Path("/pristine"), 3.0),
                ("materialize", "projection", Path("/owner"), 3.0),
                ("current", "image", 3.0),
            ],
        )

    def test_current_and_inventory_require_the_issued_image(self):
        self.refused("Original SDK source issuer is absent", SOURCE.current, object(), 1.0)
        build = SOURCE._load_build(self.repository, 1.0)[0]
        self.refused("No original factory-issued SDK image", SOURCE.current, object(), 1.0)
        image = build.StagedSource(self.repository)
        build.LOG.clear()
        self.assertIsNone(SOURCE.current(image, 2.0))
        self.assertIs(SOURCE.build_owner(image, 2.0), build)
        self.assertIn(("current", image, 2.0), build.LOG)
        build.LOG.clear()
        self.assertEqual(SOURCE.inventory(image, 4.0), (("a", 0o755, "1"), ("b", 0o644, "2")))
        self.assertIn(("current", image, 4.0), build.LOG)
        self.assertIn(("expectations", image.projection, 4.0), build.LOG)


if __name__ == "__main__":
    unittest.main()
