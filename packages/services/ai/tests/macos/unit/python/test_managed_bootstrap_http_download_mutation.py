"""Behaviour of the bootstrap download: admission, redirects, resumption, publication.

Every bound of the transfer is pinned on what a caller observes: the bytes
published, the requests sent, the lines printed and the reason raised.
"""

import hashlib
import io
import os
from pathlib import Path
import stat
import unittest
from unittest import mock

import managed_bootstrap_tree as fixture
from managed_bootstrap_tree import Requests, Response, broken

URL = "https://origin.example/a/file"
PAYLOAD = b"0123456789"
DIGEST = hashlib.sha256(PAYLOAD).hexdigest()
IDENTITY = ("Accept-Encoding", "identity")


class BootstrapCase(unittest.TestCase):
    def setUp(self):
        fixture.isolate(self)
        self.module = self.tree.load()
        self.clock = fixture.use_clock(self, self.module)
        self.output = self.tree.root / "asset"

    def failure(self, reason):
        return self.module.BootstrapFailure(reason)

    def refuses(self, reason, call, *args, **kwargs):
        with self.assertRaises(self.module.BootstrapFailure) as caught:
            call(*args, **kwargs)
        self.assertEqual(caught.exception.reason, reason)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


# =========================
# ===== URL admission =====
# =========================


class UrlAdmission(BootstrapCase):
    def test_the_limit_counts_encoded_bytes_and_includes_its_bound(self):
        value = "https://h.example/é"
        size = len(value) + 1
        self.assertEqual(self.module._url(value, size).path, "/é")
        self.refuses("protocol", self.module._url, value, size - 1)

    def test_only_text_is_a_url(self):
        for value in (None, b"https://h.example/", 5):
            with self.subTest(value=value):
                self.refuses("protocol", self.module._url, value, 100)

    def test_control_characters_and_spaces_are_refused_and_their_neighbours_kept(self):
        for character in ("\x00", "\n", " ", "\x7f"):
            with self.subTest(character=character):
                self.refuses("protocol", self.module._url, "https://h.example/a" + character, 100)
        for character in ("!", "~", "\x80"):
            with self.subTest(character=character):
                parsed = self.module._url("https://h.example/a" + character, 100)
                self.assertEqual(parsed.path, "/a" + character)

    def test_a_refused_shape_never_chains_the_private_url(self):
        for value in ("https://[::1/private", "https://h.example:port/private"):
            with self.subTest(value=value):
                failure = self.refuses("protocol", self.module._url, value, 100)
                self.assertIsNone(failure.__cause__)
                self.assertTrue(failure.__suppress_context__)

    def test_scheme_host_credentials_and_fragment(self):
        for value in (
            "ftp://h.example/",
            "h.example/",
            "https:///path",
            "https://user@h.example/",
            "https://@h.example/",
            "https://user:word@h.example/",
            "https://h.example/#part",
        ):
            with self.subTest(value=value):
                self.refuses("protocol", self.module._url, value, 100)
        for value in ("http://h.example/", "https://h.example/?q=a@b"):
            with self.subTest(value=value):
                self.assertEqual(self.module._url(value, 100).hostname, "h.example")

    def test_port_bounds(self):
        for port in (1, 65535):
            with self.subTest(port=port):
                self.assertEqual(self.module._url(f"http://h.example:{port}/", 100).port, port)
        for port in (0, 65536):
            with self.subTest(port=port):
                self.refuses("protocol", self.module._url, f"http://h.example:{port}/", 100)


# =========================
# ===== Shared owners =====
# =========================


