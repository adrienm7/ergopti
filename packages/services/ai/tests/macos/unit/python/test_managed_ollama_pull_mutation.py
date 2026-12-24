"""Pin the pull's output lines, retirement proof, refusal receipt and entry point."""

import contextlib
import io
import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import types
import unittest
from unittest import mock

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_pull"
REPOSITORY = Path(__file__).resolve().parents[7]
APP = REPOSITORY / "apps/ergoptia/src/macos/ai/engine/ollama"
SOURCE = Path(
    os.environ.get(
        "ERGOPTI_MUT_SOURCE_DIR",
        REPOSITORY / "packages/services/ai/src/macos/engine/ollama",
    )
)


def load_source(module_name):
    """Run the package source as if it sat in the app mount, where its imports resolve."""
    installed = str(APP / (NAME + ".py"))
    module = types.ModuleType(module_name)
    module.__file__ = installed
    before, bytecode = set(sys.modules), sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        code = compile((SOURCE / (NAME + ".py")).read_text("utf-8"), installed, "exec")
        exec(code, module.__dict__)
    finally:
        sys.dont_write_bytecode = bytecode
        for added in set(sys.modules) - before:
            if added.startswith("ergopti"):
                del sys.modules[added]
    return module


PULL = load_source("mutation_pull")
REFUSAL = PULL.POLICY.RuntimeRefusal
SESSION_REFUSAL = PULL.SESSIONS.POLICY.RuntimeRefusal
RUNTIME_REFUSAL = PULL.RUNTIME.POLICY.RuntimeRefusal
NONCE = "12345678-1234-1234-1234-123456789012"
REFUSED_PREFIX = "Managed Ollama pull admission refused: "


class Time:
    """A monotonic clock that only `sleep` and the test advance."""

    def __init__(self, now=1000.0):
        self.now, self.sleeps = now, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


def temporary_directory(test):
    temporary = tempfile.TemporaryDirectory()
    test.addCleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


# =======================================
# ===== 2) Progress lines and words =====
# =======================================


class VocabularyTests(unittest.TestCase):
    def test_bytes_are_summed_per_layer_and_clamped(self):
        layers = {}
        frame = {"digest": "a", "completed": 40, "total": 100}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 40 100")
        frame = {"digest": "b", "completed": 12, "total": 10}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 50 110")
        frame = {"digest": "a", "completed": 100, "total": 100}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 110 110")
        frame = {"completed": 1, "total": 2}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 111 112")
        frame = {"digest": "", "completed": 2, "total": 2}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 112 112")

    def test_status_words(self):
        cases = {
            "pulling manifest": "pulling_manifest",
            "verifying sha256 digest": "verifying_digest",
            "writing manifest": "writing_manifest",
            "removing unused layers": "removing_unused_layers",
            "pulling 0123abc": "pulling_layer",
            "couldn't remove unused layers: /private": "unused_layers_not_removed",
            "success": "other",
            "pulling": "other",
        }
        for status, word in cases.items():
            with self.subTest(status=status):
                self.assertEqual(PULL.status_word(status), word)

    def test_error_classes(self):
        cases = {
            "Digest Mismatch": "digest_mismatch",
            "no space left on device": "no_space",
            "not enough space on the disk": "no_space",
            "permission denied": "permission_denied",
            "context canceled": "cancelled",
            "max retries exceeded": "max_retries",
            "pull model manifest: context deadline exceeded": "timeout",
            "pull model manifest: i/o timeout": "timeout",
            "x509: certificate signed by unknown authority": "certificate",
            "TLS handshake failure": "certificate",
            "dial tcp: lookup: no such host": "dns",
            "connect: connection refused": "connection",
            "read: connection reset by peer": "connection",
            "unexpected EOF": "connection",
            "429 Too Many Requests": "rate_limited",
            "pull model manifest: file does not exist": "manifest",
            "file does not exist": "not_found",
            "something else": "other",
        }
        for error, word in cases.items():
            with self.subTest(error=error):
                self.assertEqual(PULL.error_class(error), word)


# ======================
# ===== 3) execute =====
# ======================


