# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_command_mutation.py
"""The command line of the managed Ollama runtime owner, and its refusal lines."""

import contextlib
import errno
import io
import json
import os
from pathlib import Path
import runpy
import signal
import subprocess
import sys
import unittest
from unittest.mock import patch

from managed_ollama_runtime_sandbox import NativeHTTPError, Sandbox

REFUSED = "Managed Ollama runtime admission refused.\n"
OPTIONS = {
    "--timeout": "50",
    "--idle-timeout": "5",
    "--connect-timeout": "4",
    "--minimum-bytes-per-second": "1",
}


# =============================
# ======= The command =========
# =============================


class Command(unittest.TestCase):
    def setUp(self):
        self.sandbox = Sandbox(self)
        self.signals = {}

    def run_command(self, *action, **changes):
        """Run the script as the driver does; return its exit status and output."""
        options = OPTIONS | {
            "--" + name.replace("_", "-"): value for name, value in changes.items()
        }
        arguments = [str(self.sandbox.owner), *action]
        for name, value in options.items():
            arguments += [] if value is None else [name + "=" + value]
        stdout, stderr = io.StringIO(), io.StringIO()
        code = 0
        with (
            patch.dict(sys.modules),
            patch.object(sys, "argv", arguments),
            patch.object(signal, "signal", self.signals.__setitem__),
            contextlib.redirect_stdout(stdout),
            contextlib.redirect_stderr(stderr),
        ):
            try:
                runpy.run_path(str(self.sandbox.owner), run_name="__main__")
            except SystemExit as leaving:
                code = leaving.code
        return code, stdout.getvalue(), stderr.getvalue()

    def refuse_install(self, evidence, network=""):
        self.assertEqual(
            self.run_command("install"),
            (78, network + "OLLAMA_INSTALL_FAILURE " + evidence + "\n", REFUSED),
        )

    def test_install_then_verify_then_create_a_session(self):
        binary = str(self.sandbox.target / "ollama") + "\n"
        self.assertEqual(self.run_command("install"), (0, binary, ""))
        ((_, request),) = self.sandbox.transport.requests
        self.assertEqual(request["idle_timeout"], 5.0)
        self.assertEqual(self.run_command("verify"), (0, binary, ""))
        code, answer, errors = self.run_command("create-session", port="11434")
        self.assertEqual((code, errors), (0, ""))
        self.assertEqual(json.loads(Path(answer.rstrip("\n")).read_text())["port"], "11434")
        self.assertEqual(self.run_command("create-session"), (78, "", REFUSED))
        self.assertEqual(len(self.sandbox.transport.requests), 1)
        for child in self.sandbox.codesign.children:
            self.assertLessEqual(child.timeouts[0], 50.0)
            self.assertGreater(child.timeouts[0], 20.0)

    def test_transfer_limits_reach_the_relay(self):
        started = []

        def curl(arguments, **options):
            started.append(arguments)
            raise PermissionError(errno.EACCES, "curl")

        with patch.dict(os.environ, {"https_proxy": "http://relay.invalid:1"}):
            with patch.object(subprocess, "Popen", curl):
                code, answer, _ = self.run_command(
                    "install", connect_timeout="3.5", minimum_bytes_per_second="77"
                )
        self.assertEqual(
            (code, answer),
            (78, "OLLAMA_INSTALL_FAILURE phase=download reason=oserror errno=EACCES\n"),
        )
        ((*arguments,),) = started
        self.assertEqual(arguments[arguments.index("--connect-timeout") + 1], "3.5")
        self.assertEqual(arguments[arguments.index("--speed-limit") + 1], "77")

    def test_unusable_limits_exit_64_before_any_work(self):
        for name in ("timeout", "idle_timeout", "connect_timeout"):
            for value in ("0", "-1", "nan", "inf"):
                with self.subTest(name=name, value=value):
                    self.assertEqual(self.run_command("install", **{name: value}), (64, "", ""))
        for value in ("0", "-1"):
            self.assertEqual(
                self.run_command("install", minimum_bytes_per_second=value), (64, "", "")
            )
        self.assertEqual(self.signals, {})
        self.assertEqual(self.sandbox.transport.requests, [])

    def test_limits_below_one_second_are_usable(self):
        binary = str(self.sandbox.place(receipt=self.sandbox.receipt()) / "ollama") + "\n"
        limits = {"idle_timeout": "0.5", "connect_timeout": "0.5"}
        self.assertEqual(self.run_command("verify", **limits), (0, binary, ""))

    def test_malformed_command_line_exits_2(self):
        for action, changes in (
            ((), {}),
            (("remove",), {}),
            (("verify",), {"timeout": None}),
            (("verify",), {"idle_timeout": None}),
            (("verify",), {"connect_timeout": None}),
            (("verify",), {"minimum_bytes_per_second": None}),
            (("verify",), {"timeout": "soon"}),
            (("verify",), {"idle_timeout": "soon"}),
            (("verify",), {"connect_timeout": "soon"}),
            (("verify",), {"minimum_bytes_per_second": "1.5"}),
            (("verify",), {"port": "1.5"}),
        ):
            with self.subTest(action=action, changes=changes):
                code, answer, errors = self.run_command(*action, **changes)
                self.assertEqual((code, answer), (2, ""))
                self.assertIn("usage:", errors)

    def test_help_says_what_the_command_owns(self):
        code, answer, _ = self.run_command("--help")
        self.assertEqual(code, 0)
        self.assertIn("runtime-only Ollama installation", answer)

    def test_termination_signals_become_a_refusal(self):
        self.run_command("verify")
        self.assertEqual(set(self.signals), {signal.SIGTERM, signal.SIGINT, signal.SIGHUP})
        for number, handler in self.signals.items():
            with self.assertRaises(Exception) as caught:
                handler(number, None)
            self.assertEqual(type(caught.exception).__name__, "RuntimeRefusal")
            self.assertEqual(caught.exception.args, ("cancelled",))

    def test_absent_catalogue_has_its_own_line_for_every_action(self):
        (self.sandbox.data / "managed_ollama_release.json").unlink()
        for action in ("install", "verify"):
            self.assertEqual(
                self.run_command(action), (78, "", "OLLAMA_MANAGED_CATALOGUE_MISSING\n")
            )

    def test_install_refusal_names_its_evidence_on_stdout(self):
        self.sandbox.codesign.exits = [1]
        self.refuse_install("phase=install reason=signature")
        self.sandbox.transport.status = 404
        self.refuse_install("phase=download reason=http")
        self.sandbox.transport.failure = NativeHTTPError("offline")
        self.refuse_install(
            "phase=download reason=offline", "OLLAMA_INSTALL_NETWORK native:offline\n"
        )

    def test_each_install_fact_reaches_the_driver_as_soon_as_it_is_printed(self):
        flushed = []

        class Stream(io.StringIO):
            def flush(self):
                flushed.append(self.getvalue().count("\n"))

        self.sandbox.transport.failure = NativeHTTPError("offline")
        with patch.object(io, "StringIO", Stream):
            self.assertEqual(self.run_command("install")[0], 78)
        self.assertEqual([count for count in (1, 2) if count in flushed], [1, 2])

    def test_every_expected_failure_is_a_refusal_without_a_traceback(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        for failure in (
            PermissionError(errno.EACCES, "codesign"),
            ValueError("value"),
            TypeError("type"),
            KeyError("key"),
            subprocess.TimeoutExpired("codesign", 1),
            NativeHTTPError("offline"),
        ):
            with self.subTest(failure=failure):
                self.sandbox.codesign.exits = [failure]
                self.assertEqual(self.run_command("verify"), (78, "", REFUSED))
        self.sandbox.codesign.exits = [RuntimeError("a defect")]
        with self.assertRaises(RuntimeError):
            self.run_command("verify")


# ================================
# ======= Refusal lines ==========
# ================================


def raised(source, name="/private/owner.py", **names):
    """Run source as if it were the named file; return what it raises."""
    try:
        exec(compile(source, name, "exec"), names)
    except Exception as error:
        # The frame of this helper is not one of the described program.
        return error.with_traceback(error.__traceback__.tb_next)
    raise AssertionError("The described program did not fail")


class DescribeRefusal(unittest.TestCase):
    def setUp(self):
        self.runtime = Sandbox(self).load()

    def describe(self, error):
        return self.runtime.describe_refusal(error, "/elsewhere/owner.py")

    def test_failure_never_raised_is_named_by_its_type_and_facts(self):
        error = ValueError("https://private.invalid/")
        self.assertEqual(self.describe(error), "ValueError")
        error.reason = "offline"
        self.assertEqual(self.describe(error), "ValueError, reason=offline")

    def test_innermost_frame_in_the_owner_is_named_once(self):
        source = "def main():\n    check()\ndef check():\n    raise KeyError\nmain()\n"
        self.assertEqual(self.describe(raised(source)), "KeyError at owner.py:4 check")

    def test_innermost_frame_elsewhere_adds_the_last_phase_of_the_owner(self):
        names = {}
        exec(compile("def deep():\n\n    raise OSError\n", "/private/lib/other.py", "exec"), names)
        source = "def first():\n    second()\ndef second():\n    deep()\nfirst()\n"
        self.assertEqual(
            self.describe(raised(source, deep=names["deep"])),
            "OSError at other.py:3 deep, from owner.py:4 second",
        )

    def test_main_is_not_a_phase(self):
        names = {}
        exec(compile("def deep():\n    raise OSError\n", "/private/other.py", "exec"), names)
        source = "def main():\n    deep()\nmain()\n"
        self.assertEqual(
            self.describe(raised(source, deep=names["deep"])),
            "OSError at other.py:2 deep, from owner.py:3 <module>",
        )
        self.assertEqual(
            self.describe(raised(source, "/private/caller.py", deep=names["deep"])),
            "OSError at other.py:2 deep",
        )

    def test_native_facts_are_fixed_words_and_bounded_numbers(self):
        error = ValueError()
        error.native_diagnostic = {
            "stage": "native_request",
            "native_child_status": -65535,
            "native_receipt_reason": "a" * 64,
            "cleanup": 65535,
            "url": "private",
        }
        self.assertEqual(
            self.describe(error),
            "ValueError, stage=native_request, native_child_status=-65535, "
            "native_receipt_reason=" + "a" * 64 + ", cleanup=65535",
        )

    def test_any_other_fact_is_left_out(self):
        for value in (-65536, 65536, True, 1.0, None, "", "Word", "9a", "a b", "a-b", "a" * 65):
            with self.subTest(value=value):
                error = ValueError()
                error.reason = value
                error.native_diagnostic = {"stage": value, "cleanup": "a_9"}
                self.assertEqual(self.describe(error), "ValueError, cleanup=a_9")
        error = ValueError()
        error.native_diagnostic = [("stage", "word")]
        self.assertEqual(self.describe(error), "ValueError")


if __name__ == "__main__":
    unittest.main()
