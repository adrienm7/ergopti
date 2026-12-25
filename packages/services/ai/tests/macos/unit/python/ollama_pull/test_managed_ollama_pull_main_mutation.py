# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_pull_main_mutation.py

"""Pin the pull's entry point."""

import contextlib
import io
import json
import signal
import sys
import types
import unittest
from unittest import mock

from mounted_source import load_source
from pull_support import (
    NAME,
    NONCE,
    PULL,
    REFUSAL,
    REFUSED_PREFIX,
    Time,
    temporary_directory,
    refusal_proof,
)


class Files:
    def __init__(self, *arguments):
        self.arguments, self.calls, self.sealed = arguments, [], False

    def bind(self, *values):
        self.calls.append(("bind", values))

    def seal_window(self, *values):
        self.calls.append(("seal", values))

    def remove(self):
        self.calls.append(("remove", ()))

    def close(self):
        self.calls.append(("close", ()))


class MainTests(unittest.TestCase):
    def setUp(self):
        self.receipt = temporary_directory(self) / "receipt"
        self.receipt.touch()
        self.receipt.chmod(0o600)
        self.options = {
            "--admission-timeout": "20",
            "--idle-timeout": "1.0005",
            "--retirement-timeout": "2.0005",
            "--maximum-bytes": "4096",
            "--receipt-path": str(self.receipt),
            "--nonce": NONCE,
        }
        self.value = {"receipt_path": str(self.receipt), "nonce": NONCE, "anchor": {"a": 1}}
        self.handlers, self.files, self.executions, self.deadlines = {}, [], [], []
        self.request_error = None
        self.scenario = lambda keywords: 7

    def run_main(self):
        def request(deadline):
            self.deadlines.append(deadline)
            if self.request_error is not None:
                raise self.request_error
            return self.value

        def files(*arguments):
            self.files.append(Files(*arguments))
            return self.files[-1]

        def execute(value, **keywords):
            self.executions.append((value, keywords))
            return self.scenario(keywords)

        fake_signal = types.SimpleNamespace(
            SIGTERM=signal.SIGTERM,
            SIGINT=signal.SIGINT,
            SIGHUP=signal.SIGHUP,
            signal=self.handlers.__setitem__,
        )
        arguments = ["pull"]
        for name, value in self.options.items():
            arguments += [name, value]
        self.output, self.errors = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(PULL, "signal", fake_signal),
            mock.patch.object(PULL, "time", Time()),
            mock.patch.object(PULL, "request", request),
            mock.patch.object(PULL, "execute", execute),
            mock.patch.object(PULL.AUTH, "OperationFiles", files),
            mock.patch.object(sys, "argv", arguments),
            contextlib.redirect_stdout(self.output),
            contextlib.redirect_stderr(self.errors),
        ):
            return PULL.main()

    def published(self):
        data = self.receipt.read_bytes()
        return json.loads(data) if data else None

    def test_wires_the_pull_with_its_clocks_and_policy(self):
        def scenario(keywords):
            keywords["before_submit"]("owner")
            keywords["on_retirement_clock"](55.0)
            return 7

        self.scenario = scenario
        self.assertEqual(self.run_main(), 7)
        self.assertEqual(self.deadlines, [1020.0])
        [(value, keywords)] = self.executions
        self.assertIs(value, self.value)
        self.assertIs(keywords["owner_factory"], PULL.select_owner)
        self.assertEqual(
            [keywords[name] for name in ("idle_timeout", "maximum_bytes", "deadline")],
            [1.0005, 4096, 1020.0],
        )
        self.assertEqual(keywords["retirement_timeout"], 2.0005)
        self.assertEqual(set(self.handlers), {signal.SIGTERM, signal.SIGINT, signal.SIGHUP})
        for handler in self.handlers.values():
            self.assertEqual(handler, keywords["cancellation"].signal)
        [files] = self.files
        self.assertEqual(files.arguments, ({"a": 1}, NONCE))
        policy = {"retirement_ms": 2001, "idle_ms": 1001, "maximum_bytes": 4096}
        self.assertEqual(
            files.calls,
            [
                (
                    "bind",
                    ("owner", policy, PULL.POLICY.private_session, PULL.PORTS.listener),
                ),
                ("seal", (55.0, PULL.CLEANUP.boot_session)),
                ("close", ()),
            ],
        )
        self.assertIsNone(self.published())
        self.assertFalse(keywords["private_receipt"].published)

    def test_only_unsealed_retired_handoffs_are_removed(self):
        for state, sealed, removed in (
            ("retired", False, True),
            ("retired", True, False),
            ("pending", False, False),
        ):
            with self.subTest(state=state, sealed=sealed):

                def scenario(keywords, state=state, sealed=sealed):
                    self.files[-1].sealed = sealed
                    keywords["on_completion"]({"state": state})
                    return 0

                self.scenario = scenario
                self.run_main()
                self.assertEqual(("remove", ()) in self.files[-1].calls, removed)

    def test_progress_is_reduced_to_closed_lines(self):
        def scenario(keywords):
            emit = keywords["emit"]
            emit({"status": "pulling x", "digest": "a", "completed": 1, "total": 4})
            emit({"status": "pulling y", "digest": "b", "completed": 2, "total": 2})
            emit({"status": "success"})
            emit({"outcome": "error_row"})
            emit({"error": "no such host /private"})
            emit({"status": "writing manifest"})
            emit({"status": "pulling z", "completed": 1})
            emit({"status": "pulling z", "total": 1})
            emit({"digest": "d"})
            return 0

        self.scenario = scenario
        # A frame with neither bytes nor a status is ignored, never a refusal.
        self.assertEqual(self.run_main(), 0)
        self.assertEqual(
            self.output.getvalue().splitlines(),
            [
                "OLLAMA_PULL_BYTES 1 4",
                "OLLAMA_PULL_BYTES 3 6",
                "OLLAMA_PULL_COMPLETE",
                "OLLAMA_PULL_OUTCOME error_row",
                "OLLAMA_PULL_ERROR dns",
                "OLLAMA_PULL_STATUS writing_manifest",
                "OLLAMA_PULL_STATUS pulling_layer",
                "OLLAMA_PULL_STATUS pulling_layer",
            ],
        )

    def test_progress_lines_are_flushed_as_they_arrive(self):
        flushed = []

        class Stream(io.StringIO):
            def flush(self):
                flushed.append(self.getvalue().count("\n"))

        def scenario(keywords):
            with contextlib.redirect_stdout(Stream()):
                for progress in (
                    {"completed": 1, "total": 1},
                    {"status": "success"},
                    {"outcome": "x"},
                    {"error": "x"},
                    {"status": "x"},
                ):
                    keywords["emit"](progress)
            return 0

        self.scenario = scenario
        self.run_main()
        self.assertEqual(sorted(set(flushed)), [1, 2, 3, 4, 5])

    def test_invalid_options_exit_64_before_opening_the_receipt(self):
        cases = [
            (name, value)
            for name in ("--admission-timeout", "--idle-timeout", "--retirement-timeout")
            for value in ("0", "-1", "inf", "nan")
        ]
        cases += [
            ("--maximum-bytes", "0"),
            ("--maximum-bytes", "65537"),
            ("--receipt-path", "relative"),
            ("--nonce", NONCE[:-1]),
            ("--nonce", NONCE + "1"),
        ]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                original = self.options[name]
                self.options[name] = value
                self.assertEqual(self.run_main(), 64)
                self.assertEqual((self.deadlines, self.published()), ([], None))
                self.options[name] = original

    def test_sub_second_clocks_are_accepted(self):
        for name in ("--admission-timeout", "--idle-timeout", "--retirement-timeout"):
            self.options[name] = "0.5"
        self.assertEqual(self.run_main(), 7)

    def test_maximum_bytes_bounds_are_inclusive(self):
        for value in ("1", "65536"):
            self.options["--maximum-bytes"] = value
            self.assertEqual(self.run_main(), 7)

    def test_every_option_is_required(self):
        for name in list(self.options):
            with self.subTest(name=name):
                value = self.options.pop(name)
                with self.assertRaises(SystemExit) as caught:
                    self.run_main()
                self.assertEqual(caught.exception.code, 2)
                self.options[name] = value

    def assert_pre_dispatch(self, status):
        self.assertEqual(self.run_main(), status)
        self.assertEqual(self.published(), refusal_proof(status))
        self.assertEqual(self.executions, [])
        self.receipt.write_bytes(b"")

    def test_refused_request_closes_the_task_slot(self):
        self.request_error = REFUSAL("protocol")
        self.assert_pre_dispatch(78)
        self.assertRegex(
            self.errors.getvalue(), r"\A" + REFUSED_PREFIX + r"RuntimeRefusal at .+\.\n\Z"
        )
        self.request_error = PULL.Cancelled()
        self.assert_pre_dispatch(130)
        self.assertEqual(self.errors.getvalue(), "")

    def test_request_must_repeat_the_command_line_identity(self):
        for name in ("receipt_path", "nonce"):
            with self.subTest(name=name):
                original = self.value[name]
                self.value[name] = "other"
                self.assert_pre_dispatch(78)
                self.value[name] = original

    def test_clock_policy_fits_a_signed_32_bit_millisecond(self):
        for name in ("--idle-timeout", "--retirement-timeout"):
            with self.subTest(name=name):
                original = self.options[name]
                self.options[name] = "2147483.6465"
                self.assertEqual(self.run_main(), 7)
                self.options[name] = "2147483.6475"
                self.executions.clear()
                self.assert_pre_dispatch(78)
                self.assertIn(("close", ()), self.files[-1].calls)
                self.options[name] = original

    def test_after_dispatch_only_execute_may_publish(self):
        for error, status in ((RuntimeError(), 78), (PULL.Cancelled(), 130)):
            with self.subTest(status=status):

                def scenario(keywords, error=error):
                    raise error

                self.scenario = scenario
                self.assertEqual(self.run_main(), status)
                self.assertIsNone(self.published())
                self.assertEqual(self.files[-1].calls, [("close", ())])

    def test_unreservable_receipt_exits_78(self):
        self.receipt.write_bytes(b"used")
        self.assertEqual(self.run_main(), 78)
        self.assertEqual((self.deadlines, self.receipt.read_bytes()), ([], b"used"))
        self.assertTrue(self.errors.getvalue().startswith(REFUSED_PREFIX))

    def test_script_entry_exits_with_the_result_of_main(self):
        self.options["--maximum-bytes"] = "0"
        arguments = ["pull"]
        for name, value in self.options.items():
            arguments += [name, value]
        with mock.patch.object(sys, "argv", arguments):
            with self.assertRaises(SystemExit) as caught:
                load_source(NAME, "__main__")
        self.assertEqual(caught.exception.code, 64)


if __name__ == "__main__":
    unittest.main()
