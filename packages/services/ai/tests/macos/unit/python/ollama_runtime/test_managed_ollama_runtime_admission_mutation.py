# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_admission_mutation.py
"""What the managed Ollama runtime owner admits before it publishes anything."""

import ctypes
import json
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

from managed_ollama_runtime_sandbox import (
    RECEIPT_NAME,
    RuntimeCase,
    Sandbox,
    digest,
    native_binary,
)


# ====================================
# ======= Verified directories =======
# ====================================


class OwnedDirectory(RuntimeCase):
    def test_folder_belongs_to_an_absolute_home(self):
        self.assertEqual(self.runtime.owned_directory(), self.sandbox.target)
        with patch.dict(os.environ, {"HOME": "relative/home"}):
            self.refuse("runtime", self.runtime.owned_directory)
        with patch.dict(os.environ):
            del os.environ["HOME"]
            self.refuse("runtime", self.runtime.owned_directory)


class NativeVerify(RuntimeCase):
    def verify(self, deadline=130.0, **options):
        box = self.sandbox
        return self.runtime.native_verify(
            box.target, box.contract, box.asset, box.receipt(), deadline, **options
        )

    def test_intact_signed_runtime_is_admitted(self):
        for architecture in ("arm64", "amd64"):
            with self.subTest(architecture=architecture):
                self.use(Sandbox(self, architecture=architecture))
                binary = self.sandbox.place(receipt=self.sandbox.receipt()) / "ollama"
                self.assertEqual(self.verify(), binary)
                (child,) = self.sandbox.codesign.children
                self.assertEqual(
                    child.arguments, ["/usr/bin/codesign", "--verify", "--strict", str(binary)]
                )
                quiet = subprocess.DEVNULL
                self.assertEqual(child.options, {"stdout": quiet, "stderr": quiet})
                self.assertEqual(child.timeouts[0], 30.0)
                self.assertFalse(child.killed)

    def test_changed_files_and_receipts_are_refused_before_codesign(self):
        self.sandbox.place(receipt=self.sandbox.receipt(host="other"))
        self.refuse("runtime", self.verify)
        self.sandbox.place(receipt=self.sandbox.receipt())
        (self.sandbox.target / "lib/runner.dylib").write_bytes(b"changed")
        self.refuse("runtime", self.verify)
        self.assertEqual(self.sandbox.codesign.children, [])

    def test_last_fraction_of_a_second_is_still_used(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        self.verify(100.5)
        self.assertEqual(self.sandbox.codesign.children[0].timeouts[0], 0.5)

    def test_invalid_signature_is_refused(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        for code in (1, -9):
            self.sandbox.codesign.exits = [code]
            self.refuse("signature", self.verify)

    def test_codesign_shares_the_deadline_and_is_reaped(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        for deadline in (100.0, 99.0):
            self.refuse("deadline", self.verify, deadline)
        self.assertEqual(self.sandbox.codesign.children, [])
        self.sandbox.codesign.exits = [subprocess.TimeoutExpired("codesign", 1)]
        with self.assertRaises(subprocess.TimeoutExpired):
            self.verify()
        (child,) = self.sandbox.codesign.children
        self.assertTrue(child.killed)
        self.assertEqual(child.timeouts, [30.0, None])

    def test_only_a_whole_header_of_the_selected_processor_is_admitted(self):
        header = native_binary(body=b"")
        for binary, accepted in (
            (header, True),
            (header[:-1], False),
            (b"\xce" + header[1:], False),
            (native_binary("amd64"), False),
        ):
            with self.subTest(binary=binary):
                self.use(Sandbox(self, binary=binary))
                self.sandbox.place(receipt=self.sandbox.receipt())
                if accepted:
                    self.assertEqual(self.verify(), self.sandbox.target / "ollama")
                else:
                    self.refuse("architecture", self.verify)

    # =========================================
    # ======= A source-bound alias ============
    # =========================================

    def alias(self):
        """Lay out the image and lease a live operation holds in the folder."""
        root = self.sandbox.place(receipt=self.sandbox.receipt())
        root.chmod(0o700)
        nonce = "ab" * 16
        binary = root / "ollama"
        binary.chmod(0o755)
        os.link(binary, root / (".ergopti-image-" + nonce))
        lease = root / (".ergopti-lease-" + nonce)
        lease.mkdir(mode=0o700)
        proof = {"version": 1, "nonce": nonce, "binary_sha256": digest(self.sandbox.binary)}
        for stem, path in (("directory", root), ("ancestor", root), ("lease", lease)):
            proof[stem + "_device"] = str(path.stat().st_dev)
            proof[stem + "_inode"] = str(path.stat().st_ino)
        identity = {"device": str(binary.stat().st_dev), "inode": str(binary.stat().st_ino)}
        marker = lease / "source.json"
        marker.write_text(json.dumps(proof | identity, sort_keys=True, separators=(",", ":")))
        marker.chmod(0o600)
        return {"source_alias": proof, "source_identity": identity}

    def test_alias_files_are_admitted_only_with_their_proof(self):
        alias = self.alias()
        self.assertEqual(self.verify(**alias), self.sandbox.target / "ollama")
        self.refuse("runtime", self.verify)
        self.refuse("runtime", self.verify, source_identity=alias["source_identity"])
        wrong = alias | {"source_identity": {"device": "1", "inode": "1"}}
        failure = self.refuse("runtime", self.verify, **wrong)
        self.assertIsInstance(failure.__cause__, self.runtime.ALIASES.AliasRefusal)

    def test_identity_without_an_alias_is_refused_for_an_intact_runtime(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        self.refuse("runtime", self.verify, source_identity={"device": "1", "inode": "1"})
        self.assertEqual(self.sandbox.codesign.children, [])

    def test_alias_admission_shares_the_deadline(self):
        alias = self.alias()
        # A changed library would be refused as such, were the folder read first.
        (self.sandbox.target / "lib/runner.dylib").write_bytes(b"changed")
        self.refuse("runtime", self.verify, 100.5, **alias)
        for deadline in (100.0, 99.0):
            self.refuse("deadline", self.verify, deadline, **alias)


# =====================================
# ======= Kernel publication ==========
# =====================================


class Rename(RuntimeCase):
    def test_exact_call_and_its_answer(self):
        calls = []

        class Function:
            answer = 0

            def __call__(self, *arguments):
                calls.append(arguments)
                return self.answer

        function = self.sandbox.library.renameatx_np = Function()
        self.assertIs(self.runtime.rename_at(Path("/a/é"), "/b", 9), True)
        self.assertEqual(calls, [(-2, "/a/é".encode(), -2, b"/b", 9)])
        self.assertEqual(
            self.sandbox.libraries_opened,
            [(("/usr/lib/libSystem.B.dylib",), {"use_errno": True})],
        )
        self.assertEqual(
            function.argtypes,
            [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint],
        )
        self.assertIs(function.restype, ctypes.c_int)
        for answer in (-1, 1):
            function.answer = answer
            self.assertIs(self.runtime.rename_at("/a", "/b", 9), False)

    def test_identity_is_the_entry_and_not_what_it_points_to(self):
        link = self.sandbox.root / "link"
        link.symlink_to(self.sandbox.home)
        for path in (link, self.sandbox.home):
            status = path.lstat()
            self.assertEqual(self.runtime.directory_identity(path), (status.st_dev, status.st_ino))


class EarlierInstall(RuntimeCase):
    def setUp(self):
        super().setUp()
        self.target = self.sandbox.place_earlier()
        self.receipt = self.target / RECEIPT_NAME

    def admit(self, target=None):
        box = self.sandbox
        return self.runtime.earlier_owned_install(
            target or self.target, box.contract, box.host, box.receipt()
        )

    def test_intact_earlier_install_is_admitted_by_identity(self):
        (self.target / "lib/link").symlink_to("old.dylib")
        (self.target / "lib/.ergopti-note").write_bytes(b"not at the top")
        (self.target / "unlisted").write_bytes(b"of an older layout")
        status = self.target.stat()
        self.assertEqual(self.admit(), (status.st_dev, status.st_ino))

    def test_link_or_file_in_place_of_the_folder_is_refused(self):
        link = self.sandbox.root / "link"
        link.symlink_to(self.target)
        self.refuse("runtime", self.admit, link)
        self.refuse("runtime", self.admit, self.target / "ollama")

    def test_folder_of_another_user_is_refused(self):
        with patch.object(os, "geteuid", lambda: self.target.stat().st_uid + 1):
            self.refuse("runtime", self.admit)

    def test_receipt_must_be_a_regular_file(self):
        real = self.receipt.rename(self.target / "receipt.json")
        self.refuse("runtime", self.admit)
        self.receipt.symlink_to(real.name)
        self.refuse("runtime", self.admit)

    def test_receipt_must_be_an_earlier_one_of_this_host(self):
        earlier = json.loads(self.receipt.read_text())
        without_host = {name: value for name, value in earlier.items() if name != "host"}
        for receipt in (
            earlier | {"extra": 1},
            without_host,
            earlier | {"schema_version": 2},
            earlier | {"host": "macos-amd64"},
            earlier | {"binary_sha256": 5},
            earlier | {"binary_sha256": "0" * 64},
        ):
            with self.subTest(receipt=receipt):
                self.receipt.write_text(json.dumps(receipt))
                self.refuse("runtime", self.admit)
        self.receipt.write_text("not json")
        self.refuse("metadata", self.admit)

    def test_current_receipt_is_not_an_earlier_one(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        self.refuse("runtime", self.admit)

    def test_binary_must_be_a_regular_file(self):
        real = (self.target / "ollama").rename(self.target / "moved")
        self.refuse("runtime", self.admit)
        (self.target / "ollama").symlink_to(real.name)
        self.refuse("runtime", self.admit)

    def test_files_of_a_live_operation_are_refused(self):
        lease = self.target / ".ergopti-lease-1"
        lease.mkdir()
        self.refuse("runtime", self.admit)
        lease.rmdir()
        (self.target / ".ergopti-image-1").write_bytes(b"")
        self.refuse("runtime", self.admit)

    def test_links_out_of_the_folder_and_special_files_are_refused(self):
        entry = self.target / "lib/entry"
        for destination, cause in ((self.sandbox.home, ValueError), ("absent", OSError)):
            entry.symlink_to(destination)
            failure = self.refuse("runtime", self.admit)
            self.assertIsInstance(failure.__cause__, cause)
            entry.unlink()
        os.mkfifo(entry)
        self.assertIsNone(self.refuse("runtime", self.admit).__cause__)


if __name__ == "__main__":
    unittest.main()
