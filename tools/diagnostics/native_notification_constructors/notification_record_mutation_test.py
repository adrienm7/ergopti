# tools/diagnostics/native_notification_constructors/notification_record_mutation_test.py
"""The census of pinned sources and what the probe publishes while it runs."""

import sys
import json
import signal
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402  (the generated projection)

import notification_probe_mutation_test as probe
import run_native as subject

ROOT = repo_root(Path(subject.__file__))


class Census(unittest.TestCase):
    def test_every_pin_names_one_existing_file(self):
        self.assertEqual([pin for pin in subject.PINS if not (ROOT / pin).is_file()], [])
        self.assertEqual(len(set(subject.PINS)), len(subject.PINS))

    def test_the_probe_its_owners_and_the_notifier_are_pinned(self):
        here = Path(subject.__file__).resolve().parent
        for path in (
            here / "run_native.py",
            here / "receipt.py",
            here / "fixture.lua",
            here.parent / "native_hs_program_providers/run_native.py",
            here.parent / "macos/processes/macos_owned_process.py",
        ):
            self.assertIn(path.relative_to(ROOT).as_posix(), subject.PINS)
        names = [pin.rsplit("/", 1)[-1] for pin in subject.PINS]
        for name in ("application_notifier.lua", "window_titles.lua", "apps.manifest.json"):
            self.assertIn(name, names)
        self.assertIn("repo_paths.lua", names)

    def test_the_official_source_is_named_by_a_complete_digest(self):
        self.assertRegex(subject.NOTIFY_SOURCE, r"\A[0-9a-f]{64}\Z")


class Flow(unittest.TestCase):
    """The recorded owners of the flow controls, without rerunning those."""

    setUp = probe.Probe.setUp
    fault = probe.Probe.fault
    acquire = probe.Probe.acquire
    owned_tool = probe.Probe.owned_tool
    inventory = probe.Probe.inventory
    ownership = probe.Probe.ownership
    main = probe.Probe.main
    refuses = probe.Probe.refuses
    saved = probe.Probe.saved
    of = probe.Probe.of

    def test_the_output_folder_is_created_whole_and_never_reused(self):
        self.output = self.base / "a" / "b"
        self.assertEqual(self.main(), 0)
        with self.assertRaises(FileExistsError):
            self.main()

    def test_the_graphics_session_is_asked_through_typed_calls(self):
        self.main()
        graphics = self.graphics
        types = subject.ctypes
        self.assertIs(graphics.CGMainDisplayID.restype, types.c_uint32)
        self.assertEqual(graphics.CGDisplayPixelsWide.argtypes, [types.c_uint32])
        self.assertIs(graphics.CGDisplayPixelsWide.restype, types.c_size_t)

    def test_a_download_prepares_the_folder_it_extracts_into(self):
        self.main("--download")
        self.assertTrue((self.output / "official").is_dir())

    def test_a_non_ascii_source_root_reaches_the_fixture_literally(self):
        renamed = self.base / "sourcé"
        self.root.rename(renamed)
        self.root = renamed
        self.main()
        self.assertIn("sourcé", (self.output / "init.lua").read_text(encoding="utf-8"))

    def test_the_interruption_names_the_probe(self):
        caught = []

        def capture_handlers():
            for number in (signal.SIGTERM, signal.SIGINT):
                handler = signal.getsignal(number)
                try:
                    handler(number, None)
                except probe.Interrupted as error:
                    caught.append(str(error))

        real = self.inventory

        def inventory():
            value = real()
            value.await_packet = lambda path, group: capture_handlers()
            return value

        self.inventory = inventory
        self.main()
        self.assertEqual(caught, ["notification_probe_interrupted"] * 2)

    def test_custody_is_published_before_the_persistent_value_is_read_again(self):
        seen = []
        real = self.owned_tool

        def owned_tool(arguments, native, ownership, accepted=(0,)):
            if arguments[0] == "/usr/bin/defaults" and len(self.preference) == 1:
                seen.append((self.output / "physical-group.json").read_text())
            return real(arguments, native, ownership, accepted)

        self.owned_tool = owned_tool
        self.main()
        self.assertTrue(seen[0].endswith("}\n"))
        self.assertEqual(
            json.loads(seen[0]),
            {
                "source_sha": probe.SHA,
                "capabilities": [{"name": "/usr/bin/defaults"}, {"name": "runtime"}],
                "closed": True,
            },
        )

    def test_a_first_retirement_refusal_alone_fails_the_probe(self):
        refusals = []
        real = subject.retire_registered

        def retire(inventory, owners, output):
            done = real(inventory, owners, output)
            refusals.append(done)
            return done and len(refusals) != 1

        with mock.patch.object(subject, "retire_registered", retire):
            self.refuses("native_retirement_refused")
        self.assertEqual(self.saved("failure.json")["reason"], "native_retirement_refused")

    def test_a_lowercase_error_text_is_never_published_as_a_category(self):
        reads = []

        class Sources(list):
            def __bool__(inner):
                return True

            def pop(inner, index=0):
                reads.append(index)
                if len(reads) == 4:
                    raise OSError("private_text")
                return {"a": "1"}

        self.sources = Sources()
        self.refuses("native_probe_failed")


if __name__ == "__main__":
    unittest.main()
