# tests/common/unit/python/test_managed_source_alias_mutation.py
"""Behavioural controls for the retained source-alias admission and its cleanup."""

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


class Refusals(unittest.TestCase):
    def assert_refusal(self, reason, operation, *arguments, **options):
        with self.assertRaises(ALIASES.AliasRefusal) as caught:
            operation(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class ScalarAdmission(Refusals):
    def test_decimal_returns_the_integer_up_to_the_maximum(self):
        self.assertEqual(ALIASES.decimal("0", 10), 0)
        self.assertEqual(ALIASES.decimal("10", 10), 10)
        self.assertEqual(ALIASES.decimal("1", 10, positive=True), 1)
        self.assertEqual(ALIASES.decimal("9" * 20, 10**30), 10**20 - 1)

    def test_decimal_refuses_noncanonical_or_oversized_text(self):
        class Text(str):
            pass

        for wrong in (None, 1, b"1", Text("1"), "", "00", "01", "-1", "+1", " 1", "1\n", "11"):
            with self.subTest(value=wrong):
                error = self.assert_refusal("admission", ALIASES.decimal, wrong, 10)
                self.assertIsNone(error.primary)
                self.assertIsNone(error.cleanup)
        self.assert_refusal("admission", ALIASES.decimal, "1" * 21, 10**30)
        self.assert_refusal("admission", ALIASES.decimal, "0", 10, positive=True)

    def proof(self):
        value = {"version": 1, "nonce": "a0" * 16, "binary_sha256": "b1" * 32}
        for stem in ("directory", "ancestor", "lease"):
            value[stem + "_device"] = str(2**32 - 1)
            value[stem + "_inode"] = str(2**64 - 1)
        return value

    def test_proof_fields_returns_an_equal_private_copy_at_the_limits(self):
        value = self.proof()
        received = ALIASES.proof_fields(value)
        self.assertEqual(received, value)
        self.assertIsNot(received, value)
        value = self.proof() | {"lease_device": "0", "lease_inode": "1"}
        self.assertEqual(ALIASES.proof_fields(value), value)

    def test_proof_fields_refuses_every_wrong_field(self):
        class Mapping(dict):
            pass

        wrong = [
            None,
            Mapping(self.proof()),
            list(self.proof()),
            self.proof() | {"extra": 1},
            {name: item for name, item in self.proof().items() if name != "nonce"},
        ]
        for name, item in (
            ("version", True),
            ("version", 1.0),
            ("version", 2),
            ("version", 0),
            ("nonce", 5),
            ("nonce", "a" * 31),
            ("nonce", "a" * 33),
            ("nonce", "A" * 32),
            ("nonce", "g" * 32),
            ("binary_sha256", 5),
            ("binary_sha256", "b" * 63),
            ("binary_sha256", "b" * 65),
            ("binary_sha256", "B" * 64),
        ):
            wrong.append(self.proof() | {name: item})
        for stem in ("directory", "ancestor", "lease"):
            wrong.append(self.proof() | {stem + "_device": str(2**32)})
            wrong.append(self.proof() | {stem + "_inode": str(2**64)})
            wrong.append(self.proof() | {stem + "_inode": "0"})
        for value in wrong:
            with self.subTest(value=value):
                self.assert_refusal("admission", ALIASES.proof_fields, value)

    def test_vnode_and_unchanged_follow_identity_but_not_access_time(self):
        base = SimpleNamespace(**{name: index for index, name in enumerate(STAT_FIELDS)})
        self.assertEqual(ALIASES.vnode(base), (base.st_dev, base.st_ino))
        for name in STAT_FIELDS:
            with self.subTest(field=name):
                other = altered(base, **{name: 100})
                self.assertNotEqual(ALIASES.unchanged(other), ALIASES.unchanged(base))
        later = SimpleNamespace(**vars(base), st_atime_ns=5)
        self.assertEqual(ALIASES.unchanged(later), ALIASES.unchanged(base))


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


class Construction(Layout):
    def test_admitted_context_publishes_its_exact_names(self):
        context = self.context()
        self.assertEqual(context.root, self.root)
        self.assertEqual(context.proof, self.proof)
        self.assertEqual(context.source, tuple(int(value) for value in self.source.values()))
        self.assertEqual(context.image_name, ".ergopti-image-" + self.nonce)
        self.assertEqual(context.lease_name, ".ergopti-lease-" + self.nonce)
        self.assertEqual(
            context.additional_files,
            frozenset((self.image.name, self.lease.name + "/source.json")),
        )
        self.assertIsInstance(context.additional_files, frozenset)

    def test_string_root_is_accepted(self):
        self.context(root=str(self.root)).validate()

    def test_source_identity_fingerprint_and_progress_are_refused_before_any_open(self):
        for options in (
            {"source_identity": None},
            {"source_identity": list(self.source)},
            {"source_identity": self.source | {"extra": "1"}},
            {"source_identity": {"device": self.source["device"]}},
            {"source_identity": self.source | {"device": str(2**32)}},
            {"source_identity": self.source | {"inode": str(2**64)}},
            {"source_identity": self.source | {"inode": "0"}},
            {"fingerprint": "f" * 64},
            {"progress": None},
        ):
            with self.subTest(options=options), self.opened() as records:
                self.refused(**options)
                self.assertEqual(records, [])

    def test_relative_root_is_refused(self):
        previous = os.getcwd()
        os.chdir(self.anchor)
        try:
            with self.opened() as records:
                self.refused(root="runtime")
            self.assertEqual(records, [])
        finally:
            os.chdir(previous)

    def test_every_declared_directory_identity_is_compared(self):
        for name in (
            "directory_device",
            "directory_inode",
            "ancestor_device",
            "ancestor_inode",
            "lease_device",
            "lease_inode",
        ):
            with self.subTest(field=name):
                original = self.proof
                # The marker repeats the proof, so only the directory comparison can refuse.
                self.proof = original | {name: str(int(original[name]) + 1)}
                self.write_marker()
                self.refused()
                self.proof = original
        self.write_marker()
        self.assert_admitted()

    def test_largest_source_identity_reaches_the_filesystem(self):
        source = {"device": str(2**32 - 1), "inode": str(2**64 - 1)}
        with self.opened() as records:
            self.refused(source_identity=source)
        self.assert_all_closed(records)

    def test_progress_precedes_every_open(self):
        events = []
        actual = os.open

        def fake(*arguments, **options):
            events.append("open")
            return actual(*arguments, **options)

        with patch.object(os, "open", fake):
            self.context(progress=lambda: events.append("progress"))
        opens = [index for index, event in enumerate(events) if event == "open"]
        self.assertEqual(len(opens), 6)
        for index in opens:
            self.assertEqual(events[index - 1], "progress")

    def test_file_where_a_directory_belongs_is_refused_by_the_open(self):
        for path in (self.lease, self.root):
            moved = self.anchor / "moved"
            path.rename(moved)
            path.write_bytes(b"x")
            with self.subTest(path=path.name), self.assertRaises(NotADirectoryError):
                self.context()
            path.unlink()
            moved.rename(path)

    def test_foreign_entries_refuse_at_admission(self):
        for path in (self.root / (".ergopti-image-" + "f" * 32), self.lease / "foreign"):
            path.write_bytes(b"x")
            with self.subTest(path=path.name):
                self.refused()
            path.unlink()

    def test_symlinked_entries_are_never_followed(self):
        for path in (self.root, self.binary, self.image, self.marker, self.lease):
            original = path.with_name("moved-" + path.name.lstrip("."))
            path.rename(original)
            path.symlink_to(original.name)
            with self.subTest(path=path.name), self.assertRaises(OSError):
                self.context()
            path.unlink()
            original.rename(path)

    def test_writable_or_public_private_directories_refuse(self):
        for path, mode, restored in (
            (self.root, 0o775, 0o755),
            (self.root, 0o757, 0o755),
            (self.lease, 0o750, 0o700),
            (self.lease, 0o500, 0o700),
        ):
            path.chmod(mode)
            with self.subTest(path=path.name, mode=oct(mode)):
                self.refused()
            path.chmod(restored)
        self.assert_admitted()

    def test_foreign_owned_or_non_directory_objects_refuse(self):
        uid = os.geteuid() + 1
        for path, skip, changes in (
            (self.root, 1, {"st_uid": uid}),
            (self.root, 1, {"st_mode": stat.S_IFREG | 0o755}),
            (self.lease, 1, {"st_uid": uid}),
            (self.marker, 0, {"st_uid": uid}),
            (self.binary, 2, {"st_uid": uid}),
            (self.binary, 2, {"st_mode": stat.S_IFCHR | 0o755}),
            (self.marker, 0, {"st_mode": stat.S_IFCHR | 0o600}),
        ):
            with self.subTest(path=path.name, changes=changes):
                with foreign_fstat(path.stat().st_ino, skip=skip, **changes):
                    self.refused()

    def test_named_root_is_compared_while_acquiring(self):
        with foreign_stat(self.root, times=1), self.opened() as records:
            self.refused()
        self.assertNotIn(self.lease.name, [name for name, _ in records])

    def test_private_root_is_its_own_anchor(self):
        self.build(self.anchor / "private", anchor=self.anchor / "private")
        context = self.context()
        context.validate()
        self.root.chmod(0o755)
        self.assert_refusal("admission", context.validate)

    def test_anchor_is_the_first_private_ancestor(self):
        self.build(self.anchor / "middle" / "runtime")
        (self.anchor / "middle").chmod(0o755)
        self.assert_admitted()
        (self.anchor / "middle").chmod(0o700)
        self.refused()

    def test_intermediate_ancestor_must_be_owned_and_unwritable(self):
        middle = self.anchor / "middle"
        self.build(middle / "runtime")
        middle.chmod(0o775)
        self.refused()
        middle.chmod(0o755)
        with foreign_fstat(middle.stat().st_ino, skip=1, st_uid=os.geteuid() + 1):
            self.refused()
        self.assert_admitted()

    def test_walk_stops_at_the_filesystem_root_without_a_private_anchor(self):
        actual = os.fstat

        def public(descriptor):
            value = actual(descriptor)
            if stat.S_ISDIR(value.st_mode):
                return altered(value, st_uid=os.geteuid(), st_mode=stat.S_IFDIR | 0o755)
            return value

        with patch.object(os, "fstat", public), self.opened() as records:
            self.refused()
        parents = [name for name, _ in records if name == ".."]
        self.assertEqual(len(parents), len(self.root.parts))
        self.assert_all_closed(records)

    def test_marker_bytes_mode_and_link_count_are_exact(self):
        original = self.marker.read_bytes()
        for payload in (original + b"\n", original[:-1], original.replace(b"1", b"2", 1)):
            self.marker.write_bytes(payload)
            with self.subTest(payload=payload):
                self.refused()
        self.marker.write_bytes(original)
        for mode in (0o400, 0o640, 0o700):
            self.marker.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.refused()
        self.marker.chmod(0o600)
        os.link(self.marker, self.anchor / "second")
        self.refused()

    def test_binary_modes_allow_any_execute_bit_but_no_foreign_write(self):
        for mode in (0o500, 0o610, 0o601):
            self.binary.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.assert_admitted()
        for mode in (0o644, 0o775, 0o757):
            self.binary.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.refused()

    def test_binary_needs_exactly_two_links(self):
        os.link(self.binary, self.anchor / "third")
        self.refused()
        (self.anchor / "third").unlink()
        self.image.unlink()
        self.image.write_bytes(self.content)
        self.image.chmod(0o755)
        self.refused()

    def test_binary_and_image_must_be_the_declared_source_vnode(self):
        self.source = self.source | {"inode": str(int(self.source["inode"]) + 1)}
        self.write_marker()
        self.refused()

    def test_image_copy_with_two_links_is_not_the_source(self):
        self.image.unlink()
        self.image.write_bytes(self.content)
        self.image.chmod(0o755)
        os.link(self.image, self.anchor / "copy")
        os.link(self.binary, self.anchor / "original")
        self.refused()

    def test_large_binary_is_hashed_across_chunks(self):
        content = b"".join(index.to_bytes(4, "big") for index in range(50000))
        self.build(self.anchor / "large", content=content)
        self.assert_admitted()
        self.fingerprint = "e" * 64
        self.proof = self.proof | {"binary_sha256": self.fingerprint}
        self.write_marker()
        self.refused()

    def test_change_during_hashing_refuses_even_with_a_matching_digest(self):
        state = {"change": False}

        def progress():
            if state["change"]:
                os.utime(self.binary, ns=(1, 1))

        context = self.context(progress=progress)
        state["change"] = True
        self.assert_refusal("admission", context._hash, "binary")

    def test_failed_admission_closes_everything_and_keeps_the_original_error(self):
        def expired():
            if records:
                raise TimeoutError("deadline")

        with self.opened() as records:
            with self.assertRaises(TimeoutError):
                self.context(progress=expired)
        self.assert_all_closed(records)

    def test_failed_admission_with_uncertain_close_reports_both(self):
        self.binary.chmod(0o644)
        actual = os.close
        failure = OSError("uncertain")

        def uncertain(descriptor):
            actual(descriptor)
            raise failure

        with patch.object(os, "close", uncertain):
            error = self.assert_refusal("operation", self.context)
        self.assertEqual(str(error.primary), "admission")
        self.assertIs(error.__cause__, error.primary)
        self.assertEqual(str(error.cleanup), "cleanup")
        self.assertIs(error.cleanup.cleanup, failure)


class Revalidation(Layout):
    def test_progress_runs_on_every_validation(self):
        calls = []
        context = self.context(progress=lambda: calls.append(1))
        before = len(calls)
        context.validate()
        self.assertEqual(len(calls), before + 1)

    def test_unrelated_directory_entries_stay_admitted(self):
        context = self.context()
        (self.root / "ergopti-image-note").write_bytes(b"x")
        (self.root / ".ergopti-other").write_bytes(b"x")
        context.validate()

    def test_foreign_private_names_and_lease_entries_refuse(self):
        context = self.context()
        for path in (
            self.root / (".ergopti-image-" + "f" * 32),
            self.root / (".ergopti-lease-" + "f" * 32),
            self.lease / "foreign",
        ):
            path.write_bytes(b"x")
            with self.subTest(path=path.name):
                self.assert_refusal("admission", context.validate)
            path.unlink()
        context.validate()

    def test_each_retained_file_field_is_compared(self):
        context = self.context()
        for path in (self.binary, self.marker):
            for name in STAT_FIELDS:
                actual = path.stat()
                with self.subTest(path=path.name, field=name):
                    with foreign_fstat(actual.st_ino, **{name: getattr(actual, name) + 1}):
                        self.assert_refusal("admission", context.validate)

    def test_directory_permissions_are_rechecked(self):
        context = self.context()
        for path, mode, restored in (
            (self.root, 0o775, 0o755),
            (self.lease, 0o750, 0o700),
            (self.anchor, 0o750, 0o700),
        ):
            path.chmod(mode)
            with self.subTest(path=path.name):
                self.assert_refusal("admission", context.validate)
            path.chmod(restored)
        context.validate()

    def test_replaced_root_refuses(self):
        context = self.context()
        self.root.rename(self.anchor / "moved")
        self.root.mkdir(mode=0o755)
        self.assert_refusal("admission", context.validate)

    def test_runtime_moved_under_a_new_parent_at_the_same_path_refuses(self):
        middle = self.anchor / "middle"
        self.build(middle / "runtime")
        middle.chmod(0o755)
        context = self.context()
        middle.rename(self.anchor / "old")
        middle.mkdir(mode=0o755)
        middle.chmod(0o755)
        (self.anchor / "old" / "runtime").rename(self.root)
        self.assert_refusal("admission", context.validate)

    def test_every_named_edge_is_compared(self):
        context = self.context()
        for name in ("ollama", self.image.name, self.lease.name, "source.json"):
            with self.subTest(name=name), foreign_stat(name):
                self.assert_refusal("admission", context.validate)
        context.validate()

    def test_symlinks_to_the_retained_directories_refuse(self):
        context = self.context()
        for path in (self.root, self.lease):
            moved = self.anchor / "moved"
            path.rename(moved)
            path.symlink_to(moved)
            with self.subTest(path=path.name):
                self.assert_refusal("admission", context.validate)
            path.unlink()
            moved.rename(path)

    def test_marker_bytes_are_read_again(self):
        context = self.context()
        actual = os.pread

        def fake(descriptor, size, offset):
            return actual(descriptor, size, offset) + b" "

        with patch.object(os, "pread", fake):
            self.assert_refusal("admission", context.validate)


class Closing(Layout):
    def test_closed_context_cannot_be_validated(self):
        with self.opened() as records:
            context = self.context()
        context.close()
        self.assert_all_closed(records)
        self.assert_refusal("cleanup", context.validate)

    def test_first_close_error_is_retained_and_every_descriptor_attempted(self):
        context = self.context()
        actual = os.close
        errors = []

        def uncertain(descriptor):
            actual(descriptor)
            errors.append(OSError(len(errors) + 1, "uncertain"))
            raise errors[-1]

        count = len(context._fds)
        with patch.object(os, "close", uncertain):
            first = self.assert_refusal("cleanup", context.close)
        self.assertEqual(len(errors), count)
        self.assertIs(first.cleanup, errors[0])
        self.assertIs(self.assert_refusal("cleanup", context.close).cleanup, errors[0])
        self.assert_refusal("cleanup", context.validate)

    def test_close_debt_blocks_validation_even_with_descriptors_held(self):
        context = self.context()
        context._close_debt = OSError("debt")
        self.assert_refusal("cleanup", context.validate)

    def test_scope_returns_the_context_and_closes_it(self):
        with self.opened() as records:
            context = self.context()
            with context as entered:
                self.assertIs(entered, context)
        self.assert_all_closed(records)

    def test_scope_exit_revalidates_a_successful_body(self):
        with self.opened() as records:
            context = self.context()
            with self.assertRaises(ALIASES.AliasRefusal) as caught:
                with context:
                    (self.lease / "foreign").write_bytes(b"x")
        self.assertEqual(str(caught.exception), "admission")
        self.assert_all_closed(records)

    def test_scope_exit_keeps_the_body_error_without_revalidating(self):
        context = self.context()
        failure = KeyError("body")
        with self.assertRaises(KeyError) as caught:
            with context:
                (self.lease / "foreign").write_bytes(b"x")
                raise failure
        self.assertIs(caught.exception, failure)
        self.assertEqual(context._fds, {})

    def test_scope_exit_reports_primary_and_cleanup_together(self):
        actual = os.close

        def uncertain(descriptor):
            actual(descriptor)
            raise OSError("uncertain")

        for failure in (KeyError("body"), None):
            (self.lease / "foreign").unlink(missing_ok=True)
            context = self.context()
            with patch.object(os, "close", uncertain):
                with self.assertRaises(ALIASES.AliasRefusal) as caught:
                    with context:
                        if failure is not None:
                            raise failure
                        (self.lease / "foreign").write_bytes(b"x")
            error = caught.exception
            self.assertEqual(str(error), "operation")
            self.assertEqual(str(error.cleanup), "cleanup")
            if failure is None:
                self.assertEqual(str(error.primary), "admission")
            else:
                self.assertIs(error.primary, failure)
            self.assertIs(error.__cause__, error.primary)


if __name__ == "__main__":
    unittest.main()
