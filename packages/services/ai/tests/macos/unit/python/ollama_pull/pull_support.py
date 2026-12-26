# packages/services/ai/tests/macos/unit/python/ollama_pull/pull_support.py

"""Load the pull owner and hold the clock and constants of its tests."""

from pathlib import Path
import tempfile

from mounted_source import load_source


# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_pull"


PULL = load_source(NAME, "mutation_pull")


REFUSAL = PULL.POLICY.RuntimeRefusal


SESSION_REFUSAL = PULL.SESSIONS.POLICY.RuntimeRefusal


RUNTIME_REFUSAL = PULL.RUNTIME.POLICY.RuntimeRefusal


NONCE = "12345678-1234-1234-1234-123456789012"


REFUSED_PREFIX = "Managed Ollama pull admission refused: "


class Time:
    """A monotonic clock that only `sleep` and the test advance."""

    def __init__(self, now=1000.0):
        self.now, self.sleeps = now, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


def temporary_directory(test):
    temporary = tempfile.TemporaryDirectory()
    test.addCleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


def refusal_proof(status):
    return {
        "version": 1,
        "nonce": NONCE,
        "state": "retired",
        "worker_status": status,
        "source_admitted": False,
        "listener_bound": False,
        "request_reaped": True,
        "daemon_operation_retired": True,
        "operation": "",
        "source_commit": "",
        "binary_sha256": "",
        "asset_sha256": "",
    }
