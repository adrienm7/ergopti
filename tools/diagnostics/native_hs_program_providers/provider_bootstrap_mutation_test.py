# tools/diagnostics/native_hs_program_providers/provider_bootstrap_mutation_test.py
"""The provider probe's ownership, pins, release metadata and archive refusals."""

import sys
import hashlib
import io
import json
import signal
import ssl
import subprocess
import tempfile
import unittest
import warnings
import zipfile
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock
from urllib.error import HTTPError, URLError

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402  (the generated projection)

import run_native as subject

URL = "https://github.com/Hammerspoon/hammerspoon/releases/download/1.1.1/Hammerspoon-1.1.1.zip"
API = "https://api.github.com/repos/Hammerspoon/hammerspoon/releases/tags/1.1.1"
# The probe's user agent keeps the application's former name.
FORMER_APP = json.loads((repo_root() / "manifest" / "products.json").read_text(encoding="utf-8"))[
    "products"
]["app"]["former"][0]["file_stem"]


def asset(**changes):
    value = {
        "name": "Hammerspoon-1.1.1.zip",
        "digest": "sha256:" + "a" * 64,
        "size": 100,
        "browser_download_url": URL,
    }
    value.update(changes)
    return value


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments, **options):
        with self.assertRaises(ValueError) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class Ownership(Refusing):
    def test_settles_every_group_with_signals_ignored_then_restores(self):
        def handler(_signal, _frame):
            return None

        previous = {s: signal.signal(s, handler) for s in (signal.SIGTERM, signal.SIGINT)}
        self.addCleanup(lambda: [signal.signal(s, old) for s, old in previous.items()])
        seen = []

        def settle():
            seen.append((signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)))
            return True

        subject.settle_registered([SimpleNamespace(settle=settle)] * 2)
        self.assertEqual(seen, [(signal.SIG_IGN, signal.SIG_IGN)] * 2)
        self.assertIs(signal.getsignal(signal.SIGTERM), handler)
        self.assertIs(signal.getsignal(signal.SIGINT), handler)
        self.refuses(
            "native_group_retirement_refused",
            subject.settle_registered,
            [SimpleNamespace(settle=lambda: False)],
        )
        self.assertIs(signal.getsignal(signal.SIGINT), handler)

    def tool(self, code, out=b"", err=b"", **options):
        record = {"settled": 0}

        def settle():
            record["settled"] += 1
            return True

        def acquire(arguments, native, register, stdout, stderr, **extra):
            stdout.write(out)
            stderr.write(err)
            group = SimpleNamespace(
                settle=settle,
                wait_for_exit=lambda timeout: record.update(timeout=timeout),
                process=SimpleNamespace(returncode=code),
            )
            register(group)
            record.update(arguments=arguments, native=native, extra=extra)
            return group

        owner = SimpleNamespace(acquire_owned=acquire)
        try:
            record["result"] = subject.owned_tool(["tool"], "native", owner, **options)
        finally:
            record.setdefault("result", None)
            self.record = record
        return record

    def test_returns_bounded_streams_and_status_of_an_owned_tool(self):
        record = self.tool(0, b"o" * 1048600, b"e" * 1048600, env={"A": "1"})
        out, err, status = record["result"]
        self.assertEqual((len(out), len(err), status), (1048577, 1048577, 0))
        self.assertEqual((record["arguments"], record["native"]), (["tool"], "native"))
        self.assertEqual((record["extra"], record["timeout"]), ({"env": {"A": "1"}}, 20))
        self.assertEqual(record["settled"], 1)

    def test_refuses_an_unaccepted_status_after_retiring_the_group(self):
        self.refuses("native_tool_refused", self.tool, 1)
        self.assertEqual(self.record["settled"], 1)
        self.assertEqual(self.tool(1, accepted=(0, 1))["result"][2], 1)


