# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_bootstrap_http_command_mutation.py

"""Behaviour of the bootstrap command: arguments, exit statuses and failure provenance.

The report is the only thing a log keeps of a failed bootstrap, so each field is
pinned with the closed vocabulary it may hold and with what must never enter it.
"""

import io
import json
import runpy
import signal
import subprocess
import sys
import unittest
from unittest import mock

import managed_bootstrap_tree as fixture
from managed_bootstrap_tree import Requests, Response

URL = "https://origin.example/a"
PREFIX = "# managed_bootstrap_failure "
PAC_STAGE = "native_pac_download"
PAC_LINES = (
    "# managed_bootstrap_route direct_fallback=native_pac_download\n"
    "__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:native_pac_download\n"
    "WARNING: The automatic network configuration could not be used "
    "(native_pac_download). Trying a direct connection.\n"
)


class CommandCase(unittest.TestCase):
    def setUp(self):
        fixture.isolate(self)
        self.module = self.tree.load()

    def engine(self, stages=None):
        """Register a loaded native engine with this stage vocabulary."""
        engine = type(sys)(fixture.NATIVE_NAME)
        engine.FAILURE_STAGES = {PAC_STAGE: ("unavailable",)} if stages is None else stages
        sys.modules[fixture.NATIVE_NAME] = engine
        return engine


# ========================
# ===== PAC fallback =====
# ========================


class PacFallback(CommandCase):
    def test_the_first_fallback_warns_and_the_next_ones_only_name_the_step(self):
        self.engine({PAC_STAGE: (), "native_wpad_discovery": ()})
        self.module._report_route_fallback(PAC_STAGE)
        self.assertEqual(self.stderr.flushed, PAC_LINES)
        self.module._report_route_fallback("native_wpad_discovery")
        self.assertEqual(
            self.stderr.flushed,
            PAC_LINES + "# managed_bootstrap_route direct_fallback=native_wpad_discovery\n",
        )
        self.module._report_pac_fallback_outcome("connect")
        self.assertIn("unreachable (native_pac_download)", self.stderr.flushed)

    def test_every_printed_line_is_received_at_once(self):
        self.engine()
        received = []
        real = self.stderr.flush

        def flush():
            real()
            received.append(self.stderr.flushed.count("\n"))

        self.stderr.flush = flush
        self.module._report_route_fallback(PAC_STAGE)
        self.assertEqual(received, [1, 2, 3])

    def test_a_stage_outside_the_loaded_vocabulary_is_never_printed(self):
        private = "http://pac.private.example/"
        for stages, stage in (
            ({PAC_STAGE: ()}, private),
            ({PAC_STAGE: ()}, None),
            ({PAC_STAGE: ()}, [PAC_STAGE]),
            ({5: ()}, 5),
            ((private,), private),
        ):
            with self.subTest(stages=stages, stage=stage):
                self.engine(stages)
                self.module._report_route_fallback(stage)
        sys.modules.pop(fixture.NATIVE_NAME)
        self.module._report_route_fallback(PAC_STAGE)
        self.assertEqual(self.stderr.getvalue(), "")
        # The same call does print once the engine declares the stage.
        self.engine()
        self.module._report_route_fallback(PAC_STAGE)
        self.assertEqual(self.stderr.getvalue(), PAC_LINES)

    def test_the_outcome_is_said_once_and_only_after_a_fallback(self):
        self.module._report_pac_fallback_outcome(None)
        self.assertEqual(self.stderr.getvalue(), "")
        self.engine()
        self.module._report_route_fallback(PAC_STAGE)
        self.module._report_pac_fallback_outcome(None)
        worked = (
            "The direct connection worked after the automatic network configuration failed "
            "(native_pac_download).\n"
        )
        self.assertEqual(self.stderr.flushed, PAC_LINES + worked)
        self.module._report_pac_fallback_outcome("connect")
        self.assertEqual(self.stderr.getvalue(), PAC_LINES + worked)

    def test_a_failed_direct_attempt_names_its_cause(self):
        self.engine()
        self.module._report_route_fallback(PAC_STAGE)
        self.module._report_pac_fallback_outcome("connect")
        self.assertEqual(
            self.stderr.flushed,
            PAC_LINES + "The automatic network configuration was unreachable "
            "(native_pac_download) and the direct connection failed (connect).\n",
        )

    def test_a_download_reports_its_fallback_and_its_success(self):
        self.engine()
        body = Response(200, [b"abc"], route_fallback=PAC_STAGE)
        digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        output = self.tree.root / "asset"
        deadline = self.module.time.monotonic() + 60
        self.module.download(URL, output, digest, 3, deadline, 5, Requests(body))
        self.assertTrue(self.stderr.getvalue().startswith(PAC_LINES))
        self.assertIn("The direct connection worked", self.stderr.getvalue())