class SharedOwners(BootstrapCase):
    def test_the_declared_forge_host_is_read(self):
        self.assertEqual(self.module._github_host(), "forge.example")

    def test_a_missing_identifier_owner_is_unavailable_without_its_path(self):
        (self.tree.shared / "core/text/data/identifiers.py").unlink()
        failure = self.refuses("unavailable", self.module._github_host)
        self.assertIsNone(failure.__cause__)
        self.assertTrue(failure.__suppress_context__)

    def test_an_owner_python_cannot_load_is_unavailable(self):
        unloadable = mock.Mock(loader=None)
        for answer in (None, unloadable):
            for call in (
                self.module._github_host,
                lambda: self.module._direct_route(URL),
                lambda: self.module._native_request(URL),
            ):
                with self.subTest(answer=answer, call=call):
                    with mock.patch.object(
                        self.module.importlib.util, "spec_from_file_location", return_value=answer
                    ):
                        self.refuses("unavailable", call)

    def test_direct_route_hides_only_the_excluded_names_from_the_policy(self):
        os.environ["FIXTURE_EXCLUDED"] = "exported-by-the-shell"
        self.assertIs(self.module._direct_route("https://direct.example/"), True)
        self.assertIs(self.module._direct_route("https://routed.example/"), False)
        self.assertEqual(os.environ["FIXTURE_EXCLUDED"], "exported-by-the-shell")

    def test_retry_policy_schema(self):
        self.assertEqual(self.module._retry_policy(), fixture.RETRY_POLICY)
        without = {k: v for k, v in fixture.RETRY_POLICY.items() if k != "schema_version"}
        for policy in (fixture.RETRY_POLICY | {"schema_version": 2}, without):
            with self.subTest(policy=policy):
                self.tree.write("core/network/data/download_retry.json", policy)
                self.refuses("unavailable", self.module._retry_policy)

    def test_remaining_time_is_positive_or_a_deadline(self):
        self.assertEqual(self.module._remaining(100.5), 0.5)
        self.refuses("deadline", self.module._remaining, 100.0)
        self.refuses("deadline", self.module._remaining, 99.0)


class NativeRequest(BootstrapCase):
    def test_the_engine_is_loaded_once_and_receives_the_exact_call(self):
        engine_answers = [object(), object()]
        with self.assertRaises(IndexError) as caught:
            self.module._native_request(URL, method="HEAD")
        self.assertEqual(caught.exception.bootstrap_stage, "native_request")
        engine = fixture.sys.modules[fixture.NATIVE_NAME]
        engine.ANSWERS.extend(engine_answers)
        self.assertIs(self.module._native_request(URL, method="GET"), engine_answers[0])
        self.assertIs(self.module._native_request(URL, timeout=3), engine_answers[1])
        self.assertIs(fixture.sys.modules[fixture.NATIVE_NAME], engine)
        self.assertEqual(
            engine.CALLS,
            [((URL,), {"method": "HEAD"}), ((URL,), {"method": "GET"}), ((URL,), {"timeout": 3})],
        )

    def test_a_failure_while_loading_names_the_import_stage(self):
        self.module.NATIVE_ENGINE.write_text("raise ImportError('no engine')", encoding="utf-8")
        with self.assertRaises(ImportError) as caught:
            self.module._native_request(URL)
        self.assertEqual(caught.exception.bootstrap_stage, "native_import")


# ========================
# ===== Retry policy =====
# ========================


class RetryDecisions(BootstrapCase):
    def retry(self, total=100, **overrides):
        return self.module.DownloadRetry(fixture.RETRY_POLICY | overrides, total)

    def test_a_download_never_answered_is_not_tried_again(self):
        self.assertIsNone(self.retry().next(0, False))

    def test_one_answer_is_remembered_for_the_following_failures(self):
        retry = self.retry()
        self.assertEqual(retry.next(10, True), (2000, 10))
        self.assertEqual(retry.next(10, False), (4000, 10))

    def test_delay_doubles_to_its_ceiling_and_progress_resets_it(self):
        retry = self.retry(max_failures_without_progress=9, max_attempts=9)
        self.assertEqual(
            [retry.next(received, True)[0] for received in (5, 5, 5, 6, 5)],
            [2000, 4000, 6000, 2000, 4000],
        )
        self.assertEqual(retry.best, 6)
        self.assertEqual(retry.attempts, 5)

    def test_failures_without_progress_stop_at_the_bound(self):
        retry = self.retry()
        self.assertIsNotNone(retry.next(5, True))
        self.assertIsNotNone(retry.next(5, True))
        self.assertIsNone(retry.next(5, True))

    def test_a_start_without_bytes_counts_as_no_progress(self):
        retry = self.retry()
        self.assertEqual(retry.next(0, True), (2000, 0))
        self.assertEqual(retry.next(0, True), (4000, 0))
        self.assertIsNone(retry.next(0, True))

    def test_attempts_stop_at_the_bound_even_with_progress(self):
        retry = self.retry()
        for received in (1, 2, 3, 4):
            self.assertEqual(retry.next(received, True), (2000, received))
        self.assertIsNone(retry.next(5, True))

    def test_only_a_listed_status_is_tried_again(self):
        self.assertEqual(self.retry().next(0, False, 503), (2000, 0))
        self.assertIsNone(self.retry().next(0, True, 404))

    def test_a_refused_reason_is_final(self):
        self.assertIsNone(self.retry().next(5, True, reason="certificate"))
        self.assertEqual(self.retry().next(5, True, reason="connect"), (2000, 5))

    def test_a_server_that_ignored_ranges_once_restarts_for_good(self):
        retry = self.retry()
        self.assertEqual(retry.next(10, True, ranges=False), (2000, 0))
        self.assertEqual(retry.next(20, True, ranges=True), (2000, 0))

    def test_only_an_incomplete_file_is_resumed(self):
        self.assertEqual(self.retry(10).next(9, True), (2000, 9))
        self.assertEqual(self.retry(10).next(10, True), (2000, 0))
        self.assertEqual(self.retry(None).next(10, True), (2000, 10))


