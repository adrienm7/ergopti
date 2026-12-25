# packages/services/ai/tests/macos/unit/python/bootstrap_http/network_check_support.py

"""Hold the fake bootstrap the network check tests run against."""

import unittest
from unittest import mock

import managed_bootstrap_tree as fixture

from managed_bootstrap_tree import Requests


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
# ===== Model pull =====
# ======================

DIGEST = "sha256:" + "cd" * 32


BLOB_URL = f"{REGISTRY}/v2/library/tiny/blobs/{DIGEST}"


MANIFEST_PASS = "step blob_manifest pass http_200"


SERVED = "step blob_host pass registry_served"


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