# ==============================
# ===== Failure provenance =====
# ==============================

NATIVE = {
    "stage": "native_body",
    "exception_class": "NativeHTTPError",
    "native_child_pid": 42,
    "native_child_status": 74,
    "native_receipt_reason": "connect",
    "cleanup": "confirmed",
}
UNKNOWN = {
    "version": 1,
    "stage": "bootstrap",
    "exception_class": "other",
    "native_child_pid": None,
    "native_child_status": None,
    "native_receipt_reason": None,
    "cleanup": "unconfirmed",
}


class FailureProvenance(CommandCase):
    def report(self, failure=None, **attributes):
        """The fact the module returns, after checking the line it printed for it."""
        failure = RuntimeError("private text") if failure is None else failure
        for name, value in attributes.items():
            setattr(failure, name, value)
        start = len(self.stderr.getvalue())
        fact = self.module._report_failure(failure, "connect")
        first, *others = self.stderr.getvalue()[start:].splitlines()
        self.assertEqual(first, PREFIX + json.dumps(fact, sort_keys=True))
        self.assertEqual(others[-1], "Managed bootstrap request failed: connect.")
        return fact

    def native(self, **changes):
        return self.report(native_diagnostic=NATIVE | changes)

    def test_an_unknown_failure_keeps_only_the_closed_defaults(self):
        self.assertEqual(self.report(), UNKNOWN)
        self.assertNotIn("private text", self.stderr.getvalue())
        self.assertEqual(self.stderr.getvalue().count("\n"), 2)

    def test_the_exception_class_is_a_known_name_or_its_known_base(self):
        class NativeHTTPError(Exception):
            pass

        class Private(Exception):
            pass

        class BootstrapFailure(OSError):
            pass

        for failure, expected in (
            (NativeHTTPError(), "NativeHTTPError"),
            (self.module.BootstrapFailure("http"), "BootstrapFailure"),
            (BootstrapFailure(), "OSError"),
            (Private(), "other"),
            (subprocess.TimeoutExpired("uv", 1), "TimeoutExpired"),
            (FileNotFoundError(), "OSError"),
            # Both an OSError and a ValueError: the first class of the list names it.
            (io.UnsupportedOperation(), "OSError"),
            (ModuleNotFoundError(), "ImportError"),
            (json.JSONDecodeError("m", "d", 0), "ValueError"),
            (TypeError(), "TypeError"),
            (AttributeError(), "AttributeError"),
        ):
            with self.subTest(expected=expected, failure=failure):
                self.assertEqual(self.report(failure)["exception_class"], expected)

    def test_the_bootstrap_stage_is_a_known_one(self):
        for stage in ("native_import", "native_request", "native_body", "bootstrap"):
            with self.subTest(stage=stage):
                self.assertEqual(self.report(bootstrap_stage=stage)["stage"], stage)
        for stage in ("private", ["native_import"], None):
            with self.subTest(stage=stage):
                self.assertEqual(self.report(bootstrap_stage=stage)["stage"], "bootstrap")

    def test_a_confirmed_native_diagnostic_is_projected(self):
        fact = self.report(bootstrap_stage="native_request", native_diagnostic=dict(NATIVE))
        self.assertEqual(fact, {"version": 1} | NATIVE)

    def test_every_native_stage_and_class_of_the_contract_is_kept(self):
        for stage in (
            ["bootstrap", "native_import", "native_request", "native_identity"]
            + ["native_spawn", "native_pipe_setup", "native_write", "native_first_frame"]
            + ["native_head", "native_terminal", "native_body", "native_cleanup"]
        ):
            with self.subTest(stage=stage):
                self.assertEqual(
                    self.native(stage=stage), {"version": 1} | NATIVE | {"stage": stage}
                )
        for name in ["NativeHTTPError", "BootstrapFailure", "TimeoutExpired", "OSError"] + [
            "ImportError",
            "ValueError",
            "TypeError",
            "AttributeError",
            "other",
        ]:
            with self.subTest(name=name):
                fact = self.native(exception_class=name)
                self.assertEqual(fact, {"version": 1} | NATIVE | {"exception_class": name})

    def test_an_unconfirmed_cleanup_hides_the_child(self):
        self.assertEqual(
            self.native(cleanup="unconfirmed"),
            UNKNOWN | {"stage": "native_body", "exception_class": "NativeHTTPError"},
        )

    def test_a_diagnostic_of_another_shape_is_ignored_whole(self):
        class Mapping(dict):
            pass

        without = {key: value for key, value in NATIVE.items() if key != "native_child_pid"}
        for diagnostic in (
            None,
            list(NATIVE),
            Mapping(NATIVE),
            NATIVE | {"version": 1},
            without,
            NATIVE | {"stage": "private"},
            NATIVE | {"stage": ["native_body"]},
            NATIVE | {"exception_class": "Private"},
            NATIVE | {"exception_class": ["OSError"]},
            NATIVE | {"cleanup": "maybe"},
            NATIVE | {"cleanup": ["confirmed"]},
        ):
            with self.subTest(diagnostic=diagnostic):
                self.assertEqual(self.report(native_diagnostic=diagnostic), UNKNOWN)

    def test_the_child_pid_is_a_positive_integer(self):
        self.assertEqual(self.native(native_child_pid=1)["native_child_pid"], 1)
        for pid in (0, -1, True, "42"):
            with self.subTest(pid=pid):
                self.assertEqual(
                    self.native(native_child_pid=pid),
                    {"version": 1} | NATIVE | {"native_child_pid": None},
                )

    def test_the_child_status_is_a_bounded_integer(self):
        for status in (-65535, 0, 65535):
            with self.subTest(status=status):
                self.assertEqual(
                    self.native(native_child_status=status)["native_child_status"], status
                )
        for status in (-65536, 65536, False, "74"):
            with self.subTest(status=status):
                self.assertEqual(
                    self.native(native_child_status=status),
                    {"version": 1} | NATIVE | {"native_child_status": None},
                )

    def test_the_receipt_reason_is_a_closed_word(self):
        for reason in ["complete", "deadline", "cancelled", "offline", "certificate"] + [
            "proxy",
            "connect",
            "unavailable",
            "protocol",
            "content_encoding",
        ]:
            with self.subTest(reason=reason):
                fact = self.native(native_receipt_reason=reason)
                self.assertEqual(fact["native_receipt_reason"], reason)
        for reason in ("private", ["connect"], None):
            with self.subTest(reason=reason):
                self.assertEqual(
                    self.native(native_receipt_reason=reason),
                    {"version": 1} | NATIVE | {"native_receipt_reason": None},
                )

    def test_a_narrow_stage_needs_the_reason_its_engine_declares(self):
        narrow = {"stage": PAC_STAGE, "native_receipt_reason": "unavailable"}
        self.assertEqual(self.native(**narrow), UNKNOWN)
        self.engine((PAC_STAGE,))
        self.assertEqual(self.native(**narrow), UNKNOWN)
        self.engine()
        self.assertEqual(self.native(**narrow), {"version": 1} | NATIVE | narrow)
        for reason in ("connect", None):
            with self.subTest(reason=reason):
                self.assertEqual(self.native(**narrow | {"native_receipt_reason": reason}), UNKNOWN)
        self.engine({PAC_STAGE: (None,)})
        self.assertEqual(self.native(**narrow | {"native_receipt_reason": None}), UNKNOWN)

    def test_a_failure_after_a_fallback_reports_both(self):
        self.engine()
        self.report(native_route_fallback=PAC_STAGE)
        lines = self.stderr.getvalue().split("\n", 1)[1]
        self.assertEqual(
            lines,
            PAC_LINES + "The automatic network configuration was unreachable "
            "(native_pac_download) and the direct connection failed (connect).\n"
            "Managed bootstrap request failed: connect.\n",
        )


