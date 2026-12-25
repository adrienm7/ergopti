# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_network_check_model_mutation.py

"""Pin the model pull step and the program of the network check."""

import runpy
import sys
import unittest
from unittest import mock

from managed_bootstrap_tree import Response, broken
from network_check_support import (
    BLOB_URL,
    BOOTSTRAP_FILE,
    DIGEST,
    IDENTITY,
    MANIFEST_ACCEPT,
    MANIFEST_PASS,
    RANGE,
    REGISTRY,
    SERVED,
    CheckCase,
    failing,
)


def manifest(text=None):
    body = (text or '{"config": {"digest": "%s"}}' % DIGEST).encode("utf-8")
    return Response(200, [body[:5], body[5:]])


def moved(target, status=307):
    return Response(status, headers=[("Location", target)])


def ranged(*chunks, content_range="bytes 1-2/9"):
    return Response(206, chunks, [("Content-Range", content_range)])


class ModelPull(CheckCase):
    def pull(self, *answers, model="tiny:1b"):
        return self.check("main_blob", *answers, arguments=(model,))

    def range_step(self, *answers):
        """The last line of a pull whose HEAD the registry answered itself."""
        *first, last = self.pull(manifest(), Response(200), *answers)
        self.assertEqual(first, [MANIFEST_PASS, SERVED])
        self.assertTrue(last.startswith("step blob_range "), last)
        return last.removeprefix("step blob_range ")

    def test_a_blob_the_registry_serves_itself(self):
        answers = manifest(), Response(200), ranged(b"a", b"b")
        self.assertEqual(
            self.pull(*answers), [MANIFEST_PASS, SERVED, "step blob_range pass honoured"]
        )
        self.assertEqual(
            self.requests(),
            [
                (
                    "GET",
                    REGISTRY + "/v2/library/tiny/manifests/1b",
                    (("Accept", MANIFEST_ACCEPT), IDENTITY),
                ),
                ("HEAD", BLOB_URL, (IDENTITY,)),
                ("GET", BLOB_URL, (RANGE, IDENTITY)),
            ],
        )
        self.assertEqual([answer.closed for answer in answers], [1, 1, 1])
        # Never more than one byte past the two asked for.
        self.assertEqual(answers[2].reads, [(3,), (2,), (1,)])

    def test_a_blob_on_a_planned_host_is_asked_there(self):
        self.assertEqual(
            self.pull(manifest(), moved("//cdn.example/x"), ranged(b"ab")),
            [MANIFEST_PASS, "step blob_host pass planned", "step blob_range pass honoured"],
        )
        self.assertEqual(self.requests()[2][1], "https://cdn.example/x")

    def test_a_refused_manifest_stops_the_check(self):
        self.assertEqual(
            self.pull(Response(404, [b"{}"])),
            ["step blob_manifest fail http_404", "step blob_host skip no_manifest"],
        )

    def test_an_unreadable_manifest_stops_the_check(self):
        for answer, value in (
            (failing("offline"), "offline"),
            (Response(200, [broken(failing("deadline"))]), "deadline"),
            (Response(200, [b"not json"]), "unreadable"),
        ):
            with self.subTest(value=value):
                self.assertEqual(
                    self.pull(answer),
                    [f"step blob_manifest fail {value}", "step blob_host skip no_manifest"],
                )

    def test_a_manifest_without_a_sha256_digest_stops_the_check(self):
        for text in (
            "{}",
            '{"config": null}',
            '{"config": {}}',
            '{"config": {"digest": 5}}',
            '{"config": {"digest": "sha512:00"}}',
        ):
            with self.subTest(text=text):
                self.assertEqual(
                    self.pull(manifest(text)),
                    ["step blob_manifest fail no_digest", "step blob_host skip no_manifest"],
                )

    def test_a_blob_host_that_does_not_pass_is_not_asked_a_range(self):
        for answer, value in (
            (moved("https://other.example/x"), "unplanned_host"),
            (moved(""), "no_location"),
            (failing("connect"), "connect"),
            (RuntimeError("private text"), "unavailable"),
        ):
            with self.subTest(value=value):
                self.assertEqual(
                    self.pull(manifest(), answer),
                    [MANIFEST_PASS, f"step blob_host fail {value}", "step blob_range skip no_blob"],
                )

    def test_a_failed_range_request_names_its_reason(self):
        self.assertEqual(self.range_step(failing("deadline")), "fail deadline")
        self.assertEqual(self.range_step(RuntimeError("private text")), "fail unavailable")

    def test_two_bytes_exactly_are_received(self):
        for chunks in ((), (b"a",), (b"abc",), (b"ab", b"c")):
            with self.subTest(chunks=chunks):
                self.assertEqual(self.range_step(ranged(*chunks)), "fail wrong_length")
        extra = ranged(b"ab", b"c", b"never read")
        self.assertEqual(self.range_step(extra), "fail wrong_length")
        self.assertEqual(extra.chunks, [b"never read"])

    def test_a_body_is_read_only_for_an_honoured_range(self):
        wrong = ranged(b"ab", content_range="bytes 0-1/9")
        whole = Response(200, [b"ab"], [("Content-Range", "bytes 1-2/9")])
        self.assertEqual(self.range_step(wrong), "fail wrong_range")
        self.assertEqual(self.range_step(whole), "info ignored")
        self.assertEqual((wrong.reads, whole.reads), ([], []))

    def test_each_redirect_of_the_range_is_followed_and_judged(self):
        answers = moved("https://cdn.example/x"), moved("/y"), ranged(b"ab")
        self.assertEqual(self.range_step(*answers), "pass honoured")
        self.assertEqual(
            [request[1] for request in self.requests()[2:]],
            [BLOB_URL, "https://cdn.example/x", "https://cdn.example/y"],
        )
        for target, value in (
            ("https://other.example/x", "unplanned_host"),
            ("http://cdn.example/x", "not_https"),
            ("", "no_location"),
        ):
            with self.subTest(target=target):
                self.assertEqual(self.range_step(moved(target)), "fail " + value)

    def test_redirects_stop_after_ten(self):
        hops = [moved(f"https://cdn.example/{index}") for index in range(11)]
        self.assertEqual(self.range_step(*hops[:10], ranged(b"ab")), "pass honoured")
        self.assertEqual(self.range_step(*hops), "fail too_many_redirects")
        self.assertEqual(len(self.requests()), 13)


