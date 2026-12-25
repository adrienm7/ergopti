# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_curl_mutation.py
"""How the relay request starts curl, configures it and is selected."""

import os
import subprocess
import unittest
from unittest.mock import patch

from managed_ollama_runtime_curl_host import PRIVATE_URL, CurlCase, ScriptedCurl, descriptors

TOKEN = "!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"


# ===============================
# ======= The child's start =====
# ===============================


class Launch(CurlCase):
    def test_exact_arguments_pipes_and_environment(self):
        curl = ScriptedCurl()
        with patch.dict(os.environ, {"KEPT": "yes", "no_proxy": "*", "NO_PROXY": "*"}):
            before = dict(os.environ)
            response = self.open(curl)
            self.assertEqual(dict(os.environ), before)
        (writer,) = curl.options["pass_fds"]
        self.assertEqual(
            curl.arguments,
            ["/usr/bin/curl", "-q", "--silent", "--fail", "--config", "-"]
            + ["--connect-timeout", "20.0", "--max-time", "30.0"]
            + ["--speed-limit", "17", "--speed-time", "5"]
            + ["--suppress-connect-headers", "--no-buffer", "--output", "-"]
            + ["--dump-header", "/dev/fd/%d" % writer],
        )
        expected = before | {"http_proxy": "http://relay.invalid:3128"}
        self.assertEqual(curl.options["env"], expected | {"no_proxy": "", "NO_PROXY": ""})
        self.assertEqual(curl.options["stdin"], subprocess.PIPE)
        self.assertEqual(curl.options["stdout"], subprocess.PIPE)
        self.assertEqual(curl.options["stderr"], subprocess.DEVNULL)
        response.close()
        self.assert_retired(curl)

    def test_https_request_selects_the_https_relay_variable(self):
        curl = ScriptedCurl()
        self.open(curl, "https://files.invalid/a", proxy="socks5h://relay.invalid").close()
        self.assertEqual(curl.options["env"]["https_proxy"], "socks5h://relay.invalid")
        self.assertNotIn("http_proxy", curl.options["env"])

    def test_connect_timeout_never_exceeds_the_whole_deadline(self):
        curl = ScriptedCurl()
        self.open(curl, timeout=4.0, connect_timeout=9.0).close()
        self.assertEqual(curl.arguments[7], "4.0")

    def test_speed_time_is_whole_seconds_and_at_least_one(self):
        for idle, expected in ((0.5, "1"), (1.9, "1"), (7.9, "7")):
            with self.subTest(idle=idle):
                curl = ScriptedCurl()
                self.open(curl, idle_timeout=idle).close()
                self.assertEqual(curl.arguments[curl.arguments.index("--speed-time") + 1], expected)

    def test_expired_request_starts_no_child(self):
        for timeout in (0, -1):
            curl = ScriptedCurl()
            self.refuse_curl(curl, "deadline", timeout=timeout)
            self.assertFalse(curl.launched)

    def test_last_fraction_of_a_second_is_still_used(self):
        curl = ScriptedCurl()
        self.open(curl, timeout=0.5).close()
        self.assertEqual(curl.arguments[curl.arguments.index("--max-time") + 1], "0.5")

    def test_child_that_cannot_start_leaves_no_descriptor(self):
        def absent(*arguments, **options):
            raise FileNotFoundError("curl")

        with self.assertRaises(FileNotFoundError):
            self.open(absent)
        self.assertEqual(len(descriptors()), self.opened)


# ===================================
# ======= The configuration =========
# ===================================


