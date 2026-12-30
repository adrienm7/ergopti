# tools/build/remap-runtime/tests/build/remap_runtime_build_custodian_mutation_test.py
"""The last custody checks: each journal condition alone, each owner and name.

Covers: Journal, Owners, Staging, Current, Controls, Metadata.
"""

import contextlib
import io
import json
import os
import stat
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import remap_runtime_build_acquire_mutation_test as acquire
import remap_runtime_build_inputs_mutation_test as inputs
import remap_runtime_build_journal_mutation_test as journals
import remap_runtime_build_materialize_mutation_test as materialize
import remap_runtime_build_observe_mutation_test as observe
from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put, sha


class Journal(journals.Case):
    def blind(self, journal):
        """Every stat looks like the held stamp, so one condition speaks alone."""
        stamp = journal.stamp
        return patch.object(BUILD, "_identity", lambda info: stamp)

    def stopped(self, journal):
        self.assertRaises(BUILD._BoundaryStopped, journal._guard)

    def test_each_property_of_the_held_file_is_checked_on_its_own(self):
        journal = self.journal()
        with self.blind(journal):
            journal._guard()
            with patch.object(BUILD.os, "getuid", lambda: os.geteuid() + 1):
                self.stopped(journal)
            with patch.object(BUILD.stat, "S_IMODE", lambda mode: 0o640):
                self.stopped(journal)
            with patch.object(BUILD.stat, "S_ISREG", lambda mode: False):
                self.stopped(journal)
            os.link(self.path, self.base / "second")
            self.stopped(journal)
            (self.base / "second").unlink()
            os.truncate(self.path, 0)
            self.stopped(journal)

    def only(self, seen):
        """Make the nth identity taken differ from every other one."""
        real = BUILD._identity
        calls = []

        def identity(info):
            calls.append(info)
            value = real(info)
            return value + ("odd",) if len(calls) == seen else value

        return patch.object(BUILD, "_identity", identity)

    def test_the_held_file_and_its_name_must_both_match(self):
        for seen in (1, 2):
            with self.subTest(seen=seen):
                self.setUp()
                journal = self.journal()
                with self.only(seen):
                    self.stopped(journal)

    def test_the_name_is_compared_again_after_the_write(self):
        journal = self.journal()
        # held, named (guard), after, held again, then the name.
        with self.only(6):
            self.assertFalse(journal._append("a"))
        self.assertTrue(journal.disabled)

    def test_an_owner_reopened_after_the_write_stops_the_journal(self):
        journal = self.journal()
        with patch.object(BUILD.os, "fsync", lambda descriptor: self.owner.chmod(0o755)):
            self.assertFalse(journal._append("a"))

    def test_single_bytes_and_late_overreports(self):
        real = os.write
        with patch.object(BUILD.os, "write", lambda fd, data: real(fd, data[:1])):
            journal = self.journal()
        self.assertFalse(journal.disabled)
        self.setUp()
        journal = self.journal()
        answers = []

        def write(fd, data):
            answers.append(len(data))
            if len(answers) == 1:
                return real(fd, data[:7])
            return real(fd, data) + 1

        with patch.object(BUILD.os, "write", write):
            self.assertFalse(journal._append("a"))

    def test_a_late_clock_does_not_exhaust_the_sync_total(self):
        with self.clock([1, 6 * 10**19, 6 * 10**19]):
            journal = self.journal()
        self.assertFalse(journal.disabled)

    def test_the_record_keys_are_written_sorted(self):
        self.journal()
        line = self.path.read_text().splitlines()[0]
        keys = list(json.loads(line))
        self.assertEqual(keys, sorted(keys))

    def test_the_end_record_belongs_to_no_span(self):
        journal = self.journal()
        journal.close()
        row = self.rows()[-1]
        self.assertEqual(
            (row["event"], row["span"], row["parent"], row["phase"], row["code"]),
            ("writer_end", 0, 0, "", ""),
        )
        journal.close()
        self.assertFalse(journal.close_debt)

    def test_an_opening_that_cannot_be_stamped_keeps_a_debt(self):
        opened = []
        real = os.fstat

        def fstat(descriptor):
            if not opened:
                opened.append(descriptor)
                raise OSError("no stat")
            return real(descriptor)

        with patch.object(BUILD.os, "fstat", fstat):
            journal = self.journal()
        self.addCleanup(os.close, opened[0])
        self.assertTrue(journal.disabled and journal.close_debt)

    def test_a_mode_that_cannot_be_set_still_closes_the_held_file(self):
        def refused(descriptor, mode):
            raise OSError("no chmod")

        with patch.object(BUILD.os, "fchmod", refused):
            journal = self.journal()
        self.assertFalse(journal.close_debt)
        self.assertRaises(OSError, os.fstat, journal.descriptor)

    def test_an_owner_changed_before_the_opening_gets_no_file(self):
        real = BUILD._directory_identity
        depth = len(self.owner.parents) + 1
        seen = []

        def identity(info):
            value = real(info)
            seen.append(value)
            if len(seen) == depth:
                self.owner.chmod(0o755)
            return value

        with patch.object(BUILD, "_directory_identity", identity):
            journal = self.journal()
        self.assertTrue(journal.disabled)
        self.assertFalse(self.path.exists())

    def test_a_dispatch_span_measures_from_its_own_entry(self):
        journal = self.journal()
        ticks = iter(range(1000, 2000, 10))
        with patch.object(BUILD.time, "perf_counter_ns", lambda: next(ticks)):
            span = BUILD._DispatchSpan(journal, "version")
            token = BUILD._BOUNDARY_OBSERVER.set(journal)
            try:
                BUILD._finish_dispatch_span(span)
            finally:
                BUILD._BOUNDARY_OBSERVER.reset(token)
        self.assertLess(self.rows()[-1]["elapsed_ns"], 100)

    def test_a_dispatch_span_whose_clock_is_lost_records_no_end(self):
        journal = self.journal()
        ticks = iter([5, 6, 7, -1])
        with patch.object(BUILD.time, "perf_counter_ns", lambda: next(ticks)):
            span = BUILD._DispatchSpan(journal, "version")
        self.assertFalse(span.entered)
        self.assertTrue(journal.disabled)


