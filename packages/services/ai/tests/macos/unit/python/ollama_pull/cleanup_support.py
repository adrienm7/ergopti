# packages/services/ai/tests/macos/unit/python/ollama_pull/cleanup_support.py

"""Load the cleanup owner and hold the constants of its tests."""

import os

from mounted_source import load_source


# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_cleanup"


CLEANUP = load_source(NAME, "mutation_cleanup")


AUTH = CLEANUP.AUTH


REFUSAL = AUTH.AuthorityRefusal


NONCE, ORIGINAL = "n" * 36, "o" * 36


OPERATION = "1" * 32


BOOT = "01234567-89ab-cdef-0123-456789abcdef"


ADMISSION = "/api/ergopti-native-http-admission"


STARTED = 1_000_000_000_000


RETIREMENT_MS = 5000


DEADLINE = STARTED + RETIREMENT_MS * 1_000_000


# ==============================
# ===== 3) Handoff fixture =====
# ==============================

LISTENER = {
    "pid": 4321,
    "uid": os.geteuid(),
    "start_seconds": "10",
    "start_microseconds": "20",
    "device": "7",
    "inode": "8",
}


SESSION = {
    "version": 1,
    "token": "a" * 64,
    "source_commit": "b" * 40,
    "binary_sha256": "c" * 64,
    "asset_sha256": "d" * 64,
    "device": "7",
    "inode": "8",
    "port": "11434",
}
