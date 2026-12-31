"""Receive the daemon report reference projection from literal catalogue rows."""

import hashlib
import importlib.util
import runpy
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import FORMER_STEM, HERE, ROOT, rel

TOOL = HERE / "remap-runtime/virtual-device/generate_vhd_daemon_report_reference.py"
SPEC = importlib.util.spec_from_file_location("vhd_reference", TOOL)
REFERENCE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(REFERENCE)

DAEMON = (
    "/Library/Application Support/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/"
    "Applications/Karabiner-VirtualHIDDevice-Daemon.app"
)
PLIST = DAEMON[1:] + "/Contents/Info.plist"
BINARY = DAEMON[1:] + "/Contents/MacOS/Karabiner-VirtualHIDDevice-Daemon"
CHECKED_IN = ROOT / (
    f"{rel('ergoptia.macos')}/launcher/Sources/{FORMER_STEM}/"
    "OwnedVirtualHIDDaemonReportReference.swift"
)


def row(path, size, digest):
    return f'  "{path}": (false, {size}, "{digest}"),\n'


class Projection(unittest.TestCase):
    def generate(self, text):
        data = text.encode()
        with mock.patch.object(REFERENCE, "SOURCE_SHA256", hashlib.sha256(data).hexdigest()):
            return REFERENCE.generate(data)

    def test_exact_two_rows_project(self):
        output = self.generate(row(PLIST, 12, "a" * 64) + row(BINARY, 345, "b" * 64))
        lines = output.decode().splitlines()
        self.assertIn(f'\t\t"{PLIST}": (false, 12, "{"a" * 64}"),', lines)
        self.assertIn(f'\t\t"{BINARY}": (false, 345, "{"b" * 64}"),', lines)
        self.assertIn(f'\tstatic let daemon = "{DAEMON}"', lines)
        self.assertIn(f'\tstatic let daemonExecutable = "/{BINARY}"', lines)

    def test_missing_or_duplicated_leaf_is_refused(self):
        good = row(PLIST, 1, "a" * 64)
        for text in (good, good + good + row(BINARY, 2, "b" * 64)):
            with self.assertRaisesRegex(ValueError, "^daemon catalogue leaf is not unique$"):
                self.generate(text)

    def test_other_catalogue_bytes_are_refused(self):
        with self.assertRaisesRegex(ValueError, "^original immutable daemon catalogue differs$"):
            REFERENCE.generate(b"other")

    def test_the_checked_in_swift_is_the_exact_projection(self):
        # The committed Swift file was reviewed with its source catalogue.
        self.assertEqual(REFERENCE.generate(REFERENCE.SOURCE.read_bytes()), CHECKED_IN.read_bytes())
        self.assertEqual(REFERENCE.OUTPUT, CHECKED_IN)

    def test_command_writes_only_the_reference(self):
        written = []
        with mock.patch.object(
            Path, "write_bytes", lambda path, data: written.append((path, data))
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(written, [(CHECKED_IN, CHECKED_IN.read_bytes())])


if __name__ == "__main__":
    unittest.main()
