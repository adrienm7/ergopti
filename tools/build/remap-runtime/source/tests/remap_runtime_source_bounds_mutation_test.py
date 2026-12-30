# tools/build/remap-runtime/source/tests/remap_runtime_source_bounds_mutation_test.py
"""Read bounds, pinned identities and closed inventories of the owned source projection.

Covers: Pins, ReadBounds, Names, Assembly.
"""

import dataclasses
import json
import sys
import time
import unittest
from pathlib import Path
from unittest.mock import patch
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import (
    Base,
    LIFECYCLE,
    LOWER,
    PEER,
    REAL,
    REPOSITORY,
    SRC,
    SUBJECT,
    TIMEOUT,
    original,
    sha,
    write,
)
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401
from repo_paths import rel  # noqa: E402


# The largest source leaf any capture accepts.
LIMIT = 8 * 1024 * 1024
BOUND = "Retained source descriptor differs or exceeds its bound"
EXPIRED = "The original absolute source deadline expired"
CONSTANTS = SRC + "/share/constants.hpp"


def oversize(path):
    """Make one existing file exactly one byte larger than any accepted leaf."""
    with open(path, "r+b") as stream:
        stream.truncate(LIMIT + 1)


class Pins(unittest.TestCase):
    def test_every_preimage_is_a_full_sha256(self):
        for name in (
            "STREAM_INPUTS",
            "OWNED_INVENTORY_INPUTS",
            "AUTH_VENDOR_ORIGINAL_PREIMAGES",
            "VHD_ORIGINAL_INPUTS",
        ):
            for path, digest in REAL[name]:
                with self.subTest(scope=name, path=path):
                    self.assertRegex(digest, r"\A[0-9a-f]{64}\Z")
        for _, name, digest, _ in REAL["VIRTUAL_HID_DRIVER_RESOURCES"]:
            with self.subTest(resource=name):
                self.assertRegex(digest, r"\A[0-9a-f]{64}\Z")

    def test_driver_package_is_the_released_one(self):
        manifest = REPOSITORY / rel("ergoptia.macos") / "vendor/remap-runtime/manifest.json"
        released = json.loads(manifest.read_text(encoding="utf-8"))
        text = json.dumps(released)
        _, name, digest, size = REAL["VIRTUAL_HID_DRIVER_RESOURCES"][0]
        self.assertIn(name, text)
        self.assertIn(digest, text)
        self.assertIn(str(size), text)

    def test_checked_out_sdk_supplier_is_the_pinned_one(self):
        with patch.multiple(SUBJECT, **REAL):
            rows = SUBJECT.capture_sdk_dependencies(REPOSITORY, time.monotonic() + TIMEOUT)
        self.assertEqual(len(rows), 54)


class ReadBounds(Base):
    def test_oversized_dependencies(self):
        for capture, name in (
            (SUBJECT.capture_dependencies, "DEPENDENCIES"),
            (SUBJECT.capture_vhd_dependencies, "VHD_DEPENDENCIES"),
        ):
            with self.subTest(scope=name):
                oversize(self.keep(S.WORLD.repository / getattr(SUBJECT, name)[0][0]))
                self.refused(
                    "source_changed",
                    BOUND,
                    lambda: capture(S.WORLD.repository, S.WORLD.deadline),
                )
                self.doCleanups()

    def test_oversized_sdk_supplier_and_leaf(self):
        for relative in (
            SUBJECT.SDK_SOURCE_PATH,
            SUBJECT.SDK_SOURCE_PREFIX + S.WORLD.sdk_rows[0][0],
        ):
            with self.subTest(relative=relative):
                oversize(self.keep(S.WORLD.repository / relative))
                self.refused(
                    "source_changed",
                    BOUND,
                    lambda: SUBJECT.capture_sdk_dependencies(S.WORLD.repository, S.WORLD.deadline),
                )
                self.doCleanups()

    def test_oversized_sdk_original_refuses_before_composition(self):
        oversize(self.keep(S.WORLD.upstream / S.WORLD.upstream_rows[0]))
        with patch.object(SUBJECT, "_compose_sdk_outputs") as compose:
            self.refused(
                "source_changed",
                BOUND,
                lambda: SUBJECT.prepare_sdk_owned_source(
                    S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline
                ),
            )
        compose.assert_not_called()

    def test_sdk_original_grown_after_capture(self):
        projection = S.SDK_PROJECTION
        oversize(self.keep(S.WORLD.upstream / S.WORLD.upstream_rows[0]))
        self.refused(
            "source_changed",
            BOUND,
            lambda: SUBJECT._compose_sdk_outputs(projection, S.WORLD.deadline),
        )

    def test_retained_input_grown_before_publication(self):
        projection = S.PROJECTION
        oversize(self.keep(S.WORLD.upstream / LIFECYCLE))
        self.refused(
            "source_changed",
            BOUND,
            lambda: SUBJECT.revalidate_owned_source(projection, S.WORLD.deadline),
        )


