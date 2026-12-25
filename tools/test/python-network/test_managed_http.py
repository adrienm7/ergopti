# tools/test/python-network/test_managed_http.py
"""The HTTPX transport that sends Hugging Face's requests to the native worker.

The real httpx2 client runs over a scripted native port and a scripted relay
transport: no socket is opened. The tables pin the route of each request, what
is sent, every refusal before any contact, and the ownership of each stream.
"""

import os
import sys
import threading
import types
import unittest
from pathlib import Path
from unittest import mock

import httpx2

sys.path.insert(0, str(Path(__file__).resolve().parent))

import native_wire  # noqa: E402

managed = native_wire.adapter("managed_http")
Failure = managed.Native.NativeHTTPError
URL = "https://host.example/a"
RELAY = "http://relay.example:8080"
LOCAL = "http://localhost/a"


class Answer:
    """What the native port returns: a status, headers and body parts."""

    def __init__(self, status=200, headers=(), parts=()):
        self.status, self.headers, self.parts = status, list(headers), list(parts)
        self.closings = 0
        self.refusal = None

    def read(self):
        part = self.parts.pop(0) if self.parts else b""
        if isinstance(part, Exception):
            raise part
        return part

    def close(self):
        self.closings += 1
        if self.refusal is not None:
            raise self.refusal


class Relay:
    """A stand-in for httpx2.HTTPTransport, kept with what it was given."""

    def __init__(self, case, options):
        self.case, self.options = case, options
        self.requests, self.closings, self.refusal = [], 0, None

    def handle_request(self, request):
        self.requests.append((str(request.url), dict(request.extensions["timeout"])))
        self.case.during(self)
        return httpx2.Response(200, stream=self.case.relayed)

    def close(self):
        self.closings += 1
        if self.refusal is not None:
            raise self.refusal


class Stream(httpx2.SyncByteStream):
    def __init__(self, content=b"relayed"):
        self.closings, self.refusal = 0, None
        self.content = content

    def __iter__(self):
        yield self.content

    def close(self):
        self.closings += 1
        if self.refusal is not None:
            raise self.refusal


class TransportTestCase(unittest.TestCase):
    def setUp(self):
        self.start(mock.patch.dict(os.environ, {}, clear=True))
        self.answer = Answer()
        self.opened = self.start(
            mock.patch.object(managed.Native, "open_request", side_effect=self.native)
        )
        self.relays = []
        self.relayed = Stream()
        self.start(mock.patch.object(httpx2, "HTTPTransport", self.relay))
        self.now = 1000.0
        self.start(
            mock.patch.object(managed, "time", types.SimpleNamespace(monotonic=lambda: self.now))
        )
        self.transport = managed.ManagedHTTPTransport(30)
        self.during = lambda owner: None

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def native(self, *arguments):
        self.during(None)
        if isinstance(self.answer, Exception):
            raise self.answer
        return self.answer

    def relay(self, **options):
        self.relays.append(Relay(self, options))
        return self.relays[-1]

    @staticmethod
    def request(url=URL, method="GET", headers=None, extensions=None, **more):
        return httpx2.Request(method, url, headers=headers, extensions=extensions, **more)

    def send(self, *arguments, **options):
        return self.transport.handle_request(self.request(*arguments, **options))

    def refused(self, kind, message, action, *arguments, **options):
        with self.assertRaises(kind) as caught:
            action(*arguments, **options)
        self.assertIs(type(caught.exception), kind)
        self.assertEqual(str(caught.exception), message)
        self.assertIsInstance(caught.exception.request, httpx2.Request)
        self.assertTrue(
            caught.exception.__context__ is None or caught.exception.__suppress_context__
        )


# ===========================
# ===== 1/ Native route =====
# ===========================


