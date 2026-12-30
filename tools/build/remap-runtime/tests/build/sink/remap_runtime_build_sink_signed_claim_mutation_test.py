# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_signed_claim_mutation_test.py
"""The signed claim and the last checks around the commands answer for changes.

Covers: Claim, Boundaries, Outcome, Requirement.
"""

import contextlib
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, CLI, PRODUCTS, SigningCase, put
from remap_runtime_build_sink_packaging_mutation_test import PackagingCase

LAST_COMMAND = "signing_2_0_arm64_leaf"


class Claim(PackagingCase):
    def keeping_the_claim(self):
        """The claim object the export continuation is handed."""
        kept = []
        export = BUILD._ProductionSink.export_signed

        def keeping(sink, *arguments):
            kept.append(arguments[7])
            return export(sink, *arguments)

        patcher = patch.object(BUILD._ProductionSink, "export_signed", keeping)
        self.addCleanup(patcher.stop)
        patcher.start()
        return kept

    def stale_answers(self, ask):
        """What the claim answers once a compilation input moved under it."""
        answers, kept = [], self.keeping_the_claim()

        def during(arguments, keywords):
            (self.source_root / "input.txt").write_bytes(b"edited")
            try:
                answers.append(ask(kept[0]))
            except BUILD.BASE.NativeBuildError as error:
                answers.append(error.code)

        self.during_package = during
        self.produce("source_identity")
        return answers

    def test_a_stale_claim_is_not_current(self):
        self.assertEqual(self.stale_answers(lambda claim: claim.current()), ["source_identity"])

    def test_a_stale_claim_hands_out_no_members(self):
        self.assertEqual(self.stale_answers(lambda claim: claim.members()), ["source_identity"])

    def test_a_stale_claim_hands_out_no_inputs(self):
        self.assertEqual(self.stale_answers(lambda claim: claim.inputs()), ["source_identity"])

    def test_a_retired_claim_says_so(self):
        kept = self.keeping_the_claim()
        self.produce()
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            kept[0].current()
        self.assertEqual(
            (caught.exception.code, str(caught.exception)),
            ("handoff_required", "The original signed scope retired"),
        )


class Boundaries(SigningCase):
    def on_the_check(self, number, change, since):
        """Apply a change as one check of the unsigned copy returns, counted from an event."""
        load, seen = BUILD._load_artifact, []

        def loading(*arguments):
            module = load(*arguments)
            scope = module._unsigned_handoff_scope

            @contextlib.contextmanager
            def watched(*inner):
                with scope(*inner) as live:
                    directories, files = live.members()

                    class Live:
                        outcome = live.outcome
                        members = staticmethod(live.members)

                        def current(_):
                            live.current()
                            if since(directories, files):
                                seen.append(True)
                                if len(seen) == number:
                                    change()

                    yield Live()

            module._unsigned_handoff_scope = watched
            return module

        patcher = patch.object(BUILD, "_load_artifact", loading)
        self.addCleanup(patcher.stop)
        patcher.start()

    def edit_input(self):
        (self.source_root / "input.txt").write_bytes(b"edited")

    def test_the_unsigned_copy_changed_during_the_next_to_last_check_is_still_seen(self):
        def after_the_last_command(directories, files):
            return bool(self.calls) and self.calls[-1][0] == LAST_COMMAND

        program = self.owner / ".unsigned-runtime-preparation" / CLI
        self.on_the_check(3, lambda: program.write_bytes(b"other"), after_the_last_command)
        self.refused("identity_changed")

    def test_an_input_changed_before_the_first_command_runs_no_command(self):
        checks = []

        def after_the_copy(directories, files):
            checks.append(True)
            # One check before the roots, one per folder, two per file.
            return len(checks) > 1 + len(directories) + 2 * len(files)

        self.on_the_check(1, self.edit_input, after_the_copy)
        self.refused("source_identity")
        self.assertEqual(self.calls, [])

    def test_the_copied_tree_is_judged_before_anything_else_is_looked_at_again(self):
        checks = []

        def at_the_last_file(directories, files):
            checks.append(True)
            return len(checks) == 1 + len(directories) + 2 * len(files)

        def change():
            self.edit_input()
            put(self.tree / "unowned", b"x", 0o644)

        self.on_the_check(1, change, at_the_last_file)
        self.refused("signed_inventory")

    def test_a_certificate_waiting_where_one_is_to_be_extracted_is_a_collision(self):
        fullmatch, done = BUILD.re.fullmatch, []

        def matching(pattern, text, *arguments):
            if not done and text.startswith("designated => "):
                done.append(True)
                put(self.work / "signing_0_0_x86_64_leaf_0", b"early", 0o644)
            return fullmatch(pattern, text, *arguments)

        with patch.object(BUILD.re, "fullmatch", matching):
            self.refused("signed_collision")


class Outcome(SigningCase):
    def test_the_signed_outcome_lists_where_each_product_sits(self):
        signing = self.sign().signing
        self.assertEqual(signing.products, tuple(row[0] for row in PRODUCTS))
        self.assertEqual(signing.root, self.tree)


class Requirement(SigningCase):
    def test_a_requirement_that_is_not_text_is_a_requirement_refusal(self):
        self.outputs["signing_0_0_x86_64_requirement"] = b"\xff"
        self.refused("signature_requirement")


if __name__ == "__main__":
    unittest.main()
