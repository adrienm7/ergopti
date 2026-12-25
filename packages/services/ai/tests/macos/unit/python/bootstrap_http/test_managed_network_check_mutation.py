# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_network_check_mutation.py

"""Pin the lines, inputs, declared hosts and blob verdicts of the network check."""

import unittest

from managed_bootstrap_tree import Response
from network_check_support import IDENTITY, REGISTRY, SOURCE_URL, CheckCase, EngineFailure, failing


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

    def test_a_location_without_a_host_is_never_planned(self):
        for planned in ({"cdn.example"}, {"mutated"}):
            with self.subTest(planned=planned):
                self.assertEqual(
                    self.module.blob_redirect_verdict(302, "https:///x", planned),
                    ("fail", "unplanned_host"),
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


if __name__ == "__main__":
    unittest.main()
