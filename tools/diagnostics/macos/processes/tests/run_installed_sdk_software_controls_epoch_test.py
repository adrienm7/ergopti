#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/run_installed_sdk_software_controls_epoch_test.py
"""Paths, strict resolution and per-suite revalidation of the software controls.

Reuses the fake repository, factory and actors of the mutation test beside this
one; no vendor header is compiled here.
"""

import contextlib
import io
import os
import runpy
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import run_installed_sdk_software_controls as subject
import run_installed_sdk_software_controls_mutation_test as fake

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import rel  # noqa: E402  (the generated projection)


class Constants(unittest.TestCase):
    def test_the_vendor_and_fixture_folders_are_the_repository_ones(self):
        vendor = rel(
            "tools.build", "core_sdk", "source", "vendor", "vendor", "include", "pqrs", "osx"
        )
        self.assertEqual(subject.PREFIX, vendor + "/")
        fixtures = rel("tools", "diagnostics", "fixtures", "installed_sdk")
        self.assertEqual(subject.FIXTURE_PREFIX, fixtures + "/")

    def test_a_missing_folder_is_not_normalized_away(self):
        root = fake.temporary(self)
        fake.publish(root / "a", b"data")
        with self.assertRaises(FileNotFoundError):
            subject.ordinary_input(root / "gone" / ".." / "a", fake.sha(b"data"))

    def test_the_script_entry_point_runs_main(self):
        with (
            mock.patch.object(sys, "argv", ["x"]),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(caught.exception.code, 2)


class Roots(unittest.TestCase):
    """Each given path must exist as written, before its kind is judged."""

    def test_a_missing_root_or_tool_stops_at_its_resolution(self):
        for name in ("repository", "pristine", "compiler", "blocks"):
            with self.subTest(name):
                world = fake.World(self)
                real = getattr(world, name)
                given = world.root / "gone"
                extra = "--blocks-library" if name == "blocks" else "--" + name
                with self.assertRaises(FileNotFoundError):
                    world.run(extra, str(given))
                self.assertTrue(real.exists())
                self.assertEqual(world.events, [])

    def test_the_default_compiler_is_resolved_as_the_search_returned_it(self):
        world = fake.World(self)
        searched = str(world.root / "gone" / ".." / world.default.name)
        with self.assertRaises(FileNotFoundError):
            world.run(which=searched)
        self.assertEqual(world.events, [])

    def test_the_default_compiler_searched_is_the_cxx_driver(self):
        world = fake.World(self)
        # The actors run while the search is still the recording double.
        search = f"__import__({subject.__name__!r}).shutil.which"
        world.actor("cli", 8, f"{search}.assert_called_once_with('c++')")
        status, _ = world.run("--suite", "cli")
        self.assertEqual(status, 0)

    def test_every_suite_can_be_asked_for_by_name(self):
        world = fake.World(self)
        status, output = world.run("--suite", "all")
        self.assertEqual(status, 0)
        self.assertIn(f": {sum(subject.COUNTS.values())}; ", output)


class Epoch(unittest.TestCase):
    """The fixed inputs stay the same before and after every suite."""

    def refused(self, world, message):
        with self.assertRaises(RuntimeError) as caught:
            world.run("--suite", "cli")
        self.assertEqual(str(caught.exception), message)

    def ran(self, world):
        return [event for event in world.events if event[0] == "test"]

    def test_the_provenance_manifest_is_revalidated_with_the_sources(self):
        world = fake.World(self)
        path = world.repository / subject.FIXTURE_PREFIX / "provenance.json"
        world.actor("cli", 8, f"open({str(path)!r}, 'a').write(' ')")
        self.refused(world, "Frozen software input changed")

    def test_a_source_changed_by_the_last_suite_is_refused(self):
        world = fake.World(self)
        path = world.repository / subject.FIXTURE_PREFIX / fake.FIXTURE_NAMES[1]
        world.actor("cli", 8, f"open({str(path)!r}, 'w').write('x')")
        self.refused(world, "Frozen software input changed")
        self.assertEqual(len(self.ran(world)), 8)

    def test_a_source_changed_before_a_suite_stops_it_from_running(self):
        world = fake.World(self)
        path = world.repository / subject.FIXTURE_PREFIX / fake.FIXTURE_NAMES[1]
        factory = world.factory()
        factory.revalidate_owned_source = lambda projection, deadline: path.write_bytes(b"x")
        world.factory = lambda: factory
        self.refused(world, "Frozen software input changed")
        self.assertEqual(self.ran(world), [])

    def test_other_bytes_are_named_before_or_after_the_suite(self):
        for after, message in (
            (False, "Software source changed before execution"),
            (True, "Software source changed while controls executed"),
        ):
            with self.subTest(after=after):
                world = fake.World(self)
                real = subject.ordinary_input
                seen = []

                def ordinary_input(path, digest):
                    data = real(path, digest)
                    seen.append(path)
                    # The first reading of a path freezes it; later ones compare.
                    again = seen.count(path) > (2 if path.name.endswith(".txt") else 1)
                    swap = again and bool(self.ran(world)) is after
                    return data + b"x" if swap else data

                with mock.patch.object(subject, "ordinary_input", ordinary_input):
                    self.refused(world, message)

    def test_a_tool_whose_identity_alone_changed_is_refused(self):
        world = fake.World(self)
        world.actor("cli", 8, f"__import__('os').utime({str(world.blocks)!r}, ns=(1, 1))")
        self.refused(world, "Compiler or Blocks runtime changed while controls executed")
        self.assertEqual(world.blocks.read_bytes(), b"tool")
        self.assertEqual(os.stat(world.blocks).st_mtime_ns, 1)


if __name__ == "__main__":
    unittest.main()