class SourcePins(Refusing):
    def test_pins_must_equal_the_committed_bytes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)

            def git(*arguments):
                return subprocess.check_output(["git", *arguments], cwd=root, text=True)

            git("init", "-q")
            (root / "pin").write_bytes(b"one\n")
            git("add", "pin")
            git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "x")
            sha = git("rev-parse", "HEAD").strip()
            self.assertEqual(
                subject.source_hashes(root, sha, ("pin",)),
                {"pin": hashlib.sha256(b"one\n").hexdigest()},
            )
            (root / "pin").write_bytes(b"two\n")
            self.refuses("source_worktree_drift", subject.source_hashes, root, sha, ("pin",))
        for bad in ("a" * 39, "a" * 41, "g" * 40):
            self.refuses("source_sha_refused", subject.source_hashes, Path("."), bad, ())


class MetadataToken(Refusing):
    def test_token_grammar_and_bounds(self):
        for token in (None, "a", "A" * 4096, "a.b_c~d+e/f-g="):
            self.assertEqual(subject.validate_metadata_token(token), token)
        for token in ("", "A" * 4097, "a b", "=", "a\n", 7, b"abc"):
            self.refuses("metadata_token_refused", subject.validate_metadata_token, token)

    def test_redirects_never_carry_the_credential(self):
        handler = subject.MetadataNoRedirect()
        self.assertIsNone(handler.redirect_request(None, None, 302, "m", {}, API))


class BootstrapNetwork(Refusing):
    def fail(self, error, phase="release_metadata"):
        output = io.StringIO()
        with mock.patch.object(subject, "urlopen", side_effect=error), redirect_stdout(output):
            with self.assertRaises(type(error)) as caught:
                with subject.bootstrap_response(phase, "request", timeout=3):
                    self.fail("no response")
        self.assertIs(caught.exception, error)
        return json.loads(output.getvalue())

    def test_closed_families(self):
        def http(code):
            return HTTPError("u", code, "m", {}, None)

        for error, family, status in (
            (http(100), "http_error", 100),
            (http(599), "http_error", 599),
            (http(99), "http_error", None),
            (http(600), "http_error", None),
            (http("404"), "http_error", None),
            (ssl.SSLError("x"), "tls_error", None),
            (URLError(ssl.SSLError("x")), "tls_error", None),
            (TimeoutError(), "read_timeout", None),
            (URLError("refused"), "transport_error", None),
        ):
            with self.subTest(family=family, status=status):
                self.assertEqual(
                    self.fail(error),
                    {
                        "schema": 1,
                        "contract": "macos-native-bootstrap-failure",
                        "phase": "release_metadata",
                        "family": family,
                        "http_status": status,
                        "native_pass": False,
                    },
                )
        self.assertEqual(self.fail(URLError("x"), "archive_download")["phase"], "archive_download")

    def test_a_failed_diagnostic_write_keeps_the_network_error(self):
        with (
            mock.patch.object(subject, "urlopen", side_effect=TimeoutError("kept")),
            mock.patch("builtins.print", side_effect=OSError("closed")),
        ):
            with self.assertRaisesRegex(TimeoutError, "kept"):
                with subject.bootstrap_response("archive_download", "r", timeout=1):
                    pass

    def test_phases_and_openers(self):
        opened = []

        def opening(request, timeout):
            opened.append((request, timeout))
            return io.BytesIO(b"body")

        with mock.patch.object(subject, "urlopen", opening):
            with subject.bootstrap_response("archive_download", "r", timeout=4) as reply:
                self.assertEqual(reply.read(), b"body")
        with subject.bootstrap_response(
            "release_metadata", "s", timeout=5, metadata_opener=opening
        ) as reply:
            self.assertEqual(reply.read(), b"body")
        self.assertEqual(opened, [("r", 4), ("s", 5)])
        for phase, opener in (("other", None), (1, None), ("archive_download", opening)):
            with self.assertRaisesRegex(ValueError, "bootstrap_phase_refused"):
                with subject.bootstrap_response(phase, "r", timeout=1, metadata_opener=opener):
                    pass


