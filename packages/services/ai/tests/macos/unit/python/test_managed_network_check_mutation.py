"""Behaviour of the managed network check: one closed verdict line per step.

The transport is a fake bootstrap module, so every line the field run reads is
pinned together with the requests that led to it, without a connection.
"""

import runpy
import sys
import unittest
from unittest import mock

import managed_bootstrap_tree as fixture
from managed_bootstrap_tree import Requests, Response, broken

SOURCE_URL = "https://files.example/input"
SOURCE = {"url": SOURCE_URL, "sha256": "ab" * 32, "bytes": 12}
REGISTRY = "https://registry.example"
IDENTITY = ("Accept-Encoding", "identity")
RANGE = ("Range", "bytes=1-2")
MANIFEST_ACCEPT = (
    "application/vnd.docker.distribution.manifest.v2+json, "
    "application/vnd.oci.image.manifest.v1+json"
)


class BootstrapFailure(Exception):
    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


def failing(reason, **attributes):
    failure = BootstrapFailure(reason)
    for name, value in attributes.items():
        setattr(failure, name, value)
    return failure


class EngineFailure(Exception):
    """A failure of the native engine: it has a reason but is no BootstrapFailure."""

    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


class FakeBootstrap:
    """The three names of managed_bootstrap_http the check uses."""

    BootstrapFailure = BootstrapFailure

    def __init__(self, *answers, download=None):
        self._native_request = Requests(*answers)
        self.downloads = []
        self.failure = download

    @staticmethod
    def _direct_route(url):
        return "route of " + url

    def download(self, url, output, *arguments):
        self.downloads.append((url, output, *arguments))
        output.write_bytes(b"input")
        if self.failure is not None:
            raise self.failure


class CheckCase(unittest.TestCase):
    def setUp(self):
        fixture.isolate(self)
        self.module = self.tree.load("bootstrap/managed_network_check.py")
        self.tree.write("ai/data/managed_python_release.json", {"source": SOURCE})
        hosts = {"zeta": "z.example", "ollama_registry": "registry.example", "alpha": "a.example"}
        self.tree.write("core/text/data/identifiers.json", {"hosts": hosts})
        origins = [REGISTRY + "/", "https://Blobs.example/", "https://cdn.example"]
        self.tree.write("core/network/data/route_origins.json", {"clients": {"ollama": origins}})
        fixture.use_clock(self, self.module)

    def lines(self, call, *arguments):
        """The step lines of one call, as its reader receives them."""
        start = len(self.stdout.getvalue())
        call(*arguments)
        self.assertEqual(self.stdout.flushed, self.stdout.getvalue())
        printed = self.stdout.getvalue()[start:]
        self.assertTrue(printed == "" or printed.endswith("\n"))
        return printed.splitlines()

    def check(self, name, *answers, arguments=(), **options):
        """Run one entry point over these answers."""
        self.bootstrap = FakeBootstrap(*answers, **options)
        with mock.patch.object(self.module, "load_bootstrap", return_value=self.bootstrap):
            return self.lines(getattr(self.module, name), *arguments)

    def requests(self):
        """Each request as (method, URL, headers), after checking its bounds."""
        port = self.bootstrap._native_request
        for url, options in zip(port.urls, port.options, strict=True):
            self.assertEqual(
                (options["timeout"], options["idle_timeout"], options["direct"]),
                (15.0, 10.0, "route of " + url),
            )
        return [
            (options["method"], url, options["headers"])
            for url, options in zip(port.urls, port.options, strict=True)
        ]


# ======================
# ===== Step lines =====
# ======================


class StepLines(CheckCase):
    def emitted(self, value):
        (line,) = self.lines(self.module.emit, "step_id", "state", value)
        prefix = "step step_id state "
        self.assertTrue(line.startswith(prefix), line)
        return line.removeprefix(prefix)

    def test_a_value_of_the_closed_grammar_is_printed(self):
        for value in ("a", "Az09_.:+-", "x" * 48):
            with self.subTest(value=value):
                self.assertEqual(self.emitted(value), value)
        self.assertEqual(self.emitted(404), "404")

    def test_anything_else_is_redacted(self):
        for value in ("", "x" * 49, "a b", "https://private.example/", "a\nb", "user@host"):
            with self.subTest(value=value):
                self.assertEqual(self.emitted(value), "redacted")

    def test_the_route_step_names_the_kind_or_the_fallback(self):
        route = self.module.route_step
        self.assertEqual(self.lines(route, None), ["step route_lookup pass selected"])
        self.assertEqual(
            self.lines(route, None, "socks"), ["step route_lookup pass selected:socks"]
        )
        self.assertEqual(
            self.lines(route, "native_pac_download", "direct"),
            ["step route_lookup info direct_pac_download"],
        )


