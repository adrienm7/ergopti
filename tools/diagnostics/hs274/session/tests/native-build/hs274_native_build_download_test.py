# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_download_test.py
"""Bounded verified download of the pinned tool, against an in-memory opener."""

import http.client
import io
import ssl
import unittest
from unittest.mock import patch
import urllib.request
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

URL = "https://github.com/tool.zip"


class Response:
    def __init__(self, body=b"payload", status=200, url=URL, length="auto"):
        self.stream = io.BytesIO(body)
        self.status, self.url, self.reads = status, url, []
        self.headers = {}
        if length is not None:
            self.headers["Content-Length"] = str(len(body)) if length == "auto" else length

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def geturl(self):
        return self.url

    def read(self, size):
        self.reads.append(size)
        return self.stream.read(size)


class Opener:
    def __init__(self, response):
        self.response, self.handlers, self.calls = response, None, []

    def build(self, *handlers):
        self.handlers = handlers
        return self

    def open(self, request, timeout):
        self.calls.append((request, timeout))
        if isinstance(self.response, BaseException):
            raise self.response
        return self.response


class Download(unittest.TestCase):
    def fetch(self, response, maximum=100, url=URL, clock=None, **options):
        self.opener = Opener(response)
        moments = iter(clock) if clock else None
        monotonic = (lambda: next(moments)) if moments else (lambda: 1000.0)
        with patch.object(build.urllib.request, "build_opener", self.opener.build):
            with patch.object(build.time, "monotonic", monotonic):
                return build._download_tool_input(url, maximum, 1100.0, **options)

    def refused(self, code, message, response, **options):
        with self.assertRaises(build.NativeBuildError) as caught:
            self.fetch(response, **options)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        return caught.exception

    def test_complete_response_returns_bytes_and_transport_facts(self):
        body, facts = self.fetch(Response())
        self.assertEqual(body, b"payload")
        self.assertEqual(
            facts,
            {"status": 200, "TLS": "default-verified", "final_host": "github.com", "bytes": 7},
        )

    def test_request_is_anonymous_and_uses_a_verifying_context(self):
        self.fetch(Response())
        request, timeout = self.opener.calls[0]
        self.assertEqual(
            request.headers, {"User-agent": "Ergopti-owned-native-source-qualification"}
        )
        self.assertEqual(timeout, 30)
        redirect, https = self.opener.handlers
        self.assertIsInstance(redirect, build._PinnedToolRedirect)
        self.assertIsInstance(https, urllib.request.HTTPSHandler)
        self.assertEqual(https._context.verify_mode, ssl.CERT_REQUIRED)
        self.assertTrue(https._context.check_hostname)

    def test_timeout_is_the_remaining_budget_when_smaller(self):
        self.fetch(Response(), clock=[1080.0, 1095.0, 1096.0, 1096.0, 1096.0])
        self.assertEqual(self.opener.calls[0][1], 5.0)

    def test_metadata_request_names_the_api_and_keeps_the_token_to_it(self):
        url = build.XCODEGEN_METADATA_URL
        self.fetch(Response(url=url), url=url, metadata=True, metadata_token="token")
        request = self.opener.calls[0][0]
        self.assertEqual(
            request.headers,
            {
                "User-agent": "Ergopti-owned-native-source-qualification",
                "Accept": "application/vnd.github+json",
                "X-github-api-version": "2022-11-28",
                "Authorization": "Bearer token",
            },
        )
        self.assertIsInstance(self.opener.handlers[0], build._MetadataCredentialRedirect)

    def test_token_never_leaves_the_fixed_metadata_request(self):
        message = "Official tool metadata credential is confined to the fixed metadata URL"
        for options in (
            {"url": URL, "metadata": True},
            {"url": build.XCODEGEN_METADATA_URL, "metadata": False},
            {"url": build.XCODEGEN_METADATA_URL, "metadata": 1},
        ):
            self.refused(
                "xcodegen_metadata_token",
                message,
                Response(),
                metadata_token="token",
                **options,
            )
            self.assertEqual(self.opener.calls, [])

    def test_authenticated_answer_must_come_from_the_same_url(self):
        url = build.XCODEGEN_METADATA_URL
        self.refused(
            "xcodegen_transport",
            "Official tool authenticated metadata response changed its fixed URL",
            Response(url=url + "?moved"),
            url=url,
            metadata=True,
            metadata_token="token",
        )

    def test_final_url_outside_the_official_hosts_is_refused(self):
        self.refused(
            "xcodegen_transport",
            "Official tool URL redirects outside verified HTTPS",
            Response(url="https://example.com/a"),
        )

    def test_status_other_than_200_is_refused_with_its_status(self):
        failure = self.refused(
            "xcodegen_transport", "Official tool HTTP status is not 200", Response(status=206)
        )
        self.assertEqual(failure.transport_diagnostic, {"kind": "http_status", "http_status": 206})

    def test_advertised_length_is_bounded_and_complete(self):
        message = "Official tool response exceeds its advertised bound"
        for length in ("101", "-1", "1.5", ""):
            self.refused("xcodegen_size", message, Response(length=length))
        self.assertEqual(self.fetch(Response(length=None))[0], b"payload")
        self.assertEqual(self.fetch(Response(), maximum=7)[0], b"payload")
        self.refused(
            "xcodegen_size",
            "Official tool response ended before its advertised byte size",
            Response(length="8"),
        )

    def test_unadvertised_body_over_the_bound_is_refused(self):
        response = Response(b"x" * 11, length=None)
        self.refused(
            "xcodegen_size",
            "Official tool response exceeds its measured bound",
            response,
            maximum=10,
        )
        self.assertEqual(response.reads, [11])

    def test_large_body_is_read_in_bounded_chunks(self):
        response = Response(b"x" * 70000)
        self.assertEqual(len(self.fetch(response, maximum=80000)[0]), 70000)
        self.assertEqual(response.reads[:2], [65536, 14465])

    def test_deadline_before_the_request(self):
        for deadline in (1000.0, 999.0, float("inf"), float("nan"), "1100", True):
            with patch.object(build.time, "monotonic", return_value=1000.0):
                with patch.object(build.urllib.request, "build_opener") as opener:
                    with self.assertRaises(build.NativeBuildError) as caught:
                        build._download_tool_input(URL, 1, deadline)
            self.assertEqual(
                (caught.exception.code, str(caught.exception)),
                ("phase_deadline", "Tool acquisition deadline elapsed before request"),
            )
            opener.assert_not_called()

    def test_deadline_spent_while_preparing_tls(self):
        self.refused(
            "phase_deadline",
            "Tool TLS preparation exceeded calibration deadline",
            Response(),
            clock=[1000.0, 1100.0],
        )
        self.assertEqual(self.opener.calls, [])

    def test_deadline_while_reading_and_after_reading(self):
        self.refused(
            "phase_deadline",
            "Tool acquisition exceeded calibration deadline",
            Response(),
            clock=[1000.0, 1000.0, 1100.0],
        )
        self.refused(
            "phase_deadline",
            "Tool acquisition completed after its deadline",
            Response(),
            clock=[1000.0, 1000.0, 1000.0, 1000.0, 1100.5],
        )
        body, _ = self.fetch(Response(), clock=[1000.0, 1000.0, 1000.0, 1000.0, 1100.0])
        self.assertEqual(body, b"payload")

    def test_transport_errors_become_one_typed_refusal(self):
        for error in (ConnectionResetError("private"), http.client.IncompleteRead(b"")):
            failure = self.refused(
                "xcodegen_transport", "Official tool HTTPS acquisition failed", error
            )
            self.assertEqual(failure.transport_diagnostic, build._tool_transport_failure(error))
            self.assertIs(failure.__cause__, error)

    def test_authenticated_failure_drops_its_cause(self):
        url = build.XCODEGEN_METADATA_URL
        failure = self.refused(
            "xcodegen_transport",
            "Official tool HTTPS acquisition failed",
            ConnectionResetError("private"),
            url=url,
            metadata=True,
            metadata_token="token",
        )
        self.assertIsNone(failure.__cause__)
        self.assertTrue(failure.__suppress_context__)


if __name__ == "__main__":
    unittest.main()
