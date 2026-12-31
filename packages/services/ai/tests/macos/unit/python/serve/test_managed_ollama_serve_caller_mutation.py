# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_caller_mutation.py

"""Pin the serve owner's command line, its refusal line and its caller pipe."""

import contextlib
import io
import os
import runpy
import selectors
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import managed_ollama_serve_fixture as fixture
from managed_ollama_serve_fixture import NONCE, ServeCase, subject

ARGV = {"--port": "11434", "--timeout": "5", "--idle-timeout": "60", "--retirement-timeout": "7"}
RELAY_ARGV = {
    "--proxy-relay-receipt": "/caches/refusal",
    "--proxy-relay-authority": "registry.ollama.ai:443",
    "--proxy-relay-dial-ms": "11",
    "--proxy-relay-handshake-ms": "12",
    "--proxy-relay-idle-ms": "13",
    "--proxy-relay-probe-ms": "14000",
}


def command(*flags, **changes):
    """The driver's argv, one option replaced or added per keyword."""
    values = dict(ARGV)
    for name, value in changes.items():
        values["--" + name.replace("_", "-")] = value
    return ["serve", *("%s=%s" % pair for pair in values.items()), *flags]


# =================================
# =================================
# ======= 1/ Refusal facts  =======
# =================================
# =================================


class RefusalFacts(unittest.TestCase):
    def test_the_refusal_retains_its_failures_and_a_private_copy_of_its_facts(self):
        primary, cleanup, facts = ValueError(), OSError(), {"errno": 5}
        refusal = subject.ServeRefusal("word", primary=primary, cleanup=cleanup, facts=facts)
        facts["errno"] = 6
        self.assertEqual(str(refusal), "word")
        self.assertIs(refusal.primary, primary)
        self.assertIs(refusal.cleanup, cleanup)
        self.assertEqual(refusal.facts, {"errno": 5})
        self.assertEqual(subject.ServeRefusal("word").facts, {})

    def test_only_bounded_integers_are_named(self):
        refusal = subject.ServeRefusal(
            "word",
            facts={
                "high": 65535,
                "low": -65535,
                "over": 65536,
                "under": -65536,
                "flag": True,
                "path": "/private",
                "none": None,
                "zero": 0,
            },
        )
        self.assertEqual(
            subject.serve_refusal_facts(refusal), "word, high=65535, low=-65535, zero=0"
        )

    def test_nested_failures_are_prefixed_by_the_side_that_retains_them(self):
        inner = subject.ServeRefusal("inner", primary=KeyError("/private"), facts={"status": 74})
        refusal = subject.ServeRefusal(
            "outer",
            primary=subject.ServeRefusal("bare"),
            cleanup=subject.ServeRefusal("middle", cleanup=inner),
        )
        self.assertEqual(
            subject.serve_refusal_facts(refusal),
            "outer, primary=bare, cleanup=middle, cleanup_cleanup=inner, "
            "cleanup_cleanup_status=74, cleanup_cleanup_primary=KeyError",
        )


# =================================
# =================================
# ======= 2/ Command line  ========
# =================================
# =================================


