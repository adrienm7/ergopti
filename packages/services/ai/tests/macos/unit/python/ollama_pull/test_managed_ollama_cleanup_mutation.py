# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_cleanup_mutation.py

"""Pin the boot session and the runtime verification of the retirement."""

import hashlib
from pathlib import Path
import subprocess
import tempfile
import types
import unittest
from unittest import mock

from cleanup_support import BOOT, CLEANUP, REFUSAL


# ===============================
# ===== 2) Boot and runtime =====
# ===============================


class BootSessionTests(unittest.TestCase):
    def boot(self, output=BOOT.encode(), *, platform="darwin", timeout=2.5, error=None):
        self.calls = []

        def run(arguments, **keywords):
            self.calls.append((arguments, keywords))
            if error is not None:
                raise error
            return types.SimpleNamespace(stdout=output)

        fake = types.SimpleNamespace(
            run=run,
            PIPE=subprocess.PIPE,
            DEVNULL=subprocess.DEVNULL,
            SubprocessError=subprocess.SubprocessError,
        )
        with (
            mock.patch.object(CLEANUP, "subprocess", fake),
            mock.patch.object(CLEANUP, "sys", types.SimpleNamespace(platform=platform)),
        ):
            return CLEANUP.boot_session(timeout)

    def test_reads_and_normalises_the_boot_identifier(self):
        self.assertEqual(self.boot(("  " + BOOT.upper() + "\n").encode()), BOOT)
        self.assertEqual(
            self.calls,
            [
                (
                    ["/usr/sbin/sysctl", "-n", "kern.bootsessionuuid"],
                    {
                        "stdout": subprocess.PIPE,
                        "stderr": subprocess.DEVNULL,
                        "check": True,
                        "timeout": 2.5,
                    },
                )
            ],
        )

    def test_sub_second_timeout_is_accepted(self):
        self.assertEqual(self.boot(timeout=0.5), BOOT)

    def test_output_is_bounded_to_64_bytes(self):
        self.assertEqual(self.boot(BOOT.encode().ljust(64)), BOOT)
        with self.assertRaises(REFUSAL):
            self.boot(BOOT.encode().ljust(65))

    def test_refuses_without_running_on_bad_platform_or_timeout(self):
        for keywords in (
            {"platform": "linux"},
            {"timeout": 0},
            {"timeout": -1},
            {"timeout": float("inf")},
            {"timeout": float("nan")},
        ):
            with self.subTest(keywords=keywords):
                with self.assertRaises(REFUSAL):
                    self.boot(**keywords)
                self.assertEqual(self.calls, [])

    def test_refuses_failed_command_or_malformed_identifier(self):
        for keywords in (
            {"error": OSError()},
            {"error": subprocess.TimeoutExpired("sysctl", 1)},
            {"output": b""},
            {"output": BOOT.encode() + b"0"},
            {"output": BOOT.replace("-", "").encode()},
        ):
            with self.subTest(keywords=keywords):
                with self.assertRaises(REFUSAL):
                    self.boot(**keywords)


class VerifyRuntimeTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.binary = Path(temporary.name).resolve() / "ollama"
        self.binary.write_bytes(b"x")
        actual = self.binary.stat()
        self.asset = {"source_commit": "a" * 40, "binary_sha256": "b" * 64, "sha256": "c" * 64}
        self.authority = {
            "contract_sha256": hashlib.sha256(b"contract").hexdigest(),
            "catalogue_sha256": hashlib.sha256(b"catalogue").hexdigest(),
            "source_alias": None,
            "executable": str(self.binary),
            "session": {
                "source_commit": "a" * 40,
                "binary_sha256": "b" * 64,
                "asset_sha256": "c" * 64,
                "device": str(actual.st_dev),
                "inode": str(actual.st_ino),
            },
        }
        self.calls = []

    def verify(self, returned=None):
        def native_verify(*positional, **keywords):
            self.calls.append((positional, keywords))
            return returned or self.binary

        runtime = CLEANUP.RUNTIME
        inputs = (b"contract", b"catalogue", "macos-arm64", {"k": 1}, self.asset)
        with (
            mock.patch.object(runtime, "inputs", lambda: inputs),
            mock.patch.object(runtime, "native_verify", native_verify),
            mock.patch.object(runtime, "owned_directory", lambda: Path("/owned")),
            mock.patch.object(CLEANUP.POLICY, "receipt", lambda *values: ("receipt", values)),
        ):
            CLEANUP.verify_runtime(self.authority, 12.5)

    def test_admits_the_exact_runtime_without_alias_keywords(self):
        self.verify()
        receipt = ("receipt", (b"contract", b"catalogue", "macos-arm64", self.asset))
        self.assertEqual(self.calls, [((Path("/owned"), {"k": 1}, self.asset, receipt, 12.5), {})])

    def test_alias_authority_verifies_the_alias_with_its_identity(self):
        self.authority["source_alias"] = {"nonce": "x"}
        self.verify()
        session = self.authority["session"]
        self.assertEqual(
            self.calls[0][1],
            {
                "source_alias": {"nonce": "x"},
                "source_identity": {"device": session["device"], "inode": session["inode"]},
            },
        )

    def test_refuses_each_changed_identity(self):
        cases = [(self.authority, "contract_sha256"), (self.authority, "catalogue_sha256")]
        cases.append((self.authority, "executable"))
        cases += [
            (self.authority["session"], name)
            for name in ("source_commit", "binary_sha256", "asset_sha256", "device", "inode")
        ]
        for owner, name in cases:
            with self.subTest(name=name):
                original = owner[name]
                owner[name] = "0"
                with self.assertRaises(REFUSAL):
                    self.verify()
                owner[name] = original

    def test_identity_is_that_of_the_path_itself_not_of_a_link_target(self):
        link = self.binary.with_name("link")
        link.symlink_to(self.binary)
        self.authority["executable"] = str(link)
        with self.assertRaises(REFUSAL):
            self.verify(link)


if __name__ == "__main__":
    unittest.main()
