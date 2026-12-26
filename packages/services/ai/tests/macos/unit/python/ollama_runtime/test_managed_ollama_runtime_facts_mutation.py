# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_facts_mutation.py
"""The inputs, local copies, free space and failure facts of the runtime owner."""

import contextlib
import errno
import io
import os
from pathlib import Path
import platform
import subprocess
import sys
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import patch

from managed_ollama_runtime_sandbox import NativeHTTPError, RuntimeCase, Sandbox, digest

MEBIBYTE = 1024 * 1024


# ===============================
# ======= Shipped inputs ========
# ===============================


class Inputs(RuntimeCase):
    def test_each_supported_machine_selects_its_own_asset(self):
        for architecture in ("arm64", "amd64"):
            with self.subTest(architecture=architecture):
                self.use(Sandbox(self, architecture=architecture))
                box = self.sandbox
                self.assertEqual(
                    self.runtime.inputs(),
                    (box.contract_bytes, box.catalogue_bytes, box.host, box.contract, box.asset),
                )

    def test_other_hosts_are_unavailable(self):
        with patch.object(sys, "platform", "linux"):
            self.refuse("unavailable", self.runtime.inputs)
        with patch.object(platform, "machine", lambda: "i386"):
            self.refuse("unavailable", self.runtime.inputs)

    def test_only_the_absent_catalogue_has_its_own_refusal(self):
        (self.sandbox.data / "managed_ollama_release.json").unlink()
        failure = self.refuse("missing-catalogue", self.runtime.inputs)
        self.assertIs(type(failure), self.runtime.MissingReleaseCatalogue)
        self.assertIsInstance(failure.__cause__, FileNotFoundError)
        (self.sandbox.data / "managed_ollama_runtime.json").unlink()
        with self.assertRaises(FileNotFoundError):
            self.runtime.inputs()