class NativeRouteTests(TransportTestCase):
    def test_what_the_native_port_receives(self):
        for url, method, options, expected in (
            (URL, "GET", {}, (None, 30, False)),
            (LOCAL, "HEAD", {}, (None, 30, True)),
            (URL, "GET", {"timeout": {"read": 5, "connect": 1}}, (None, 5, False)),
            (URL, "GET", {"timeout": {"read": None}}, (None, 30, False)),
            (URL, "GET", {"timeout": 5}, (None, 30, False)),
            (URL, "GET", {"ergopti_native_deadline": 1007.0}, (7.0, 30, False)),
            (URL, "GET", {"ergopti_native_deadline": 1000.5}, (0.5, 30, False)),
        ):
            with self.subTest(options):
                self.send(url, method, extensions=options)
                sent = self.opened.call_args[0]
                self.assertEqual((sent[0], sent[2]), (url, method))
                self.assertEqual(sent[3:], expected)

    def test_the_headers_are_joined_and_the_encoding_is_plain(self):
        self.send(
            headers=[
                ("X-A", "1"),
                ("Accept-Encoding", "gzip"),
                ("x-a", "2"),
                ("Cookie", "a=1"),
                ("cookie", "b=2"),
                ("X-B", "é".encode("latin-1")),
            ]
        )
        self.assertEqual(
            self.opened.call_args[0][1],
            [
                ("Host", "host.example"),
                ("X-A", "1, 2"),
                ("Cookie", "a=1; b=2"),
                ("X-B", "é"),
                ("Accept-Encoding", "identity"),
            ],
        )

    def test_the_response(self):
        self.answer = Answer(206, [["X-A", "é"], ["X-A", "b"]], [b"ab", b"c"])
        response = self.send()
        self.assertEqual(response.status_code, 206)
        self.assertEqual(response.headers.raw, [(b"X-A", "é".encode("latin-1")), (b"X-A", b"b")])
        self.assertEqual(response.extensions, {"ergopti_native": True})
        self.assertEqual(self.transport.active, {response.stream})
        self.assertEqual(list(response.stream), [b"ab", b"c"])
        response.stream.close()
        response.stream.close()
        self.assertEqual(self.answer.closings, 1)
        self.assertEqual(self.transport.active, set())

    def test_native_failures_keep_their_kind_and_reason(self):
        for reason, kind in (
            ("deadline", httpx2.ReadTimeout),
            ("proxy", httpx2.ProxyError),
            ("connect", httpx2.ConnectError),
            ("certificate", httpx2.ConnectError),
        ):
            message = "Managed network request failed: " + reason
            self.answer = Failure(reason)
            self.refused(kind, message, self.send)
            self.assertEqual(self.transport.acquiring, 0)
            self.answer = Answer(parts=[b"a", Failure(reason)])
            stream = self.send().stream
            self.refused(kind, message, list, stream)
            stream.close()

    def test_a_header_no_byte_can_carry_ends_the_request(self):
        self.answer = Answer(headers=[["X-A", "\u20ac"]])
        self.refused(
            httpx2.RemoteProtocolError,
            "Managed network response contains an invalid header",
            self.send,
        )
        self.assertEqual(self.answer.closings, 1)
        self.assertEqual(self.transport.active, set())

    def test_only_reads_without_a_body(self):
        method = "Managed network method is unavailable"
        body = "Managed network request body is unavailable"
        for message, options in (
            (method, {"method": "POST"}),
            (method, {"method": "OPTIONS"}),
            (body, {"content": b"a"}),
            (body, {"headers": {"Content-Length": "1"}}),
            (body, {"headers": {"Transfer-Encoding": "chunked"}}),
            (body, {"stream": httpx2.ByteStream(b"a")}),
            (body, {"stream": Stream()}),
            (body, {"stream": Stream(b"")}),
        ):
            with self.subTest(options):
                self.refused(httpx2.UnsupportedProtocol, message, self.send, **options)
        self.opened.assert_not_called()
        for options in (
            {"headers": {"Content-Length": "0"}},
            {"stream": httpx2.ByteStream(b"")},
        ):
            self.send(**options)
        self.assertEqual(self.opened.call_count, 2)

    def test_the_deadline_of_the_caller(self):
        for deadline, message in (
            (0, "Managed network deadline is invalid"),
            ("1", "Managed network deadline is invalid"),
            (1000.0, "Managed network deadline is exhausted"),
            (999.0, "Managed network deadline is exhausted"),
        ):
            for environment in ({}, {"https_proxy": RELAY}):
                with mock.patch.dict(os.environ, environment):
                    self.refused(
                        httpx2.ReadTimeout,
                        message,
                        self.send,
                        extensions={"ergopti_native_deadline": deadline},
                    )
        self.opened.assert_not_called()
        self.assertEqual(self.relays, [])

    def test_the_idle_time_of_the_transport(self):
        for value in (0, None, True, "1"):
            with self.assertRaises(Failure) as caught:
                managed.ManagedHTTPTransport(value)
            self.assertEqual(caught.exception.reason, "protocol")

    def test_an_invalid_environment_is_told_without_its_text(self):
        os.environ["https_proxy"] = "ftp://user:secret@relay"
        self.refused(httpx2.ProxyError, "Managed network policy is invalid", self.send)


