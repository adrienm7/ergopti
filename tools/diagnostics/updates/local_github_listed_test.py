#!/usr/bin/env python3
# tools/diagnostics/updates/local_github_listed_test.py
"""The local GitHub serves the offered files alone, and says each request at once.

gh and openssl are faked or real inside a temporary folder; servers bind free
ports of 127.0.0.1 only.
"""

import contextlib
import http.client
import http.server
import io
import json
import socket
import ssl
import threading
import unittest
from unittest import mock

import local_github as subject
from local_github_mutation_test import folder

STORAGE = {"Host": subject.STORAGE_HOST}


class Stream(io.StringIO):
    """Keeps what had been printed at each flush, as a CI log would receive it."""

    def __init__(self):
        super().__init__()
        self.sent = []

    def flush(self):
        self.sent.append(self.getvalue())


class Served(unittest.TestCase):
    """`serve` itself, on free ports, asked as a published updater asks."""

    def setUp(self):
        self.work = folder(self)
        subject.create_certificate(self.work / "certificate")
        (self.work / "offered").mkdir()
        (self.work / "offered/app.bin").write_bytes(b"new")
        (self.work / "releases.json").write_text("[]")
        real, self.servers = http.server.ThreadingHTTPServer, []

        def bind(address, handler):
            server = real(("127.0.0.1", 0), handler)
            self.servers.append(server)
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)
            return server

        before = set(threading.enumerate())
        with mock.patch.object(subject.http.server, "ThreadingHTTPServer", bind):
            subject.serve(self.work)
        self.threads = [thread for thread in threading.enumerate() if thread not in before]

    def ask(self, path):
        context = ssl.create_default_context(cafile=str(self.work / "certificate/authority.pem"))
        port = self.servers[0].server_port
        with (
            socket.create_connection(("127.0.0.1", port), 10) as plain,
            context.wrap_socket(plain, server_hostname=subject.DOWNLOAD_HOST) as secured,
        ):
            client = http.client.HTTPConnection(subject.STORAGE_HOST)
            client.sock = secured
            client.request("GET", path, headers=STORAGE)
            answer = client.getresponse()
            return answer.status, answer.read()

    def test_only_the_offered_files_leave_the_machine(self):
        with contextlib.redirect_stdout(Stream()):
            self.assertEqual(self.ask("/proof/app.bin"), (200, b"new"))
            for name in ("releases.json", "certificate", "server.key", "authority.key"):
                self.assertEqual(self.ask("/proof/" + name)[0], 404, name)

    def test_the_servers_never_keep_the_proof_alive(self):
        self.assertEqual([thread.daemon for thread in self.threads], [True, True])

    def test_each_request_is_in_the_log_as_it_is_answered(self):
        output = Stream()
        with contextlib.redirect_stdout(output):
            self.ask("/proof/app.bin")
            answered = list(output.sent)
            client = http.client.HTTPConnection(
                "127.0.0.1", self.servers[1].server_port, timeout=10
            )
            client.request("GET", "/proof.crl")
            client.getresponse().read()
            client.close()
        request = '[github] release-assets.githubusercontent.com "GET'
        self.assertTrue(any(request in sent for sent in answered))
        self.assertTrue(any("[revocation list]" in sent for sent in output.sent))


class Offered(unittest.TestCase):
    def test_the_new_release_keeps_the_fields_of_the_newest_published_one(self):
        work = folder(self)
        (work / "offered").mkdir()
        (work / "offered/app").write_bytes(b"new")

        def release(tag):
            return {
                "tag_name": tag,
                "draft": False,
                "prerelease": False,
                "body": f"notes of {tag}",
                "assets": [{"name": "app", "browser_download_url": f"u/{tag}/app"}],
            }

        with (
            mock.patch.object(
                subject, "published_releases", return_value=[release("v2"), release("v1.1.5")]
            ),
            mock.patch.object(subject, "create_certificate"),
            mock.patch.object(subject, "download"),
        ):
            subject.prepare_github(work, ("app",))
        offered = json.loads((work / "releases.json").read_text())[0]
        self.assertEqual(offered["body"], "notes of v2")


if __name__ == "__main__":
    unittest.main()