class Program(CheckCase):
    def run_program(self, *arguments):
        path = self.tree.engine / "bootstrap/managed_network_check.py"
        with mock.patch.object(sys, "argv", ["check", *arguments]):
            return self.lines(lambda: runpy.run_path(str(path), run_name="__main__"))

    def use_bootstrap(self, text=BOOTSTRAP_FILE):
        (self.tree.engine / "managed_bootstrap_http.py").write_text(text, encoding="utf-8")

    def test_the_arguments_select_the_check(self):
        self.use_bootstrap()
        managed = "step route_lookup pass selected"
        for arguments, first in (
            ((), managed),
            (("--hosts",), "step host_alpha pass http_204"),
            (("--ollama-blob", "tiny"), "step blob_manifest fail http_404"),
            (("--ollama-blob",), managed),
            (("--ollama-blob", "tiny", "more"), managed),
            (("--other", "tiny"), managed),
            (("--hosts", "more"), managed),
        ):
            with self.subTest(arguments=arguments):
                self.assertEqual(self.run_program(*arguments)[0], first)

    def test_an_internal_failure_names_the_check_and_fails(self):
        self.use_bootstrap("raise RuntimeError('private text')")
        for arguments, step in (
            ((), "transfer"),
            (("--hosts",), "hosts"),
            (("--ollama-blob", "tiny"), "blob_host"),
        ):
            with self.subTest(arguments=arguments):
                start = len(self.stdout.getvalue())
                with self.assertRaises(SystemExit) as caught:
                    self.run_program(*arguments)
                self.assertEqual(caught.exception.code, 1)
                self.assertEqual(self.stdout.getvalue()[start:], f"step {step} fail internal\n")


if __name__ == "__main__":
    unittest.main()