# ============================
# ===== 2/ Relayed route =====
# ============================


class RelayRouteTests(TransportTestCase):
    def setUp(self):
        super().setUp()
        os.environ["https_proxy"] = RELAY

    def test_the_relay_is_opened_once_and_reused(self):
        for _ in range(2):
            response = self.send()
            self.assertEqual(list(response.stream), [b"relayed"])
        self.assertEqual(len(self.relays), 1)
        self.assertEqual(self.relays[0].options, {"proxy": RELAY, "trust_env": False})
        self.assertEqual(len(self.relays[0].requests), 2)
        self.opened.assert_not_called()
        self.assertEqual(self.transport.acquiring, 0)
        os.environ["https_proxy"] = "http://other.example:8080"
        self.send()
        self.assertEqual(len(self.relays), 2)

    def test_every_wait_is_bounded(self):
        whole = dict.fromkeys(("connect", "read", "write", "pool"), 30)
        for extensions, expected in (
            ({}, whole),
            ({"timeout": {}}, whole),
            ({"timeout": {"read": 5, "write": None}}, dict(whole, read=5)),
            (
                {"timeout": {"read": 5}, "ergopti_native_deadline": 1007.0},
                dict.fromkeys(whole, 7) | {"read": 5},
            ),
            ({"ergopti_native_deadline": 1100.0}, whole),
            ({"ergopti_native_deadline": 1000.5}, dict.fromkeys(whole, 0.5)),
        ):
            given = extensions.get("timeout")
            kept = None if given is None else dict(given)
            self.send(extensions=extensions)
            self.assertEqual(self.relays[0].requests[-1], (URL, expected))
            self.assertEqual(given, kept, "the caller's own map is left as it was")
        for timeouts in (5, {"connect": 0}, {"read": -1}, {"write": "1"}, {"pool": True}):
            with self.subTest(timeouts):
                self.refused(
                    httpx2.ReadTimeout,
                    "Managed network timeout is invalid",
                    self.send,
                    extensions={"timeout": timeouts},
                )

    def test_the_number_of_relays_is_bounded(self):
        self.transport.policy.maximum_selections = 2
        for number in range(3):
            os.environ["https_proxy"] = "http://relay%d.example:8080" % number
            if number < 2:
                self.send()
        self.refused(httpx2.ProxyError, "Managed network relay limit is exhausted", self.send)
        self.assertEqual(len(self.relays), 2)

    def test_a_relay_that_cannot_be_opened(self):
        for error in (ValueError("secret"), ImportError("secret"), httpx2.InvalidURL("secret")):
            with mock.patch.object(httpx2, "HTTPTransport", side_effect=error):
                self.refused(httpx2.ProxyError, "Managed network relay is unavailable", self.send)
            self.assertEqual(self.transport.acquiring, 0)
        with mock.patch.object(Relay, "handle_request", side_effect=httpx2.ConnectError("x")):
            with self.assertRaises(httpx2.ConnectError):
                self.send()
        self.assertEqual(self.transport.acquiring, 0)


# ========================
# ===== 3/ Redirects =====
# ========================


