# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_cleanup_entry_mutation.py

"""Pin the cleanup entry point: bounded input, signals, receipt and exit status."""

import contextlib
import io
import json
import os
from pathlib import Path
import select
import signal
import sys
import tempfile
import threading
import time
import types
import unittest
from unittest import mock

from mounted_source import load_source

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_cleanup"
CLEANUP = load_source(NAME, "mutation_cleanup")
AUTH = CLEANUP.AUTH
REFUSAL = AUTH.AuthorityRefusal
NONCE, ORIGINAL = "n" * 36, "o" * 36
OPERATION = "1" * 32
BOOT = "01234567-89ab-cdef-0123-456789abcdef"
ADMISSION = "/api/ergopti-native-http-admission"
STARTED = 1_000_000_000_000
RETIREMENT_MS = 5000
DEADLINE = STARTED + RETIREMENT_MS * 1_000_000


# ===================
# ===== 2) main =====
# ===================


NONCE, ORIGINAL = "n" * 36, "o" * 36
OPERATION = "1" * 32


class MainTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.receipt = self.root / "receipt"
        self.receipt.touch(0o600)
        self.receipt.chmod(0o600)
        self.value = {
            "version": 1,
            "nonce": NONCE,
            "original_nonce": ORIGINAL,
            "original_worker_status": 78,
            "operation": OPERATION,
            "anchor": {},
            "receipt_path": str(self.receipt),
        }
        self.handlers, self.received = {}, []

    def run_main(self, stdin=None, *, arguments=None, outcome=None, writer=None):
        read_end, write_end = os.pipe()
        data = json.dumps(self.value).encode() if stdin is None else stdin

        def feed():
            if writer is not None:
                writer(write_end)
            else:
                os.write(write_end, data[:7])
                time.sleep(0.02)
                os.write(write_end, data[7:])
                os.close(write_end)

        def receive(value, **keywords):
            self.received.append((value, keywords))
            if outcome is not None:
                return outcome()
            return {"worker_status": 41, "state": "pending"}

        fake_signal = types.SimpleNamespace(
            SIGTERM=signal.SIGTERM,
            SIGINT=signal.SIGINT,
            SIGHUP=signal.SIGHUP,
            signal=self.handlers.__setitem__,
        )
        stream = types.SimpleNamespace(fileno=lambda: read_end)
        fake_sys = types.SimpleNamespace(stdin=stream)
        thread = threading.Thread(target=feed)
        thread.start()
        try:
            with (
                mock.patch.object(CLEANUP, "signal", fake_signal),
                mock.patch.object(CLEANUP, "sys", fake_sys),
                mock.patch.object(CLEANUP, "receive", receive),
                mock.patch.object(
                    sys,
                    "argv",
                    ["x", *(arguments or ["--mode", "explicit-cleanup", "--timeout", "10"])],
                ),
            ):
                return CLEANUP.main()
        finally:
            thread.join()
            os.close(read_end)
            if writer is not None:
                with contextlib.suppress(OSError):
                    os.close(write_end)

    def test_publishes_the_proof_and_returns_its_status(self):
        before = time.monotonic_ns()
        self.assertEqual(self.run_main(), 41)
        self.assertEqual(
            json.loads(self.receipt.read_bytes()), {"worker_status": 41, "state": "pending"}
        )
        [(value, keywords)] = self.received
        self.assertEqual(value, self.value)
        self.assertTrue(before <= keywords.pop("started_ns") <= time.monotonic_ns())
        self.assertEqual(keywords, {"mode": "explicit-cleanup", "timeout": 10.0})
        self.assertEqual(set(self.handlers), {signal.SIGTERM, signal.SIGINT, signal.SIGHUP})

    def test_signal_during_the_cleanup_returns_130(self):
        for kind in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            with self.subTest(kind=kind):
                self.assertEqual(
                    self.run_main(outcome=lambda: self.handlers[kind](kind, None)), 130
                )
                self.assertEqual(self.receipt.read_bytes(), b"")

    def test_failures_return_78_and_publish_nothing(self):
        def fail():
            raise RuntimeError()

        self.assertEqual(self.run_main(outcome=fail), 78)
        self.value["extra"] = 1
        self.assertEqual(self.run_main(), 78)
        del self.value["extra"]
        self.value["receipt_path"] = str(self.root / "missing")
        self.assertEqual(self.run_main(), 78)
        self.assertEqual(self.run_main(b"{"), 78)
        self.assertEqual(self.receipt.read_bytes(), b"")

    def test_oversized_input_is_refused_without_waiting_for_its_end(self):
        release = threading.Event()

        def flood(descriptor):
            os.write(descriptor, b" " * 65537)

        started = time.monotonic()
        self.assertEqual(self.run_main(writer=flood), 78)
        release.set()
        self.assertLess(time.monotonic() - started, 5)
        self.assertEqual(self.received, [])

    def test_input_of_exactly_65536_bytes_is_read_to_its_end(self):
        # The document bound then refuses it, but only one byte more is flooding.
        def whole(descriptor):
            os.write(descriptor, b" " * 65536)
            time.sleep(0.3)
            os.close(descriptor)

        started = time.monotonic()
        self.assertEqual(self.run_main(writer=whole), 78)
        self.assertGreaterEqual(time.monotonic() - started, 0.3)

    def test_budget_is_whole_whatever_the_origin_of_the_monotonic_clock(self):
        # One billion seconds of uptime: an error of one part per billion in the
        # nanosecond conversion costs a whole second of the budget.
        clock = types.SimpleNamespace(monotonic=lambda: 1e9, monotonic_ns=lambda: 10**18)
        with mock.patch.object(CLEANUP, "time", clock):
            arguments = ["--mode", "explicit-cleanup", "--timeout", "0.5"]
            self.assertEqual(self.run_main(arguments=arguments), 41)

    def test_silent_input_ends_at_the_deadline(self):
        def silent(descriptor):
            pass

        arguments = ["--mode", "original-window", "--timeout", "0.2"]
        started = time.monotonic()
        self.assertEqual(self.run_main(writer=silent, arguments=arguments), 78)
        self.assertTrue(0.15 < time.monotonic() - started < 5)

    def test_late_input_within_the_deadline_is_read(self):
        def late(descriptor):
            time.sleep(0.2)
            os.write(descriptor, json.dumps(self.value).encode())
            os.close(descriptor)

        self.assertEqual(self.run_main(writer=late), 41)

    def test_exactly_exhausted_budget_reads_nothing(self):
        clock = types.SimpleNamespace(monotonic=lambda: 1010.0, monotonic_ns=lambda: 10**12)
        real = select.select

        def wait_for_data(readers, writers, errors, timeout):
            return real(readers, writers, errors, 5)

        with (
            mock.patch.object(CLEANUP, "time", clock),
            mock.patch.object(select, "select", wait_for_data),
        ):
            self.assertEqual(self.run_main(), 78)
        self.assertEqual(self.received, [])

    def test_invalid_timeout_returns_64_and_mode_is_closed(self):
        for value in ("0", "-1", "inf", "nan"):
            with self.subTest(value=value):
                arguments = ["--mode", "explicit-cleanup", "--timeout", value]
                self.assertEqual(self.run_main(arguments=arguments), 64)
        for arguments in (["--mode", "other", "--timeout", "1"], ["--timeout", "1"], []):
            with self.subTest(arguments=arguments):
                with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
                    self.run_main(arguments=arguments or ["--mode", "explicit-cleanup"])
        self.assertEqual(self.received, [])

    def test_script_entry_exits_with_the_result_of_main(self):
        arguments = ["x", "--mode", "explicit-cleanup", "--timeout", "0"]
        with mock.patch.object(sys, "argv", arguments):
            with self.assertRaises(SystemExit) as caught:
                load_source(NAME, "__main__")
        self.assertEqual(caught.exception.code, 64)


if __name__ == "__main__":
    unittest.main()