class Work:
    """A pull owner whose daemon answers are scripted."""

    def __init__(self, clock, *, result=True, error=None, answers=(True,)):
        self.clock, self.result, self.error = clock, result, error
        self.answers = list(answers)
        self.submitted = self.request_finished = False
        self.retired = False
        self.admitted, self.listener, self.operation = True, {}, "op"
        self.session = {"source_commit": "s", "binary_sha256": "b", "asset_sha256": "a"}
        self.pulls, self.retirements = [], []
        self.finishes = True

    @property
    def pending(self):
        return self.submitted and not self.retired

    def pull(self, model, emit, timeout):
        self.pulls.append((model, emit, timeout))
        self.submitted = True
        self.request_finished = self.finishes
        if self.error is not None:
            raise self.error
        return self.result

    def retirement(self, timeout):
        self.retirements.append(timeout)
        answer = self.answers.pop(0) if self.answers else False
        if isinstance(answer, BaseException):
            raise answer
        self.retired = answer
        return answer


class ExecuteTests(unittest.TestCase):
    def setUp(self):
        self.clock = Time()
        patcher = mock.patch.object(PULL, "time", self.clock)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.cancellation = PULL.Cancellation()
        self.published, self.emitted, self.factory = [], [], []

    def execute(self, work, **keywords):
        def factory(*values):
            self.factory.append(values)
            if isinstance(work, BaseException):
                raise work
            return work

        receipt = types.SimpleNamespace(publish=self.published.append)
        return PULL.execute(
            {"model": "m", "nonce": "n"},
            owner_factory=factory,
            idle_timeout=2.0,
            maximum_bytes=7,
            deadline=1234.0,
            retirement_timeout=0.25,
            cancellation=self.cancellation,
            emit=self.emitted.append,
            private_receipt=receipt,
            **keywords,
        )

    def proof(self, **changes):
        expected = {
            "version": 1,
            "nonce": "n",
            "state": "retired",
            "worker_status": 0,
            "source_admitted": True,
            "listener_bound": True,
            "request_reaped": True,
            "daemon_operation_retired": True,
            "operation": "op",
            "source_commit": "s",
            "binary_sha256": "b",
            "asset_sha256": "a",
        }
        expected.update(changes)
        return expected

    def test_successful_pull_is_retired_and_published(self):
        work = Work(self.clock)
        order = []
        status = self.execute(
            work,
            before_submit=lambda owner: order.append((owner, list(work.pulls))),
            on_completion=lambda proof: order.append((dict(proof), list(self.published))),
        )
        self.assertEqual(status, 0)
        self.assertEqual(self.factory, [({"model": "m", "nonce": "n"}, 1234.0, 2.0, 7)])
        self.assertEqual(order, [(work, []), (self.proof(), [])])
        self.assertEqual((work.pulls[0][0], work.pulls[0][2]), ("m", None))
        self.assertEqual(work.retirements, [0.25])
        self.assertEqual(self.published, [self.proof()])
        self.assertEqual(self.emitted, [])
        self.assertTrue(self.cancellation.retiring)

    def test_unsuccessful_pull_returns_1_and_names_the_outcome(self):
        work = Work(self.clock, result=False)
        self.assertEqual(self.execute(work), 1)
        self.assertEqual(self.emitted, [{"outcome": "unknown"}])
        self.assertEqual(self.published, [self.proof(worker_status=1)])
        work = Work(self.clock, result=False)
        work.outcome = "error_row"
        self.execute(work)
        self.assertEqual(self.emitted[-1], {"outcome": "error_row"})

    def test_factory_failure_retires_with_nothing_submitted(self):
        for error, status in ((RuntimeError(), 78), (PULL.Cancelled(), 130)):
            with self.subTest(status=status):
                self.published.clear()
                self.assertEqual(self.execute(error), status)
                self.assertEqual(
                    self.published,
                    [
                        self.proof(
                            worker_status=status,
                            source_admitted=False,
                            listener_bound=False,
                            operation="",
                            source_commit="",
                            binary_sha256="",
                            asset_sha256="",
                        )
                    ],
                )

    def test_earlier_cancellation_prevents_submission(self):
        work = Work(self.clock)
        work.admitted, work.listener = False, None
        self.cancellation.requested = True
        self.assertEqual(self.execute(work), 130)
        self.assertEqual((work.pulls, work.retirements), ([], []))
        self.assertEqual(
            self.published,
            [
                self.proof(
                    worker_status=130,
                    source_admitted=False,
                    listener_bound=False,
                    operation="",
                )
            ],
        )

    def test_failed_and_cancelled_pulls_still_retire(self):
        for error, status in ((ValueError(), 78), (PULL.Cancelled(), 130)):
            with self.subTest(status=status):
                self.published.clear()
                self.assertEqual(self.execute(Work(self.clock, error=error)), status)
                self.assertEqual(self.published, [self.proof(worker_status=status)])

    def test_failure_while_naming_the_outcome_is_an_owner_failure(self):
        def broken(progress):
            raise OSError()

        self.emitted = types.SimpleNamespace(append=broken)
        self.assertEqual(self.execute(Work(self.clock, result=False)), 78)
        self.assertEqual(self.published, [self.proof(worker_status=78)])

    def test_uncaught_interruption_still_publishes_a_failed_status(self):
        with self.assertRaises(KeyboardInterrupt):
            self.execute(Work(self.clock, error=KeyboardInterrupt()))
        self.assertEqual(self.published, [self.proof(worker_status=78)])

    def pending(self, **changes):
        return self.proof(state="pending", worker_status=78, **changes)

    def test_retirement_polls_until_its_own_clock_ends(self):
        work = Work(self.clock, answers=())
        stops = []
        self.assertEqual(self.execute(work, on_retirement_clock=stops.append), 78)
        self.assertEqual(stops, [1000.25])
        self.assertEqual(len(work.retirements), 3)
        for observed, expected in zip(work.retirements, (0.25, 0.15, 0.05)):
            self.assertAlmostEqual(observed, expected)
        for observed, expected in zip(self.clock.sleeps, (0.1, 0.1, 0.05)):
            self.assertAlmostEqual(observed, expected)
        self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])

    def test_retirement_stops_at_the_first_confirmation(self):
        work = Work(self.clock, answers=(False, True))
        self.assertEqual(self.execute(work), 0)
        self.assertEqual(len(work.retirements), 2)
        self.assertEqual(self.clock.sleeps, [0.1])

    def test_no_poll_once_the_clock_is_exhausted(self):
        work = Work(self.clock)

        def late(stop):
            self.clock.now = stop

        self.assertEqual(self.execute(work, on_retirement_clock=late), 78)
        self.assertEqual(work.retirements, [])

    def test_retirement_failures_keep_the_operation_pending(self):
        def broken(stop):
            raise OSError()

        for work, keywords in (
            (Work(self.clock, answers=(OSError(),)), {}),
            (Work(self.clock), {"on_retirement_clock": broken}),
        ):
            self.published.clear()
            self.assertEqual(self.execute(work, **keywords), 78)
            self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])

    def test_unreaped_request_is_pending_even_when_retired(self):
        work = Work(self.clock)
        work.finishes = False
        self.assertEqual(self.execute(work), 78)
        self.assertEqual(self.published, [self.pending(request_reaped=False)])

    def test_submitted_work_no_longer_pending_is_not_assumed_retired(self):
        work = Work(self.clock)
        work.retired = True
        self.assertEqual(self.execute(work), 78)
        self.assertEqual(work.retirements, [])
        self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])