class Names(Base):
    """Each retained dependency runs as its own registered module."""

    def forget(self, *names):
        for name in names:
            sys.modules.pop(name, None)

    def registered(self, name, relative):
        self.assertIn(name, sys.modules)
        self.assertEqual(sys.modules[name].__file__, relative)

    def dependency(self, name):
        return rel("tools.build") + "/remap-runtime/" + name

    def assemble_vhd(self):
        return SUBJECT._assemble_vhd_outputs(
            S.WORLD.originals, S.PROJECTION.dependencies, S.WORLD.deadline
        )

    def test_assembly_modules(self):
        wanted = {
            "fixed_owned_source_provider": self.dependency("remap_runtime_patch.py"),
            "hs274_raw_patch": rel("tools", "diagnostics", "hs274/native/hs274_raw_patch.py"),
            "fixed_owned_producer": self.dependency("remap_runtime_producer.py"),
            "fixed_owned_source_stream": rel(
                "tools", "diagnostics", "hs274/native/hs274_stream_patch.py"
            ),
            "fixed_owned_source_transport": self.dependency("remap_runtime_auth_transport.py"),
            "fixed_official_vhd_source_transport": self.dependency(
                "virtual-device/remap_runtime_vhd_transport.py"
            ),
            "fixed_owned_inventory_producer": self.dependency("remap_runtime_producer.py"),
        }
        self.forget(*wanted)
        self.assemble_vhd()
        for name, relative in wanted.items():
            with self.subTest(name=name):
                self.registered(name, relative)

    def test_preparation_and_revalidation_providers(self):
        seen = []

        class Rows(list):
            def __iter__(self):
                seen.append(sys._getframe(1).f_globals["__name__"])
                return super().__iter__()

        with patch.object(S.WORLD, "inventory_rows", Rows(S.WORLD.inventory_rows)):
            SUBJECT.prepare_owned_source(S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline)
        self.assertEqual(
            seen, ["fixed_owned_source_provider", "fixed_owned_source_revalidation_provider"]
        )

    def test_sdk_supplier_modules(self):
        names = (
            "fixed_owned_sdk_source_supplier",
            "fixed_owned_sdk_projection",
            "fixed_owned_sdk_preparation",
        )
        self.forget(*names)
        SUBJECT.prepare_sdk_owned_source(S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline)
        for name in names:
            with self.subTest(name=name):
                self.registered(name, SUBJECT.SDK_SOURCE_PATH)


