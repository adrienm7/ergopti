# tools/build/remap-runtime/tests/patch/remap_runtime_patch_mutation_support.py
"""Shared harness for the namespace-patch tests: subject, fixtures and clock.

The real originals are not vendored, so the pins that name them are replaced by
the digests of the reduced fixtures. The released digests themselves are checked
separately, against the table computed from the upstream checkout.
"""

import contextlib
import hashlib
import importlib.util
from pathlib import Path
import sys
import time
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_anchor_mutation_support import ORIGINALS  # noqa: E402

SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_patch_mutation_subject",
    Path(__file__).parents[2] / "remap_runtime_patch.py",
)
SUBJECT = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = SUBJECT
SPEC.loader.exec_module(SUBJECT)

# The stand-in for any upstream step out of a folder.
UP = "../"


def tail(path):
    return ":".join(path.split("/")[-2:])


def keyed(mapping):
    """Name each file as the fixtures and digest tables do."""
    return {tail(path): value for path, value in mapping.items()}


def upstream(name):
    """The full path the module gives the upstream file called `name`."""
    rows = (*SUBJECT.PARENT_PREIMAGES, SUBJECT.PARENT_LIFECYCLE_PREIMAGE)
    return next(path for path, _ in rows if tail(path) == name)


LIFECYCLE = SUBJECT.PARENT_LIFECYCLE_PREIMAGE[0]
RUNTIME = upstream("src:runtime.cpp")
FIXTURES = {path: ORIGINALS[tail(path)] for path, _ in SUBJECT.PARENT_PREIMAGES}
FIXTURES[LIFECYCLE] = b"// the whole lifecycle file is replaced\n"


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def repin(rows):
    return tuple((path, sha256(FIXTURES[path])) for path, _ in rows)


@contextlib.contextmanager
def pinned_to_fixtures():
    """Admit the reduced fixtures in place of the released originals."""
    with mock.patch.multiple(
        SUBJECT,
        PREIMAGES=repin(SUBJECT.PREIMAGES),
        HEADLESS_PREIMAGES=repin(SUBJECT.HEADLESS_PREIMAGES),
        PARENT_PREIMAGES=repin(SUBJECT.PARENT_PREIMAGES),
        PARENT_LIFECYCLE_PREIMAGE=repin((SUBJECT.PARENT_LIFECYCLE_PREIMAGE,))[0],
    ):
        yield


def originals(rows):
    return {path: FIXTURES[path] for path, _ in rows}


def soon():
    return time.monotonic() + 120


def owned_headers():
    """The headers the parent stage admits: the rendered identity and two sources."""
    here = Path(__file__).parents[2]
    identity, *written = (path for path, _ in SUBJECT.PARENT_HEADER_PREIMAGES)
    headers = {identity: SUBJECT.render_identity_header(soon())}
    for path in written:
        headers[path] = (here / Path(path).name).read_bytes()
    return headers


class Clock:
    """A monotonic clock a test expires at the exact moment it chooses."""

    deadline = 100.0

    def __init__(self):
        self.now = 1.0
        self.events = []

    def expire(self):
        self.now = self.deadline + 1

    def monotonic(self):
        self.events.append("clock")
        return self.now

    @contextlib.contextmanager
    def installed(self):
        with mock.patch.object(SUBJECT, "time", SimpleNamespace(monotonic=self.monotonic)):
            yield self
