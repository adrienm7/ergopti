# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_curl_answer_mutation.py
"""The answer of the relay request: its headers, its refusals and its body."""

import subprocess
import unittest

from managed_ollama_runtime_curl_host import CurlCase, ScriptedCurl, descriptors


# ==================================
# ======= Response headers =========
# ==================================


class Headers(CurlCase):
    def test_final_status_and_headers(self):
        block = (
            b"HTTP/1.1 206 Partial Content\r\n!~: edge\r\nX-Two:  a:b \r\n"
            b"X-Two: \xe9\r\nEmpty:\r\n\r\n"
        )
        with self.open(ScriptedCurl(block)) as response:
            self.assertEqual(response.status, 206)
            self.assertEqual(
                response.headers,
                [("!~", "edge"), ("X-Two", "a:b"), ("X-Two", "é"), ("Empty", "")],
            )

    def test_status_line_without_a_phrase_and_both_final_bounds(self):
        for status in (200, 599):
            with self.open(ScriptedCurl(b"HTTP/2 %d\r\n\r\n" % status)) as response:
                self.assertEqual((response.status, response.headers), (status, []))

    def test_interim_answers_are_skipped(self):
        interim = b"HTTP/1.1 100 Continue\r\nA: b\r\n\r\nHTTP/1.1 199 Wait\r\n\r\n"
        with self.open(ScriptedCurl(interim + b"HTTP/1.1 204 None\r\nC: d\r\n\r\n")) as response:
            self.assertEqual((response.status, response.headers), (204, [("C", "d")]))

    def test_malformed_answers_are_refused_and_the_child_stopped(self):
        for block in (
            b"HTTP/1.1",
            b"HTTX/1.1 200 OK",
            b"HTTP/1.1 0200 OK",
            b"HTTP/1.1  200 OK",
            b"HTTP/1.1 20 OK",
            b"HTTP/1.1 2x0 OK",
            b"HTTP/1.1 099 Low",
            b"HTTP/1.1 600 High",
            b"HTTP/1.1 200 OK\r\nno-separator",
            b"HTTP/1.1 200 OK\r\n: no name",
            b"HTTP/1.1 200 OK\r\nna me: value",
            b"HTTP/1.1 200 OK\r\nna\x7fme: value",
            b"HTTP/1.1 200 OK\r\nna\xe9me: value",
        ):
            with self.subTest(block=block):
                curl = ScriptedCurl(block + b"\r\n\r\n", hold=True)
                self.refuse_curl(curl, "protocol")
                self.assertTrue(curl.killed)

    def test_headers_may_hold_65536_bytes_and_no_more(self):
        def block(size):
            start = b"HTTP/1.1 200 OK\r\nFill: "
            return start + b"x" * (size - len(start) - 4) + b"\r\n\r\n"

        with self.open(ScriptedCurl(block(65536))) as response:
            self.assertEqual(len(response.headers[0][1]), 65536 - 23 - 4)
        self.refuse_curl(ScriptedCurl(block(65537), hold=True), "protocol")


# ====================================
# ======= curl's own refusal =========
# ====================================


class Refusal(CurlCase):
    def test_exit_status_of_a_child_without_an_answer(self):
        for code, fact in ((1, 1), (7, 7), (255, 255), (0, None), (256, None), (-15, None)):
            for headers in (b"", b"HTTP/1.1 100 Continue\r\n\r\n", b"HTTP/1.1 200 OK\r\n"):
                with self.subTest(code=code, headers=headers):
                    curl = ScriptedCurl(headers, code=code)
                    failure = self.refuse_curl(curl, "connect")
                    self.assertEqual(getattr(failure, "curl_exit", None), fact)
                    self.assertEqual(curl.timeouts[0], 30.0)
                    self.assertFalse(curl.killed)

    def test_child_that_does_not_end_has_no_exit_status(self):
        curl = ScriptedCurl(b"", code=7)
        curl.wait_failure = subprocess.TimeoutExpired("curl", 1)
        failure = self.refuse_curl(curl, "connect")
        self.assertFalse(hasattr(failure, "curl_exit"))
        self.assertTrue(curl.killed)

    def test_deadline_reached_at_the_end_keeps_the_connect_reason(self):
        def expire(ready):
            if ready[0]:
                self.sandbox.clock[0] = 130.0
            return ready

        self.after_select = expire
        failure = self.refuse_curl(ScriptedCurl(b"", code=7), "connect")
        self.assertFalse(hasattr(failure, "curl_exit"))

    def test_silent_child_is_stopped_after_the_idle_time(self):
        curl = ScriptedCurl(b"HTTP/1.1 200", hold=True)
        self.refuse_curl(curl, "deadline", idle_timeout=0.05)
        self.assertTrue(curl.killed)
        self.assertEqual({budget for _, _, budget in self.waits}, {0.05})

    def test_each_wait_is_bounded_by_what_remains(self):
        curl = ScriptedCurl()
        self.open(curl, timeout=3.0, idle_timeout=8.0).close()
        self.assertEqual({budget for _, _, budget in self.waits}, {3.0})

    def test_interruption_stops_the_child(self):
        def interrupt(ready):
            if ready[0]:
                raise KeyboardInterrupt
            return ready

        self.after_select = interrupt
        curl = ScriptedCurl(hold=True)
        with self.assertRaises(KeyboardInterrupt):
            self.open(curl)
        self.assertTrue(curl.killed)
        self.assert_retired(curl)


