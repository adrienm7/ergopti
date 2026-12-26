#!/usr/bin/env python3
# tools/diagnostics/updates/local_github_mutation_test.py
"""Pin what local_github.py answers, downloads, writes and serves.

gh is stubbed; openssl runs for real inside a temporary folder; servers bind
free ports of 127.0.0.1 only.
"""

import contextlib
import datetime
import hashlib
import http.client
import http.server
import io
import json
import ssl
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import ClassVar
from unittest import mock

import local_github as subject


def folder(case):
    temporary = tempfile.TemporaryDirectory()
    case.addCleanup(temporary.cleanup)
    return Path(temporary.name)


class Tools(unittest.TestCase):
    def test_output_is_returned_and_options_reach_the_tool(self):
        done = SimpleNamespace(returncode=0, stdout="out", stderr="noise")
        with mock.patch.object(subject.subprocess, "run", return_value=done) as run:
            self.assertEqual(subject.command("tool", "-x", cwd="here"), "out")
        run.assert_called_once_with(
            ("tool", "-x"),
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            check=False,
            cwd="here",
        )

    def test_a_failure_names_the_tool_its_status_and_its_error(self):
        done = SimpleNamespace(returncode=2, stdout="out", stderr=" broke \n")
        with (
            mock.patch.object(subject.subprocess, "run", return_value=done),
            self.assertRaises(RuntimeError) as caught,
        ):
            subject.command("tool", "-x")
        self.assertEqual(str(caught.exception), "tool failed (2): broke")


class Description(unittest.TestCase):
    PUBLISHED: ClassVar = {
        "id": 5,
        "tag_name": "v1.0.0",
        "name": "one",
        "draft": True,
        "prerelease": True,
        "created_at": "then",
        "published_at": "then",
        "assets": [
            {
                "label": "kept",
                "name": "old",
                "browser_download_url": "https://github.com/o/r/releases/download/v1.0.0/old",
            }
        ],
    }

    def test_the_new_release_describes_each_file_in_name_order(self):
        directory = folder(self)
        (directory / "b").write_bytes(b"22")
        (directory / "a").write_bytes(b"1")
        before = datetime.datetime.now(datetime.UTC).replace(microsecond=0)
        release = subject.describe_new_release(self.PUBLISHED, directory)
        stamp = datetime.datetime.strptime(release["created_at"], "%Y-%m-%dT%H:%M:%S%z")
        self.assertLess(abs((stamp - before).total_seconds()), 60)
        self.assertEqual(release["published_at"], release["created_at"])
        self.assertEqual(
            {k: release[k] for k in ("id", "tag_name", "name", "draft", "prerelease")},
            {
                "id": 5,
                "tag_name": "v99.0.0",
                "name": "v99.0.0",
                "draft": False,
                "prerelease": False,
            },
        )
        self.assertEqual(
            release["assets"],
            [
                {
                    "label": "kept",
                    "name": name,
                    "size": len(data),
                    "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
                    "browser_download_url": f"https://github.com/o/r/releases/download/v99.0.0/{name}",
                }
                for name, data in (("a", b"1"), ("b", b"22"))
            ],
        )


class Certificate(unittest.TestCase):
    """The throwaway authority, read back with openssl."""

    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.directory = Path(temporary.name) / "certificate"
        subject.create_certificate(cls.directory)

    def text(self, *arguments):
        return subprocess.run(
            ["openssl", *arguments], capture_output=True, text=True, check=True, cwd=self.directory
        ).stdout

    def test_the_server_certificate_names_every_host_and_the_revocation_list(self):
        text = self.text("x509", "-in", "server.pem", "-noout", "-text")
        self.assertIn(
            "DNS:api.github.com, DNS:github.com, DNS:release-assets.githubusercontent.com", text
        )
        self.assertIn("TLS Web Server Authentication", text)
        self.assertIn("URI:http://github.com:8097/proof.crl", text)
        self.assertIn("CN = github.com", text.replace("CN=", "CN = "))
        self.assertIn("2048 bit", text)

    def test_the_server_certificate_verifies_against_the_authority_for_two_days(self):
        self.text(
            "verify", "-CAfile", "authority.pem", "-crl_check", "-CRLfile", "authority.crl.pem",
            "server.pem",
        )  # fmt: skip
        authority = self.text("x509", "-in", "authority.pem", "-noout", "-text")
        self.assertIn("Certificate Sign, CRL Sign", authority)
        self.assertRegex(authority, r"X509v3 Key Usage: critical")
        self.assertIn("Update proof (throwaway)", authority)
        for name in ("authority.pem", "server.pem"):
            dates = dict(
                line.split("=", 1)
                for line in self.text("x509", "-in", name, "-noout", "-dates").splitlines()
            )
            start, end = (
                datetime.datetime.strptime(dates[key] + "+0000", "%b %d %H:%M:%S %Y %Z%z")
                for key in ("notBefore", "notAfter")
            )
            self.assertEqual((end - start).days, 2)

    def test_the_revocation_list_is_der_valid_two_days_and_signed_with_sha256(self):
        text = self.text("crl", "-in", "authority.crl", "-inform", "DER", "-noout", "-text")
        self.assertIn("sha256WithRSAEncryption", text)
        dates = dict(
            line.strip().split(": ", 1) for line in text.splitlines() if " Update: " in line
        )
        start, end = (
            datetime.datetime.strptime(dates[key] + "+0000", "%b %d %H:%M:%S %Y %Z%z")
            for key in ("Last Update", "Next Update")
        )
        self.assertEqual((end - start).days, 2)

    def test_an_existing_folder_is_never_reused(self):
        with self.assertRaises(FileExistsError):
            subject.create_certificate(self.directory)