class FailureLines(CheckCase):
    def failed(self, failure):
        return self.lines(self.module.failure_steps, failure)

    def test_a_certificate_failure_is_a_tls_verdict(self):
        self.assertEqual(
            self.failed(failing("certificate")),
            [
                "step route_lookup pass selected",
                "step tls fail certificate",
                "step transfer fail certificate",
            ],
        )

    def test_another_failure_never_reached_tls(self):
        self.assertEqual(
            self.failed(failing("connect", native_route_fallback="native_pac_download")),
            [
                "step route_lookup info direct_pac_download",
                "step tls skip not_reached",
                "step transfer fail connect",
            ],
        )
        self.assertEqual(
            self.failed(RuntimeError("private text"))[1:],
            ["step tls skip not_reached", "step transfer fail unavailable"],
        )

    def test_unreadable_trust_variables_are_neither_a_route_nor_a_handshake(self):
        diagnostic = {"stage": "native_certificate_load"}
        self.assertEqual(
            self.failed(failing("certificate", native_diagnostic=diagnostic)),
            [
                "step route_lookup skip not_reached",
                "step tls fail ssl_cert_env",
                "step transfer fail certificate",
            ],
        )

    def test_any_other_diagnostic_keeps_the_ordinary_verdicts(self):
        for diagnostic in ({"stage": "native_head"}, {}, "native_certificate_load"):
            with self.subTest(diagnostic=diagnostic):
                self.assertEqual(
                    self.failed(failing("certificate", native_diagnostic=diagnostic))[:2],
                    ["step route_lookup pass selected", "step tls fail certificate"],
                )


# =========================
# ===== Managed input =====
# =========================


class ManagedInput(CheckCase):
    def answer(self, status=200, **extra):
        return Response(status, **{"route_fallback": None} | extra)

    def test_a_reachable_input_is_downloaded_and_removed(self):
        response = self.answer(399, route_kind="http")
        self.assertEqual(
            self.check("main", response),
            [
                "step route_lookup pass selected:http",
                "step tls pass trusted",
                "step transfer pass http_399",
                "step digest pass sha256",
            ],
        )
        self.assertEqual(response.closed, 1)
        port = self.bootstrap._native_request
        self.assertEqual(port.urls, [SOURCE_URL])
        self.assertEqual(
            port.options,
            [
                {
                    "headers": (IDENTITY,),
                    "method": "HEAD",
                    "timeout": 20.0,
                    "idle_timeout": 10.0,
                    "direct": "route of " + SOURCE_URL,
                }
            ],
        )
        ((url, output, digest, size, deadline, idle),) = self.bootstrap.downloads
        self.assertEqual((url, digest, size), (SOURCE_URL, "ab" * 32, 12))
        self.assertEqual((deadline, idle), (115.0, 10.0))
        self.assertTrue(output.parent.name.startswith("ergopti-network-check-"))
        self.assertFalse(output.parent.exists())

    def test_an_http_refusal_is_not_downloaded(self):
        self.assertEqual(
            self.check("main", self.answer(400, route_fallback="native_wpad_discovery")),
            [
                "step route_lookup info direct_wpad_discovery",
                "step tls pass trusted",
                "step transfer fail http_400",
                "step digest skip not_reached",
            ],
        )
        self.assertEqual(self.bootstrap.downloads, [])

    def test_an_older_launcher_names_no_route_kind(self):
        self.assertEqual(self.check("main", self.answer())[0], "step route_lookup pass selected")

    def test_a_failed_request_is_not_downloaded(self):
        self.assertEqual(
            self.check("main", failing("offline")),
            [
                "step route_lookup pass selected",
                "step tls skip not_reached",
                "step transfer fail offline",
                "step digest skip not_reached",
            ],
        )
        self.assertEqual(self.bootstrap.downloads, [])

    def test_a_download_failure_names_its_reason(self):
        for failure, value in (
            (failing("integrity"), "mismatch"),
            (failing("deadline"), "deadline"),
            (EngineFailure("integrity"), "integrity"),
            (OSError("private text"), "unavailable"),
        ):
            with self.subTest(failure=failure):
                lines = self.check("main", self.answer(), download=failure)
                self.assertEqual(
                    lines[2:], ["step transfer pass http_200", f"step digest fail {value}"]
                )
                self.assertFalse(self.bootstrap.downloads[0][1].parent.exists())


# ==========================
# ===== Declared hosts =====
# ==========================


class DeclaredHosts(CheckCase):
    def test_every_declared_host_is_asked_once_in_key_order(self):
        self.assertEqual(
            self.check(
                "main_hosts",
                Response(499),
                failing("certificate"),
                Response(500),
            ),
            [
                "step host_alpha pass http_499",
                "step host_ollama_registry fail certificate",
                "step host_zeta fail http_500",
            ],
        )
        self.assertEqual(
            self.requests(),
            [
                ("HEAD", "https://a.example/", (IDENTITY,)),
                ("HEAD", "https://registry.example/v2/", (IDENTITY,)),
                ("HEAD", "https://z.example/", (IDENTITY,)),
            ],
        )

    def test_a_failure_without_reason_is_unavailable(self):
        answers = [RuntimeError("private text")] * 3
        self.assertEqual(self.check("main_hosts", *answers)[0], "step host_alpha fail unavailable")