class RedirectTests(TransportTestCase):
    def follow(self, *targets):
        """Follows redirects with the real client; returns the last status."""
        answers = [Answer(302, [["Location", target]]) for target in targets] + [Answer(200)]

        def native(*arguments):
            return answers.pop(0)

        self.opened.side_effect = native
        with httpx2.Client(transport=self.transport, follow_redirects=True) as client:
            return client.get(self.first).status_code

    def test_https_never_becomes_http(self):
        downgrade = "Managed HTTPS redirects cannot downgrade transport security"
        self.first = URL
        self.assertEqual(self.follow("https://b.example/"), 200)
        self.assertEqual(self.opened.call_count, 2)
        for target in ("http://b.example/", LOCAL):
            self.transport = managed.ManagedHTTPTransport(30)
            self.refused(httpx2.UnsupportedProtocol, downgrade, self.follow, target)
        self.transport = managed.ManagedHTTPTransport(30)
        self.first = "http://a.example/"
        self.assertEqual(self.follow("http://b.example/", URL), 200)
        self.transport = managed.ManagedHTTPTransport(30)
        self.refused(httpx2.UnsupportedProtocol, downgrade, self.follow, URL, LOCAL)


# =======================
# ===== 4/ Shutdown =====
# =======================

CLOSED = "Managed network transport is closed"


class ShutdownTests(TransportTestCase):
    def test_a_closed_transport_contacts_nothing(self):
        self.transport.close()
        for environment in ({}, {"https_proxy": RELAY}, {"https_proxy": "ftp://a"}):
            with mock.patch.dict(os.environ, environment):
                self.refused(httpx2.ConnectError, CLOSED, self.send)
        self.assertEqual((self.opened.call_count, self.relays), (0, []))

    def test_a_shutdown_between_the_route_and_the_request(self):
        real = self.transport.policy.route
        for environment in ({}, {"https_proxy": RELAY}):
            self.transport.closed = False

            def route(url, given):
                self.transport.closed = True
                return real(url, given)

            with (
                mock.patch.dict(os.environ, environment),
                mock.patch.object(self.transport.policy, "route", route),
            ):
                self.refused(httpx2.ConnectError, CLOSED, self.send)
        self.assertEqual((self.opened.call_count, self.relays), (0, []))

    def test_every_owner_is_closed(self):
        os.environ["http_proxy"] = RELAY
        self.send("http://b.example/")
        self.send()
        self.transport.close()
        self.assertEqual((self.answer.closings, self.relays[0].closings), (1, 1))
        self.assertEqual(self.transport.active, set())

    def test_a_refused_close_is_told_and_retried(self):
        os.environ["http_proxy"] = RELAY
        self.send("http://b.example/")
        first, second = Answer(), Answer()
        for answer in (first, second):
            self.answer = answer
            self.send()
        first.refusal, self.relays[0].refusal = KeyboardInterrupt("one"), OSError("two")
        with self.assertRaises((KeyboardInterrupt, OSError)) as caught:
            self.transport.close()
        self.assertIs(caught.exception, first.refusal)
        self.assertEqual([stream.response for stream in self.transport.active], [first])
        self.assertEqual((second.closings, self.relays[0].closings), (1, 1))
        first.refusal = self.relays[0].refusal = None
        self.transport.close()
        self.assertEqual((first.closings, second.closings), (2, 1))
        self.assertEqual(self.transport.active, set())

    def close_during(self, moment):
        """Closes the transport from inside an acquisition, as a signal would."""
        seen = []

        def during(owner):
            self.assertEqual(self.transport.acquiring, 1)
            if moment == "request":
                with self.assertRaisesRegex(
                    RuntimeError, "^Managed network acquisition remains active$"
                ):
                    self.transport.close()
                seen.append(1)

        self.during = during
        self.refused(httpx2.ConnectError, CLOSED, self.send)
        self.assertEqual(seen, [1])
        self.assertEqual(self.transport.active, set())
        self.assertEqual(self.transport.acquiring, 0)

    def test_a_native_answer_after_the_shutdown_is_closed(self):
        self.close_during("request")
        self.assertEqual(self.answer.closings, 1)

    def test_a_relayed_answer_after_the_shutdown_is_closed(self):
        os.environ["https_proxy"] = RELAY
        self.close_during("request")
        self.assertEqual(self.relayed.closings, 1)

    def test_a_late_answer_that_resists_stays_owned(self):
        os.environ["https_proxy"] = RELAY
        self.relayed.refusal = OSError("busy")

        def during(owner):
            self.transport.closed = True

        self.during = during
        with self.assertRaises(OSError):
            self.send()
        self.assertEqual(self.transport.active, {self.relayed})
        self.relayed.refusal = None
        self.transport.close()
        self.assertEqual(self.transport.active, set())

    def test_a_relay_opened_during_the_shutdown_is_closed(self):
        os.environ["https_proxy"] = RELAY

        def relay(**options):
            self.assertEqual(self.transport.acquiring, 1)
            self.transport.closed = True
            return self.relay(**options)

        with mock.patch.object(httpx2, "HTTPTransport", relay):
            self.refused(httpx2.ConnectError, CLOSED, self.send)
        self.assertEqual((self.relays[0].closings, self.relays[0].requests), (1, []))
        self.assertEqual(self.transport.acquiring, 0)

    def test_a_shutdown_waits_for_the_running_acquisition(self):
        reached, go, closed = threading.Event(), threading.Event(), threading.Event()

        def during(owner):
            reached.set()
            go.wait(30)

        def close():
            self.transport.close()
            closed.set()

        self.during = during
        for environment in ({}, {"https_proxy": RELAY}):
            for event in (reached, go, closed):
                event.clear()
            self.transport.closed = False
            with mock.patch.dict(os.environ, environment):
                sender = threading.Thread(target=self.send)
                sender.start()
                self.assertTrue(reached.wait(30))
                closer = threading.Thread(target=close)
                closer.start()
                self.assertFalse(closed.wait(0.05), "closed while a request was starting")
                go.set()
                sender.join()
                closer.join()
            self.assertTrue(closed.is_set())
            self.assertEqual(self.transport.active, set())