class Pages(unittest.TestCase):
    def test_the_second_page_starts_after_the_first(self):
        releases = list(range(70))
        self.assertEqual(subject.release_page(releases, "page=2"), releases[30:60])
        self.assertEqual(subject.release_page(releases, "per_page=5"), releases[:5])


class Serving(unittest.TestCase):
    """One request and its whole answer."""

    def start(self, handler):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        return server.server_port

    def ask(self, port, path, host=None):
        client = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        headers = {"Host": host} if host else {}
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            client.request("GET", path, headers=headers)
            answer = client.getresponse()
            body = answer.read()
        client.close()
        return answer, body, output.getvalue()

    def github(self):
        files = folder(self)
        (files / "a.bin").write_bytes(b"data")
        return self.start(subject.make_handler([{"n": 1}], files))

    def test_each_route_answers_with_its_headers_and_is_logged(self):
        port = self.github()
        answer, body, log = self.ask(port, "/repos/o/r/releases", "api.github.com:443")
        self.assertEqual((answer.status, json.loads(body)), (200, [{"n": 1}]))
        self.assertEqual(answer.getheader("Content-Type"), "application/json; charset=utf-8")
        self.assertEqual(answer.getheader("Content-Length"), str(len(body)))
        self.assertTrue(log.startswith("  [github] api.github.com:443 "), log)
        self.assertIn('"GET /repos/o/r/releases HTTP/1.1" 200', log)

        answer, body, _ = self.ask(port, "/o/r/releases/download/v99.0.0/a.bin", "github.com")
        self.assertEqual((answer.status, body), (302, b""))
        self.assertEqual(answer.getheader("Content-Length"), "0")
        self.assertEqual(
            answer.getheader("Location"),
            "https://release-assets.githubusercontent.com/proof/a.bin",
        )

        answer, body, _ = self.ask(port, "/proof/a.bin?x=1", "release-assets.githubusercontent.com")
        self.assertEqual((answer.status, body), (200, b"data"))
        self.assertEqual(answer.getheader("Content-Type"), "application/octet-stream")

    def test_anything_else_is_not_found(self):
        port = self.github()
        for host, path in (
            ("github.com", "/repos/o/r/releases"),
            ("api.github.com", "/repos/o/r/releases/latest"),
            ("github.com", "/o/r/releases/download/v1.0.0/a.bin"),
            ("api.github.com", "/o/r/releases/download/v99.0.0/a.bin"),
            ("release-assets.githubusercontent.com", "/proof/absent"),
            ("api.github.com", "/proof/a.bin"),
            (None, "/proof/a.bin"),
        ):
            answer, body, _ = self.ask(port, path, host)
            self.assertEqual((answer.status, body), (404, b'{"message":"Not Found"}'), (host, path))
            self.assertEqual(answer.getheader("Content-Type"), "application/json; charset=utf-8")

    def test_the_revocation_list_answers_any_path(self):
        port = self.start(subject.make_list_handler(b"list"))
        answer, body, log = self.ask(port, "/anything")
        self.assertEqual((answer.status, body), (200, b"list"))
        self.assertEqual(answer.getheader("Content-Type"), "application/pkix-crl")
        self.assertEqual(answer.getheader("Content-Length"), "4")
        self.assertIn('  [revocation list] "GET /anything HTTP/1.1" 200', log)

    def test_serve_answers_https_as_github_and_the_list_in_clear(self):
        work = folder(self)
        subject.create_certificate(work / "certificate")
        (work / "offered").mkdir()
        (work / "releases.json").write_text('[{"n": 2}]')
        real, servers, asked = http.server.ThreadingHTTPServer, [], []

        def bind(address, handler):
            asked.append(address)
            server = real(("127.0.0.1", 0), handler)
            servers.append(server)
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)
            return server

        with mock.patch.object(subject.http.server, "ThreadingHTTPServer", bind):
            subject.serve(work)
        self.assertEqual(asked, [("127.0.0.1", 443), ("127.0.0.1", 8097)])
        context = ssl.create_default_context(cafile=str(work / "certificate/authority.pem"))
        client = http.client.HTTPSConnection("localhost", servers[0].server_port, context=context)
        client._create_connection = lambda address, *rest: __import__("socket").create_connection(
            ("127.0.0.1", address[1]), 10
        )
        client.host = "github.com"
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            client.request("GET", "/releases", headers={"Host": "api.github.com"})
            answer = client.getresponse()
            self.assertEqual(json.loads(answer.read()), [{"n": 2}])
            self.assertGreaterEqual(client.sock.version() if client.sock else "TLSv1.3", "TLSv1.2")
        client.close()
        _, body, _ = self.ask(servers[1].server_port, "/proof.crl")
        self.assertEqual(body, (work / "certificate/authority.crl").read_bytes())


