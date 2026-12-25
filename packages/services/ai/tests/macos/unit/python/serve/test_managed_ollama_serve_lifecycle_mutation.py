# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_lifecycle_mutation.py

"""Pin the lifecycle lines the serve owner prints and the order it earns them."""

import os
import signal
import sys
import unittest
from unittest.mock import patch

import managed_ollama_serve_fixture as fixture
from managed_ollama_serve_fixture import NONCE, ServeCase, subject

SIGNALS = (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)
PREFIX = "ERGOPTI_MANAGED_DAEMON_V1 " + NONCE + " "


class ScriptedOwner:
    """Records each call in one shared journal; a script answers or raises."""

    def __init__(self, *arguments, **options):
        self.arguments, self.options = arguments, options
        self.cancelled = False
        self._api_ready = True
        self._cleanup_debt = None
        self._caller_input = None
        self.script = {"wait": 0, "retire": True}
        self.journal = []

    def call(self, name, *arguments):
        self.journal.append((name, *arguments))
        answer = self.script.get(name)
        if callable(answer):
            answer = answer(self)
        if isinstance(answer, BaseException):
            raise answer
        return answer

    def prepare(self):
        self.call("prepare")
        return self

    def start(self):
        self.call("start")
        return self

    def progress(self):
        self.call("progress")

    def acquire_readiness(self):
        self.call("readiness")

    def _api_current(self):
        self.call("current")

    def wait(self, timeout):
        return self.call("wait", timeout)

    def retire(self, timeout):
        return self.call("retire", timeout)


class Output:
    """Standard output whose writes and flushes join the journal of the owner."""

    def __init__(self, owner):
        self.owner = owner
        self.failure = {}

    def write(self, text):
        if text != "\n":
            self.owner.journal.append(("print", text))
            if text in self.failure:
                raise self.failure[text]

    def flush(self):
        self.owner.journal.append(("flush",))


def printed(line):
    return [("print", PREFIX + line), ("flush",)]


