#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_sparkle_archive_fixture_refusals_test.py
"""What the private feed server reports when it serves, refuses and retires.

The server is real: a child process or this one, bound to loopback in a private
temporary folder. libproc and ps are fakes.
"""

import contextlib
import errno
import http.client
import io
import json
import os
import runpy
import signal
import socket
import socketserver
import subprocess
import sys
import threading
import unittest
from types import SimpleNamespace
from unittest import mock

import macos_sparkle_archive_fixture_census_mutation_test as census
import macos_sparkle_archive_fixture_serving_mutation_test as serving
from macos_sparkle_archive_fixture_mutation_test import (
    HELPER,
    NONCE,
    PHASES,
    STARTUP,
    Temporary,
    fixture,
)

DIAGNOSTICS_ON = {
    "ERGOPTI_SPARKLE_SERVER_DIAGNOSTICS": "1",
    "ERGOPTI_SPARKLE_STARTUP_DIAGNOSTICS": "1",
}


class Child(Temporary):
    def test_a_served_run_reports_every_step_and_retires(self):
        child = subprocess.Popen(
            [sys.executable, str(HELPER), "serve", str(self.root), NONCE],
            env={**os.environ, **DIAGNOSTICS_ON},
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(child.stderr.close)
        self.addCleanup(child.stdout.close)
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        watchdog = threading.Timer(30, child.kill)
        watchdog.start()
        self.addCleanup(watchdog.cancel)
        frames = []
        while True:
            frame = child.stdout.readline()
            self.assertTrue(frame, "the server ended before it entered its loop")
            frames.append(frame)
            if frame == b"SPARKLE_STARTUP/1 loop-entered\n":
                break
        child.send_signal(signal.SIGTERM)
        rest, errors = child.communicate(timeout=20)
        self.assertEqual(child.returncode, 0)
        self.assertEqual(
            b"".join(frames) + rest,
            b"".join(b"SPARKLE_STARTUP/1 %s\n" % name.encode() for name in STARTUP),
        )
        progress = [
            json.loads(line.split(b": ", 1)[1])["phase"]
            for line in errors.splitlines()
            if line.startswith(b"Sparkle server progress: ")
        ]
        self.assertEqual(progress, list(PHASES))


class Refusals(serving.Serving):
    """Each refusal says where the server stood and why."""

    def refusal(self, arguments):
        errors = io.StringIO()
        with (
            mock.patch.dict(os.environ, DIAGNOSTICS_ON),
            contextlib.redirect_stderr(errors),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(fixture.entrypoint(arguments), 1)
        lines = errors.getvalue().splitlines()
        packets = [line for line in lines if line.startswith("Sparkle server diagnostic: ")]
        return json.loads(packets[-1].split(": ", 1)[1])

    def test_a_refused_session_is_located_at_its_nonce(self):
        packet = self.refusal(["serve", str(self.root), "short"])
        self.assertEqual(packet["phase"], "nonce-admission")

    def test_a_failed_request_is_located_in_the_request_loop(self):
        (self.root / "feed.xml").write_bytes(b"")

        def client(port, stop):
            with self.assertRaises((OSError, http.client.HTTPException)):
                self.get(port, "/feed.xml")

        def run(root, nonce):
            self.serve(client, nonce)

        with mock.patch.object(fixture, "main", lambda arguments: run(*arguments[1:])):
            packet = self.refusal(["serve", str(self.root), NONCE])
        self.assertEqual(packet["phase"], "request-loop")

    def cause(self):
        with self.assertRaises(RuntimeError) as caught:
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        return str(caught.exception.__context__)

    def test_the_cause_of_a_refused_resource_is_kept(self):
        (self.root / "feed.xml").write_bytes(b"")
        self.assertEqual(self.cause(), "Private Sparkle resource refused")

    def test_a_resource_that_changes_while_it_is_read_is_refused(self):
        real = os.fstat

        def grown(descriptor):
            found = real(descriptor)
            return SimpleNamespace(st_mode=found.st_mode, st_size=found.st_size + 1)

        with mock.patch.object(fixture.os, "fstat", grown):
            self.assertEqual(self.cause(), "Private Sparkle resource changed")
        self.assertFalse((self.root / "request-000001.json").exists())

    def test_a_second_accepted_socket_is_never_taken_over(self):
        outcome = []

        def client(port, stop):
            server = stop.__self__
            server.active_request = object()
            try:
                server.process_request(None, None)
            except RuntimeError as error:
                outcome.append(str(error))
            finally:
                server.active_request = None

        self.serve(client)
        self.assertEqual(outcome, ["Private Sparkle accepted-socket owner is already active"])


class Limits(serving.Serving):
    """The edges of what the running server accepts and how long it waits."""

    def sized(self, size):
        real = os.fstat

        def claimed(descriptor):
            return SimpleNamespace(st_mode=real(descriptor).st_mode, st_size=size)

        with (
            mock.patch.object(fixture.os, "fstat", claimed),
            self.assertRaises(RuntimeError) as caught,
        ):
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        for name in ("server-start.json", "server-retired.json"):
            (self.root / name).unlink()
        return str(caught.exception.__context__)

    def test_a_resource_of_one_byte_is_served(self):
        (self.root / "feed.xml").write_bytes(b"1")
        outcome = self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        self.assertEqual(outcome["result"][2], b"1")

    def test_the_largest_accepted_resource_is_a_hundred_million_bytes(self):
        self.assertEqual(self.sized(100_000_000), "Private Sparkle resource changed")
        self.assertEqual(self.sized(100_000_001), "Private Sparkle resource refused")

    def test_each_resource_is_closed_once_it_was_read(self):
        opened, closed = [], []
        real_open, real_close = os.open, os.close

        def opening(path, *arguments):
            descriptor = real_open(path, *arguments)
            if str(path).endswith("feed.xml"):
                opened.append(descriptor)
            return descriptor

        def closing(descriptor):
            closed.append(descriptor)
            real_close(descriptor)

        with (
            mock.patch.object(fixture.os, "open", opening),
            mock.patch.object(fixture.os, "close", closing),
        ):
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        self.assertEqual(len(opened), 1)
        self.assertIn(opened[0], closed)

    def test_a_silent_client_is_given_five_seconds(self):
        waits, real = [], socket.socket.settimeout

        def settimeout(connection, seconds):
            waits.append(seconds)
            real(connection, seconds)

        with mock.patch.object(socket.socket, "settimeout", settimeout):
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        # The client of this test waits ten seconds; every other bound is the server's.
        self.assertEqual({wait for wait in waits if wait not in (None, 10)}, {5})

    def test_a_stop_is_noticed_within_a_fifth_of_a_second(self):
        waits, real = [], socketserver._ServerSelector

        class Recording(real):
            def select(self, timeout=None):
                waits.append(timeout)
                return super().select(timeout)

        with mock.patch.object(socketserver, "_ServerSelector", Recording):
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        self.assertTrue(waits)
        self.assertLessEqual(max(waits), 0.2)


class OwnedShutdown(serving.Serving):
    """A stop while the accepted socket is still being read, as Windows reports it."""

    def stopped(self, refuse=False):
        outcome = []
        client_socket = socket.socket()
        self.addCleanup(client_socket.close)

        def client(port, stop):
            server = stop.__self__
            calls = []

            def shutdown(how):
                calls.append(how)
                if refuse and how == socket.SHUT_RDWR:
                    raise OSError("refused")

            request = SimpleNamespace(shutdown=shutdown, close=lambda: calls.append("closed"))

            def read(*_arguments):
                server.request_stop()
                server.request_stop()
                # An unconnected socket fails inside the standard receive itself.
                socket.SocketIO(client_socket, "r").readinto(bytearray(1))

            server.finish_request = read
            try:
                server.process_request(request, ("127.0.0.1", 1))
            except OSError as error:
                outcome.append(error.errno)
            outcome.append(calls)

        with (
            mock.patch.object(fixture.sys, "platform", "win32"),
            mock.patch.object(fixture.errno, "WSAESHUTDOWN", errno.ENOTCONN, create=True),
        ):
            try:
                self.serve(client)
            except RuntimeError as error:
                outcome.append(str(error))
        return outcome

    def test_the_receive_interrupted_by_the_owned_stop_retires_cleanly(self):
        self.assertEqual(self.stopped(), [[socket.SHUT_RDWR, socket.SHUT_WR, "closed"]])
        self.assertTrue((self.root / "server-retired.json").is_file())

    def test_a_refused_shutdown_is_never_a_successful_stop(self):
        self.assertEqual(
            self.stopped(refuse=True),
            [
                errno.ENOTCONN,
                [socket.SHUT_RDWR, socket.SHUT_WR, "closed"],
                "Private Sparkle accepted-socket stop refused",
            ],
        )


class Binding(Temporary):
    def test_the_lowest_port_is_a_binding(self):
        real = fixture.http.server.socketserver.TCPServer.server_bind

        def bind(server):
            real(server)
            server.server_address = ("127.0.0.1", 1)

        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        with (
            mock.patch.object(fixture.http.server.socketserver.TCPServer, "server_bind", bind),
            mock.patch.object(fixture.signal, "signal", lambda number, stop: stop(number, None)),
        ):
            fixture.serve(str(self.root), NONCE)
        self.assertEqual(json.loads((self.root / "server-start.json").read_bytes())["port"], 1)


class Durability(Temporary):
    def test_a_receipt_is_complete_when_it_is_synced_and_progress_is_sent_at_once(self):
        sizes, real = [], os.fsync

        def synced(descriptor):
            sizes.append(os.fstat(descriptor).st_size)
            real(descriptor)

        with mock.patch.object(fixture.os, "fsync", synced):
            fixture.publish(self.root / "receipt.json", {"a": 1})
        self.assertEqual(sizes, [(self.root / "receipt.json").stat().st_size])
        errors = mock.Mock()
        self.addCleanup(setattr, fixture, "SERVER_DIAGNOSTIC_PHASE", "entry")
        with (
            mock.patch.dict(os.environ, DIAGNOSTICS_ON),
            mock.patch.object(fixture.sys, "stderr", errors),
        ):
            fixture.server_phase("entry")
        errors.flush.assert_called()


class OwnedErrno(unittest.TestCase):
    def test_only_a_typed_windows_error_number_is_an_owned_stop(self):
        verdict = serving.OwnedStop("test_only_the_exact_owned_shutdown_is_accepted").verdict
        self.assertIs(verdict(code=10058.0), False)

        def inexact(values):
            values["failure"].errno = 10058.0

        self.assertIs(verdict(inexact), False)


class Retirement(Temporary):
    def serve_with_trace(self, failing):
        failures = {phase: RuntimeError(phase) for phase in failing}

        def emit(phase):
            if phase in failures:
                raise failures[phase]

        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        with (
            mock.patch.object(fixture.signal, "signal", lambda number, stop: stop(number, None)),
            mock.patch.object(fixture, "startup_phase", emit),
            self.assertRaises(RuntimeError) as caught,
        ):
            fixture.serve(str(self.root), NONCE)
        self.assertTrue((self.root / "server-retired.json").is_file())
        return str(caught.exception)

    def test_a_trace_refused_after_retirement_still_fails(self):
        self.assertEqual(self.serve_with_trace(["retired-published"]), "retired-published")

    def test_the_first_refused_trace_is_the_one_reported(self):
        self.assertEqual(
            self.serve_with_trace(["retirement-begin", "retired-published"]), "retirement-begin"
        )


class Inventory(census.Census):
    def test_a_bad_line_after_a_good_one_is_an_inventory_refusal(self):
        self.inventory = "3 50\nbad\n"
        self.paths = {3: "/private/r/a"}
        with self.assertRaises(RuntimeError) as caught:
            self.census()
        self.assertEqual(caught.exception._sparkle_census_stage, "inventory")


class ShortPath(census.Census):
    def test_a_path_of_one_character_is_a_readable_path(self):
        self.inventory = "3 50\n"
        self.paths = {3: "/"}
        self.assertEqual(self.census(), [])


class Script(unittest.TestCase):
    def test_the_receipt_has_the_same_bytes_on_a_host_that_ends_lines_otherwise(self):
        streams = [io.TextIOWrapper(io.BytesIO(), newline="\r\n") for _ in range(2)]
        with (
            mock.patch("sys.argv", [str(HELPER), "unknown"]),
            mock.patch("sys.stdout", streams[0]),
            mock.patch("sys.stderr", streams[1]),
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(str(HELPER), run_name="__main__")
        self.assertEqual(ended.exception.code, 1)
        for stream in streams:
            print("receipt", file=stream, flush=True)
            self.assertNotIn(b"\r", stream.buffer.getvalue())
        self.assertIn(b"Private Sparkle fixture refused.\n", streams[1].buffer.getvalue())


if __name__ == "__main__":
    unittest.main()
