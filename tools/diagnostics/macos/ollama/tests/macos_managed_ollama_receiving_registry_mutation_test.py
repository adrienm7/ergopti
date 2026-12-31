# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_registry_mutation_test.py
"""Pin the private registry peer and the retained source checks.

Requests are recording fakes; nothing reaches a network.
"""

import hashlib
import io
import json
import os
import threading
from types import SimpleNamespace
import unittest
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary


class SourceTests(Temporary):
    def test_retained_identity_and_bytes(self):
        binary = self.root / "bin"
        data = b"z" * 200000
        binary.write_bytes(data)
        binary.chmod(0o700)
        info = binary.stat()
        session = {
            "device": str(info.st_dev),
            "inode": str(info.st_ino),
            "binary_sha256": hashlib.sha256(data).hexdigest(),
        }
        self.assertEqual(owner.digest(str(binary)), session["binary_sha256"])
        descriptor = owner.retained_source(binary, session)
        self.addCleanup(os.close, descriptor)
        owner.check_retained_source(binary, descriptor, session)

        def refuse(code, **changes):
            self.refuses(
                code, owner.check_retained_source, binary, descriptor, {**session, **changes}
            )

        refuse("actual_retained_source_identity", device="0")
        refuse("actual_retained_source_identity", inode="0")
        refuse("actual_retained_source_bytes", binary_sha256="0")
        with mock.patch.object(owner.os, "geteuid", return_value=os.geteuid() + 1):
            refuse("actual_retained_source_identity")
        binary.chmod(0o600)
        refuse("actual_retained_source_identity")
        binary.chmod(0o700)
        os.link(binary, self.root / "second")
        refuse("actual_retained_source_identity")

    def test_a_refused_retention_closes_its_descriptor(self):
        binary = self.root / "bin"
        binary.write_bytes(b"x")
        opened = []
        real = os.open

        def record(*arguments):
            opened.append(real(*arguments))
            return opened[-1]

        with mock.patch.object(owner.os, "open", record):
            self.refuses(
                "actual_retained_source_identity",
                owner.retained_source,
                binary,
                {"device": "0", "inode": "0"},
            )
        with self.assertRaises(OSError):
            os.fstat(opened[0])


class Request:
    """A recording HTTP request handed to the registry."""

    def __init__(self, path, headers=None, port=5, received=b""):
        self.path, self.headers = path, headers or {}
        self.client_address = ("127.0.0.1", port)
        self.sent, self.wfile = [], io.BytesIO()
        self.connection = mock.Mock()
        self.connection.recv.side_effect = received if isinstance(received, BaseException) else None
        self.connection.recv.return_value = received

    def send_response(self, status):
        self.sent.append(("status", status))

    def send_header(self, name, value):
        self.sent.append((name, value))

    def end_headers(self):
        pass

    def send_error(self, status):
        self.sent.append(("error", status))


