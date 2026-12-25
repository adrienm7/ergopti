# packages/services/ai/tests/common/integration/python/test_managed_source_alias_retirement_mutation.py

"""Pin the revalidation and closing of a managed source alias."""

import os
import unittest
from unittest.mock import patch

from source_alias_support import ALIASES, STAT_FIELDS, Layout, foreign_fstat, foreign_stat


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
