# packages/services/ai/tests/macos/unit/python/bootstrap_http/bootstrap_download_support.py

"""Hold the fixtures of the bootstrap download tests."""

import hashlib
import unittest

import managed_bootstrap_tree as fixture

from managed_bootstrap_tree import Requests


URL = "https://origin.example/a/file"


PAYLOAD = b"0123456789"


DIGEST = hashlib.sha256(PAYLOAD).hexdigest()


IDENTITY = ("Accept-Encoding", "identity")


class BootstrapCase(unittest.TestCase):
    def setUp(self):
        fixture.isolate(self)
        self.module = self.tree.load()
        self.clock = fixture.use_clock(self, self.module)
        self.output = self.tree.root / "asset"

    def failure(self, reason):
        return self.module.BootstrapFailure(reason)

    def refuses(self, reason, call, *args, **kwargs):
        with self.assertRaises(self.module.BootstrapFailure) as caught:
            call(*args, **kwargs)
        self.assertEqual(caught.exception.reason, reason)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


# =====================
# ===== Downloads =====
# =====================


class DownloadCase(BootstrapCase):
    def receive(self, *answers, **overrides):
        self.requests = Requests(*answers)
        parameters = dict(
            url=URL,
            output=self.output,
            digest=DIGEST,
            size=len(PAYLOAD),
            deadline=200.0,
            idle_timeout=7,
            request=self.requests,
            wait=self.clock.wait,
        )
        return self.module.download(**parameters | overrides)

    def refused(self, reason, *answers, **overrides):
        failure = self.refuses(reason, self.receive, *answers, **overrides)
        self.assertFalse(self.output.exists())
        return failure

    def ranges(self):
        """The Range header of each request, or None."""
        return [dict(options["headers"]).get("Range") for options in self.requests.options]
