# tools/diagnostics/macos/hammerspoon/tests/hs_native_bootstrap_probe_product_mutation_test.py
"""Bound every receipt read and bind a measurement to the installed product."""

import sys
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_native_bootstrap_probe as probe
import hs_native_bootstrap_probe_test as model

REGULAR = "A native bootstrap receipt is not its owned regular file"
# The digest of the fixed tree below; a receipt taken earlier stays comparable.
TREE_DIGEST = "1c3e20a638ffe3d959d1ad452e0acbabca3435b7e2b33096f464673287af856e"


class Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def refused(self, message, action, kind=ValueError):
        with self.assertRaises(kind) as caught:
            action()
        self.assertEqual(str(caught.exception), message)


class Receipts(Case):
    def test_a_receipt_may_reach_eight_mebibytes_and_no_more(self):
        path = self.root / "r.json"
        path.write_bytes(b"{}".ljust(8 * 1024 * 1024))
        self.assertEqual(probe.read_receipt(path), {})
        path.write_bytes(b"{}".ljust(8 * 1024 * 1024 + 1))
        self.refused(
            "A native bootstrap receipt exceeds its bounded inventory",
            lambda: probe.read_receipt(path),
        )

    def test_a_device_or_a_swapped_file_is_not_the_owned_receipt(self):
        self.refused(REGULAR, lambda: probe.read_receipt(Path("/dev/null")))
        path, other = self.root / "r.json", self.root / "other.json"
        path.write_text("{}")
        other.write_text("{}")
        swapped = os.lstat(other)
        with mock.patch.object(Path, "lstat", lambda _: swapped):
            self.refused(REGULAR, lambda: probe.read_receipt(path))

    def test_publication_is_utf8_lines_from_a_hidden_sibling(self):
        destination = self.root / "admit.json"
        sources = []
        link = os.link

        def observe(source, target):
            sources.append(Path(source).name)
            link(source, target)

        with mock.patch.object(probe.os, "link", observe):
            probe.publish(destination, {"text": "é"})
        self.assertEqual(destination.read_bytes(), '{"text": "é"}\n'.encode())
        self.assertTrue(sources[0].startswith(".admit.json."), sources)

    def test_a_timeout_names_no_command(self):
        self.assertEqual(
            probe.bounded_refusal(subprocess.TimeoutExpired(["x"], 1)),
            "TimeoutExpired: the owned native bootstrap command exceeded its unchanged deadline",
        )

    def test_each_karabiner_variant_has_ten_seconds(self):
        self.assertEqual(probe.KARABINER_FEATURE_TIMEOUT_SECONDS, 80)


class Progress(Case):
    def progress(self, raw):
        path = self.root / "progress"
        path.write_bytes(raw)
        return probe.karabiner_progress(path)

    def summary(self, timings):
        return f"Karabiner variants completed: {len(timings)}/8; elapsed_ms={timings}"

    def test_a_missing_file_is_no_variant(self):
        self.assertEqual(
            probe.karabiner_progress(self.root / "absent"), "Karabiner variants completed: 0/8"
        )

    def test_counting_stops_at_the_first_unreadable_row(self):
        good = b'{"elapsed_ms": 1}\n'
        for row in (b"[1]", b'{"elapsed_ms": "2"}', b"{}", b"\xff"):
            with self.subTest(row=row):
                self.assertEqual(self.progress(good + row + b"\n" + good), self.summary([1]))

    def test_only_the_first_four_kibibytes_are_read(self):
        row = b'{"elapsed_ms": 1}'.ljust(1023) + b"\n"
        self.assertEqual(self.progress(row * 3 + row), self.summary([1] * 4))
        shifted = row * 3 + b'{"elapsed_ms": 1}'.ljust(1008) + b"\n" + b'{"elapsed_ms": 12}'
        self.assertEqual(self.progress(shifted), self.summary([1] * 4))
        one_over = row * 3 + b'{"elapsed_ms": 1}'.ljust(1006) + b"\n" + b'{"elapsed_ms": 12}'
        self.assertEqual(len(one_over), 4097)
        self.assertEqual(self.progress(one_over), self.summary([1] * 4))


class Product(Case):
    def fixture(self):
        return model.NativeFixture(self.root)

    def product(self, fixture, executable=None):
        return probe.installed_product(
            fixture.app, model.DOMAIN, fixture.run, executable=executable
        )

    def test_the_two_module_roots(self):
        base = (self.root / "Contents/Resources" / rel("ergoptia.macos")).parent
        self.assertEqual(probe.module_roots(self.root), (base / "macos", base / "common"))

    def test_the_installed_executable_and_its_signature_command(self):
        fixture = self.fixture()
        self.assertEqual(self.product(fixture)["executable"], str(fixture.executable))
        arguments, options = fixture.calls[-1]
        self.assertEqual(arguments[0], "/usr/bin/codesign")
        self.assertEqual(options, {"capture_output": True, "timeout": 30})

    def test_a_product_without_its_module_owners_is_refused(self):
        message = "The installed product lacks its native module owners"
        fixture = self.fixture()
        macos, shared = probe.module_roots(fixture.app)
        shared.rmdir()
        self.refused(message, lambda: self.product(fixture), RuntimeError)
        shared.mkdir()
        (macos / "init.lua").unlink()
        self.refused(message, lambda: self.product(fixture), RuntimeError)

    def test_a_receipt_drifting_from_its_validator_is_refused(self):
        fixture = self.fixture()
        with mock.patch.object(probe, "PRODUCT_FIELDS", {"executable"}):
            self.refused(
                "The installed product receipt drifted from its validator",
                lambda: self.product(fixture),
                RuntimeError,
            )

    def test_the_tree_digest_is_stable_and_records_links_as_links(self):
        macos, shared = probe.module_roots(self.root)
        (macos / "sub").mkdir(parents=True)
        shared.mkdir()
        (macos / "init.lua").write_text("a")
        (macos / "twin.lua").write_text("a")
        (macos / "sub/b.lua").write_text("b")
        (macos / "linked").symlink_to("sub")
        (shared / "alias.lua").symlink_to("../macos/init.lua")
        digest = probe.module_tree_sha256(self.root)
        self.assertEqual(digest, TREE_DIGEST)
        (shared / "alias.lua").unlink()
        (shared / "alias.lua").symlink_to("../macos/twin.lua")
        self.assertNotEqual(probe.module_tree_sha256(self.root), digest)


if __name__ == "__main__":
    unittest.main()