# =====================
# ===== Downloads =====
# =====================


class DownloadCase(BootstrapCase):
    def receive(self, *answers, **overrides):
        self.requests = Requests(*answers)
        parameters = dict(
            url=URL,
            output=self.output,
            digest=DIGEST,
            size=len(PAYLOAD),
            deadline=200.0,
            idle_timeout=7,
            request=self.requests,
            wait=self.clock.wait,
        )
        return self.module.download(**parameters | overrides)

    def refused(self, reason, *answers, **overrides):
        failure = self.refuses(reason, self.receive, *answers, **overrides)
        self.assertFalse(self.output.exists())
        return failure

    def ranges(self):
        """The Range header of each request, or None."""
        return [dict(options["headers"]).get("Range") for options in self.requests.options]


class Admission(DownloadCase):
    def test_the_request_and_the_published_file(self):
        self.clock.now = 150.0
        response = Response(200, [PAYLOAD[:4], PAYLOAD[4:]])
        os.environ["FIXTURE_KEPT"] = "no"
        previous = os.umask(0)
        try:
            result = self.receive(response, output=str(self.output))
        finally:
            os.umask(previous)
        self.assertEqual(result, self.output)
        self.assertIsInstance(result, Path)
        self.assertEqual(self.output.read_bytes(), PAYLOAD)
        self.assertEqual(stat.S_IMODE(self.output.stat().st_mode), 0o600)
        self.assertEqual(self.requests.urls, [URL])
        self.assertEqual(
            self.requests.options,
            [{"headers": (IDENTITY,), "timeout": 50.0, "idle_timeout": 7, "direct": False}],
        )
        self.assertEqual(response.closed, 1)
        self.assertEqual(self.stderr.getvalue(), "")

    def test_the_default_request_is_the_native_engine(self):
        with self.assertRaises(IndexError):
            self.module.download(URL, self.output, DIGEST, None, 200.0, 7)
        engine = fixture.sys.modules[fixture.NATIVE_NAME]
        engine.ANSWERS.append(Response(200, [PAYLOAD]))
        self.module.download(URL, self.output, DIGEST, None, 200.0, 7)
        self.assertEqual(self.output.read_bytes(), PAYLOAD)
        self.assertEqual([call[0] for call in engine.CALLS], [(URL,), (URL,)])

    def test_the_default_wait_is_a_real_sleep(self):
        self.tree.write(
            "core/network/data/download_retry.json", fixture.RETRY_POLICY | {"first_delay_ms": 0}
        )
        requests = Requests(
            Response(200, [PAYLOAD[:3], broken(self.failure("connect"))]),
            Response(200, [PAYLOAD]),
        )
        self.module.download(URL, self.output, DIGEST, 10, 200.0, 7, requests)
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_a_digest_is_sixty_four_lowercase_hexadecimal_characters(self):
        for digest in (None, DIGEST[:-1], DIGEST + "0", DIGEST.upper(), DIGEST + "\n", "g" * 64):
            with self.subTest(digest=digest):
                self.refused("integrity", digest=digest)
                self.assertEqual(self.requests.urls, [])

    def test_a_size_is_a_positive_integer_or_unknown(self):
        for size in (0, -1, True, 10.0, "10"):
            with self.subTest(size=size):
                self.refused("integrity", size=size)
                self.assertEqual(self.requests.urls, [])
        self.receive(Response(200, [b"x"]), digest=hashlib.sha256(b"x").hexdigest(), size=1)
        self.assertEqual(self.output.read_bytes(), b"x")

    def test_a_relative_output_is_refused(self):
        self.refuses("file_create", self.receive, output="asset")
        self.assertEqual(self.requests.urls, [])

    def test_a_file_already_there_is_neither_replaced_nor_removed(self):
        self.output.write_bytes(b"owner")
        with self.assertRaises(FileExistsError):
            self.receive(Response(200, [PAYLOAD]))
        self.assertEqual(self.output.read_bytes(), b"owner")

    def test_a_file_removed_by_someone_else_keeps_the_real_failure(self):
        def vanish():
            self.output.unlink()
            raise self.failure("certificate")

        self.refused("certificate", Response(200, [vanish]))