class Owners(materialize.Case):
    def test_an_open_owner_is_refused_before_any_staging(self):
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.materialize)
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_a_name_that_leaves_the_tree_is_refused_by_name(self):
        self.inventory = [("../escape", "100644", "", "0" * 64)]
        self.refused("unsafe_path", self.materialize, "Input path escapes or aliases its owner")

    def test_deep_names_get_their_folders(self):
        put(self.upstream / "a" / "b" / "c", b"deep", 0o644)
        self.inventory.append(("a/b/c", "100644", "", sha(b"deep")))
        self.replacements.append(("x/y/z", b"z"))
        self.materialize()
        self.assertEqual((self.destination / "a" / "b" / "c").read_bytes(), b"deep")
        self.assertEqual((self.destination / "x" / "y" / "z").read_bytes(), b"z")

    def test_an_overlay_keeps_the_mode_of_the_file_it_replaces(self):
        self.inventory = [self.inventory[3], self.inventory[1]]
        self.materialize()
        mode = (self.destination / "replaced.txt").stat().st_mode
        self.assertEqual(stat.S_IMODE(mode), 0o755)


class Staging(inputs.Clocked):
    def setUp(self):
        super().setUp()
        put(self.root / "deep" / "only", b"only", 0o644)
        self.inputs = self.snapshot({"deep/only": sha(b"only")})

    def test_a_tree_of_nested_names_is_published_with_a_private_root(self):
        destination = BUILD.stage_inputs(self.inputs, self.owner, 10)
        self.assertEqual(stat.S_IMODE(destination.stat().st_mode), 0o700)

    def test_a_refused_staging_keeps_its_named_folder(self):
        with patch.object(BUILD, "_WRITE_EXCLUSIVE", lambda path, data: put(path, b"!", 0o600)):
            self.refused("source_identity", lambda: BUILD.stage_inputs(self.inputs, self.owner, 10))
        kept = [path.name for path in self.owner.iterdir()]
        self.assertEqual([name[:15] for name in kept], [".input-staging-"])

    def test_a_replaced_owner_is_named(self):
        def replace():
            self.owner.rename(self.base / "old")
            self.owner.mkdir(mode=0o700)

        with self.after("_ordinary", replace, 3):
            self.refused(
                "owner_identity",
                lambda: BUILD.stage_inputs(self.inputs, self.owner, 10),
                "Staging owner changed",
            )


class Current(OwnedCase):
    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        put(self.root / "image", b"first", 0o755)
        self.held = BUILD.product_snapshot(self.root / "image", self.root)

    def screen(self):
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            BUILD.current_product(self.held, self.root)
        return screen.getvalue()

    def test_only_a_ctime_change_is_mentioned_and_tolerated(self):
        self.assertEqual(self.screen(), "")
        (self.root / "image").chmod(0o755)
        self.assertEqual(
            self.screen(),
            "[owned-build] retained product ctime changed, bytes and incarnation unchanged:"
            " image (ctime)\n",
        )

    def test_a_changed_product_lists_what_changed(self):
        (self.root / "image").write_bytes(b"other bytes")
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            self.refused("source_identity", lambda: BUILD.current_product(self.held, self.root))
        self.assertIn("size,mtime,ctime,data", screen.getvalue())


class Observed(observe.Case):
    def test_a_product_changed_under_lipo_wins_over_its_bad_answer(self):
        self.answers["duktape"] = b"arm64\n"
        self.hooks["duktape"] = lambda: self.image("duktape").write_bytes(b"other")
        self.refused("source_identity", self.observe)

    def test_a_product_changed_after_the_answer_stops_before_its_plist(self):
        real = BUILD.architectures
        seen, validated = [], []

        def architectures(data):
            seen.append(data)
            if len(seen) == 2:
                self.image("core").write_bytes(b"other")
            return real(data)

        with patch.object(BUILD, "architectures", architectures):
            with patch.object(BUILD, "validate_plist", lambda *a, **k: validated.append(a)):
                self.refused("source_identity", self.observe)
        self.assertEqual(validated, [])