# =====================
# ===== Arguments =====
# =====================


class Arguments(CommandCase):
    def setUp(self):
        super().setUp()
        fixture.use_clock(self, self.module)
        self.calls = []
        self.handlers = {}
        for name in ("download", "install_python", "sync_dependencies"):
            self.start(self.module, name, lambda *a, name=name: self.calls.append((name, *a)))
        self.start(self.module.signal, "signal", self.handlers.__setitem__)

    def start(self, owner, name, value):
        patcher = mock.patch.object(owner, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_main(self, *action, timeout="50", idle="7"):
        self.module.main(["--timeout", timeout, "--idle-timeout", idle, *action])

    def test_each_action_receives_its_arguments_and_the_deadline(self):
        base = ["download", "--url", URL, "--output", "/o", "--sha256", "d"]
        self.run_main(*base, "--size", "9")
        self.run_main(*base)
        self.run_main("python-install", "--uv", "/uv", "--request", "r")
        self.run_main("sync", "--uv", "/uv", "--project", "/p", "--python", "/py")
        self.assertEqual(
            self.calls,
            [
                ("download", URL, "/o", "d", 9, 150.0, 7.0),
                ("download", URL, "/o", "d", None, 150.0, 7.0),
                ("install_python", "/uv", "r", 150.0, 7.0),
                ("sync_dependencies", "/uv", "/p", "/py", 150.0, 7.0),
            ],
        )

    def test_every_argument_is_required(self):
        complete = (
            ["--timeout", "5", "--idle-timeout", "5"],
            ["download", "--url", URL, "--output", "/o", "--sha256", "d"],
            ["python-install", "--uv", "/uv", "--request", "r"],
            ["sync", "--uv", "/uv", "--project", "/p", "--python", "/py"],
        )
        attempts = [complete[0]]
        for action in complete[1:]:
            attempts += [
                complete[0] + action[:index] + action[index + 2 :]
                for index in range(1, len(action), 2)
            ]
        attempts += [complete[0][2:] + complete[2], complete[0][:2] + complete[2]]
        for arguments in attempts:
            with self.subTest(arguments=arguments):
                with self.assertRaises(SystemExit) as caught:
                    self.module.main(arguments)
                self.assertEqual(caught.exception.code, 2)
        self.assertEqual(self.calls, [])

    def test_both_timeouts_are_finite_and_positive(self):
        for value in ("0", "-1", "nan", "inf"):
            for option in ("timeout", "idle"):
                with self.subTest(value=value, option=option):
                    with self.assertRaises(self.module.BootstrapFailure) as caught:
                        self.run_main(
                            "python-install", "--uv", "u", "--request", "r", **{option: value}
                        )
                    self.assertEqual(caught.exception.reason, "protocol")
        self.assertEqual((self.calls, self.handlers), ([], {}))
        self.run_main("python-install", "--uv", "u", "--request", "r", timeout="0.5", idle="0.5")
        self.assertEqual(self.calls, [("install_python", "u", "r", 100.5, 0.5)])

    def test_a_termination_signal_raises_through_the_owned_work(self):
        self.start(sys, "dont_write_bytecode", False)
        self.run_main("python-install", "--uv", "/uv", "--request", "r")
        self.assertIs(sys.dont_write_bytecode, True)
        self.assertEqual(set(self.handlers), {signal.SIGINT, signal.SIGTERM, signal.SIGHUP})
        for handler in self.handlers.values():
            with self.assertRaises(self.module.BootstrapFailure) as caught:
                handler(signal.SIGTERM, None)
            self.assertEqual(caught.exception.reason, "cancelled")


# =========================
# ===== Exit statuses =====
# =========================


class ExitStatus(CommandCase):
    def run_script(self, failure):
        """Run the file as a program whose first native request fails this way."""
        engine = self.engine()
        engine.open_request = mock.Mock(side_effect=failure)
        output = self.tree.root / "asset"
        arguments = ["--timeout", "60", "--idle-timeout", "5", "download", "--url", URL]
        arguments += ["--output", str(output), "--sha256", "0" * 64]
        start = len(self.stderr.getvalue())
        with mock.patch.object(sys, "argv", ["bootstrap", *arguments]):
            with mock.patch.object(signal, "signal"):
                with self.assertRaises(SystemExit) as caught:
                    runpy.run_path(
                        str(self.tree.engine / "managed_bootstrap_http.py"), run_name="__main__"
                    )
        self.assertEqual(engine.open_request.call_count, 1)
        return caught.exception.code, self.stderr.getvalue()[start:].splitlines()[-1]

    def failure(self, reason, status=None):
        failure = RuntimeError("private text")
        failure.reason = reason
        if status is not None:
            failure.native_diagnostic = NATIVE | {"native_child_status": status}
        return failure

    def test_every_public_reason_is_printed_as_itself(self):
        for reason in (
            ["integrity", "dependency", "deadline", "cancelled", "unavailable"]
            + ["protocol", "redirect", "http", "file_create", "offline"]
            + ["certificate", "proxy", "connect", "content_encoding"]
        ):
            with self.subTest(reason=reason):
                self.assertEqual(
                    self.run_script(self.failure(reason)),
                    (74, f"Managed bootstrap request failed: {reason}."),
                )

    def test_any_other_failure_is_unavailable(self):
        line = "Managed bootstrap request failed: unavailable."
        for failure in (self.failure("private"), self.failure(""), RuntimeError("private text")):
            with self.subTest(failure=failure):
                self.assertEqual(self.run_script(failure), (74, line))
        self.assertNotIn("private", self.stderr.getvalue())

    def test_a_configuration_refusal_has_its_own_status(self):
        line = "Managed bootstrap request failed: proxy."
        self.assertEqual(self.run_script(self.failure("proxy", 78)), (78, line))
        self.assertEqual(self.run_script(self.failure("proxy", 77)), (74, line))


if __name__ == "__main__":
    unittest.main()