class Integrity(DownloadCase):
    def test_more_bytes_than_declared_stop_the_transfer(self):
        response = Response(200, [PAYLOAD, b"x", b"never read"])
        self.refused("integrity", response)
        self.assertEqual(response.chunks, [b"never read"])

    def test_fewer_bytes_than_declared_are_refused_even_with_the_right_digest(self):
        self.refused("integrity", Response(200, [PAYLOAD]), size=11)

    def test_other_bytes_are_refused(self):
        self.refused("integrity", Response(200, [b"9876543210"]))
        self.refused("integrity", Response(200, [b"other"]), size=None)

    def test_an_unknown_size_accepts_any_length(self):
        self.receive(Response(200, [PAYLOAD]), size=None)
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_the_file_is_on_disk_before_it_is_published(self):
        synced = []

        def fsync(descriptor):
            synced.append(os.pread(descriptor, 100, 0))

        with mock.patch.object(self.module.os, "fsync", fsync):
            self.receive(Response(200, [PAYLOAD]))
        self.assertEqual(synced, [PAYLOAD])

    def test_a_deadline_spent_on_the_disk_publishes_nothing(self):
        def late(_descriptor):
            self.clock.now = 200.0

        with mock.patch.object(self.module.os, "fsync", late):
            self.refused("deadline", Response(200, [PAYLOAD]))

    def test_a_deadline_spent_closing_the_file_publishes_nothing(self):
        real = os.fdopen
        clock = self.clock

        class LateClose:
            def __init__(self, *arguments):
                self.stream = real(*arguments)

            def __enter__(self):
                return self.stream

            def __exit__(self, *_):
                self.stream.close()
                clock.now = 200.0

        with mock.patch.object(self.module.os, "fdopen", LateClose):
            self.refused("deadline", Response(200, [PAYLOAD]))

    def test_the_digest_reads_the_whole_file_under_the_deadline(self):
        content = bytes(range(256)) * 8200
        stream = io.BytesIO(content)
        stream.seek(0, io.SEEK_END)
        self.assertEqual(
            self.module._file_digest(stream, 200.0), hashlib.sha256(content).hexdigest()
        )
        self.refuses("deadline", self.module._file_digest, stream, 100.0)

    def test_a_deadline_reached_between_two_chunks_stops_the_reading(self):
        def late():
            self.clock.now = 200.0
            return b"0123"

        response = Response(200, [late, b"never read"])
        self.refused("deadline", response)
        self.assertEqual(response.chunks, [b"never read"])


# =====================
# ===== Redirects =====
# =====================


class Redirects(DownloadCase):
    def moved(self, target, status=302, name="Location"):
        return Response(status, headers=[("X-Other", "ignored"), (name, target)])

    def test_each_hop_is_a_new_request_under_the_same_deadline(self):
        first = self.moved("../b", name="LOCATION")

        class Late(Response):
            def __exit__(inner, *arguments):
                self.clock.now = 130.0
                super().__exit__(*arguments)

        second = Late(300, headers=[("location", "https://direct.example/c")])
        self.receive(first, second, Response(200, [PAYLOAD]))
        self.assertEqual(
            self.requests.urls,
            [URL, "https://origin.example/b", "https://direct.example/c"],
        )
        self.assertEqual([o["timeout"] for o in self.requests.options], [100.0, 100.0, 70.0])
        self.assertEqual([o["direct"] for o in self.requests.options], [False, False, True])
        self.assertEqual((first.closed, second.closed), (1, 1))
        self.assertEqual((first.reads, second.reads), ([], []))

    def test_hops_stop_after_the_bound(self):
        hops = [self.moved(f"/{index}") for index in range(4)]
        self.refused("redirect", *hops)
        self.assertEqual(len(self.requests.urls), 3)

    def test_the_status_bounds_are_the_policy_ones(self):
        for status in (300, 399):
            with self.subTest(status=status):
                self.receive(self.moved("/b", status), Response(200, [PAYLOAD]))
                self.output.unlink()
        for status in (299, 400):
            with self.subTest(status=status):
                self.refused("http", self.moved("/b", status))

    def test_a_loop_is_refused_before_it_is_requested_again(self):
        self.refused("redirect", self.moved("/b"), self.moved(URL))
        self.assertEqual(self.requests.urls, [URL, "https://origin.example/b"])

    def test_one_non_empty_location_is_required(self):
        for headers in (
            [],
            [("Location", "")],
            [("Location", "/b"), ("location", "/c")],
        ):
            with self.subTest(headers=headers):
                self.refused("redirect", Response(302, headers=headers))
                self.assertEqual(len(self.requests.urls), 1)

    def test_https_never_falls_back_to_http(self):
        self.refused("redirect", self.moved("http://origin.example/b"))
        self.assertEqual(len(self.requests.urls), 1)
        self.receive(
            self.moved("http://origin.example/b"),
            self.moved("https://origin.example/c"),
            Response(200, [PAYLOAD]),
            url="http://origin.example/a",
        )
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_urls_are_admitted_before_and_after_a_redirect(self):
        long = "https://origin.example/" + "a" * 64
        self.refused("protocol", url=long)
        self.assertEqual(self.requests.urls, [])
        # On the last hop, only the admission of the target can name the reason.
        self.refused("protocol", self.moved("/1"), self.moved("/2"), self.moved(long))