# =========================
# ===== Blob verdicts =====
# =========================


class BlobVerdicts(CheckCase):
    def test_model_names(self):
        for model, expected in (
            ("tiny", ("library/tiny", "latest")),
            ("tiny:", ("library/tiny", "latest")),
            ("tiny:1b", ("library/tiny", "1b")),
            ("owner/tiny:1b:q4", ("owner/tiny", "1b:q4")),
        ):
            with self.subTest(model=model):
                self.assertEqual(self.module.model_path(model), expected)

    def test_planned_hosts_are_bare_lowercase_names(self):
        self.assertEqual(
            self.module.ollama_planned_hosts(),
            (REGISTRY, {"registry.example", "blobs.example", "cdn.example"}),
        )

    def test_headers_are_found_in_any_case(self):
        response = Response(headers=[("X-One", "1"), ("LoCation", "first"), ("location", "2")])
        self.assertEqual(self.module.header(response, "location"), "first")
        self.assertIsNone(self.module.header(response, "content-range"))

    def test_a_manifest_is_bounded_at_one_mebibyte(self):
        half = b"x" * (512 * 1024)
        self.assertEqual(self.module.read_bounded(Response(chunks=[half, half])), half * 2)
        response = Response(chunks=[half, half, b"x", b"never read"])
        with self.assertRaises(ValueError):
            self.module.read_bounded(response)
        self.assertEqual(response.chunks, [b"never read"])

    def test_where_a_blob_answer_sends_the_pull(self):
        planned = {"cdn.example"}
        target = "https://cdn.example/x"
        served, bad = ("pass", "registry_served"), "fail"
        for status, location, expected in (
            (199, None, (bad, "http_199")),
            (200, None, served),
            (299, target, served),
            (300, target, (bad, "http_300")),
            (304, target, (bad, "http_304")),
            (404, target, (bad, "http_404")),
            (302, None, (bad, "no_location")),
            (302, "", (bad, "no_location")),
            (302, "http://cdn.example/x", (bad, "not_https")),
            (302, "HTTPS://CDN.example/x", ("pass", "planned")),
            (302, "https://other.example/x", (bad, "unplanned_host")),
            (302, "https:///x", (bad, "unplanned_host")),
        ) + tuple((status, target, ("pass", "planned")) for status in (301, 302, 303, 307, 308)):
            with self.subTest(status=status, location=location):
                self.assertEqual(
                    self.module.blob_redirect_verdict(status, location, planned), expected
                )

    def test_only_an_https_origin_requires_https(self):
        def verdict(origin):
            return self.module.blob_redirect_verdict(
                302, "http://cdn.example/x", {"cdn.example"}, origin
            )

        self.assertEqual(verdict("http://registry.example/"), ("pass", "planned"))
        self.assertEqual(verdict("HTTPS://registry.example/"), ("fail", "not_https"))

    def test_a_ranged_answer_holds_the_two_bytes_asked_for(self):
        honoured, wrong = ("pass", "honoured"), ("fail", "wrong_range")
        for content_range, expected in (
            ("bytes 1-2/*", honoured),
            ("bytes 1-2/3", honoured),
            ("bytes 1-2/10", honoured),
            ("bytes 1-2/0003", honoured),
            ("bytes 1-2/2", wrong),
            ("bytes 1-2/0002", wrong),
            ("bytes 1-2/0", wrong),
            ("bytes 1-2/", wrong),
            ("bytes 0-1/10", wrong),
            ("bytes 1-2/10 ", wrong),
            ("", wrong),
            (None, wrong),
        ):
            with self.subTest(content_range=content_range):
                self.assertEqual(self.module.blob_range_verdict(206, content_range), expected)
        self.assertEqual(self.module.blob_range_verdict(200, "bytes 1-2/3"), ("info", "ignored"))
        self.assertEqual(self.module.blob_range_verdict(416, "bytes 1-2/3"), ("fail", "http_416"))


# ======================
# ===== Model pull =====
# ======================

DIGEST = "sha256:" + "cd" * 32
BLOB_URL = f"{REGISTRY}/v2/library/tiny/blobs/{DIGEST}"
MANIFEST_PASS = "step blob_manifest pass http_200"
SERVED = "step blob_host pass registry_served"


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


# =======================
# ===== The program =====
# =======================

# Stands at the product path of managed_bootstrap_http.py: every request is
# answered 204, except the manifest of the model "tiny".
BOOTSTRAP_FILE = """
class BootstrapFailure(Exception):
    pass


class Answer:
    headers = ()
    route_fallback = None

    def __init__(self, url):
        self.status = 404 if url.endswith("/library/tiny/manifests/latest") else 204

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass


def _direct_route(url):
    return False


def _native_request(url, **_options):
    return Answer(url)


def download(*_arguments):
    pass
"""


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
