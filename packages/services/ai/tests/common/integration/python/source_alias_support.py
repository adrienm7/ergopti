# packages/services/ai/tests/common/integration/python/source_alias_support.py

"""Load the source alias owner and hold the layout its mutation tests share."""

import contextlib
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch


SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[4] / "src"
)


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        specification.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


ALIASES = load(
    "source_alias_mutation_subject",
    SOURCE_ROOT / "common/adapters/python/managed_source_alias.py",
)


STAT_FIELDS = (
    "st_dev",
    "st_ino",
    "st_uid",
    "st_mode",
    "st_nlink",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
)


def altered(value, **changes):
    fields = {name: getattr(value, name) for name in STAT_FIELDS}
    fields.update(changes)
    return SimpleNamespace(**fields)


@contextlib.contextmanager
def foreign_fstat(inode, *, skip=0, **changes):
    """Report different metadata for one inode, after ``skip`` truthful reads."""
    actual = os.fstat
    seen = []

    def fake(descriptor):
        value = actual(descriptor)
        if value.st_ino != inode:
            return value
        seen.append(descriptor)
        return value if len(seen) <= skip else altered(value, **changes)

    with patch.object(os, "fstat", fake):
        yield


@contextlib.contextmanager
def foreign_stat(wanted, *, times=None):
    """Report another inode for one named lookup, at most ``times`` times."""
    actual = os.stat
    seen = []

    def fake(path, *arguments, **options):
        value = actual(path, *arguments, **options)
        if str(path) == str(wanted) and (times is None or len(seen) < times):
            seen.append(path)
            return altered(value, st_ino=value.st_ino + 1)
        return value

    with patch.object(os, "stat", fake):
        yield


@contextlib.contextmanager
def root_swapped_for_link(root, moved):
    """Move ``root`` aside and leave a link to it just after it is first opened."""
    actual = os.open

    def fake(path, *arguments, **options):
        descriptor = actual(path, *arguments, **options)
        if str(path) == str(root) and not moved.exists():
            root.rename(moved)
            root.symlink_to(moved)
        return descriptor

    with patch.object(os, "open", fake):
        yield


def buried_runtime(anchor):
    """Name a runtime below ``anchor`` through a link that hides one level too many.

    The climb from the returned path to the anchor takes one step more than the
    path has parts.
    """
    link = anchor / "link"
    deep = anchor.joinpath(*(["d"] * len((link / "runtime").parts)))
    deep.mkdir(mode=0o755, parents=True)
    for directory in (deep, *deep.parents):
        if directory == anchor:
            break
        directory.chmod(0o755)
    link.symlink_to(deep)
    return link / "runtime"


class Refusals(unittest.TestCase):
    def assert_refusal(self, reason, operation, *arguments, **options):
        with self.assertRaises(ALIASES.AliasRefusal) as caught:
            operation(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class Layout(Refusals):
    content = b"independent executable bytes"
    nonce = "0123456789abcdef0123456789abcdef"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.anchor = Path(temporary.name).resolve()
        self.anchor.chmod(0o700)
        self.build(self.anchor / "runtime")

    def build(self, root, *, anchor=None, content=None):
        content = self.content if content is None else content
        self.anchor_used = self.anchor if anchor is None else anchor
        self.root = root
        root.mkdir(mode=0o755, parents=True, exist_ok=True)
        root.chmod(0o755 if self.anchor_used != root else 0o700)
        self.binary = root / "ollama"
        self.binary.write_bytes(content)
        self.binary.chmod(0o755)
        self.image = root / (".ergopti-image-" + self.nonce)
        os.link(self.binary, self.image)
        self.lease = root / (".ergopti-lease-" + self.nonce)
        self.lease.mkdir(mode=0o700)
        self.fingerprint = hashlib.sha256(content).hexdigest()
        self.proof = {"version": 1, "nonce": self.nonce, "binary_sha256": self.fingerprint}
        for stem, path in (
            ("directory", root),
            ("ancestor", self.anchor_used),
            ("lease", self.lease),
        ):
            self.proof[stem + "_device"] = str(path.stat().st_dev)
            self.proof[stem + "_inode"] = str(path.stat().st_ino)
        self.source = {
            "device": str(self.binary.stat().st_dev),
            "inode": str(self.binary.stat().st_ino),
        }
        self.marker = self.lease / "source.json"
        self.write_marker()

    def write_marker(self):
        self.marker.write_bytes(
            json.dumps(self.proof | self.source, sort_keys=True, separators=(",", ":")).encode()
        )
        self.marker.chmod(0o600)

    def context(self, **options):
        context = ALIASES.AliasContext(
            options.get("root", self.root),
            options.get("proof", self.proof),
            options.get("source_identity", self.source),
            options.get("fingerprint", self.fingerprint),
            progress=options.get("progress", lambda: None),
        )
        self.addCleanup(self.discard, context)
        return context

    def discard(self, context):
        with contextlib.suppress(ALIASES.AliasRefusal):
            context.close()

    def refused(self, **options):
        return self.assert_refusal("admission", self.context, **options)

    def assert_admitted(self):
        context = self.context()
        context.validate()
        context.close()

    @contextlib.contextmanager
    def opened(self):
        """Record every descriptor the module opens with the name it used."""
        actual = os.open
        records = []

        def fake(path, *arguments, **options):
            descriptor = actual(path, *arguments, **options)
            records.append((str(path), descriptor))
            return descriptor

        with patch.object(os, "open", fake):
            yield records

    def assert_all_closed(self, records):
        self.assertGreater(len(records), 0)
        for _, descriptor in records:
            with self.assertRaises(OSError):
                os.fstat(descriptor)
