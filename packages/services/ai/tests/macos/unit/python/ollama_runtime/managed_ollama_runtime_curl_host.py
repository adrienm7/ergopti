# packages/services/ai/tests/macos/unit/python/ollama_runtime/managed_ollama_runtime_curl_host.py
"""A scripted child in curl's place, over real pipes, for the relay request."""

import os
import select
import subprocess
import threading
from types import SimpleNamespace
from unittest.mock import patch

from managed_ollama_runtime_sandbox import RuntimeCase

OK = b"HTTP/1.1 200 OK\r\n\r\n"
PRIVATE_URL = "http://files.invalid/a"


class ScriptedCurl:
    """Reads its configuration to the end, then writes headers and body."""

    def __init__(self, headers=OK, body=b"", code=0, trailers=b"", hold=False, ended=None):
        self.script = (headers, body, code, trailers)
        # The one stream that ends while the other stays open and silent.
        self.hold, self.ended = hold, ended
        self.release = threading.Event()
        self.configuration = b""
        self.timeouts = []
        self.running = True
        self.killed = self.launched = False
        self.wait_failure = None

    def __call__(self, arguments, **options):
        self.launched = True
        self.arguments, self.options = arguments, options
        headers, body, self.returncode, trailers = self.script
        (writer,) = options["pass_fds"]
        header_pipe = os.fdopen(os.dup(writer), "wb", 0)
        config_read, config_write = os.pipe()
        body_read, body_write = os.pipe()
        self.stdin = os.fdopen(config_write, "wb")
        self.stdout = os.fdopen(body_read, "rb")
        body_pipe = os.fdopen(body_write, "wb", 0)
        # What fits in the pipe is there before the first read of the body.
        body = body[body_pipe.write(body[:65536]) :] if body else body

        def run():
            with os.fdopen(config_read, "rb") as source, header_pipe, body_pipe:
                self.configuration = source.read()
                try:
                    self._all(header_pipe, headers)
                    self._all(body_pipe, body)
                    body_pipe.close() if trailers else None
                    self._all(header_pipe, trailers)
                except OSError:
                    return
                if self.ended is not None:
                    {"headers": header_pipe, "body": body_pipe}[self.ended].close()
                if self.hold:
                    self.release.wait(10)

        self.thread = threading.Thread(target=run)
        self.thread.start()
        return self

    @staticmethod
    def _all(stream, data):
        while data:
            data = data[stream.write(data) :]

    def poll(self):
        return None if self.running else self.returncode

    def kill(self):
        self.killed = True
        self.returncode, self.running = -9, False
        self.release.set()

    def wait(self, timeout=None):
        self.timeouts.append(timeout)
        if timeout is not None and self.wait_failure is not None:
            raise self.wait_failure
        self.running = False
        return self.returncode


def descriptors():
    return set(os.listdir("/proc/self/fd"))


class CurlCase(RuntimeCase):
    def setUp(self):
        super().setUp()
        self.failure = self.runtime.BOOTSTRAP.BootstrapFailure
        self.waits = []
        self.after_select = lambda ready: ready

        def recorded(readable, writable, exceptional, budget):
            self.waits.append((list(readable), list(writable), budget))
            return self.after_select(select.select(readable, writable, exceptional, budget))

        self.runtime.select = SimpleNamespace(select=recorded)
        self.opened = len(descriptors())

    def open(self, curl, url=PRIVATE_URL, **changes):
        options = {
            "headers": (),
            "timeout": 30.0,
            "idle_timeout": 5.0,
            "direct": False,
            "proxy": "http://relay.invalid:3128",
            "connect_timeout": 20.0,
            "minimum_bytes_per_second": 17,
        } | changes
        with patch.object(subprocess, "Popen", curl):
            return self.runtime.CurlResponse(url, **options)

    def refuse_curl(self, curl, reason, url=PRIVATE_URL, **changes):
        with self.assertRaises(self.failure) as caught:
            self.open(curl, url, **changes)
        self.assertEqual(caught.exception.reason, reason)
        self.assert_retired(curl)
        return caught.exception

    def assert_retired(self, curl):
        if curl.launched:
            self.assertFalse(curl.running)
            self.assertIsNone(curl.timeouts[-1], "the child was not reaped at the end")
            self.assertTrue(curl.stdin.closed and curl.stdout.closed)
            curl.thread.join(10)
            self.assertFalse(curl.thread.is_alive())
        self.assertEqual(len(descriptors()), self.opened)

    def drain(self, response, *maximum):
        received = []
        while chunk := response.read(*maximum):
            received.append(chunk)
        return received
