#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_server_mutation_test.py
"""The private origin server and the fixtures built before Brew runs.

The certificate is a throwaway one made by the local openssl; the server only
listens on the loopback interface and no request leaves this machine.
"""

import sys
import os
import ssl
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Scripted, Temporary

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


class Server(Temporary):
    def setUp(self):
        super().setUp()
        self.children = SimpleNamespace(run=self.openssl, debt=[], servers=[])

    def openssl(self, command, **options):
        subprocess.run(command, check=True, capture_output=True)
        os.chmod(self.root / "tls.key", 0o644)

    def start(self):
        server = probe.Assets(self.root, self.children)
        self.addCleanup(server.close)
        return server

    def test_the_origin_is_private_and_answers_size_queries_without_a_body(self):
        server = self.start()
        self.assertEqual((self.root / "tls.key").stat().st_mode & 0o777, 0o600)
        self.assertEqual(server.server.server_address[0], "127.0.0.1")
        self.assertTrue(server.thread.daemon)
        self.assertEqual(self.children.servers, [server])
        archive = self.root / "a.zip"
        archive.write_bytes(b"payload")
        name = server.add("1", archive)
        written = []
        handler = server.server.RequestHandlerClass
        fake = SimpleNamespace(
            path=name,
            headers={"Host": "github.com"},
            send_response=lambda code: None,
            send_header=lambda *a: None,
            end_headers=lambda: None,
            wfile=SimpleNamespace(write=written.append),
        )
        handler.respond(fake, head=True)
        self.assertEqual((written, server.requests), ([], []))
        handler.respond(fake, head=False)
        self.assertEqual((written, server.requests), ([b"payload"], [name]))

    def test_each_connection_is_bounded_and_closed_when_its_handshake_fails(self):
        server = self.start()
        connection = mock.Mock()
        connection.fileno.side_effect = OSError("broken")
        listening = server.server.socket
        self.addCleanup(setattr, server.server, "socket", listening)
        server.server.socket = SimpleNamespace(accept=lambda: (connection, ("127.0.0.1", 1)))
        with self.assertRaises(Exception):  # noqa: B017  (whatever the TLS wrapper raises)
            server.server.get_request()
        server.server.socket = listening
        connection.settimeout.assert_called_once_with(5)
        connection.close.assert_called_once_with()

    def test_old_protocol_versions_are_not_offered(self):
        made = []
        load = ssl.SSLContext.load_cert_chain

        def loading(context, *arguments):
            made.append(context)
            return load(context, *arguments)

        with mock.patch.object(ssl.SSLContext, "load_cert_chain", loading):
            self.start()
        self.assertEqual(made[0].minimum_version, ssl.TLSVersion.TLSv1_2)

    def test_a_client_configuration_that_cannot_be_written_closes_the_server(self):
        (self.root / "curlrc").mkdir()
        closed = []
        real = probe.Assets.close

        def close(server):
            closed.append(real(server))

        with mock.patch.object(probe.Assets, "close", close), self.assertRaises(OSError):
            probe.Assets(self.root, self.children)
        self.assertEqual(closed, [True])
        self.assertEqual(self.children.servers, [])


class Closing(Temporary):
    def asset(self, alive=(False,), ident=1, listed=True):
        asset = object.__new__(probe.Assets)
        answers = list(alive)
        self.thread = mock.Mock(ident=ident)
        self.thread.is_alive.side_effect = lambda: answers.pop(0) if answers else False
        asset.thread, asset.closed = self.thread, False
        asset.server = mock.Mock()
        asset.children = SimpleNamespace(debt=[], servers=[asset] if listed else [])
        return asset

    def test_a_server_is_closed_once(self):
        asset = self.asset()
        self.assertTrue(asset.close())
        self.assertTrue(asset.close())
        asset.server.server_close.assert_called_once_with()
        self.thread.join.assert_called_once_with(timeout=5)
        self.assertEqual(asset.children.servers, [])

    def test_a_server_whose_thread_lives_on_stays_owned(self):
        asset = self.asset(alive=(True, True))
        debt = [{"kind": "server-thread", "server": id(asset)}]
        asset.children.debt = list(debt)
        self.assertFalse(asset.close())
        self.assertEqual(asset.children.debt, debt)
        self.assertEqual(asset.children.servers, [asset])

    def test_a_thread_that_never_started_is_not_joined(self):
        asset = self.asset(ident=None)
        self.assertTrue(asset.close())
        self.thread.join.assert_not_called()

    def test_an_unlisted_server_can_still_close(self):
        self.assertTrue(self.asset(listed=False).close())


class Fixtures(Temporary):
    def test_a_path_that_does_not_exist_is_never_owned(self):
        with self.assertRaises(FileNotFoundError):
            probe.owned_path(self.root, self.root / "absent")

    def test_the_fixture_carries_unicode_bytes_and_four_increasing_versions(self):
        self.assertTrue(any(byte > 127 for byte in probe.RESOURCE))
        parts = [tuple(int(n) for n in version.split(".")) for version in probe.VERSIONS]
        self.assertEqual(sorted(set(parts)), parts)
        self.assertEqual(len(parts), 4)

    def test_the_bundle_wraps_a_real_native_executable_confined(self):
        children = Scripted(self.root)
        sources = []

        def copyfile(source, target):
            sources.append(source)
            Path(target).write_bytes(b"binary")

        with mock.patch.object(probe.shutil, "copyfile", copyfile):
            probe.signed_bundle(children, "1.0.0")
        self.assertEqual(sources, ["/usr/bin/true"])
        self.assertEqual({options["confined"] for _, options in children.calls}, {True})

    def test_the_producer_and_the_renderer_run_confined_under_node(self):
        app = self.root / f"source/{APP}.app"
        app.mkdir(parents=True)
        tap = self.root / "tap"
        archive = self.root / f"{APP}.app.zip"
        archive.write_bytes(b"z")

        def answer(command, options):
            if command[1].endswith("macos-release-archives.cjs"):
                for name in (probe.BUNDLE + ".zip", probe.BUNDLE + ".tar.xz"):
                    (Path(command[3]) / name).write_bytes(b"a")
            if command[1].endswith("render-cask.cjs"):
                file = tap / "Casks/c.rb"
                file.parent.mkdir(parents=True)
                url = (
                    "https://github.com/adrienm7/ergopti/releases/download/v#{version}/"
                    f"{probe.BUNDLE}.zip"
                )
                file.write_text(
                    f'  sha256 "{probe.digest(archive)}"\n  url "{url}"\n  app "{APP}.app"\n'
                )
                return 0, f"{file}\n", ""
            return 0, "", ""

        children = Scripted(self.root, answer)
        with mock.patch.object(probe.shutil, "which", lambda name: f"/tools/{name}"):
            probe.archives(children, self.root, app)
            probe.render_cask(children, self.root, tap, "1.0.0", archive)
        self.assertEqual([c[0] for c, _ in children.calls[:2]], ["/tools/node", "/tools/node"])
        self.assertEqual({options["confined"] for _, options in children.calls}, {True})


if __name__ == "__main__":
    unittest.main()