class TrustedAsset(Refusing):
    def resolve(self, release, token=None):
        requests = []
        raw = release if type(release) is bytes else json.dumps(release).encode()

        def opening(request, timeout):
            requests.append((request, timeout))
            return io.BytesIO(raw)

        opener = SimpleNamespace(open=opening)
        built = mock.Mock(return_value=opener)
        with (
            mock.patch.object(subject, "urlopen", opening),
            mock.patch.object(subject, "build_opener", built),
        ):
            result = subject.trusted_asset(Path("unused"), metadata_token=token)
        self.requests, self.built = requests, built
        return result

    def release(self, *assets, tag="1.1.1"):
        return {"tag_name": tag, "assets": list(assets)}

    def test_admits_the_one_pinned_asset(self):
        other = {"name": "Other.zip"}
        self.assertEqual(self.resolve(self.release(other, asset())), asset())
        request, timeout = self.requests[0]
        self.assertEqual((request.full_url, timeout), (API, 20))
        self.assertEqual(request.get_header("Accept"), "application/vnd.github+json")
        self.assertEqual(request.get_header("User-agent"), f"{FORMER_APP}-native-qualification")
        self.assertIsNone(request.get_header("Authorization"))
        self.built.assert_not_called()

    def test_a_token_goes_only_to_the_pinned_route_without_redirects(self):
        self.resolve(self.release(asset()), token="abc")
        self.assertEqual(self.requests[0][0].get_header("Authorization"), "Bearer abc")
        self.assertIsInstance(self.built.call_args.args[0], subject.MetadataNoRedirect)
        with mock.patch.object(subject, "API", "https://example.invalid/"):
            self.refuses("metadata_route_refused", self.resolve, {}, "abc")

    def test_refuses_an_untrusted_release(self):
        reason = "release_asset_refused"
        for release in (
            self.release(),
            self.release(asset(), asset()),
            self.release(asset(), tag="1.1.0"),
            {"tag_name": "1.1.1"},
        ):
            self.refuses(reason, self.resolve, release)
        for digest in (None, "a" * 64, "sha256:" + "a" * 63, "sha256:" + "a" * 65, "sha1:ab"):
            self.refuses("trusted_digest_missing", self.resolve, self.release(asset(digest=digest)))
        for size in (0, -1, 16 * 1024 * 1024, "100", 100.0, True):
            self.refuses("release_size_refused", self.resolve, self.release(asset(size=size)))
        for size in (1, 16 * 1024 * 1024 - 1):
            self.assertEqual(self.resolve(self.release(asset(size=size)))["size"], size)
        self.refuses(
            "release_url_refused",
            self.resolve,
            self.release(asset(browser_download_url=URL + "?x")),
        )

    def test_bounds_the_metadata_body(self):
        body = json.dumps(self.release(asset())).encode()
        exact = body + b" " * (1048576 - len(body))
        self.assertEqual(self.resolve(exact), asset())
        self.refuses("release_metadata_size_refused", self.resolve, exact + b"  ")


class Archive(Refusing):
    def verify(self, names, **changes):
        with tempfile.TemporaryDirectory() as temporary, warnings.catch_warnings():
            warnings.simplefilter("ignore")
            path = Path(temporary) / "a.zip"
            with zipfile.ZipFile(path, "w") as zipped:
                for name in names:
                    zipped.writestr(name, b"x")
            raw = path.read_bytes()
            value = {"size": len(raw), "digest": "sha256:" + hashlib.sha256(raw).hexdigest()}
            value.update(changes)
            return subject.verify_archive(path, value)

    def test_size_digest_and_member_paths(self):
        self.assertIsNone(self.verify(["a", "b/..c"]))
        self.refuses("archive_digest_refused", self.verify, ["a"], size=1)
        self.refuses("archive_digest_refused", self.verify, ["a"], digest="sha256:" + "0" * 64)
        self.refuses("archive_duplicate_member", self.verify, ["a", "a"])
        for name in ("/etc/x", "../x", "a/../b"):
            self.refuses("archive_path_refused", self.verify, [name])


if __name__ == "__main__":
    unittest.main()