class CommandLine(unittest.TestCase):
    def run_main(self, argv, serve=None):
        errors = io.StringIO()
        serve = serve or Mock(return_value=9)
        with (
            patch.object(sys, "argv", argv),
            patch.object(sys, "stderr", errors),
            patch.object(subject, "serve", serve),
        ):
            return subject.main(), serve, errors.getvalue()

    def test_the_minimal_command_uses_the_closed_defaults(self):
        status, serve, errors = self.run_main(command())
        self.assertEqual((status, errors), (9, ""))
        serve.assert_called_once_with(
            11434,
            5.0,
            60.0,
            7.0,
            caller_nonce=None,
            acquire_readiness=False,
            owned_stdin=False,
            log_directory=None,
            relay_options=None,
        )

    def test_every_option_reaches_its_own_parameter(self):
        argv = command("--acquire-readiness", caller_nonce=NONCE, log_directory="/logs")
        _, serve, _ = self.run_main(argv + ["%s=%s" % pair for pair in RELAY_ARGV.items()])
        options = dict(serve.call_args.kwargs)
        relay = options.pop("relay_options")
        self.assertEqual(
            options,
            {
                "caller_nonce": NONCE,
                "acquire_readiness": True,
                "owned_stdin": False,
                "log_directory": "/logs",
            },
        )
        self.assertEqual(
            (relay.receipt, relay.authority, relay.timings, relay.probe_seconds),
            (
                "/caches/refusal",
                "registry.ollama.ai:443",
                {"dial_ms": 11, "handshake_ms": 12, "idle_ms": 13},
                14.0,
            ),
        )
        _, serve, _ = self.run_main(command("--owned-stdin"))
        self.assertIs(serve.call_args.kwargs["owned_stdin"], True)
        self.assertIs(serve.call_args.kwargs["acquire_readiness"], False)

    def test_a_partial_relay_is_a_usage_error(self):
        for name, value in RELAY_ARGV.items():
            with self.subTest(only=name):
                status, serve, _ = self.run_main(command() + ["%s=%s" % (name, value)])
                self.assertEqual(status, 64)
                serve.assert_not_called()

    def test_numeric_bounds(self):
        refused = [{"port": "1023"}, {"port": "65536"}]
        for name in ("timeout", "idle_timeout", "retirement_timeout"):
            refused += [{name: value} for value in ("0", "-1", "nan", "inf")]
        for changes in refused:
            with self.subTest(changes=changes):
                status, serve, _ = self.run_main(command(**changes))
                self.assertEqual(status, 64)
                serve.assert_not_called()
        for changes in ({"port": "1024"}, {"port": "65535"}, {"timeout": "0.5"}):
            with self.subTest(changes=changes):
                self.assertEqual(self.run_main(command(**changes))[0], 9)

    def test_each_clock_and_the_port_are_required_numbers(self):
        for name in ARGV:
            argv = [value for value in command() if not value.startswith(name + "=")]
            for candidate in (argv, argv + [name + "=word"]):
                with self.subTest(argv=candidate), self.assertRaises(SystemExit) as caught:
                    self.run_main(candidate)
                self.assertEqual(caught.exception.code, 2)

    def test_help_describes_the_owner(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), self.assertRaises(SystemExit) as caught:
            self.run_main(["serve", "--help"])
        self.assertEqual(caught.exception.code, 0)
        self.assertIn(subject.__doc__, output.getvalue())

    def test_a_refusal_is_one_named_line(self):
        refusal = subject.ServeRefusal("cleanup", facts={"guardian_status": 74})
        status, _, errors = self.run_main(command(), Mock(side_effect=refusal))
        self.assertEqual(status, 78)
        self.assertEqual(
            errors, "Managed Ollama daemon admission refused: cleanup, guardian_status=74.\n"
        )

    def test_a_failure_to_name_the_facts_keeps_the_reason(self):
        with patch.object(subject, "serve_refusal_facts", side_effect=IndexError):
            status, _, errors = self.run_main(
                command(), Mock(side_effect=subject.ServeRefusal("source"))
            )
        self.assertEqual(status, 78)
        self.assertEqual(errors, "Managed Ollama daemon admission refused: source.\n")

    def test_an_unexpected_failure_names_the_phase_of_the_owner(self):
        with patch.object(subject, "ServeOwner", side_effect=KeyError("/private")):
            status, _, errors = self.run_main(command(), subject.serve)
            refusal = subject.ServeRefusal("operation")
            try:
                subject.serve(11434, 5, 60, 7)
            except KeyError as error:
                refusal.primary = error
        phase = r"KeyError at mock\.py:\d+ \w+, from managed_ollama_serve\.py:\d+ serve"
        self.assertEqual(status, 78)
        self.assertRegex(errors, r"\AManaged Ollama daemon admission refused: " + phase + r"\.\n\Z")
        self.assertRegex(
            subject.serve_refusal_facts(refusal), r"\Aoperation, primary=" + phase + r"\Z"
        )

    def test_the_script_exits_with_the_status_of_main(self):
        with (
            patch.object(sys, "argv", command(port="80")),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(fixture.BUNDLE.serve), run_name="__main__")
        self.assertEqual(caught.exception.code, 64)