class Names(unittest.TestCase):
    def test_each_identity_provider_is_loaded_under_its_own_name(self):
        previous = sys.modules.pop("four_target_single_identity_provider", None)
        if previous:
            self.addCleanup(
                sys.modules.__setitem__, "four_target_single_identity_provider", previous
            )
        BUILD._identifiers()
        self.assertIn("four_target_single_identity_provider", sys.modules)

    def test_the_help_names_the_hosted_runner_deadline(self):
        with contextlib.redirect_stdout(io.StringIO()) as screen:
            with self.assertRaises(SystemExit) as caught:
                BUILD.main(["--help"])
        self.assertEqual(caught.exception.code, 0)
        self.assertIn("hosted runner deadline", " ".join(screen.getvalue().split()))


class Controls(acquire.ControlCase):
    def test_an_identity_answer_past_its_bound_is_not_read(self):
        self.pins["upstream"] = self.pins["upstream"] + " " * (1025 - 41)
        self.refused("unsafe_path", self.run_controls)

    def test_each_refusal_names_itself(self):
        self.refused(
            "invalid_budget",
            lambda: self.run_controls(299),
            "Source controls require exactly 300 seconds",
        )
        self.platform = "linux"
        self.refused(
            "tool_unavailable",
            self.run_controls,
            "The actual source-control phase owner requires Darwin",
        )

    def test_git_is_the_tool_asked_for_and_it_must_exist(self):
        asked = []
        with (
            patch.object(BUILD.sys, "platform", "darwin"),
            patch.object(BUILD.shutil, "which", lambda name: asked.append(name) or "/nowhere/x"),
            patch.object(BUILD, "_source_factory", lambda: self.factory),
        ):
            with self.assertRaises(FileNotFoundError):
                BUILD.source_controls(self.repository, self.owner, 300)
        self.assertEqual(asked, ["git"])

    def test_an_owner_given_as_text_is_accepted(self):
        with (
            patch.object(BUILD.sys, "platform", "darwin"),
            patch.object(BUILD.shutil, "which", lambda name: self.found),
            patch.object(BUILD, "_source_factory", lambda: self.factory),
            patch.object(BUILD, "_observed_run_phase", self.phase),
        ):
            record = BUILD.source_controls(str(self.repository), str(self.owner), 300)
        self.assertEqual(record["status"], "passed")

    def test_an_owner_replaced_by_another_private_folder_is_refused(self):
        def replace():
            self.owner.rename(self.base / "old")
            self.owner.mkdir(mode=0o700)

        self.hooks["source_clean"] = replace
        self.refused("source_identity", self.run_controls, "The source-control owner changed")

    def test_a_failed_exit_of_any_control_stops_there(self):
        for name in ("auth_transport21", "auth_policy26"):
            with self.subTest(name=name):
                self.__dict__.pop("phase", None)
                self.setUp()
                real = self.phase

                def failing(phase, *arguments, name=name, real=real):
                    row = real(phase, *arguments)
                    return {**row, "exit_status": 1} if phase == name else row

                self.phase = failing
                self.refused("source_controls_refused", self.run_controls)
                self.assertEqual(self.calls[-1][0], name)

    def test_a_record_outside_its_closed_form_is_never_retained(self):
        real = self.phase

        def slow(phase, *arguments):
            return {**real(phase, *arguments), "elapsed_seconds": 400}

        self.phase = slow
        self.refused("source_controls_refused", self.run_controls)
        self.assertFalse(self.result.exists())


class Preflighted(OwnedCase):
    def test_the_refusals_name_the_budget_and_the_owner(self):
        self.refused(
            "invalid_budget",
            lambda: BUILD.preflight(self.base, self.owner, 299),
            "Owned calibration must retain exactly 300 seconds",
        )
        self.owner.chmod(0o755)
        self.refused("owner_mode", lambda: BUILD.preflight(self.base, self.owner, 300))


class Metadata(OwnedCase):
    def test_a_profile_the_module_did_not_make_admits_nothing(self):
        record = (
            __import__("remap_runtime_build_records_mutation_test").Records("record").record("live")
        )
        self.refused(
            "owned_receipt_refused", lambda: BUILD._validate_owned_record(record, object())
        )

    def test_the_published_profile_names(self):
        self.assertEqual(
            (BUILD.CURRENT_OWNED_SOURCE_PROFILE, BUILD.SDK_OWNED_SOURCE_PROFILE),
            ("owned_vhd_broker_source_v1", "owned_installed_sdk_source_v1"),
        )


if __name__ == "__main__":
    unittest.main()