class RegistryTests(unittest.TestCase):
    def registry(self):
        handler = type("Handler", (), {})
        fixture = SimpleNamespace(
            lock=threading.Lock(),
            records=[],
            routes={5: "first"},
            host="h.test",
            origin_port=9,
            ports={"first": 1, "second": 2, "refused": 3},
            servers=[SimpleNamespace(RequestHandlerClass=handler)],
        )
        return owner.Registry(fixture), handler, fixture

    def blob(self):
        return "sha256:" + "a" * 64

    def receive(self, registry, request, head=False):
        registry.receive(request, head)
        return dict((k, v) for k, v in request.sent), request.wfile.getvalue()

    def test_the_handler_dispatches_get_and_head(self):
        registry, handler, fixture = self.registry()
        handler.do_GET(Request("/a"))
        handler.do_HEAD(Request("/b", port=6))
        self.assertEqual(
            fixture.records,
            [
                {"event": "origin", "route": "first", "path": "/a", "method": "GET"},
                {"event": "origin", "route": "direct", "path": "/b", "method": "HEAD"},
            ],
        )

    def test_manifest_redirects_then_serves_each_model(self):
        registry, _, _ = self.registry()
        registry.manifest, registry.cancel_manifest = b"good", b"cancel"
        path = "/v2/library/native-pulled/manifests/latest"
        headers, body = self.receive(registry, Request(path))
        self.assertEqual(headers["status"], 302)
        self.assertEqual(headers["Location"], f"https://h.test:9{path}?native=manifest")
        self.assertEqual(
            (headers["Content-Length"], headers["Connection"], body), ("0", "close", b"")
        )
        for model, expected in (("native-pulled", b"good"), ("native-cancel", b"cancel")):
            request = Request(f"/v2/library/{model}/manifests/latest?native=manifest")
            headers, body = self.receive(registry, request)
            self.assertEqual(body, expected)
            self.assertEqual(
                headers,
                {
                    "status": 200,
                    "Content-Type": "application/vnd.docker.distribution.manifest.v2+json",
                    "Content-Length": str(len(expected)),
                    "Connection": "close",
                },
            )
            self.assertTrue(request.close_connection)
        headers, body = self.receive(registry, Request(path + "?native=manifest"), head=True)
        self.assertEqual(body, b"")
        registry.manifest = None
        with self.assertRaisesRegex(RuntimeError, "peer_model_not_ready"):
            registry.receive(Request(path + "?native=manifest"), False)

    def test_unknown_paths_and_blobs_are_not_found(self):
        registry, _, _ = self.registry()
        for path in (
            "/x",
            f"/v2/library/native-pulled/blobs/{self.blob()}",
            "/v2/library/other/manifests/latest",
            "/v2/library/native-pulled/manifests/latest?q",
        ):
            headers, _ = self.receive(registry, Request(path))
            self.assertEqual(headers, {"error": 404}, path)

    def test_blob_ranges(self):
        registry, _, _ = self.registry()
        registry.blobs = {self.blob(): b"0123456789"}
        path = f"/v2/library/native-cancel/blobs/{self.blob()}"
        headers, body = self.receive(registry, Request(path))
        self.assertEqual(body, b"0123456789")
        self.assertEqual(
            headers,
            {
                "status": 200,
                "Content-Length": "10",
                "Content-Type": "application/octet-stream",
                "Location": f"https://h.test:9{path}?native=blob",
                "Connection": "close",
            },
        )
        for bounds, expected in (
            ("bytes=0-0", b"0"),
            ("bytes=2-9", b"23456789"),
            ("bytes=3-3", b"3"),
        ):
            headers, body = self.receive(registry, Request(path, {"Range": bounds}))
            self.assertEqual((headers["status"], body), (206, expected))
            start, end = bounds[6:].split("-")
            self.assertEqual(headers["Content-Range"], f"bytes {start}-{end}/10")
        for bounds in ("bytes=0-10", "bytes=5-4", "bytes=a-1", "bytes=1-"):
            headers, body = self.receive(registry, Request(path, {"Range": bounds}))
            self.assertEqual((headers, body), ({"error": 416}, b""), bounds)
        headers, body = self.receive(registry, Request(path), head=True)
        self.assertEqual((headers["status"], body), (200, b""))

    def test_the_held_blob_sends_a_prefix_and_waits_for_the_peer_to_close(self):
        registry, _, fixture = self.registry()
        data = bytes(range(256)) * 10
        registry.blobs, registry.held_digest = {self.blob(): data}, self.blob()
        path = f"/v2/library/native-cancel/blobs/{self.blob()}"
        import ssl

        for received, closed in (
            (b"", True),
            (b"x", False),
            (ConnectionResetError(), True),
            (ssl.SSLEOFError(), True),
            (TimeoutError(), False),
        ):
            request = Request(path, {"Range": "bytes=10-2000"}, received=received)
            _, body = self.receive(registry, request)
            self.assertEqual(body, data[10:1034])
            request.connection.settimeout.assert_called_once_with(15)
            self.assertEqual(fixture.records[-1], {"event": "held_closed", "closed": closed})
        for head, headers in ((False, {}), (True, {"Range": "bytes=0-5"})):
            request = Request(path, headers)
            _, body = self.receive(registry, request, head=head)
            self.assertEqual(body, b"" if head else data)
            request.connection.recv.assert_not_called()

    def test_model_substitution_and_pac_routes(self):
        registry, _, _ = self.registry()
        original = b"g" * 51072
        sha = hashlib.sha256(original).hexdigest()
        digest = "sha256:" + sha
        manifest = json.dumps(
            {
                "layers": [
                    {"mediaType": "other", "digest": "x"},
                    {"mediaType": "application/vnd.ollama.image.model", "digest": digest},
                ]
            }
        ).encode()
        with mock.patch.object(owner, "GGUF_SHA256", sha):
            registry.set_model(manifest, {digest: original})
        changed = original[:-1] + bytes([original[-1] ^ 1])
        held = "sha256:" + hashlib.sha256(changed).hexdigest()
        self.assertEqual(
            (registry.held_digest, registry.blobs[held], registry.manifest),
            (held, changed, manifest),
        )
        self.assertEqual(json.loads(registry.cancel_manifest)["layers"][1]["digest"], held)
        self.assertNotIn(b" ", registry.cancel_manifest)
        script = registry.pac()
        for wrong in (original[:-1], b"h" * 51072):
            with (
                mock.patch.object(owner, "GGUF_SHA256", sha),
                self.assertRaisesRegex(RuntimeError, "actual_model_bytes"),
            ):
                registry.set_model(manifest, {digest: wrong})
        for layers in ([], json.loads(manifest)["layers"][1:] * 2):
            with self.assertRaisesRegex(RuntimeError, "actual_model_layer"):
                registry.set_model(json.dumps({"layers": layers}).encode(), {})
        base = "https://h.test:9/v2/library/"
        for model in ("native-pulled", "native-cancel"):
            for url, route in (
                (f"{model}/manifests/latest", "PROXY 127.0.0.1:1"),
                (f"{model}/manifests/latest?native=manifest", "PROXY 127.0.0.1:2"),
                (f"{model}/blobs/{held}", "PROXY 127.0.0.1:3; PROXY 127.0.0.1:2"),
                (f"{model}/blobs/{held}?native=blob", "PROXY 127.0.0.1:2"),
            ):
                self.assertIn(f'if (url == "{base}{url}") return "{route}";', script)
        self.assertTrue(script.startswith("function FindProxyForURL(url, host) { if (url == "))
        self.assertTrue(script.endswith(' return "PROXY 127.0.0.1:3"; }'))


if __name__ == "__main__":
    unittest.main()
