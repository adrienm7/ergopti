# packages/services/ai/tests/common/integration/python/operation_authority_values_support.py

"""Load the operation authority and hold the helpers of its value and pinned-file tests."""

import importlib.util
import os
from pathlib import Path
import stat
from types import SimpleNamespace
from unittest.mock import patch


SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_operation_authority.py"
)


SPEC = importlib.util.spec_from_file_location("operation_authority_values_under_test", SOURCE)


AUTHORITY = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(AUTHORITY)


Refusal = AUTHORITY.AuthorityRefusal


LIMIT = 16384


HEX = "0123456789abcdef"


def after(name, action):
    """Run one real OS call of the module, then ``action`` once, after its first use."""
    real, pending = getattr(os, name), [action]

    def wrapped(*arguments, **options):
        result = real(*arguments, **options)
        if pending:
            pending.pop()()
        return result

    return patch.object(os, name, wrapped)


def open_descriptors():
    """The live descriptors; the one that lists them is closed again when checked."""
    live = set()
    for name in os.listdir("/dev/fd"):
        try:
            os.fstat(int(name))
        except OSError:
            continue
        live.add(int(name))
    return live


def status(**changes):
    value = {
        "st_dev": 11,
        "st_ino": 12,
        "st_uid": os.geteuid(),
        "st_nlink": 1,
        "st_mode": stat.S_IFREG | 0o600,
        "st_size": 13,
        "st_mtime_ns": 14,
        "st_ctime_ns": 15,
    }
    value.update(changes)
    return SimpleNamespace(**value)


def alias(**changes):
    value = {
        "version": 1,
        "nonce": HEX * 2,
        "directory_device": "1",
        "directory_inode": "2",
        "ancestor_device": "3",
        "ancestor_inode": "4",
        "lease_device": "5",
        "lease_inode": "6",
        "binary_sha256": HEX * 4,
    }
    value.update(changes)
    return value