class Configuration(CurlCase):
    def configuration(self, *arguments, **changes):
        curl = ScriptedCurl()
        self.open(curl, *arguments, **changes).close()
        curl.thread.join(10)
        return curl.configuration

    def test_url_and_headers_are_quoted_lines(self):
        self.assertEqual(
            self.configuration(
                PRIVATE_URL + '?q="\\é~ ', headers=((TOKEN, 'a "b" \\c'), ("Range", "bytes=3-"))
            ),
            (
                'url = "http://files.invalid/a?q=\\"\\\\é~ "\n'
                'header = "' + TOKEN + ': a \\"b\\" \\\\c"\n'
                'header = "Range: bytes=3-"\n'
            ).encode(),
        )

    def test_control_characters_and_invalid_names_start_no_child(self):
        for case in (
            {"url": "http://files.invalid/\x7f"},
            {"headers": (("Name", "a\nb"),)},
            {"headers": (("Name", "a\x1fb"),)},
            {"headers": (("Name", "a\x7fb"),)},
            {"headers": (("", "value"),)},
            {"headers": (("Na me", "value"),)},
            {"headers": (("Name:", "value"),)},
            {"headers": (("é", "value"),)},
        ):
            with self.subTest(case=case):
                curl = ScriptedCurl()
                self.refuse_curl(curl, "protocol", **case)
                self.assertFalse(curl.launched)

    def test_configuration_may_hold_65536_bytes_and_no_more(self):
        frame = len('url = ""\n') + len(PRIVATE_URL)
        largest = PRIVATE_URL + "x" * (65536 - frame)
        self.assertEqual(self.configuration(largest), b'url = "' + largest.encode() + b'"\n')
        self.refuse_curl(ScriptedCurl(), "protocol", largest + "x")

    def test_blocked_pipe_is_awaited_and_written_in_bounded_pieces(self):
        actual, pieces = os.write, []

        def write(descriptor, data):
            self.assertFalse(os.get_blocking(descriptor))
            pieces.append(len(data))
            if len(pieces) == 2:
                raise BlockingIOError
            return actual(descriptor, data)

        url = PRIVATE_URL + "y" * 5000
        with patch.object(os, "write", write):
            sent = self.configuration(url)
        self.assertEqual(sent, b'url = "' + url.encode() + b'"\n')
        self.assertEqual(pieces, [4096, len(sent) - 4096, len(sent) - 4096])
        self.assertEqual([len(writable) for _, writable, _ in self.waits[:3]], [1, 1, 1])
        self.assertEqual([readable for readable, _, _ in self.waits[:3]], [[], [], []])
        self.assertEqual([writable for _, writable, _ in self.waits[3:]], [[]])


# =================================
# ======= Route selection =========
# =================================


class Route(CurlCase):
    OPTIONS = {
        "headers": (("Range", "bytes=1-"),),
        "timeout": 11,
        "idle_timeout": 12,
    }

    def request(self, url, direct, environment=None):
        with patch.dict(os.environ, environment or {}):
            return self.runtime.runtime_request(
                url,
                **self.OPTIONS,
                direct=direct,
                connect_timeout=13,
                minimum_bytes_per_second=14,
            )

    def test_environment_relay_uses_curl_with_every_limit(self):
        calls = []

        def response(*arguments, **options):
            calls.append((arguments, options))
            return "relayed"

        self.runtime.CurlResponse = response
        url = "https://files.invalid/a"
        answer = self.request(url, True, {"https_proxy": "http://relay.invalid:8080"})
        self.assertEqual(answer, "relayed")
        limits = {"connect_timeout": 13, "minimum_bytes_per_second": 14}
        route = {"direct": False, "proxy": "http://relay.invalid:8080"}
        self.assertEqual(calls, [((url,), self.OPTIONS | route | limits)])
        self.assertEqual(self.sandbox.transport.requests, [])

    def test_other_routes_use_the_native_session(self):
        for url, given, direct in (
            ("https://files.invalid/a", True, False),
            ("http://127.0.0.1:81/a", False, True),
        ):
            with self.subTest(url=url):
                self.sandbox.transport.requests.clear()
                answer = self.request(url, given)
                self.assertEqual(answer.read(), self.sandbox.archive)
                self.assertEqual(
                    self.sandbox.transport.requests, [(url, self.OPTIONS | {"direct": direct})]
                )


if __name__ == "__main__":
    unittest.main()
