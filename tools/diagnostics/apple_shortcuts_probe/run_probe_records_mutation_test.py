# tools/diagnostics/apple_shortcuts_probe/run_probe_records_mutation_test.py
"""The capture's published record, signal custody and the closed parsers' answers."""

import json
import signal
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_probe as subject
from run_probe_bounds_mutation_test import LIMIT, owned


class Record(unittest.TestCase):
    def capture(self, role="cli_help", ownership=None, **options):
        keywords = {k: options.pop(k) for k in ("allow_empty", "environment") if k in options}
        self.evidence = []
        with mock.patch.object(subject.time, "sleep") as self.sleep:
            return subject.capture(
                ["x"], "n", ownership or owned(**options), self.evidence, role, **keywords
            )

    def test_the_published_observation_is_complete(self):
        self.capture(raw=b"abc", errors=b"", running=2)
        observation = dict(self.evidence[0]["observation"])
        observation.pop("elapsed_us")
        self.assertEqual(
            observation,
            {
                "failure": "none",
                "terminal_before_retirement": {"pid": 321, "code": 1, "status": 0},
                "metadata_available": True,
                "metadata_failure": "none",
                "stdout_bytes": 3,
                "stderr_bytes": 0,
                "checkpoint": {"valid": True, "last": 0},
            },
        )
        self.assertEqual(self.sleep.call_args_list, [mock.call(0.02)] * 2)

    def test_a_failed_exit_or_checkpoint_is_named_in_the_record(self):
        for options, failure in (
            ({"status": 1}, "native_exit"),
            ({"errors": b"noise"}, "diagnostic_shape"),
        ):
            with self.assertRaises(subject.ProbeObservationRefused):
                self.capture(**options)
            self.assertEqual(self.evidence[0]["observation"]["failure"], failure)

    def test_a_permitted_empty_answer_may_also_fill_the_limit(self):
        self.assertEqual(self.capture(raw=b"a" * LIMIT, allow_empty=True), b"a" * LIMIT)

    def test_the_first_process_may_own_the_capture(self):
        self.capture(terminal=(1, 1, None), pid=1)
        self.assertEqual(self.evidence[0]["observation"]["terminal_before_retirement"]["pid"], 1)

    def test_the_environment_is_passed_only_when_given(self):
        seen = []
        real = owned()

        def acquire(arguments, native, register, **options):
            seen.append(sorted(options))
            return real.acquire_owned(arguments, native, register, **options)

        ownership = SimpleNamespace(acquire_owned=acquire)
        self.capture(ownership=ownership)
        self.capture(ownership=ownership, environment={"A": "1"})
        self.assertEqual(seen, [["stderr", "stdout"], ["env", "stderr", "stdout"]])

    def test_a_retirement_refusal_outranks_a_diagnostic_failure(self):
        real = owned()

        def acquire(arguments, native, register, **options):
            def adopt(group):
                group.settle = lambda: False
                register(group)

            return real.acquire_owned(arguments, native, adopt, **options)

        with mock.patch.object(subject, "_checkpoint_from_capture", side_effect=OSError):
            with self.assertRaises(ValueError) as caught:
                self.capture(ownership=SimpleNamespace(acquire_owned=acquire))
        self.assertNotIsInstance(caught.exception, subject.ProbeObservationRefused)
        self.assertIs(self.evidence[0]["retirement_ack"], False)


class Custody(unittest.TestCase):
    def test_retirement_ignores_interrupts_and_restores_the_handlers(self):
        def handler(_number, _frame):
            return None

        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.signal(number, handler))
        seen = []

        def settle():
            seen.append((signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)))
            return True

        subject.retire([SimpleNamespace(settle=settle)])
        self.assertEqual(seen, [(signal.SIG_IGN, signal.SIG_IGN)])
        self.assertIs(signal.getsignal(signal.SIGTERM), handler)
        self.assertIs(signal.getsignal(signal.SIGINT), handler)

    def test_no_sample_is_no_terminal(self):
        self.assertIsNone(subject.terminal_summary(None, None))


class Answers(unittest.TestCase):
    def refused(self, function, *arguments):
        with self.assertRaisesRegex(ValueError, "^probe_refused$"):
            function(*arguments)

    def test_absent_and_invalid_segments_claim_no_native_call(self):
        nothing = {"call_attempted": False, "native_returned": False}
        self.assertEqual(
            subject.permission_preflight_summary(b"a" * LIMIT, "discovery"),
            (b"a" * LIMIT, {"state": "absent", **nothing}),
        )
        self.assertEqual(
            subject.permission_preflight_summary(b"a" * (LIMIT + 1), "discovery"),
            (None, {"state": "invalid_grammar", **nothing}),
        )

    def test_only_discovery_may_carry_checkpoints(self):
        self.assertEqual(
            subject.checkpoint_summary(b"ASCP:1\n", "cli_help"), {"valid": False, "last": 0}
        )

    def test_repeated_keys_and_foreign_states_are_refused(self):
        self.refused(subject.unique_object, [("a", 1), ("a", 1)])
        value = {"version": 1, "status": "other", "choices": [], "truncated": False}
        self.refused(subject.validate, json.dumps(value).encode())
        self.refused(subject.validate, b"")
        self.refused(subject.validate_permission_preflight, b"")

    def test_an_sdk_answer_is_bounded_bytes(self):
        self.refused(subject.sdk_tool_path, bytearray(b"/tmp\n"))
        self.refused(subject.sdk_tool_path, b"/" + b"a" * 4095 + b"\n")
        with tempfile.TemporaryDirectory() as temporary:
            path = str(Path(temporary).resolve())
            while len(path) < 4095:
                step = min(200, 4095 - len(path) - 1)
                if 4095 - len(path) - step - 1 == 1:
                    step -= 1
                path += "/" + "d" * step
                Path(path).mkdir()
            self.assertEqual(len(path), 4095)
            self.assertEqual(str(subject.sdk_tool_path(path.encode() + b"\n")), path)

    def test_a_one_byte_file_named_by_text_is_leased(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "f"
            path.write_bytes(b"a")
            self.assertEqual(subject.lease_file(str(path), 1)[0], path)


class Retry(unittest.TestCase):
    def test_an_absent_target_is_retried_until_exactly_the_deadline(self):
        now, sleeps = [0.0], []

        def capture(arguments, *rest, **options):
            if arguments[0] == "/usr/bin/open":
                return b""
            now[0] += 0.125
            return b'{"mode":"permission_preflight","status":-600,"version":1}\n'

        def sleep(seconds):
            sleeps.append(seconds)
            now[0] += seconds

        with (
            mock.patch.object(subject, "capture", capture),
            mock.patch.object(subject.time, "monotonic", lambda: now[0]),
            mock.patch.object(subject.time, "sleep", sleep),
            self.assertRaises(subject.ProbeObservationRefused) as caught,
        ):
            build = {"image": "i", "leases": {}}
            subject.discover_with_native_preflight("s", build, None, None, [], {})
        self.assertEqual(caught.exception.kind, "target_not_running")
        self.assertEqual(now[0], 45.0)
        self.assertEqual(set(sleeps[:-1]), {0.25})
        self.assertLess(sleeps[-1], 0.25)


if __name__ == "__main__":
    unittest.main()
