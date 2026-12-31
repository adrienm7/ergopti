#!/usr/bin/env python3
# tools/diagnostics/updates/local_github_authority_test.py
"""The throwaway authority starts with an empty database, and the server keeps its TLS floor.

openssl runs for real inside a temporary folder; servers bind free ports of
127.0.0.1 only.
"""

import http.server
import re
import ssl
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import local_github as subject
from local_github_mutation_test import folder


class Authority(unittest.TestCase):
    def test_the_revocation_list_is_built_from_an_empty_database_file(self):
        work = folder(self) / "certificate"
        subject.create_certificate(work)
        configuration = (work / "authority.cnf").read_text()
        database = Path(re.search(r"^database=(.*)$", configuration, re.MULTILINE).group(1))
        self.assertTrue(database.is_file(), database)
        self.assertEqual(database.read_bytes(), b"")


class Floor(unittest.TestCase):
    def test_the_server_refuses_old_tls_even_where_python_would_allow_it(self):
        work = folder(self)
        subject.create_certificate(work / "certificate")
        (work / "offered").mkdir()
        (work / "releases.json").write_text("[]")
        real_server, servers = http.server.ThreadingHTTPServer, []
        real_context = ssl.SSLContext

        def bind(address, handler):
            server = real_server(("127.0.0.1", 0), handler)
            servers.append(server)
            self.addCleanup(server.server_close)
            return server

        def permissive(protocol):
            # A Python built with a lower floor than the usual TLS 1.2.
            context = real_context(protocol)
            context.minimum_version = ssl.TLSVersion.MINIMUM_SUPPORTED
            return context

        lowered = SimpleNamespace(
            SSLContext=permissive,
            TLSVersion=ssl.TLSVersion,
            PROTOCOL_TLS_SERVER=ssl.PROTOCOL_TLS_SERVER,
        )
        with (
            mock.patch.object(subject.http.server, "ThreadingHTTPServer", bind),
            mock.patch.object(subject, "ssl", lowered),
        ):
            subject.serve(work)
        # Only a server that `serve` started can be asked to stop.
        for server in servers:
            self.addCleanup(server.shutdown)
        floor = servers[0].socket.context.minimum_version
        self.assertEqual(floor, ssl.TLSVersion.TLSv1_2)


if __name__ == "__main__":
    unittest.main()
