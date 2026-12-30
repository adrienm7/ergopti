"""Small refusals of the PAC preparation, the daemon reference and the Karabiner identity."""

import contextlib
import hashlib
import io
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "remap-runtime/virtual-device/tests"))
import generate_vhd_daemon_report_reference_mutation_test as vhd

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "macos"))
import karabiner_manifest_mutation_test as karabiner

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "release"))
import prepare_network_pac_sources_mutation_test as pac


class PacSources(unittest.TestCase):
    setUp = pac.Preparation.setUp
    write = pac.Preparation.write
    pack = pac.Preparation.pack
    generate = pac.Preparation.generate

    def test_helpers_that_are_not_utf8_leave_no_output(self):
        self.write(pac.HELPERS, b"\xff")
        with self.assertRaises(UnicodeDecodeError):
            self.generate()
        self.assertFalse(self.output.exists())

    def test_a_configuration_that_is_not_utf8_is_reported_as_such(self):
        members = dict(pac.MEMBERS)
        members["duktape-2.7.0/src/duk_config.h"] = b"\xff"
        self.pack(members)
        with self.assertRaises(UnicodeDecodeError):
            self.generate()


class DaemonReference(unittest.TestCase):
    generate = vhd.Projection.generate

    def test_only_a_whole_catalogue_row_names_a_leaf(self):
        rows = vhd.row(vhd.PLIST, 1, "a" * 64) + vhd.row(vhd.BINARY, 2, "b" * 64)
        other = f'  "other"{vhd.PLIST}": (false, 3, "{"c" * 64}"),\n'
        self.assertEqual(self.generate(rows), self.generate(rows + other).replace(
            hashlib.sha256((rows + other).encode()).hexdigest().encode(),
            hashlib.sha256(rows.encode()).hexdigest().encode(),
        ))  # fmt: skip

    def test_importing_the_projection_writes_nothing(self):
        written = []
        spec = vhd.importlib.util.spec_from_file_location("vhd_imported", vhd.TOOL)
        imported = vhd.importlib.util.module_from_spec(spec)
        with (
            mock.patch.object(Path, "write_bytes", lambda *a: written.append(a)),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            spec.loader.exec_module(imported)
        self.assertEqual(written, [])


class Karabiner(unittest.TestCase):
    setUp = karabiner.Manifest.setUp
    read = karabiner.Manifest.read
    refused = karabiner.Manifest.refused
    refused_document = karabiner.Manifest.refused_document

    def test_an_address_without_a_path_is_refused_as_an_address(self):
        self.refused(karabiner.URL, source_url="https://example.org")


if __name__ == "__main__":
    unittest.main()