# ===============================
# ===============================
# ======= 3/ Caller pipe  =======
# ===============================
# ===============================


class CallerPipe(ServeCase):
    def setUp(self):
        super().setUp()
        self.reader, self.writer = os.pipe()
        self.addCleanup(self.close, self.reader)
        self.addCleanup(self.close, self.writer)
        self.enterContext(fixture.descriptor_zero(self.reader))
        self.state = SimpleNamespace(cancelled=False, _retirement_deadline=None, _cleanup_debt=None)
        self.caller = subject._CallerInput(self.state)

    def hang_up(self):
        os.close(self.writer)
        self.writer = None

    def attached(self):
        selector = selectors.DefaultSelector()
        self.addCleanup(selector.close)
        self.assertIs(self.caller.attach(selector), self.caller)
        return selector

    def test_only_a_pipe_is_a_caller(self):
        with (
            tempfile.TemporaryFile() as regular,
            fixture.descriptor_zero(regular.fileno()),
            self.refuses("caller"),
        ):
            subject._CallerInput(self.state)

    def test_the_borrowed_pipe_must_stay_the_same_vnode(self):
        self.assertIsNone(self.caller.current())
        found = os.fstat(0)
        for name in ("st_dev", "st_ino", "st_mode"):
            values = {key: getattr(found, key) for key in ("st_dev", "st_ino", "st_mode")}
            values[name] += 1
            with (
                self.subTest(changed=name),
                patch.object(os, "fstat", return_value=SimpleNamespace(**values)),
                self.refuses("caller"),
            ):
                self.caller.current()

    def test_a_replaced_pipe_is_never_read_or_registered(self):
        reader, writer = os.pipe()
        self.addCleanup(self.close, reader)
        self.addCleanup(self.close, writer)
        os.write(writer, b"x")
        selector = selectors.DefaultSelector()
        self.addCleanup(selector.close)
        with fixture.descriptor_zero(reader):
            for action in (
                self.caller.consume,
                self.caller.probe,
                lambda: self.caller.attach(selector),
            ):
                with self.refuses("caller"):
                    action()
        self.assertEqual(os.read(reader, 2), b"x")
        self.assertEqual(len(selector.get_map()), 0)
        self.assertFalse(self.state.cancelled)

    def test_a_replaced_idle_pipe_is_refused_too(self):
        reader, writer = os.pipe()
        self.addCleanup(self.close, reader)
        self.addCleanup(self.close, writer)
        with fixture.descriptor_zero(reader), self.refuses("caller"):
            self.caller.probe()

    def test_an_idle_caller_is_probed_without_waiting(self):
        with patch.object(subject.select, "select", wraps=subject.select.select) as polled:
            self.assertIsNone(self.caller.probe())
        polled.assert_called_once_with([0], [], [], 0)
        self.assertEqual((self.state.cancelled, self.caller.eof), (False, False))

    def test_hanging_up_cancels_once(self):
        self.hang_up()
        with self.refuses("cancelled"):
            self.caller.probe()
        self.assertEqual((self.state.cancelled, self.caller.eof), (True, True))
        # The end of the pipe was consumed: a later probe looks at nothing
        with patch.object(os, "fstat", side_effect=AssertionError):
            self.assertIsNone(self.caller.probe())

    def test_hanging_up_during_retirement_is_no_refusal(self):
        self.state._retirement_deadline = 0
        self.hang_up()
        self.assertIsNone(self.caller.consume())
        self.assertTrue(self.state.cancelled)

    def test_a_byte_is_a_protocol_error_even_during_retirement(self):
        os.write(self.writer, b"ab")
        self.state._retirement_deadline = 0
        with self.refuses("protocol"):
            self.caller.consume()
        self.assertTrue(self.state.cancelled)
        self.assertEqual(os.read(0, 2), b"b")

    def test_consuming_releases_the_registration(self):
        selector = self.attached()
        self.assertEqual(selector.get_key(0).events, selectors.EVENT_READ)
        self.hang_up()
        with self.refuses("cancelled"):
            self.caller.consume()
        self.assertEqual(len(selector.get_map()), 0)
        self.assertIsNone(self.state._cleanup_debt)

    def test_attaching_happens_once(self):
        second = selectors.DefaultSelector()
        self.addCleanup(second.close)
        selector = self.attached()
        second = selectors.DefaultSelector()
        self.addCleanup(second.close)
        with self.refuses("state"):
            self.caller.attach(second)
        self.assertIs(self.caller.selector, selector)

    def test_a_failed_attachment_cannot_be_tried_again(self):
        with self.assertRaises(AttributeError):
            self.caller.attach(None)
        selector = selectors.DefaultSelector()
        self.addCleanup(selector.close)
        with self.refuses("state"):
            self.caller.attach(selector)
        self.assertEqual(len(selector.get_map()), 0)

    def test_detaching_waits_for_a_selector_then_runs_once(self):
        self.assertIsNone(self.caller.detach())
        selector = self.attached()
        self.caller.detach()
        self.assertEqual(len(selector.get_map()), 0)
        selector.register(0, selectors.EVENT_READ)
        self.caller.detach()
        self.assertEqual(len(selector.get_map()), 1)

    def test_a_failed_release_is_debt_and_the_first_debt_stays(self):
        for debt in (None, ValueError("first")):
            with self.subTest(debt=debt):
                failure = KeyError("unknown registration")
                self.state._cleanup_debt = debt
                caller = subject._CallerInput(self.state)
                caller.attach(Mock(**{"unregister.side_effect": failure}))
                caller.detach()
                self.assertIs(self.state._cleanup_debt, debt or failure)

    def test_selection_hides_the_caller_and_passes_the_rest(self):
        selector = self.attached()
        reader, writer = os.pipe()
        self.addCleanup(self.close, reader)
        self.addCleanup(self.close, writer)
        selector.register(reader, selectors.EVENT_READ, "stdout")
        self.assertEqual(self.caller.select(0), [])
        os.write(writer, b"x")
        ((key, mask),) = self.caller.select(0)
        self.assertEqual((key.data, mask), ("stdout", selectors.EVENT_READ))
        self.assertFalse(self.state.cancelled)
        self.hang_up()
        with self.refuses("cancelled"):
            self.caller.select(0)

    def test_selection_during_retirement_never_reads_the_caller(self):
        self.attached()
        self.state._retirement_deadline = 0
        self.hang_up()
        self.assertEqual(self.caller.select(0), [])
        self.assertEqual((self.caller.eof, self.state.cancelled), (False, False))

    def test_the_timeout_reaches_the_original_selector(self):
        selector = Mock(**{"select.return_value": []})
        self.caller.attach(selector)
        self.caller.select(0.25)
        self.caller.select()
        self.assertEqual([call.args for call in selector.select.call_args_list], [(0.25,), (None,)])

    def test_closing_happens_once_and_repeats_its_failure(self):
        selector = Mock()
        self.caller.attach(selector)
        self.assertIsNone(self.caller.close())
        self.assertIsNone(self.caller.close())
        selector.close.assert_called_once_with()
        failure = OSError("uncertain")
        broken = Mock(**{"close.side_effect": failure})
        caller = subject._CallerInput(self.state)
        caller.attach(broken)
        for _ in range(2):
            with self.assertRaises(OSError) as caught:
                caller.close()
            self.assertIs(caught.exception, failure)
        broken.close.assert_called_once_with()

    def test_other_selector_methods_are_the_original_ones(self):
        selector = self.attached()
        self.assertEqual(self.caller.get_key(0), selector.get_key(0))


if __name__ == "__main__":
    unittest.main()