class DeveloperArchive(RuntimeCase):
    def find(self):
        return self.runtime.developer_archive(self.sandbox.catalogue_bytes, self.sandbox.asset)

    def test_unpublished_catalogue_finds_the_archive_of_the_clone(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        self.assertIsNone(self.find())
        path = self.sandbox.developer_archive()
        self.assertEqual(self.find(), path)
        real = path.rename(path.with_name("elsewhere"))
        path.symlink_to(real)
        self.assertIsNone(self.find())
        path.unlink()
        path.mkdir()
        self.assertIsNone(self.find())

    def test_published_catalogue_never_uses_the_archive_of_the_clone(self):
        self.sandbox.developer_archive()
        self.assertIsNone(self.find())


class CopyVerified(RuntimeCase):
    def copy(self, data, *, expected=None, size=None, deadline=101.0):
        source = self.sandbox.root / "source"
        source.write_bytes(data)
        self.destination = self.sandbox.root / "copied"
        self.destination.unlink(missing_ok=True)
        self.runtime.copy_verified(
            source,
            self.destination,
            digest(data) if expected is None else expected,
            len(data) if size is None else size,
            deadline,
        )

    def test_exact_bytes_are_copied(self):
        data = os.urandom(2 * MEBIBYTE) + b"tail"
        self.copy(data)
        self.assertEqual(self.destination.read_bytes(), data)

    def test_any_other_size_or_digest_is_refused(self):
        self.refuse("checksum", self.copy, b"abc", size=2)
        self.assertEqual(self.destination.read_bytes(), b"")
        self.refuse("checksum", self.copy, b"abc", size=4)
        self.refuse("checksum", self.copy, b"abc", expected=digest(b"abd"))

    def test_deadline_is_checked_once_for_each_mebibyte(self):
        self.refuse("deadline", self.copy, b"abc", deadline=100.0)
        for size, late in ((MEBIBYTE, False), (MEBIBYTE + 1, True)):
            with self.subTest(size=size):
                times = iter((100.0, 101.0))
                self.runtime.time = SimpleNamespace(monotonic=lambda: next(times))
                if late:
                    self.refuse("deadline", self.copy, bytes(size))
                else:
                    self.copy(bytes(size))

    def test_existing_destination_is_never_overwritten(self):
        source, destination = self.sandbox.root / "source", self.sandbox.root / "kept"
        source.write_bytes(b"new")
        destination.write_bytes(b"old")
        with self.assertRaises(FileExistsError):
            self.runtime.copy_verified(source, destination, digest(b"new"), 3, 101.0)
        self.assertEqual(destination.read_bytes(), b"old")


# ===========================
# ======= Free space ========
# ===========================


class FreeSpace(RuntimeCase):
    def test_margin_is_a_whole_number_of_the_registry(self):
        for value in (0, 7):
            self.sandbox.set_margin(value)
            self.assertEqual(self.runtime.free_space_margin(), value)
        for value in ("-1", "true", "1.5", '"9"'):
            with self.subTest(value=value):
                self.sandbox.set_margin(value)
                self.refuse("registry", self.runtime.free_space_margin)

    def test_the_three_sizes_must_fit_together(self):
        self.assertIs(self.runtime.fits(100, 20, 3, 123), True)
        self.assertIs(self.runtime.fits(100, 20, 3, 122), False)
        self.assertIs(self.runtime.fits(0, 0, 0, 0), True)

    def test_each_size_must_be_a_natural_number(self):
        for position in range(4):
            for value in (-1, True, 1.0, None):
                with self.subTest(position=position, value=value):
                    sizes = [1, 1, 1, 9]
                    sizes[position] = value
                    self.refuse("free_space", self.runtime.fits, *sizes)

    def test_volume_of_the_nearest_existing_folder_is_measured(self):
        status = SimpleNamespace(f_bavail=6, f_frsize=7, f_bfree=1000, f_bsize=1000)
        for path in (self.sandbox.home / "a/b/c", self.sandbox.home):
            with self.subTest(path=path):
                asked = []
                with patch.object(os, "statvfs", lambda path: asked.append(path) or status):
                    self.assertEqual(self.runtime.free_bytes(str(path)), 42)
                self.assertEqual(asked, [self.sandbox.home])

    def test_volume_without_any_existing_folder_is_refused(self):
        with patch.object(Path, "exists", lambda path: False):
            self.refuse("free_space", self.runtime.free_bytes, "/a/b")

    def test_refusal_names_the_needed_and_the_free_bytes(self):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            self.sandbox.free = 1123
            self.assertIsNone(self.runtime.require_free_space(self.sandbox.home, 100, 23))
            self.assertEqual(stderr.getvalue(), "")
            self.sandbox.free = 1122
            self.refuse(
                "install_disk_full", self.runtime.require_free_space, self.sandbox.home, 100, 23
            )
        self.assertEqual(
            stderr.getvalue(), "Managed Ollama runtime needs 1123 free bytes, 1122 are free.\n"
        )


# ================================
# ======= Failure evidence =======
# ================================


def with_facts(error, **facts):
    for name, value in facts.items():
        setattr(error, name, value)
    return error


class Evidence(RuntimeCase):
    def test_reason_phase_and_errno(self):
        refusal = self.refusal
        longest = "a" * 64
        for error, expected in (
            (refusal("signature"), "phase=install reason=signature"),
            (
                with_facts(OSError(errno.ENOSPC, "/private"), ergopti_install_phase="download"),
                "phase=download reason=oserror errno=ENOSPC",
            ),
            (OSError(999999, "unknown"), "phase=install reason=oserror"),
            (OSError("no number"), "phase=install reason=oserror"),
            (subprocess.TimeoutExpired("a", 1), "phase=install reason=deadline"),
            (with_facts(refusal("first"), reason="second"), "phase=install reason=second"),
            (with_facts(ValueError("x"), errno=errno.EACCES), "phase=install reason=x"),
            (KeyError(), "phase=install reason=unavailable"),
            (refusal("first", "last"), "phase=install reason=first"),
            (refusal(7), "phase=install reason=unavailable"),
            (refusal("/private/path"), "phase=install reason=unavailable"),
            (refusal("word /private"), "phase=install reason=unavailable"),
            (refusal("Upper"), "phase=install reason=unavailable"),
            (refusal("9th"), "phase=install reason=unavailable"),
            (refusal("a_9"), "phase=install reason=a_9"),
            (refusal(longest), "phase=install reason=" + longest),
            (refusal(longest + "a"), "phase=install reason=unavailable"),
        ):
            with self.subTest(error=error):
                self.assertEqual(self.runtime.install_failure_evidence(error), expected)

    def test_native_error_class_is_known_only_once_loaded(self):
        self.assertEqual(self.runtime.native_request_errors(), (NativeHTTPError,))
        for declared in (None, "NativeHTTPError", int, NativeHTTPError("offline")):
            with self.subTest(declared=declared):
                module = ModuleType("_ergopti_native_http")
                module.NativeHTTPError = declared
                with patch.dict(sys.modules, {"_ergopti_native_http": module}):
                    self.assertEqual(self.runtime.native_request_errors(), ())
        with patch.dict(sys.modules):
            del sys.modules["_ergopti_native_http"]
            self.assertEqual(self.runtime.native_request_errors(), ())
            offline = with_facts(NativeHTTPError("offline"), ergopti_install_phase="download")
            self.assertIsNone(self.runtime.install_network_fact(offline))

    def test_network_fact_of_a_failed_download(self):
        unnamed = NativeHTTPError("offline")
        del unnamed.reason
        for error, facts, expected in (
            (NativeHTTPError("offline"), {}, "native:offline"),
            (NativeHTTPError("https://private"), {}, None),
            (NativeHTTPError(None), {}, None),
            (unnamed, {}, None),
            (self.refusal("connect"), {"reason": "offline"}, None),
            (self.refusal("connect"), {"curl_exit": 1}, "curl:1"),
            (self.refusal("connect"), {"curl_exit": 255}, "curl:255"),
            (self.refusal("connect"), {"curl_exit": 0}, None),
            (self.refusal("connect"), {"curl_exit": 256}, None),
            (self.refusal("connect"), {"curl_exit": True}, None),
            (NativeHTTPError("offline"), {"curl_exit": 6}, "curl:6"),
        ):
            with self.subTest(error=error, facts=facts):
                with_facts(error, **facts)
                self.assertIsNone(self.runtime.install_network_fact(error))
                error.ergopti_install_phase = "download"
                self.assertEqual(self.runtime.install_network_fact(error), expected)


if __name__ == "__main__":
    unittest.main()