# ===============================
# ===== 5/ The Hugging Face =====
# ===============================


class InstallationTests(TransportTestCase):
    def test_the_client_of_the_library(self):
        constants = types.SimpleNamespace(HF_HUB_DISABLE_XET=False, HF_HUB_DOWNLOAD_TIMEOUT=11)
        hook = mock.Mock()
        factories = []
        hub = types.ModuleType("huggingface_hub")
        hub.constants, hub.set_client_factory = constants, factories.append
        utils, http = types.ModuleType("utils"), types.ModuleType("_http")
        http.hf_request_event_hook = hook
        modules = {
            "huggingface_hub": hub,
            "huggingface_hub.utils": utils,
            "huggingface_hub.utils._http": http,
        }
        with mock.patch.dict(sys.modules, modules):
            managed.install_huggingface_transport()
        self.assertEqual(
            dict(os.environ), {"HF_HUB_DISABLE_XET": "1", "HF_HUB_ENABLE_HF_TRANSFER": "0"}
        )
        self.assertIs(constants.HF_HUB_DISABLE_XET, True)
        with factories[0]() as client:
            self.assertEqual(client.max_redirects, self.transport.policy.maximum_hops)
            self.assertIs(client.follow_redirects, True)
            self.assertIs(client.trust_env, False)
            self.assertEqual(client.timeout, httpx2.Timeout(None))
            self.assertEqual(client.headers["Accept-Encoding"], "identity")
            self.assertEqual(client.get(URL).status_code, 200)
        hook.assert_called_once()
        self.assertEqual(self.opened.call_args[0][3:], (None, 11, False))


class LoadingTests(unittest.TestCase):
    def test_a_missing_source_is_refused(self):
        for answer in (None, types.SimpleNamespace(loader=None)):
            with (
                mock.patch.object(
                    managed.importlib.util, "spec_from_file_location", return_value=answer
                ),
                self.assertRaisesRegex(RuntimeError, "^Managed network source is unavailable$"),
            ):
                managed._load("a", "b")


if __name__ == "__main__":
    unittest.main()
