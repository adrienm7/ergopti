# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_pull_selection_mutation.py

"""Pin the pull's cancellation, request schema and source-qualified owner selection."""

import json
import signal
import tempfile
import types
import unittest
from unittest import mock

from pull_selection_support import ASSET, Owner, SelectionFixture
from pull_support import NONCE, PULL, REFUSAL, RUNTIME_REFUSAL, SESSION_REFUSAL, Time


# =======================================
# ===== 2) Cancellation and request =====
# =======================================


class CancellationTests(unittest.TestCase):
    def test_signal_interrupts_until_retirement_starts(self):
        cancellation = PULL.Cancellation()
        self.assertEqual((cancellation.requested, cancellation.retiring), (False, False))
        with self.assertRaises(PULL.Cancelled):
            cancellation.signal(signal.SIGTERM, None)
        self.assertTrue(cancellation.requested)
        cancellation = PULL.Cancellation()
        cancellation.retiring = True
        cancellation.signal(signal.SIGTERM, None)
        self.assertTrue(cancellation.requested)

    def test_cancellation_is_not_an_ordinary_exception(self):
        self.assertFalse(issubclass(PULL.Cancelled, Exception))


class RequestTests(unittest.TestCase):
    def setUp(self):
        self.value = {
            "version": 2,
            "model": "library/llama3.2:1b_q-4",
            "port": 11434,
            "nonce": NONCE,
            "receipt_path": "/r",
            "anchor": {},
        }

    def read(self, data=None, *, deadline=1010.0, ready=True):
        stream = tempfile.TemporaryFile()
        self.addCleanup(stream.close)
        stream.write(json.dumps(self.value).encode() if data is None else data)
        stream.seek(0)
        self.selects = []

        def wait(read, write, exceptional, timeout):
            self.selects.append(timeout)
            return (read if ready else [], [], [])

        with (
            mock.patch.object(PULL, "time", Time()),
            mock.patch.object(PULL, "select", types.SimpleNamespace(select=wait)),
            mock.patch.object(PULL, "sys", types.SimpleNamespace(stdin=stream)),
        ):
            return PULL.request(deadline)

    def refused(self, reason, *arguments, **keywords):
        with self.assertRaises(REFUSAL) as caught:
            self.read(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)

    def test_returns_the_exact_request_under_the_deadline(self):
        self.assertEqual(self.read(), self.value)
        self.assertEqual(self.selects[0], 10.0)

    def test_deadline_and_silence_refuse(self):
        self.refused("deadline", deadline=1000.0)
        self.refused("deadline", deadline=999.0)
        self.refused("deadline", ready=False)

    def test_less_than_a_second_left_still_reads(self):
        self.assertEqual(self.read(deadline=1000.5), self.value)

    def test_input_is_bounded_to_65536_bytes(self):
        data = json.dumps(self.value).encode()
        self.assertEqual(self.read(data.ljust(65536)), self.value)
        self.refused("protocol", data.ljust(65537))

    def test_port_bounds(self):
        for port in (1024, 65535):
            self.value["port"] = port
            self.assertEqual(self.read()["port"], port)
        for port in (1023, 65536, 11434.0, "11434"):
            with self.subTest(port=port):
                self.value["port"] = port
                self.refused("protocol")

    def test_each_invalid_field_is_refused(self):
        cases = [
            ("version", 1),
            ("version", 2.0),
            ("model", 5),
            ("model", ""),
            ("model", "-x"),
            ("model", "a b"),
            ("nonce", 5),
            ("nonce", NONCE[:-1]),
            ("nonce", NONCE + "1"),
            ("receipt_path", 5),
            ("receipt_path", "relative"),
            ("extra", 1),
        ]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                original = dict(self.value)
                self.value[name] = value
                self.refused("protocol")
                self.value = original


class SelectOwnerTests(SelectionFixture):
    def choose(self, deadline=1020.0):
        return PULL.select_owner({"port": 2000}, deadline, 3.0, 99)

    def test_selects_a_session_of_the_verified_binary(self):
        owner = self.choose()
        self.assertEqual(self.digests(owner), self.expected_digests())
        positional, keywords = self.verifications[0]
        self.assertEqual(positional[:3], (self.target, self.contract, ASSET))
        self.assertEqual((positional[4], keywords), (1020.0, {}))
        [(arguments, selection)] = self.selections
        self.assertEqual(selection, {})
        self.assertEqual(arguments[0], self.root / "ollama-native-sessions")
        self.assertEqual((arguments[1], arguments[2], arguments[4]), (2000, self.expected(), 20.0))

    def test_authentication_admits_an_owner_for_the_session(self):
        self.choose()
        authenticate = self.selections[0][0][3]
        session = {"s": 1}
        owner = authenticate(session, 4.0)
        self.assertEqual(owner.arguments, (session, str(self.binary), PULL.PORTS, 3.0, 99))
        self.assertEqual(owner.admitted_with, [4.0])

    def test_admission_failures_become_a_skipped_session(self):
        self.choose()
        authenticate = self.selections[0][0][3]
        for error in (REFUSAL("x"), PULL.PORTS.ENGINE.NativeHTTPError("protocol"), OSError()):
            with self.subTest(error=type(error).__name__):
                Owner.admit_error = error
                with self.assertRaises(SESSION_REFUSAL) as caught:
                    authenticate({}, 1.0)
                self.assertEqual(str(caught.exception), "session")
        Owner.admit_error = KeyError()
        with self.assertRaises(KeyError):
            authenticate({}, 1.0)

    def test_less_than_a_second_left_still_selects(self):
        self.choose(1000.5)
        self.assertEqual(self.selections[0][0][4], 0.5)

    def test_identity_is_that_of_the_returned_path_not_of_a_link_target(self):
        target = self.binary.with_name("real")
        self.binary.rename(target)
        self.binary.symlink_to(target)
        self.choose()
        self.assertEqual(self.selections[0][0][2]["inode"], str(self.binary.lstat().st_ino))

    def test_expired_clock_selects_nothing(self):
        with self.assertRaises(REFUSAL) as caught:
            self.choose(1000.0)
        self.assertEqual(str(caught.exception), "deadline")
        self.assertEqual(self.selections, [])

    def test_only_a_runtime_refusal_falls_back_to_the_alias(self):
        self.verify_error = RUNTIME_REFUSAL("deadline")
        with self.assertRaises(RUNTIME_REFUSAL):
            self.choose()
        self.verify_error = RUNTIME_REFUSAL("runtime")
        with mock.patch.object(PULL, "select_alias_owner", lambda *a: a):
            result = self.choose()
        self.assertEqual(
            result,
            (
                {"port": 2000},
                1020.0,
                3.0,
                99,
                b"contract",
                self.catalogue,
                "host",
                self.contract,
                ASSET,
            ),
        )


if __name__ == "__main__":
    unittest.main()