class Lifecycle(ServeCase):
    def setUp(self):
        super().setUp()
        self.scripted = ScriptedOwner()
        self.output = Output(self.scripted)
        self.handlers = {name: signal.getsignal(name) for name in SIGNALS}

        def build(*arguments, **options):
            self.scripted.arguments, self.scripted.options = arguments, options
            return self.scripted

        self.factory = self.install(patch.object(subject, "ServeOwner", side_effect=build))

    def serve(self, **options):
        try:
            with patch.object(sys, "stdout", self.output):
                return subject.serve(11434, 5, 60, 7, **options)
        finally:
            self.assertEqual({name: signal.getsignal(name) for name in SIGNALS}, self.handlers)

    # ==========================
    # ===== 1.1) Arguments =====
    # ==========================

    def test_an_invalid_caller_binding_acquires_nothing(self):
        for options in (
            {"caller_nonce": NONCE[:-1]},
            {"caller_nonce": NONCE + "0"},
            {"caller_nonce": NONCE[:-1] + "F"},
            {"caller_nonce": NONCE[:-1] + "g"},
            {"caller_nonce": NONCE[:-1] + "X"},
            {"caller_nonce": list(NONCE)},
            {"caller_nonce": ""},
            {"acquire_readiness": True},
            {"acquire_readiness": 1, "caller_nonce": NONCE},
            {"acquire_readiness": 0},
            {"owned_stdin": True},
            {"owned_stdin": 1, "caller_nonce": NONCE},
            {"owned_stdin": 0},
        ):
            with self.subTest(options=options), self.refuses("protocol"):
                self.serve(**options)
        self.factory.assert_not_called()
        self.assertEqual(self.scripted.journal, [])

    def test_the_owner_receives_each_setting(self):
        relay = self.relay_options()
        self.serve(
            caller_nonce=NONCE, acquire_readiness=True, log_directory="/logs", relay_options=relay
        )
        self.assertEqual(self.scripted.arguments, (11434, 5, 60, 7))
        register = self.scripted.options.pop("register")
        self.assertIsNone(register(self.scripted))
        self.assertEqual(
            self.scripted.options,
            {"listener_event": True, "log_directory": "/logs", "relay_options": relay},
        )
        self.serve()
        del self.scripted.options["register"]
        self.assertEqual(
            self.scripted.options,
            {"listener_event": False, "log_directory": None, "relay_options": None},
        )

    def test_a_closed_port_refuses_before_any_owner(self):
        with patch.object(subject, "NATIVE_PRODUCTION_QUALIFIED", False):
            with self.refuses("unavailable"):
                self.serve()
            self.assertEqual(self.scripted.journal, [])
            with self.refuses("unavailable"):
                self.serve(caller_nonce=NONCE)
        self.assertEqual(self.scripted.journal, printed("RETIRED 78"))
        self.factory.assert_not_called()

    # ==============================
    # ===== 1.2) Ordered lines =====
    # ==============================

    def test_an_unbound_owner_prints_nothing(self):
        self.scripted.script["wait"] = 3
        self.assertEqual(self.serve(), 3)
        self.assertEqual(
            self.scripted.journal, [("prepare",), ("start",), ("wait", 7), ("retire", 7)]
        )

    def test_a_bound_owner_prints_active_then_retired(self):
        self.scripted.script["wait"] = 255
        self.assertEqual(self.serve(caller_nonce=NONCE), 255)
        self.assertEqual(
            self.scripted.journal,
            [
                ("prepare",),
                ("start",),
                ("progress",),
                *printed("ACTIVE"),
                ("progress",),
                ("wait", 7),
                ("retire", 7),
                *printed("RETIRED 255"),
            ],
        )

    def test_ready_follows_a_last_look_at_the_admission(self):
        self.assertEqual(self.serve(caller_nonce=NONCE, acquire_readiness=True), 0)
        self.assertEqual(
            self.scripted.journal[4:],
            [
                ("flush",),
                ("progress",),
                ("readiness",),
                ("progress",),
                ("current",),
                *printed("READY"),
                ("progress",),
                ("wait", 7),
                ("retire", 7),
                *printed("RETIRED 0"),
            ],
        )

    def test_ready_is_never_printed_without_its_admission(self):
        for name, value in (("_api_ready", False), ("_api_current", None)):
            self.scripted.journal.clear()
            with (
                self.subTest(missing=name),
                patch.object(self.scripted, name, value),
                self.refuses("state"),
            ):
                self.serve(caller_nonce=NONCE, acquire_readiness=True)
            self.assertEqual(
                self.scripted.journal[-4:],
                [("progress",), ("retire", 7), *printed("RETIRED 78")],
            )

    def test_only_an_exit_status_is_published(self):
        for status in (-1, 256, True, None, "0"):
            self.scripted.journal.clear()
            self.scripted.script["wait"] = status
            with self.subTest(status=status), self.refuses("protocol"):
                self.serve(caller_nonce=NONCE)
            self.assertEqual(self.scripted.journal[-1], ("retire", 7))

    # =========================
    # ===== 1.3) Failures =====
    # =========================

    def test_a_failure_is_published_after_its_cleanup(self):
        primary = KeyError("start")
        self.scripted.script["start"] = primary
        with self.assertRaises(KeyError) as caught:
            self.serve(caller_nonce=NONCE)
        self.assertIs(caught.exception, primary)
        self.assertEqual(
            self.scripted.journal,
            [("prepare",), ("start",), ("retire", 7), *printed("RETIRED 78")],
        )

    def test_an_unfinished_cleanup_never_prints_retired(self):
        primary, debt = KeyError("wait"), OSError()
        self.scripted._cleanup_debt = debt
        self.scripted.script.update(retire=False, wait=primary)
        with self.refuses("operation") as caught:
            self.serve()
        self.assertIs(caught.exception.primary, primary)
        self.assertIs(caught.exception.cleanup, debt)
        self.assertIs(caught.exception.__cause__, primary)
        self.scripted.script["wait"] = 0
        self.scripted.journal.clear()
        with self.refuses("cleanup") as caught:
            self.serve(caller_nonce=NONCE)
        self.assertIsNone(caught.exception.primary)
        self.assertIs(caught.exception.cleanup, debt)
        self.assertEqual(self.scripted.journal[-1], ("retire", 7))

    def test_a_lost_retired_line_keeps_the_primary_failure(self):
        primary, lost = KeyError("wait"), BrokenPipeError()
        self.scripted.script["wait"] = primary
        self.output.failure[PREFIX + "RETIRED 78"] = lost
        with self.refuses("publication") as caught:
            self.serve(caller_nonce=NONCE)
        self.assertIs(caught.exception.primary, primary)
        self.assertIs(caught.exception.cleanup, lost)
        self.assertIs(caught.exception.__cause__, primary)

    def test_each_signal_cancels_the_owner(self):
        for name in SIGNALS:
            seen = []

            def deliver(owner):
                seen.append(owner.cancelled)
                os.kill(os.getpid(), name)
                seen.append(owner.cancelled)

            self.scripted.cancelled = False
            self.scripted.script["prepare"] = deliver
            with self.subTest(signal=name.name):
                self.assertEqual(self.serve(), 0)
                self.assertEqual(seen, [False, True])

    def test_the_caller_pipe_is_borrowed_before_the_preparation(self):
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        self.addCleanup(os.close, writer)
        borrowed = []
        self.scripted.script["prepare"] = lambda owner: borrowed.append(owner._caller_input)
        with fixture.descriptor_zero(reader):
            self.serve(caller_nonce=NONCE)
            self.serve(caller_nonce=NONCE, owned_stdin=True)
        self.assertIsNone(borrowed[0])
        self.assertIsInstance(borrowed[1], subject._CallerInput)
        self.assertIs(borrowed[1].owner, self.scripted)


if __name__ == "__main__":
    unittest.main()
