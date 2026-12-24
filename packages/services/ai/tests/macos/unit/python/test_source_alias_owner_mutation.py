# tests/macos/unit/python/test_source_alias_owner_mutation.py
"""Behavioural controls for source-alias acquisition and exact retirement, on POSIX."""

import contextlib
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[4] / "src"
)


def load_subject():
    """The adapter names its shared policy by the mounted driver layout."""
    actual = importlib.util.spec_from_file_location
    subject = (SOURCE_ROOT / "macos/adapters/source_alias_owner.py").resolve()
    mounted = subject.parents[3] / "_shared/ai/adapters/python"

    def locate(name, location, *arguments, **options):
        location = Path(location)
        if location.parent == mounted:
            location = SOURCE_ROOT / "common/adapters/python" / location.name
        return actual(name, location, *arguments, **options)

    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        with patch.object(importlib.util, "spec_from_file_location", locate):
            specification = importlib.util.spec_from_file_location(
                "source_alias_owner_mutation_subject",
                SOURCE_ROOT / "macos/adapters/source_alias_owner.py",
            )
            module = importlib.util.module_from_spec(specification)
            specification.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


OWNER = load_subject()
REFUSAL = OWNER.POLICY.AliasRefusal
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
def foreign_fstat(wanted, **changes):
    """Report different metadata for the descriptors ``wanted`` selects."""
    actual = os.fstat

    def fake(descriptor):
        value = actual(descriptor)
        return altered(value, **changes) if wanted(descriptor, value) else value

    with patch.object(os, "fstat", fake):
        yield