# ======================
# ===== Resumption =====
# ======================


class Resumption(DownloadCase):
    def cut(self, received=PAYLOAD[:4], reason="connect", **options):
        return Response(chunks=[received, broken(self.failure(reason))], **options)

    def part(self, start, body, total="10", name="Content-Range"):
        return Response(206, [body], [(name, f"bytes {start}-9/{total}")])

    def test_a_broken_stream_is_taken_up_where_it_stopped(self):
        self.receive(self.cut(), self.part(4, PAYLOAD[4:]))
        self.assertEqual(self.output.read_bytes(), PAYLOAD)
        self.assertEqual(self.ranges(), [None, "bytes=4-"])
        self.assertEqual(self.requests.options[1]["headers"], (IDENTITY, ("Range", "bytes=4-")))
        self.assertEqual(self.clock.waits, [2.0])
        self.assertEqual(self.requests.options[1]["timeout"], 98.0)
        line = (
            "WARNING: The download was interrupted after 4 bytes (connect): "
            "attempt 2 in 2 s, from byte 4.\n"
        )
        self.assertEqual(self.stderr.getvalue(), line)
        self.assertEqual(self.stderr.flushed, line)

    def test_resumption_starts_again_from_the_first_url(self):
        moved = Response(302, headers=[("Location", "/b")])
        again = Response(302, headers=[("Location", "/b")])
        self.receive(moved, self.cut(), again, self.part(4, PAYLOAD[4:]))
        self.assertEqual(self.requests.urls, [URL, "https://origin.example/b"] * 2)
        self.assertEqual(self.ranges(), [None, None, "bytes=4-", "bytes=4-"])

    def test_every_connection_reason_is_an_interruption(self):
        for reason in ("connect", "offline", "protocol", "deadline", "unavailable"):
            with self.subTest(reason=reason):
                self.receive(self.cut(reason=reason), self.part(4, PAYLOAD[4:]))
                self.assertEqual(self.output.read_bytes(), PAYLOAD)
                self.output.unlink()

    def test_any_other_failure_is_final(self):
        for failure in (self.failure("proxy"), self.failure("http"), OSError("disk full")):
            with self.subTest(failure=failure):
                with self.assertRaises(type(failure)) as caught:
                    self.receive(Response(200, [PAYLOAD[:4], broken(failure)]))
                self.assertIs(caught.exception, failure)
                self.assertEqual(self.clock.waits, [])
                self.assertFalse(self.output.exists())

    def test_a_dropped_range_does_not_make_another_failure_an_interruption(self):
        self.refused("proxy", self.cut(), self.cut(reason="proxy"))
        self.assertEqual(self.clock.waits, [2.0])

    def test_the_announced_wait_is_in_whole_seconds(self):
        policy = fixture.RETRY_POLICY | {"first_delay_ms": 2997}
        self.tree.write("core/network/data/download_retry.json", policy)
        self.receive(self.cut(), self.part(4, PAYLOAD[4:]))
        self.assertEqual(self.clock.waits, [2.997])
        self.assertIn("attempt 2 in 2 s, from byte 4.", self.stderr.getvalue())

    def test_a_connection_never_answered_is_final(self):
        self.refused("connect", self.failure("connect"))
        self.assertEqual(self.clock.waits, [])

    def test_a_listed_status_keeps_the_bytes_already_held(self):
        self.receive(self.cut(), Response(503), self.part(4, PAYLOAD[4:]))
        self.assertEqual(self.ranges(), [None, "bytes=4-", "bytes=4-"])
        self.assertEqual(self.clock.waits, [2.0, 4.0])
        self.assertEqual(self.output.read_bytes(), PAYLOAD)
        self.assertIn("after 4 bytes (http): attempt 3 in 4 s, from byte 4.", self.stderr.flushed)

    def test_a_listed_status_is_tried_again_before_any_byte(self):
        self.receive(Response(429), Response(200, [PAYLOAD]))
        self.assertEqual(self.ranges(), [None, None])
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_an_unlisted_status_is_final(self):
        # A part nobody asked for is such a status too.
        for answer in (Response(404), Response(201, [PAYLOAD]), self.part(0, PAYLOAD)):
            with self.subTest(status=answer.status):
                self.refused("http", answer)
                self.assertEqual(self.clock.waits, [])

    def test_the_whole_file_again_replaces_what_was_held(self):
        self.receive(self.cut(b"wrong!"), Response(200, [PAYLOAD]))
        self.assertEqual(self.ranges(), [None, "bytes=6-"])
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_a_shorter_whole_file_leaves_no_older_byte(self):
        body = b"abc"
        self.receive(
            self.cut(b"longer"),
            Response(200, [body]),
            digest=hashlib.sha256(body).hexdigest(),
            size=None,
        )
        self.assertEqual(self.output.read_bytes(), body)

    def test_a_dropped_range_header_is_not_sent_again(self):
        self.receive(self.cut(), self.cut(PAYLOAD[:6]), Response(200, [PAYLOAD]))
        self.assertEqual(self.ranges(), [None, "bytes=4-", None])

    def test_an_unusable_range_restarts_the_file(self):
        def headers(*values):
            return [("Content-Range", value) for value in values]

        for answer in (
            Response(416),
            Response(206, [PAYLOAD[4:]]),
            Response(206, [PAYLOAD[4:]], headers("bytes 5-9/10")),
            Response(206, [PAYLOAD[4:]], headers("bytes 4-9/11")),
            Response(206, [PAYLOAD[4:]], headers("bytes 4-9/*")),
            Response(206, [PAYLOAD[4:]], headers("bytes 4-9/10", "bytes 4-9/10")),
        ):
            with self.subTest(status=answer.status, headers=answer.headers):
                self.receive(self.cut(), answer, Response(200, [PAYLOAD]))
                self.assertEqual(self.ranges(), [None, "bytes=4-", None])
                self.assertEqual(self.output.read_bytes(), PAYLOAD)
                self.output.unlink()

    def test_an_unusable_range_is_an_answer(self):
        # Neither 416 nor a wrong part follows an answered attempt here.
        for answer in (Response(416), Response(206, headers=[("Content-Range", "bytes 1-2/3")])):
            transfer = self.module._Transfer(4)
            with self.subTest(status=answer.status):
                self.refuses("http", self.module._place, answer, io.BytesIO(), 10, transfer)
                self.assertEqual((transfer.answered, transfer.ranges), (True, False))
                self.assertEqual(transfer.status, 0)

    def test_an_unknown_total_accepts_the_one_the_server_names(self):
        self.receive(self.cut(), self.part(4, PAYLOAD[4:], "987", "content-RANGE"), size=None)
        self.assertEqual(self.ranges(), [None, "bytes=4-"])
        self.assertEqual(self.output.read_bytes(), PAYLOAD)

    def test_a_wait_that_reaches_the_deadline_is_not_started(self):
        self.refused("connect", self.cut(), deadline=102.0)
        self.assertEqual(self.clock.waits, [])
        self.assertEqual(self.stderr.getvalue(), "")
        self.receive(self.cut(), self.part(4, PAYLOAD[4:]), deadline=102.001)
        self.assertEqual(self.clock.waits, [2.0])

    def test_the_last_failure_is_raised_when_the_policy_gives_up(self):
        last = self.failure("offline")
        with self.assertRaises(self.module.BootstrapFailure) as caught:
            self.receive(self.cut(), self.failure("connect"), last)
        self.assertIs(caught.exception, last)
        self.assertEqual(self.clock.waits, [2.0, 4.0])
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
