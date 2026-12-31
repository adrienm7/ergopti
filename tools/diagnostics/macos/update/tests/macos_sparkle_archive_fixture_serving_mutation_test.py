#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_sparkle_archive_fixture_serving_mutation_test.py
"""Serve the private Sparkle resources on a real loopback socket."""

import hashlib
import http.client
import json
import os
import signal
import threading
import unittest
from types import SimpleNamespace
from unittest import mock

from macos_sparkle_archive_fixture_mutation_test import (
    NONCE,
    Temporary,
    fixture,
)


def stopped_receive_case():
    """A server and failure that satisfy every condition of an owned stop."""

    def readinto():
        raise OSError(10058, "stopped")

    try:
        readinto()
    except OSError as error:
        failure = error
    request = object()
    server = SimpleNamespace(
        active_request=request,
        active_stop_attempted=True,
        active_handler_admitted=False,
        active_stop_acknowledged=request,
        stop_failure=None,
    )
    return server, request, {"stopping": True}, failure, readinto.__code__


class OwnedStop(unittest.TestCase):
    def verdict(self, change=None, platform="win32", code=10058):
        server, request, state, failure, readinto = stopped_receive_case()
        values = {
            "server": server,
            "request": request,
            "state": state,
            "failure": failure,
            "readinto": readinto,
        }
        if change:
            change(values)
        with (
            mock.patch.object(fixture.sys, "platform", platform),
            mock.patch.object(fixture.errno, "WSAESHUTDOWN", code, create=True),
        ):
            return fixture._owned_stopped_receive(*values.values())

    def test_only_the_exact_owned_shutdown_is_accepted(self):
        self.assertIs(self.verdict(), True)
        self.assertIs(self.verdict(platform="linux"), False)
        self.assertIs(self.verdict(code=10059), False)
        self.assertIs(self.verdict(code=None), False)
        self.assertIs(self.verdict(lambda v: v.update(failure=ValueError())), False)
        self.assertIs(self.verdict(lambda v: v["state"].update(stopping=1)), False)
        for key, value in (
            ("active_request", object()),
            ("active_stop_attempted", 1),
            ("active_handler_admitted", True),
            ("active_stop_acknowledged", object()),
            ("stop_failure", OSError()),
        ):
            self.assertIs(self.verdict(lambda v: setattr(v["server"], key, value)), False, key)
        self.assertIs(self.verdict(lambda v: v.update(readinto=verdict_code())), False)
        self.assertIs(
            self.verdict(lambda v: v.update(failure=OSError(10058, "never raised"))), False
        )
        self.assertIs(self.verdict(lambda v: v.update(server=None)), False)


def verdict_code():
    return stopped_receive_case.__code__


