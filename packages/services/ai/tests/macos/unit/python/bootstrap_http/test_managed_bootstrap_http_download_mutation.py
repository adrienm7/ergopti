# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_bootstrap_http_download_mutation.py

"""Pin the URL admission, shared owners, native request and retry decisions of a bootstrap download."""

import os
import unittest
from unittest import mock

import managed_bootstrap_tree as fixture

from bootstrap_download_support import URL, BootstrapCase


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
        (self.tree.shared / "core/text/_generated/identifiers.py").unlink()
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


if __name__ == "__main__":
    unittest.main()
