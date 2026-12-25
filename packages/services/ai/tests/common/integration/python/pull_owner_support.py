# packages/services/ai/tests/common/integration/python/pull_owner_support.py

"""Load the pull owner and fake the daemon its mutation tests drive."""

import hashlib
import hmac
import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch


SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_pull.py"
)


SPEC = importlib.util.spec_from_file_location("ollama_pull_owner_under_test", SOURCE)


PULL = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(PULL)


Refusal = PULL.POLICY.RuntimeRefusal


ADMISSION = "/api/ergopti-native-http-admission"


EXECUTABLE = "/opt/ergopti/ollama"


IDLE = 17


LIMIT = 4096


TOKEN = "0f" * 32


SESSION = {
    "version": 1,
    "token": TOKEN,
    "source_commit": "a1" * 20,
    "binary_sha256": "b2" * 32,
    "asset_sha256": "c3" * 32,
    "device": "16777220",
    "inode": "42",
    "port": "11434",
}


LISTENER = {"pid": 321, "device": "16777220", "inode": "42"}


class Response:
    """One native response: chunks, then an optional failure, then the end."""

    def __init__(self, chunks, headers=(), status=200, listener=LISTENER, failure=None):
        self.chunks, self.headers, self.status = list(chunks), headers, status
        self.listener, self.failure = listener, failure
        self.reads = self.closed = 0

    def __enter__(self):
        return self

    def __exit__(self, *details):
        self.closed += 1

    def read(self):
        self.reads += 1
        if self.chunks:
            return self.chunks.pop(0)
        if self.failure is not None:
            raise self.failure
        return b""


class Daemon:
    """Both native ports; receipts are signed for the challenge just received."""

    def __init__(self):
        self.discovered, self.requests, self.responses = [], [], []
        self.pull = Response([b'{"status":"success"}\n'])
        self.receipt = {}
        self.listener = LISTENER

    def discover(self, *arguments):
        self.discovered.append(arguments)
        return self.listener

    def open_request(self, *arguments):
        self.requests.append(arguments)
        if arguments[5] == "POST":
            response = self.pull
        else:
            response = self.sign(dict(arguments[7]))
        if isinstance(response, BaseException):
            raise response
        self.responses.append(response)
        return response

    def document(self, headers):
        value = {
            "version": 1,
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "pid": 321,
            **{name: SESSION[name] for name in SESSION if name not in ("version", "token")},
            "lease_id": hashlib.sha256(TOKEN.encode()).hexdigest(),
        }
        if "X-Ergopti-Native-Operation" in headers:
            value.update(
                operation_id=headers["X-Ergopti-Native-Operation"],
                operation_state="active",
                native_helpers=0,
                background_downloads=0,
            )
        return value

    def sign(self, headers):
        options = dict(self.receipt)
        state = options.pop("state", None)
        value = self.document(headers)
        if state is not None:
            value["operation_state"] = state
        payload = json.dumps(value).encode()
        challenge = headers["X-Ergopti-Native-Challenge"].encode()
        proof = hmac.new(
            TOKEN.encode(),
            b"ERGOPTI_NATIVE_RESPONSE_V1\n" + challenge + b"\n" + payload,
            hashlib.sha256,
        ).hexdigest()
        self.size = len(payload)
        chunks = [payload[:10], payload[10:], *options.pop("extra", ())]
        return Response(chunks, [("X-Ergopti-Native-Proof", proof)], **options)


def clock(*readings):
    """A monotonic clock that returns each reading once."""
    return patch.object(
        PULL, "time", SimpleNamespace(monotonic=lambda values=iter(readings): next(values))
    )


class OwnerCase(unittest.TestCase):
    def setUp(self):
        self.daemon = Daemon()

    def owner(self, maximum_bytes=LIMIT):
        return PULL.PullOwner(SESSION, EXECUTABLE, self.daemon, IDLE, maximum_bytes)

    def admitted(self, maximum_bytes=LIMIT):
        owner = self.owner()
        owner.admit(30)
        owner.maximum_bytes = maximum_bytes
        self.daemon.requests.clear()
        self.daemon.responses.clear()
        return owner

    def refuse(self, reason, function, *arguments, **options):
        with self.assertRaises(Refusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