class Download(unittest.TestCase):
    def asset(self, data=b"package"):
        return {"id": 9, "name": "n.zip", "digest": "sha256:" + hashlib.sha256(data).hexdigest()}

    def run_download(self, asset):
        target = folder(self) / "t"

        def gh(command, **options):
            self.assertEqual(
                command,
                [
                    "gh",
                    "api",
                    "-H",
                    "Accept: application/octet-stream",
                    "repos/o/r/releases/assets/9",
                ],
            )
            self.assertIs(options["check"], True)
            options["stdout"].write(b"package")

        with (
            mock.patch.dict(subject.os.environ, {"GITHUB_REPOSITORY": "o/r"}),
            mock.patch.object(subject.subprocess, "run", side_effect=gh),
        ):
            subject.download(asset, target)
        return target

    def test_the_published_bytes_are_kept(self):
        self.assertEqual(self.run_download(self.asset()).read_bytes(), b"package")

    def test_other_bytes_are_refused(self):
        with self.assertRaises(RuntimeError) as caught:
            self.run_download(self.asset(b"other"))
        self.assertEqual(str(caught.exception), "n.zip is not the published file")


class Preparation(unittest.TestCase):
    def test_the_chosen_packages_and_both_listings_are_written(self):
        work = folder(self)
        (work / "offered").mkdir()
        (work / "offered/app").write_bytes(b"new")

        def release(tag, draft=False):
            return {
                "tag_name": tag,
                "draft": draft,
                "prerelease": False,
                "assets": [
                    {"name": "other", "browser_download_url": f"u/{tag}/other"},
                    {"name": "app", "browser_download_url": f"u/{tag}/app"},
                ],
            }

        releases = [release("v3", draft=True), release("v2"), release("v1.1.5")]
        downloads = []
        with (
            mock.patch.object(subject, "published_releases", return_value=releases),
            mock.patch.object(subject, "create_certificate") as certificate,
            mock.patch.object(subject, "download", lambda a, t: downloads.append((a, t))),
        ):
            subject.prepare_github(work, ("app",))
        certificate.assert_called_once_with(work / "certificate")
        self.assertEqual(
            downloads,
            [
                (releases[2]["assets"][1], work / "published/v1.1.5/app"),
                (releases[1]["assets"][1], work / "published/v2/app"),
            ],
        )
        self.assertTrue((work / "published/v2").is_dir())
        listing = json.loads((work / "releases.json").read_text())
        self.assertEqual([r["tag_name"] for r in listing], ["v99.0.0", "v2", "v1.1.5"])
        self.assertEqual([a["name"] for a in listing[0]["assets"]], ["app"])
        self.assertEqual(
            json.loads((work / "chosen.json").read_text()),
            [{"tag": "v1.1.5", "archive": "app"}, {"tag": "v2", "archive": "app"}],
        )


if __name__ == "__main__":
    unittest.main()