# ==========================
# ======= The body =========
# ==========================


class Body(CurlCase):
    def test_ended_headers_never_block_on_a_silent_body(self):
        curl = ScriptedCurl(hold=True, ended="headers")
        response = self.open(curl, idle_timeout=0.05)
        with self.assertRaises(self.failure) as caught:
            response.read()
        self.assertEqual(caught.exception.reason, "deadline")
        self.assertTrue(curl.killed)
        self.assert_retired(curl)

    def test_body_is_streamed_whole_then_the_child_reaped(self):
        body = bytes(range(256)) * 400
        curl = ScriptedCurl(body=body)
        response = self.open(curl)
        chunks = self.drain(response)
        self.assertEqual(b"".join(chunks), body)
        self.assertEqual(len(chunks[0]), 65535)
        self.assertEqual(curl.timeouts[0], 30.0)
        self.assertFalse(curl.killed)
        self.assert_retired(curl)
        self.assertEqual(response.read(), b"")
        self.assertEqual(response.read(0), b"")

    def test_end_of_the_body_is_an_empty_piece(self):
        with self.open(ScriptedCurl(body=b"one")) as response:
            self.assertEqual([response.read(), response.read()], [b"one", b""])

    def test_maximum_bounds_each_piece(self):
        response = self.open(ScriptedCurl(body=b"abcde"))
        self.assertEqual(self.drain(response, 1), [b"a", b"b", b"c", b"d", b"e"])
        response = self.open(ScriptedCurl(body=b"abcde"))
        self.assertEqual(self.drain(response, 65535), [b"abcde"])

    def test_invalid_maximum_is_refused_and_keeps_the_answer(self):
        with self.open(ScriptedCurl(body=b"kept")) as response:
            for maximum in (0, -1, 65536, True, 2.0, "2"):
                with self.subTest(maximum=maximum):
                    with self.assertRaises(self.failure) as caught:
                        response.read(maximum)
                    self.assertEqual(caught.exception.reason, "protocol")
            self.assertEqual(response.read(), b"kept")

    def test_late_failure_of_the_child_is_a_refusal(self):
        curl = ScriptedCurl(body=b"part", code=18)
        response = self.open(curl)
        self.assertEqual(response.read(), b"part")
        with self.assertRaises(self.failure) as caught:
            response.read()
        self.assertEqual((caught.exception.reason, caught.exception.curl_exit), ("connect", 18))
        self.assert_retired(curl)

    def test_trailers_after_the_body_count_against_the_header_limit(self):
        accepted = self.open(ScriptedCurl(body=b"all", trailers=b"T: 1\r\n\r\n"))
        self.assertEqual(self.drain(accepted), [b"all"])
        curl = ScriptedCurl(body=b"all", trailers=b"t" * 65536, hold=True)
        response = self.open(curl)
        with self.assertRaises(self.failure) as caught:
            self.drain(response)
        self.assertEqual(caught.exception.reason, "protocol")
        self.assertTrue(curl.killed)
        self.assert_retired(curl)

    def test_silence_inside_the_body_stops_the_child(self):
        curl = ScriptedCurl(body=b"first", hold=True)
        response = self.open(curl, idle_timeout=0.05)
        self.assertEqual(response.read(), b"first")
        with self.assertRaises(self.failure) as caught:
            response.read()
        self.assertEqual(caught.exception.reason, "deadline")
        self.assertTrue(curl.killed)
        self.assert_retired(curl)

    def test_silence_of_one_stream_is_seen_after_the_other_ended(self):
        for ended in ("headers", "body"):
            with self.subTest(ended=ended):
                curl = ScriptedCurl(body=b"first", hold=True, ended=ended)
                response = self.open(curl, idle_timeout=0.05)
                self.assertEqual(response.read(), b"first")
                with self.assertRaises(self.failure) as caught:
                    response.read()
                self.assertEqual(caught.exception.reason, "deadline")
                self.assert_retired(curl)

    def test_interruption_inside_the_body_stops_the_child(self):
        curl = ScriptedCurl(body=b"first", hold=True)
        response = self.open(curl)

        def interrupt(ready):
            raise KeyboardInterrupt

        self.after_select = interrupt
        with self.assertRaises(KeyboardInterrupt):
            response.read()
        self.assertTrue(curl.killed)
        self.assert_retired(curl)

    def test_leaving_the_context_stops_a_running_child_once(self):
        curl = ScriptedCurl(body=b"unread", hold=True)
        with self.open(curl) as response:
            self.assertEqual(response.status, 200)
            self.assertFalse(curl.killed)
        self.assertTrue(curl.killed)
        self.assert_retired(curl)
        response.close()
        self.assertEqual(len(descriptors()), self.opened)


if __name__ == "__main__":
    unittest.main()