# =======================================
# ===== 4) Refusal receipt and main =====
# =======================================


def refusal_proof(status):
    return {
        "version": 1,
        "nonce": NONCE,
        "state": "retired",
        "worker_status": status,
        "source_admitted": False,
        "listener_bound": False,
        "request_reaped": True,
        "daemon_operation_retired": True,
        "operation": "",
        "source_commit": "",
        "binary_sha256": "",
        "asset_sha256": "",
    }


class RefusalReceiptTests(unittest.TestCase):
    def test_publishes_a_retired_refusal_once(self):
        published = []
        receipt = types.SimpleNamespace(published=False, publish=published.append)
        PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertEqual(published, [refusal_proof(78)])
        receipt.published = True
        PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertEqual(len(published), 1)

    def test_publication_failure_is_reported_not_raised(self):
        def fail(value):
            raise OSError("/private")

        receipt = types.SimpleNamespace(published=False, publish=fail)
        errors = io.StringIO()
        with contextlib.redirect_stderr(errors):
            PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertRegex(
            errors.getvalue(),
            r"\AManaged Ollama pull refusal receipt was not published: OSError at .+ fail.*\.\n\Z",
        )
        self.assertNotIn("/private", errors.getvalue())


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
        self.run_main()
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
                load_source("__main__")
        self.assertEqual(caught.exception.code, 64)


if __name__ == "__main__":
    unittest.main()