class Assembly(Base):
    def originals(self):
        excluded = {path for path, _ in SUBJECT.VHD_ORIGINAL_INPUTS}
        return {path: data for path, data in S.WORLD.originals.items() if path not in excluded}

    def assemble(self, originals=None, deadline=None):
        return SUBJECT._assemble_outputs(
            originals or self.originals(),
            S.PROJECTION.dependencies[:35],
            deadline or S.WORLD.deadline,
        )

    def hooked(self, hooks):
        """Replace named functions of the retained modules as each is loaded."""
        actual = SUBJECT.load_fixed

        def load(name, input_file):
            module = actual(name, input_file)
            for function, wrapper in hooks.items():
                if hasattr(module, function):
                    setattr(module, function, wrapper(getattr(module, function)))
            return module

        return patch.object(SUBJECT, "load_fixed", load)

    def expiring(self, trigger, watched):
        """Let the clock run out inside `trigger` and record calls of `watched`."""
        now, ran = [0.0], []

        def expire(function):
            def wrapped(*args):
                now[0] = 100.0
                return function(*args)

            return wrapped

        def record(function):
            def wrapped(*args):
                ran.append(function)
                return function(*args)

            return wrapped

        hooks = {name: record for name in watched}
        hooks[trigger] = expire
        with patch.object(SUBJECT.time, "monotonic", lambda: now[0]), self.hooked(hooks):
            self.refused("deadline", EXPIRED, lambda: self.assemble(deadline=50))
        return ran

    def test_expiry_stops_the_next_transform(self):
        stream = ("stream_monitor", "owned_stream_shutdown", "stream_socket_ops")
        self.assertEqual(self.expiring("assemble_auth_link_dependencies", stream), [])
        inventory = ("owned_inventory_service_monitor", "owned_inventory_hid_manager")
        self.assertEqual(self.expiring("owned_idle_core_project", inventory), [])

    def test_expiry_during_the_last_step_refuses_the_result(self):
        self.expiring("owned_stream_runtime", ())

    def test_an_input_without_a_transform_is_not_ignored(self):
        row = ((CONSTANTS, sha(original(CONSTANTS))),)
        for name in ("STREAM_INPUTS", "OWNED_INVENTORY_INPUTS"):
            with self.subTest(scope=name):
                with patch.object(SUBJECT, name, getattr(SUBJECT, name) + row):
                    with self.assertRaises(ValueError):
                        self.assemble()

    def test_closed_output_inventory(self):
        message = (
            "Complete actual owned output inventory differs from the fixed original "
            "61 leaves plus one queue fence"
        )

        def swapped(function):
            def wrapped(rows, header, deadline):
                result = function(rows, header, deadline)
                del result[PEER]
                result["stray"] = b"x"
                return result

            return wrapped

        def mutable(function):
            def wrapped(rows, deadline):
                result = function(rows, deadline)
                first = next(iter(result))
                result[first] = bytearray(result[first])
                return result

            return wrapped

        for hooks in (
            {"assemble_owned_auth_transport": swapped},
            {"assemble_auth_link_dependencies": mutable},
        ):
            with self.subTest(hook=next(iter(hooks))), self.hooked(hooks):
                self.refused("inventory", message, self.assemble)

    def test_a_63rd_output_is_refused(self):
        extra = "vendor/extra.hpp"
        originals = dict(self.originals(), **{extra: original(extra)})
        rows = SUBJECT.AUTH_VENDOR_ORIGINAL_PREIMAGES + ((extra, sha(original(extra))),)
        with patch.object(SUBJECT, "AUTH_VENDOR_ORIGINAL_PREIMAGES", rows):
            with self.assertRaises(SUBJECT.SourceRefusal) as caught:
                self.assemble(originals)
        self.assertEqual(caught.exception.code, "inventory")

    def test_broker_step_conserves_the_auth_scope(self):
        actual = SUBJECT._assemble_outputs

        def renamed(*args):
            return tuple(("moved" if path == LOWER else path, data) for path, data in actual(*args))

        with patch.object(SUBJECT, "_assemble_outputs", renamed):
            self.refused(
                "inventory",
                "Original auth conserved scope differs",
                lambda: SUBJECT._assemble_vhd_outputs(
                    S.WORLD.originals, S.PROJECTION.dependencies, S.WORLD.deadline
                ),
            )

    @unittest.skipIf(
        sys.version_info < (3, 13), "the standard library tells a loop of links another way"
    )
    def test_redirected_root_and_leaf(self):
        root = self.scratch()
        (root / "loop").symlink_to("loop")
        self.refused(
            "unsafe_path",
            "Actual source root is unavailable",
            lambda: SUBJECT.root_identity(root / "loop"),
        )
        (root / "dangling").symlink_to("absent")
        self.refused(
            "unsafe_path",
            "Actual source input is unavailable",
            lambda: SUBJECT.read_input(root, "dangling", 9, S.WORLD.deadline),
        )

    def test_leaf_removed_at_the_end_of_the_read(self):
        root = self.scratch()
        write(root / "b", b"bytes")
        actual, calls = Path.resolve, []

        def resolve(path, strict=False):
            if path == root / "b":
                calls.append(path)
                if len(calls) == 2:
                    path.unlink()
            return actual(path, strict=strict)

        with patch.object(Path, "resolve", resolve):
            self.refused(
                "unsafe_path",
                "Actual source input is unavailable",
                lambda: SUBJECT.read_input(root, "b", 9, S.WORLD.deadline),
            )

    def test_expiry_during_the_read(self):
        root = self.scratch()
        write(root / "b", b"bytes")
        now = [0.0]
        actual = Path.resolve

        def resolve(path, strict=False):
            now[0] += 30.0
            return actual(path, strict=strict)

        with patch.object(SUBJECT.time, "monotonic", lambda: now[0]):
            with patch.object(Path, "resolve", resolve):
                self.refused("deadline", EXPIRED, lambda: SUBJECT.read_input(root, "b", 9, 50))

    def test_revalidation_reports_expiry_first(self):
        stale = dataclasses.replace(S.PROJECTION, repository_identity=())
        self.refused("deadline", EXPIRED, lambda: SUBJECT.revalidate_owned_source(stale, 1))


if __name__ == "__main__":
    unittest.main()