class Serving(Temporary):
    """The real loopback server, stopped through its own signal handler."""

    def setUp(self):
        super().setUp()
        (self.root / "feed.xml").write_bytes(b"<feed/>")
        (self.root / "archive.tar.xz").write_bytes(b"archive")
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        self.addCleanup(setattr, fixture, "SERVER_DIAGNOSTIC_PHASE", "entry")

    def serve(self, client, nonce=NONCE):
        """Run serve on this thread; `client(port, stop)` runs beside it."""
        handlers, outcome, publish = {}, {}, fixture.publish
        ready = threading.Event()

        def published(path, value):
            publish(path, value)
            if path.name == "server-start.json":
                outcome["port"] = value["port"]
                ready.set()

        def drive():
            if not ready.wait(10):
                return
            stop = handlers[signal.SIGTERM]
            try:
                outcome["result"] = client(outcome["port"], stop)
            except BaseException as error:
                outcome["error"] = error
            finally:
                stop(signal.SIGTERM, None)

        thread = threading.Thread(target=drive, daemon=True)
        thread.start()
        with (
            mock.patch.object(fixture.signal, "signal", lambda n, h: handlers.__setitem__(n, h)),
            mock.patch.object(fixture, "publish", published),
        ):
            try:
                fixture.serve(str(self.root), nonce)
            finally:
                ready.set() if "port" not in outcome else None
                thread.join(10)
        self.assertEqual(sorted(handlers), [signal.SIGINT, signal.SIGTERM])
        if "error" in outcome:
            raise outcome["error"]
        return outcome

    def get(self, port, path):
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        try:
            connection.request("GET", path)
            response = connection.getresponse()
            return response.status, dict(response.getheaders()), response.read()
        finally:
            connection.close()

    def receipt(self, name):
        return json.loads((self.root / name).read_bytes())

    def test_serves_two_resources_and_retains_each_digest(self):
        def client(port, _stop):
            return [self.get(port, p) for p in ("/feed.xml", "/other", "/archive.tar.xz")]

        outcome = self.serve(client)
        feed, other, archive = outcome["result"]
        self.assertEqual((feed[0], feed[2]), (200, b"<feed/>"))
        self.assertEqual(feed[1]["Content-Type"], "application/xml")
        self.assertEqual(feed[1]["Content-Length"], "7")
        self.assertEqual(feed[1]["Cache-Control"], "no-store")
        self.assertEqual(other[0], 404)
        self.assertEqual(archive[1]["Content-Type"], "application/octet-stream")
        self.assertEqual(
            self.receipt("server-start.json"),
            {"nonce": NONCE, "pid": os.getpid(), "port": outcome["port"]},
        )
        for number, path, data in (
            (1, "/feed.xml", b"<feed/>"),
            (2, "/archive.tar.xz", b"archive"),
        ):
            self.assertEqual(
                self.receipt("request-%06d.json" % number),
                {
                    "nonce": NONCE,
                    "path": path,
                    "bytes": 7,
                    "sha256": hashlib.sha256(data).hexdigest(),
                },
            )
        self.assertEqual(
            self.receipt("server-retired.json"),
            {"nonce": NONCE, "pid": os.getpid(), "requests": 2},
        )
        self.assertEqual(fixture.SERVER_DIAGNOSTIC_PHASE, "server-retirement")

    def test_nonce_shape(self):
        for nonce in ("a" * 31, "a" * 33, "g" * 32, "A" * 32):
            with self.assertRaisesRegex(RuntimeError, "^Private Sparkle session refused$"):
                fixture.serve(str(self.root), nonce)
        self.assertEqual(sorted(os.listdir(self.root)), ["archive.tar.xz", "feed.xml"])

    def failing(self, prepare):
        prepare()
        with self.assertRaisesRegex(RuntimeError, "^Private Sparkle resource handling refused$"):
            self.serve(lambda port, stop: self.get(port, "/feed.xml"))
        self.assertEqual(self.receipt("server-retired.json")["requests"], 0)

    def test_empty_resource_is_refused(self):
        self.failing(lambda: (self.root / "feed.xml").write_bytes(b""))

    def test_non_regular_resource_is_refused(self):
        def directory():
            (self.root / "feed.xml").unlink()
            (self.root / "feed.xml").mkdir()

        self.failing(directory)

    def test_symlinked_resource_is_never_followed(self):
        def linked():
            (self.root / "feed.xml").unlink()
            (self.root / "feed.xml").symlink_to(self.root / "archive.tar.xz")

        self.failing(linked)

    def test_a_loopback_bind_other_than_the_numeric_address_is_refused(self):
        real = fixture.http.server.socketserver.TCPServer.server_bind
        for address in (("0.0.0.0", 5), ("127.0.0.1", 0)):

            def bind(server, address=address):
                real(server)
                server.server_address = address

            with (
                mock.patch.object(fixture.http.server.socketserver.TCPServer, "server_bind", bind),
                self.assertRaisesRegex(
                    RuntimeError, "^Private Sparkle numeric loopback binding refused$"
                ),
            ):
                fixture.serve(str(self.root), NONCE)
        self.assertFalse((self.root / "server-retired.json").exists())


if __name__ == "__main__":
    unittest.main()
