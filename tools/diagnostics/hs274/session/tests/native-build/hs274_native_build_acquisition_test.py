# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_acquisition_test.py
"""Acquisition of the pinned tool records what it admitted, or why it refused."""

import io
import json
from pathlib import Path
import stat
import tempfile
import os
import unittest
from unittest.mock import patch
import zipfile
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

METADATA = {
    "id": build.XCODEGEN_ASSET_ID,
    "name": "xcodegen.zip",
    "size": build.XCODEGEN_ARCHIVE_BYTES,
    "digest": "sha256:" + build.XCODEGEN_ARCHIVE_SHA256,
    "browser_download_url": build.XCODEGEN_URL,
}


def tool_zip():
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as handle:
        info = zipfile.ZipInfo("xcodegen/bin/xcodegen")
        info.external_attr = (stat.S_IFREG | 0o755) << 16
        handle.writestr(info, b"tool")
    return buffer.getvalue()


class Acquisition(unittest.TestCase):
    """The network is replaced; size and digest pins are those of a small fixture ZIP."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.owner = Path(directory.name).resolve()
        self.owner.chmod(0o700)
        self.zip = tool_zip()
        self.metadata = {
            **METADATA,
            "size": len(self.zip),
            "digest": "sha256:" + build.digest(self.zip),
        }
        self.raw = json.dumps(self.metadata).encode()
        self.binary_digest = build.digest(b"tool")
        self.calls, self.clock, self.failure = [], 1000.0, {}
        self.after = {}
        for name, value in (
            ("XCODEGEN_ARCHIVE_BYTES", len(self.zip)),
            ("XCODEGEN_ARCHIVE_SHA256", build.digest(self.zip)),
        ):
            patcher = patch.object(build, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def download(self, url, maximum, deadline, metadata=False, **options):
        self.calls.append((url, maximum, deadline, metadata, options))
        stage = "metadata" if metadata else "archive"
        if stage in self.failure:
            raise self.failure[stage]
        return (self.raw if metadata else self.zip), {"stage": stage}

    def acquire(self, **options):
        with (
            patch.object(build, "_download_tool_input", self.download),
            patch.object(build.time, "monotonic", lambda: self.clock),
            patch.object(build, "XCODEGEN_BINARY_SHA256", self.binary_digest),
        ):
            return build.acquire_xcodegen(self.owner, 1100.0, **options)

    def receipt(self, name="xcodegen_acquisition.receipt.json"):
        return json.loads((self.owner / name).read_text(encoding="utf-8"))

    def refused(self, code, message):
        with self.assertRaises(build.NativeBuildError) as caught:
            self.acquire()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        return self.receipt()

    def test_admitted_tool_is_extracted_and_recorded(self):
        binary, record = self.acquire()
        self.assertEqual(binary, self.owner / "xcodegen-package/xcodegen/bin/xcodegen")
        self.assertEqual(binary.read_bytes(), b"tool")
        self.assertEqual((self.owner / "xcodegen-official.zip").read_bytes(), self.zip)
        self.assertEqual(
            record,
            {
                "schema": 1,
                "phase": "xcodegen_acquisition",
                "status": "passed",
                "elapsed_seconds": 0.0,
                "operation": "verified-HTTPS-download-and-ordinary-extraction",
                "child_process_executed": False,
            },
        )
        self.assertEqual(self.receipt(), record)
        self.assertEqual(
            self.receipt("xcodegen_acquisition.begin.json"),
            {"schema": 1, "phase": "xcodegen_acquisition", "status": "pending"},
        )
        self.assertEqual(
            self.receipt("xcodegen-identity.json"),
            {
                "schema": 1,
                "version": "2.46.0",
                "metadata": self.metadata,
                "archive": {"bytes": len(self.zip), "sha256": build.digest(self.zip)},
                "metadata_transport": {"stage": "metadata"},
                "archive_transport": {"stage": "archive"},
                "binary_sha256": self.binary_digest,
                "binary_relative_path": "xcodegen-package/xcodegen/bin/xcodegen",
                "global_installation_executed": False,
                "installer_executed": False,
            },
        )
        self.assertEqual(
            self.calls,
            [
                (build.XCODEGEN_METADATA_URL, 65536, 1100.0, True, {}),
                (build.XCODEGEN_URL, len(self.zip), 1100.0, False, {}),
            ],
        )

    def test_token_is_given_to_the_metadata_request_only(self):
        self.acquire(metadata_token="token")
        self.assertEqual(self.calls[0][4], {"metadata_token": "token"})
        self.assertEqual(self.calls[1][4], {})

    def test_an_owned_directory_with_wrong_mode_is_refused(self):
        self.owner.chmod(0o755)
        with self.assertRaises(build.NativeBuildError):
            self.acquire()
        self.assertEqual(self.calls, [])

    def test_repeated_or_truncated_metadata_is_refused_at_its_stage(self):
        self.raw = b'{"id": 1, "id": 1}'
        record = self.refused("xcodegen_metadata", "Official tool metadata repeats a JSON key")
        self.assertEqual(
            record,
            {
                "schema": 1,
                "phase": "xcodegen_acquisition",
                "status": "refused",
                "code": "xcodegen_metadata",
                "elapsed_seconds": 0.0,
                "acquisition_stage": "metadata",
            },
        )
        self.assertEqual(len(self.calls), 1)

    def test_incomplete_metadata_is_refused(self):
        for raw in (b'{"id": ', b"\xff\xfe\xff"):
            self.raw = raw
            with self.subTest(raw=raw):
                self.refused("xcodegen_metadata", "Official tool metadata is not complete JSON")
                for path in self.owner.iterdir():
                    path.unlink()

    def test_transport_diagnostic_of_the_archive_is_retained(self):
        failure = build.NativeBuildError("xcodegen_transport", "refused")
        failure.transport_diagnostic = {"kind": "timeout"}
        self.failure["archive"] = failure
        record = self.refused("xcodegen_transport", "refused")
        self.assertEqual(record["acquisition_stage"], "archive")
        self.assertEqual(record["transport_diagnostic"], {"kind": "timeout"})
        self.assertFalse((self.owner / "xcodegen-official.zip").exists())

    def test_deadline_refusal_is_named_as_such(self):
        self.failure["metadata"] = build.NativeBuildError("phase_deadline", "late")
        self.assertEqual(
            self.refused("phase_deadline", "late")["transport_diagnostic"], {"kind": "deadline"}
        )

    def test_extracted_binary_must_match_its_pin(self):
        self.binary_digest = "0" * 64
        self.refused(
            "xcodegen_digest", "Extracted official tool binary differs from its pinned digest"
        )
        self.assertFalse((self.owner / "xcodegen-identity.json").exists())

    def test_each_step_past_the_deadline_refuses_the_acquisition(self):
        steps = (
            ("verify_xcodegen_archive", "Tool admission exceeded calibration deadline"),
            ("write_exclusive", "Tool persistence exceeded calibration deadline"),
            ("read_regular", "Tool extraction exceeded calibration deadline"),
        )
        for name, message in steps:
            original = getattr(build, name)

            def late(*args, _original=original, _name=name, **kwargs):
                result = _original(*args, **kwargs)
                if _name != "write_exclusive" or str(args[0]).endswith("official.zip"):
                    self.clock = 1101.0
                return result

            self.clock = 1000.0
            with self.subTest(step=name), patch.object(build, name, late):
                self.refused("phase_deadline", message)
            for path in sorted(self.owner.rglob("*"), reverse=True):
                path.rmdir() if path.is_dir() else path.unlink()

    def test_identity_written_after_the_deadline_refuses(self):
        original = build.write_json

        def late(path, value):
            original(path, value)
            if path.name == "xcodegen-identity.json":
                self.clock = 1101.0

        with patch.object(build, "write_json", late):
            record = self.refused(
                "phase_deadline", "Tool identity evidence exceeded calibration deadline"
            )
        self.assertEqual(record["elapsed_seconds"], 101.0)

    def test_a_step_ending_exactly_at_the_deadline_passes(self):
        self.clock = 1100.0
        self.assertEqual(self.acquire()[1]["status"], "passed")


if __name__ == "__main__":
    unittest.main()