class Layout(unittest.TestCase):
    content = b"independent executable bytes"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.anchor = Path(temporary.name).resolve()
        self.anchor.chmod(0o700)
        self.registered = None
        self.build(self.anchor / "runtime")

    def build(self, root, *, content=None, mode=0o755):
        content = self.content if content is None else content
        self.root = root
        root.mkdir(mode=0o755, parents=True)
        root.chmod(mode)
        self.binary = root / "ollama"
        self.binary.write_bytes(content)
        self.binary.chmod(0o755)
        self.fingerprint = hashlib.sha256(content).hexdigest()
        self.source = self.open_source(self.binary)
        value = os.fstat(self.source)
        self.identity = {"device": str(value.st_dev), "inode": str(value.st_ino)}

    def open_source(self, path, flags=os.O_RDONLY):
        descriptor = os.open(path, flags | os.O_CLOEXEC)
        self.addCleanup(os.close, descriptor)
        return descriptor

    def register(self, value):
        self.registered = value
        self.addCleanup(self.discard, value)

    def discard(self, value):
        for descriptor in tuple(value._fds.values()):
            with contextlib.suppress(OSError):
                os.close(descriptor)
        value._fds.clear()

    def acquire(self, **options):
        return OWNER.AliasOwner.acquire(
            options.get("root", self.root),
            options.get("source", self.source),
            options.get("identity", self.identity),
            options.get("fingerprint", self.fingerprint),
            register=options.get("register", self.register),
            progress=options.get("progress", lambda: None),
        )

    def names(self):
        return sorted(path.name for path in self.root.iterdir())

    def refused(self, reason="admission", **options):
        with self.assertRaises(REFUSAL) as caught:
            self.acquire(**options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def assert_clean(self):
        self.assertEqual(self.names(), ["ollama"])
        self.assertEqual(self.registered._fds, {})

    def refused_before_the_lease(self, **options):
        with patch.object(os, "mkdir", wraps=os.mkdir) as mkdir:
            self.refused(**options)
        mkdir.assert_not_called()
        self.assert_clean()

    def assert_refusal(self, reason, operation, *arguments):
        with self.assertRaises(REFUSAL) as caught:
            operation(*arguments)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class Acquisition(Layout):
    def test_published_proof_marker_and_names_describe_the_real_objects(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        synced = []
        actual = os.fsync

        def fsync(descriptor):
            synced.append(os.fstat(descriptor).st_ino)
            actual(descriptor)

        with patch.object(os, "fsync", fsync):
            alias = self.acquire()
        self.assertIs(alias, self.registered)
        self.assertRegex(alias.nonce, r"\A[0-9a-f]{32}\Z")
        image = self.root / (".ergopti-image-" + alias.nonce)
        lease = self.root / (".ergopti-lease-" + alias.nonce)
        marker = lease / "source.json"
        expected = {
            "version": 1,
            "nonce": alias.nonce,
            "binary_sha256": self.fingerprint,
            "directory_device": str(self.root.stat().st_dev),
            "directory_inode": str(self.root.stat().st_ino),
            "ancestor_device": str(self.anchor.stat().st_dev),
            "ancestor_inode": str(self.anchor.stat().st_ino),
            "lease_device": str(lease.stat().st_dev),
            "lease_inode": str(lease.stat().st_ino),
        }
        self.assertEqual(alias.proof, expected)
        self.assertEqual(
            marker.read_bytes(),
            json.dumps(expected | self.identity, sort_keys=True, separators=(",", ":")).encode(),
        )
        self.assertEqual(stat.S_IMODE(marker.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(lease.stat().st_mode), 0o700)
        self.assertEqual(image.stat().st_ino, self.binary.stat().st_ino)
        self.assertEqual(synced, [marker.stat().st_ino])
        self.assertEqual(alias.executable, image)
        with alias.context() as context:
            self.assertEqual(context.proof, expected)
            self.assertEqual(context.root, self.root)

    def test_executable_is_the_physical_spelling(self):
        link = self.anchor / "link"
        link.symlink_to(self.anchor)
        alias = self.acquire(root=link / "runtime")
        self.assertEqual(alias.executable, self.root / alias.image_name)
        link.unlink()
        with self.assertRaises(FileNotFoundError):
            _ = alias.executable

    def test_identity_is_copied_from_the_caller(self):
        identity = dict(self.identity)
        alias = self.acquire(identity=identity)
        identity["inode"] = "1"
        self.assertEqual(alias.identity, self.identity)

    def test_two_acquisitions_use_distinct_names(self):
        first = self.acquire()
        first.retire()
        self.assertNotEqual(self.acquire().nonce, first.nonce)

    def test_private_root_anchors_itself(self):
        self.build(self.anchor / "private", mode=0o700)
        alias = self.acquire()
        self.assertEqual(alias.proof["ancestor_inode"], str(self.root.stat().st_ino))

    def test_nearest_private_ancestor_is_recorded(self):
        middle = self.anchor / "private"
        self.build(middle / "public" / "runtime")
        middle.chmod(0o700)
        (middle / "public").chmod(0o755)
        alias = self.acquire()
        self.assertEqual(alias.proof["ancestor_inode"], str(middle.stat().st_ino))

    def test_large_binary_is_fully_hashed(self):
        content = b"".join(index.to_bytes(4, "big") for index in range(50000))
        self.build(self.anchor / "large", content=content)
        self.assertEqual(self.acquire().proof["binary_sha256"], hashlib.sha256(content).hexdigest())

    def test_unready_alias_has_no_executable_or_binding(self):
        def register(value):
            self.register(value)
            self.assert_refusal("state", value.bind_operation, object())
            self.assert_refusal("state", lambda: value.executable)

        self.acquire(register=register)

    def test_operation_binds_once(self):
        alias = self.acquire()
        operation = SimpleNamespace(physically_retired=True)
        alias.bind_operation(operation)
        self.assertIs(alias._operation, operation)
        self.assert_refusal("state", alias.bind_operation, operation)


class Refused(Layout):
    def test_relative_root_and_missing_progress_open_nothing(self):
        previous = os.getcwd()
        os.chdir(self.anchor)
        try:
            for options in ({"root": "runtime"}, {"progress": None}):
                with self.subTest(options=options):
                    self.refused_before_the_lease(**options)
        finally:
            os.chdir(previous)

    def test_writable_root_creates_no_private_name(self):
        for mode in (0o775, 0o757):
            self.root.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.refused_before_the_lease()

    def test_foreign_or_non_directory_root_refuses(self):
        inode = self.root.stat().st_ino
        for changes in ({"st_uid": os.geteuid() + 1}, {"st_mode": stat.S_IFREG | 0o755}):
            with self.subTest(changes=changes):
                with foreign_fstat(lambda _, value: value.st_ino == inode, **changes):
                    self.refused_before_the_lease()

    def test_root_that_is_a_file_is_refused_by_the_open(self):
        with self.assertRaises(NotADirectoryError):
            self.acquire(root=self.binary)

    def test_root_replaced_under_its_name_refuses(self):
        actual = os.stat
        seen = []

        def fake(path, *arguments, **options):
            value = actual(path, *arguments, **options)
            if str(path) == str(self.root) and not seen:
                seen.append(path)
                return altered(value, st_ino=value.st_ino + 1)
            return value

        with patch.object(os, "stat", fake):
            self.refused_before_the_lease()

    def test_no_private_ancestor_refuses_at_the_filesystem_root(self):
        actual_fstat, actual_open = os.fstat, os.open
        parents = []

        def public(descriptor):
            value = actual_fstat(descriptor)
            if stat.S_ISDIR(value.st_mode):
                return altered(value, st_uid=os.geteuid(), st_mode=stat.S_IFDIR | 0o755)
            return value

        def counted(path, *arguments, **options):
            if path == "..":
                parents.append(path)
            return actual_open(path, *arguments, **options)

        with patch.object(os, "fstat", public), patch.object(os, "open", counted):
            self.refused_before_the_lease()
        self.assertEqual(len(parents), len(self.root.parts))

    def test_source_descriptor_requirements(self):
        inode = self.binary.stat().st_ino

        def source(descriptor, _):
            return descriptor == self.source

        for changes in (
            {"st_uid": os.geteuid() + 1},
            {"st_mode": stat.S_IFCHR | 0o755},
            {"st_mode": stat.S_IFREG | 0o775},
            {"st_mode": stat.S_IFREG | 0o757},
            {"st_mode": stat.S_IFREG | 0o644},
            {"st_nlink": 2},
            {"st_nlink": 0},
            {"st_ino": inode + 1},
            {"st_dev": self.binary.stat().st_dev + 1},
        ):
            with self.subTest(changes=changes), foreign_fstat(source, **changes):
                self.refused_before_the_lease()

    def test_source_descriptor_must_be_read_only(self):
        for flags in (os.O_WRONLY, os.O_RDWR):
            with self.subTest(flags=flags):
                self.refused_before_the_lease(source=self.open_source(self.binary, flags))

    def test_source_identity_schema_and_limits(self):
        for identity in (
            self.identity | {"extra": "1"},
            {"device": self.identity["device"]},
            self.identity | {"device": str(2**32)},
            self.identity | {"inode": str(2**64)},
            self.identity | {"inode": "0"},
            self.identity | {"inode": str(int(self.identity["inode"]) + 1)},
        ):
            with self.subTest(identity=identity):
                self.refused_before_the_lease(identity=identity)

    def test_largest_source_identity_is_compared_with_the_original_name(self):
        identity = {"device": str(2**32 - 1), "inode": str(2**64 - 1)}
        changes = {"st_dev": 2**32 - 1, "st_ino": 2**64 - 1}
        with foreign_fstat(lambda descriptor, _: descriptor == self.source, **changes):
            with patch.object(os, "stat", wraps=os.stat) as named:
                self.refused(identity=identity)
        self.assertIn("ollama", [call.args[0] for call in named.call_args_list])

    def test_identity_beyond_the_native_widths_never_reaches_the_original_name(self):
        real = os.fstat(self.source)
        for name, field, value in (
            ("device", "st_dev", 2**32),
            ("inode", "st_ino", 2**64),
            ("inode", "st_ino", 0),
        ):
            identity = self.identity | {name: str(value)}
            changes = {"st_dev": real.st_dev, field: value}

            def source(descriptor, _):
                return descriptor == self.source

            with self.subTest(identity=identity), foreign_fstat(source, **changes):
                with patch.object(os, "stat", wraps=os.stat) as named:
                    self.refused(identity=identity)
                self.assertNotIn("ollama", [call.args[0] for call in named.call_args_list])

    def test_any_execute_bit_admits_the_source(self):
        for mode in (0o500, 0o610, 0o601):
            self.binary.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.acquire().retire()

    def test_symlinked_original_name_refuses_before_the_lease(self):
        moved = self.anchor / "original"
        self.binary.rename(moved)
        self.binary.symlink_to(moved)
        with patch.object(os, "mkdir", wraps=os.mkdir) as mkdir:
            self.refused()
        mkdir.assert_not_called()

    def test_original_swapped_for_a_symlink_is_not_followed_by_the_link(self):
        actual = os.link

        def raced(source, target, **options):
            moved = self.anchor / "original"
            self.binary.rename(moved)
            self.binary.symlink_to(moved)
            actual(source, target, **options)

        with patch.object(os, "link", raced), patch.object(os, "write") as write:
            # The linked symlink is never opened, so it stays behind as explicit debt.
            error = self.refused("operation")
        self.assertIsInstance(error.primary, OSError)
        write.assert_not_called()

    def test_existing_marker_is_never_overwritten(self):
        def progress():
            if self.registered and "image" in self.registered._fds:
                marker = self.root / self.registered.lease_name / "source.json"
                if "marker" not in self.registered._fds and not marker.exists():
                    marker.write_bytes(b"foreign")

        with self.assertRaises(REFUSAL) as caught:
            self.acquire(progress=progress)
        self.assertIsInstance(caught.exception.primary, FileExistsError)

    def test_failure_before_the_first_marker_byte_still_cleans_up(self):
        with patch.object(os, "write", side_effect=PermissionError("write")):
            with self.assertRaises(PermissionError):
                self.acquire()
        self.assert_clean()

    def test_progress_precedes_every_native_step(self):
        events = []

        def observed(name, actual):
            def call(*arguments, **options):
                events.append(name)
                return actual(*arguments, **options)

            return call

        with contextlib.ExitStack() as stack:
            for name in ("open", "mkdir", "link", "write"):
                stack.enter_context(patch.object(os, name, observed(name, getattr(os, name))))
            self.acquire(progress=lambda: events.append("progress"))
        steps = [index for index, event in enumerate(events) if event != "progress"]
        self.assertGreater(len(steps), 8)
        for index in steps:
            self.assertEqual(events[index - 1], "progress", events[index])

    def test_replaced_original_name_refuses_before_the_lease(self):
        self.binary.rename(self.anchor / "original")
        self.binary.write_bytes(self.content)
        self.binary.chmod(0o755)
        with patch.object(os, "mkdir", wraps=os.mkdir) as mkdir:
            self.refused()
        mkdir.assert_not_called()
        self.assert_clean()

    def test_foreign_lease_name_is_preserved(self):
        foreign = self.root / (".ergopti-lease-" + "a" * 32)
        foreign.mkdir()
        with patch.object(OWNER.secrets, "token_hex", return_value="a" * 32):
            with self.assertRaises(FileExistsError):
                self.acquire()
        self.assertEqual(self.names(), [foreign.name, "ollama"])

    def test_foreign_image_name_is_preserved(self):
        foreign = self.root / (".ergopti-image-" + "a" * 32)
        foreign.write_bytes(b"foreign")
        with patch.object(OWNER.secrets, "token_hex", return_value="a" * 32):
            with self.assertRaises(FileExistsError):
                self.acquire()
        self.assertEqual(foreign.read_bytes(), b"foreign")
        self.assertEqual(self.names(), [foreign.name, "ollama"])

    def test_lease_that_is_not_private_refuses(self):
        previous = os.umask(0o200)
        try:
            self.refused()
        finally:
            os.umask(previous)
        self.assert_clean()

    def test_link_count_after_linking_must_be_two(self):
        actual = os.link

        def raced(source, target, **options):
            actual(source, target, **options)
            actual(self.binary, self.anchor / "third")

        with patch.object(os, "link", raced), patch.object(os, "write") as write:
            self.refused()
        write.assert_not_called()
        self.assert_clean()

    def test_image_that_is_not_the_source_refuses(self):
        image = []
        actual = os.open

        def observed(path, *arguments, **options):
            descriptor = actual(path, *arguments, **options)
            if str(path).startswith(".ergopti-image-"):
                image.append(descriptor)
            return descriptor

        other = self.binary.stat().st_ino + 1
        with patch.object(os, "open", observed):
            with foreign_fstat(lambda descriptor, _: descriptor in image[:1], st_ino=other):
                with self.assertRaises(REFUSAL):
                    self.acquire()

    def test_wrong_fingerprint_refuses(self):
        with patch.object(os, "write") as write:
            self.refused(fingerprint="f" * 64)
        write.assert_not_called()
        self.assert_clean()

    def test_image_changed_while_hashed_refuses(self):
        def progress():
            if self.registered and "image" in self.registered._fds:
                if "marker" not in self.registered._fds:
                    os.utime(self.binary, ns=(1, 1))

        self.refused(progress=progress)
        self.assert_clean()

    def test_final_admission_refuses_a_foreign_private_name(self):
        foreign = self.root / (".ergopti-image-" + "f" * 32)
        foreign.write_bytes(b"foreign")
        self.refused()
        self.assertEqual(self.names(), [foreign.name, "ollama"])

    def test_partial_writes_still_publish_the_whole_marker(self):
        actual = os.write
        with patch.object(os, "write", lambda fd, data: actual(fd, data[:1])):
            alias = self.acquire()
        with alias.context():
            pass
        alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_stalled_write_refuses_and_removes_the_partial_marker(self):
        actual = os.write
        for stalled in (0, -1):
            calls = []

            def write(descriptor, data):
                calls.append(1)
                return actual(descriptor, data[:5]) if len(calls) < 3 else stalled

            with self.subTest(result=stalled), patch.object(os, "write", write):
                self.refused("file")
                self.assert_clean()
                self.assertEqual(len(calls), 3)

    def test_failed_cleanup_is_reported_beside_the_primary_failure(self):
        actual = os.open
        failure = PermissionError("image")

        def refused(path, *arguments, **options):
            if str(path).startswith(".ergopti-image-"):
                raise failure
            return actual(path, *arguments, **options)

        with patch.object(os, "open", refused):
            error = self.refused("operation")
        self.assertIs(error.primary, failure)
        self.assertIs(error.__cause__, failure)
        self.assertEqual(str(error.cleanup), "cleanup")
        self.assertEqual(len(self.names()), 3)


class Retirement(Layout):
    def setUp(self):
        super().setUp()
        self.alias = self.acquire()
        self.image = self.root / self.alias.image_name
        self.lease = self.root / self.alias.lease_name
        self.marker = self.lease / "source.json"
        self.complete = self.names()

    def assert_untouched(self):
        self.assert_refusal("cleanup", self.alias.retire)
        self.assertEqual(self.names(), self.complete)
        self.assertEqual([path.name for path in self.lease.iterdir()], ["source.json"])

    def test_retirement_removes_names_in_order_and_closes_descriptors(self):
        descriptors = tuple(self.alias._fds.values())
        removed = []
        actual_unlink, actual_rmdir = os.unlink, os.rmdir

        def unlink(name, **options):
            removed.append(name)
            actual_unlink(name, **options)

        def rmdir(name, **options):
            removed.append(name)
            actual_rmdir(name, **options)

        with patch.object(os, "unlink", unlink), patch.object(os, "rmdir", rmdir):
            self.alias.retire()
            self.alias.retire()
        self.assertEqual(removed, ["source.json", self.lease.name, self.image.name])
        self.assertEqual(self.names(), ["ollama"])
        for descriptor in descriptors:
            if descriptor != self.source:
                with self.assertRaises(OSError):
                    os.fstat(descriptor)

    def test_only_exact_physical_retirement_permits_deletion(self):
        operation = SimpleNamespace(physically_retired=False)
        self.alias.bind_operation(operation)
        for state in (False, None, 1):
            operation.physically_retired = state
            with self.subTest(state=state):
                self.assert_untouched()
        operation.physically_retired = True
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_replaced_names_are_preserved(self):
        for path in (self.image, self.lease, self.marker):
            moved = self.anchor / "moved"
            path.rename(moved)
            if path == self.lease:
                path.mkdir(mode=0o700)
            else:
                path.write_bytes(moved.read_bytes())
            with self.subTest(path=path.name):
                self.assert_refusal("cleanup", self.alias.retire)
                self.assertTrue(path.exists())
                self.assertTrue(self.image.exists())
                self.assertTrue(moved.exists())
            path.rmdir() if path == self.lease else path.unlink()
            moved.rename(path)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_symlinks_to_the_owned_objects_are_preserved(self):
        for path in (self.image, self.lease, self.marker):
            moved = self.anchor / "moved"
            path.rename(moved)
            path.symlink_to(moved)
            with self.subTest(path=path.name):
                self.assert_refusal("cleanup", self.alias.retire)
                self.assertTrue(path.is_symlink())
            path.unlink()
            moved.rename(path)

    def test_descriptor_whose_vnode_changed_is_preserved(self):
        for key in ("image", "lease", "marker"):
            identity = self.alias._identities[key]
            self.alias._identities[key] = altered(identity, st_ino=identity.st_ino + 1)
            with self.subTest(key=key):
                self.assert_untouched()
            self.alias._identities[key] = identity

    def test_changed_marker_bytes_are_preserved(self):
        original = self.marker.read_bytes()
        for payload in (original + b" ", original[:-1], b"x" + original[1:]):
            self.marker.write_bytes(payload)
            with self.subTest(payload=payload):
                self.assert_untouched()
        self.marker.write_bytes(original)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_lease_removal_retries_without_the_marker(self):
        with patch.object(os, "rmdir", side_effect=OSError("busy")):
            with self.assertRaises(OSError):
                self.alias.retire()
        self.assertFalse(self.marker.exists())
        self.assertEqual(self.names(), self.complete)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_image_removal_retries_without_the_lease(self):
        actual = os.unlink

        def unlink(name, **options):
            if name == self.image.name:
                raise OSError("busy")
            actual(name, **options)

        with patch.object(os, "unlink", unlink):
            with self.assertRaises(OSError):
                self.alias.retire()
        self.assertEqual(self.names(), [self.image.name, "ollama"])
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_close_failure_keeps_the_first_debt_after_names_are_removed(self):
        actual = os.close
        errors = []
        count = len(self.alias._fds)

        def uncertain(descriptor):
            actual(descriptor)
            errors.append(OSError("uncertain"))
            raise errors[-1]

        with patch.object(os, "close", uncertain):
            error = self.assert_refusal("cleanup", self.alias.retire)
        self.assertIs(error.cleanup, errors[0])
        self.assertEqual(len(errors), count)
        self.assertEqual(self.names(), ["ollama"])
        self.assertIs(self.assert_refusal("cleanup", self.alias.retire).cleanup, errors[0])


if __name__ == "__main__":
    unittest.main()
