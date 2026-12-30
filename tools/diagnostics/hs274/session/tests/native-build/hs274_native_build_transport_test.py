# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_transport_test.py
"""Official tool URLs, redirects, credential and failure classification."""

import errno
import http.client
import os
import socket
import ssl
import unittest
from unittest.mock import patch
import urllib.error
import urllib.request
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build


class ToolUrls(unittest.TestCase):
    def test_only_verified_https_official_hosts_are_admitted(self):
        for host in (
            "api.github.com",
            "github.com",
            "release-assets.githubusercontent.com",
            "objects.githubusercontent.com",
        ):
            self.assertEqual(build._tool_https_url("https://%s/a" % host).hostname, host)
        self.assertEqual(build._tool_https_url("https://github.com:443/a").port, 443)

    def test_downgrade_credentials_and_foreign_hosts_are_refused(self):
        for url in (
            "http://github.com/a",
            "https://example.com/a",
            "https://github.com.example.com/a",
            "https://github.com:444/a",
            "https://user@github.com/a",
            "https://:pass@github.com/a",
        ):
            with self.subTest(url=url), self.assertRaises(build.NativeBuildError) as caught:
                build._tool_https_url(url)
            self.assertEqual(
                (caught.exception.code, str(caught.exception)),
                ("xcodegen_transport", "Official tool URL redirects outside verified HTTPS"),
            )

    def test_unparsable_url_is_a_typed_refusal(self):
        with self.assertRaises(build.NativeBuildError) as caught:
            build._tool_https_url("https://github.com:port/a")
        self.assertEqual(
            (caught.exception.code, str(caught.exception)),
            ("xcodegen_transport", "Official tool URL is malformed"),
        )

    def test_public_redirect_is_followed_only_to_an_official_host(self):
        handler = build._PinnedToolRedirect()
        request = urllib.request.Request("https://github.com/a")
        followed = handler.redirect_request(
            request, None, 302, "Found", {}, "https://objects.githubusercontent.com/b"
        )
        self.assertEqual(followed.full_url, "https://objects.githubusercontent.com/b")
        with self.assertRaises(build.NativeBuildError):
            handler.redirect_request(request, None, 302, "Found", {}, "https://example.com/b")

    def test_credentialed_request_never_follows_a_redirect(self):
        handler = build._MetadataCredentialRedirect()
        request = urllib.request.Request("https://api.github.com/a")
        self.assertIsNone(
            handler.redirect_request(request, None, 302, "Found", {}, "https://api.github.com/b")
        )


class Credential(unittest.TestCase):
    def test_absent_or_printable_token_is_admitted(self):
        for value in (None, "!", "~", "a" * 4096):
            self.assertEqual(build._validated_tool_metadata_token(value), value)

    def test_malformed_token_is_refused_without_being_repeated(self):
        for value in ("", "a" * 4097, "a b", "a\n", "a\x7f", "é", b"a", 1):
            with self.subTest(value=value), self.assertRaises(build.NativeBuildError) as caught:
                build._validated_tool_metadata_token(value)
            self.assertEqual(
                (caught.exception.code, str(caught.exception)),
                ("xcodegen_metadata_token", "Official tool metadata credential is malformed"),
            )

    def test_taking_the_token_removes_it_from_the_environment(self):
        name = "ERGOPTI_NATIVE_XCODEGEN_METADATA_TOKEN"
        with patch.dict(os.environ, {name: "token"}):
            self.assertEqual(build._take_tool_metadata_token(), "token")
            self.assertNotIn(name, os.environ)
            self.assertIsNone(build._take_tool_metadata_token())
        with patch.dict(os.environ, {name: "bad token"}):
            with self.assertRaises(build.NativeBuildError):
                build._take_tool_metadata_token()
            self.assertNotIn(name, os.environ)


def http_error(code):
    return urllib.error.HTTPError("https://github.com/a", code, "private", {}, None)


class FailureClassification(unittest.TestCase):
    def check(self, error, expected):
        self.assertEqual(build._tool_transport_failure(error), expected)

    def test_http_status_is_public_only_when_it_is_a_status(self):
        for status in (100, 404, 599):
            self.check(http_error(status), {"kind": "http_status", "http_status": status})
        for status in (99, 600, "404"):
            self.check(http_error(status), {"kind": "http_status"})

    def test_url_errors_are_unwrapped_to_their_reason(self):
        self.check(urllib.error.URLError(TimeoutError()), {"kind": "timeout"})
        self.check(
            urllib.error.URLError(urllib.error.URLError(TimeoutError())), {"kind": "timeout"}
        )
        self.check(
            urllib.error.URLError(http_error(500)), {"kind": "http_status", "http_status": 500}
        )
        self.check(urllib.error.URLError("private text"), {"kind": "other_transport"})
        looped = urllib.error.URLError("x")
        looped.reason = looped
        self.check(looped, {"kind": "other_transport"})

    def test_unwrapping_is_bounded(self):
        def wrapped(depth):
            error = TimeoutError()
            for _ in range(depth):
                error = urllib.error.URLError(error)
            return error

        self.check(wrapped(4), {"kind": "timeout"})
        self.check(wrapped(5), {"kind": "os_error"})

    def test_tls_failures(self):
        verification = ssl.SSLCertVerificationError("private")
        self.check(verification, {"kind": "tls_certificate_verification"})
        for code in (0, 2**31 - 1):
            verification.verify_code = code
            self.check(verification, {"kind": "tls_certificate_verification", "verify_code": code})
        for code in (-1, 2**31, "20"):
            verification.verify_code = code
            self.check(verification, {"kind": "tls_certificate_verification"})
        self.check(ssl.SSLError("private"), {"kind": "tls_error"})

    def test_network_failures(self):
        self.check(TimeoutError(), {"kind": "timeout"})
        self.check(socket.gaierror(-2, "private"), {"kind": "dns_resolution"})
        self.check(ConnectionRefusedError(), {"kind": "connection_refused"})
        self.check(ConnectionResetError(), {"kind": "connection_reset"})
        self.check(ConnectionAbortedError(), {"kind": "connection_error"})
        for number in (errno.ENETUNREACH, errno.EHOSTUNREACH):
            self.check(OSError(number, "private"), {"kind": "connection_error"})
        self.check(OSError(errno.ENOENT, "private"), {"kind": "os_error", "errno": errno.ENOENT})
        self.check(OSError(1, "private"), {"kind": "os_error", "errno": 1})
        self.check(OSError(4095, "private"), {"kind": "os_error", "errno": 4095})
        for number in (0, 4096, -1):
            self.check(OSError(number, "private"), {"kind": "os_error"})
        self.check(OSError("private"), {"kind": "os_error"})

    def test_remaining_failures(self):
        self.check(http.client.HTTPException(), {"kind": "protocol_error"})
        self.check(ValueError("private"), {"kind": "other_transport"})


if __name__ == "__main__":
    unittest.main()
