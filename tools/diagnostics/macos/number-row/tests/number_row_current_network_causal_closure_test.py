#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_current_network_causal_closure_test.py
"""Closed values, late joins and arguments of number_row_current_network_causal.py.

Git answers from memory and the node decoder is a fake.
"""

import ast
import contextlib
import io
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_current_network_causal as subject
import number_row_current_network_causal_admission_mutation_test as admission
import number_row_current_network_causal_reasons_mutation_test as reasons
import number_row_native_causal as core
from number_row_causal_fake_git_support import FakeGit
from number_row_causal_mutation_support import (
    FIXTURES,
    PRODUCER,
    REMAP,
    TEST_PATH,
    Composed,
    sha,
)

ENVELOPE = "exact independently received four-role network envelope required"
ROLE = "exact ordered current network source role required"


class Contract(FakeGit, Composed):
    def arguments(self):
        return (
            self.world.recipe_path,
            self.base,
            self.base_sha,
            self.network,
            self.network_sha,
        )

    def create(self):
        return subject.create_current_network_composition(
            core, self.world.repo, self.world.head, *self.arguments()
        )

    def judged(self, reason, change=None, composition=None):
        value = self.world.envelope(tuple(subject.CURRENT_NETWORK_ROLES))
        if change:
            change(value)
        path, digest = self.put("changed", value)
        self.refused(
            reason,
            subject._current_network_contract,
            core,
            self.world.recipe_path,
            self.base,
            self.base_sha,
            path,
            digest,
            composition,
        )

    def test_each_envelope_clause_refuses_alone(self):
        for change in (
            {"extra": 1},
            {"schema": True},
            {"schema": 2},
            {"role": "other"},
            {"approvals": dict.fromkeys("abcd")},
        ):
            with self.subTest(change=change):
                self.judged(ENVELOPE, lambda value: value.update(change))

    def test_each_record_clause_refuses_alone(self):
        for change in ({"schema": True}, {"schema": 2}, {"role": "other"}, {"path": "other"}):
            with self.subTest(change=change):
                self.judged(ROLE, lambda value: value["approvals"][1].update(change))

    def test_the_composition_is_the_closed_six_role_value(self):
        composition = self.create()
        rows = [self.world.row(p, self.expected_inputs[p]) for p in self.world.old]
        self.assertEqual(
            composition,
            {
                "schema": 2,
                "role": "reviewed-current-network-build-input-composition-not-native-qualification",
                "historical_recipe_sha256": core.MANIFEST_SHA,
                "source_approval_sha256": self.base_sha,
                "network_source_approval_sha256": self.network_sha,
                "paths": rows,
            },
        )
        self.judged(
            "exact closed six-role current network composition required",
            composition={**composition, "schema": 2.0},
        )

    def test_a_drifted_source_is_not_composed(self):
        (self.world.repo / REMAP[0]).write_bytes(b"drift")
        self.refused("reviewed actual source input drift refused: " + REMAP[0], self.create)


class Joins(FakeGit, Composed):
    """A materialized projection, then changes made while it is read again."""

    arguments = reasons.Projection.arguments
    verify = reasons.Projection.verify
    materialize = reasons.Projection.materialize

    def project(self):
        world = self.world
        composition = subject.create_current_network_composition(
            core, world.repo, world.head, *self.arguments()
        )
        self.composition, self.composition_sha = self.put("composition", composition)
        self.destination = world.fresh("projection")
        self.evidence = world.fresh("evidence")
        self.proof = self.materialize(self.destination, self.evidence)

    def test_the_rows_say_what_was_projected(self):
        self.project()
        for row in self.proof["paths"]:
            data = (self.destination / row["path"]).read_bytes()
            producer = row["path"] == PRODUCER
            self.assertEqual(row["projected_sha256"], sha(data))
            self.assertEqual(row["projected_git_blob"], None if producer else row["git_blob"])

    def test_the_evidence_keeps_the_original_and_the_sorted_proof(self):
        self.project()
        original = self.evidence / "NumberRowSourceProbe.original.swift"
        self.assertEqual(original.read_bytes(), self.world.old[PRODUCER])
        written = (self.evidence / "actual-git-projection.json").read_text()
        self.assertEqual(written, json.dumps(self.proof, sort_keys=True) + "\n")

    def test_an_approval_changed_during_the_reads_is_refused(self):
        self.project()
        real = core.verify_mutation

        def change(*arguments):
            self.network.write_bytes(b"{}")
            return real(*arguments)

        with mock.patch.object(core, "verify_mutation", change):
            self.refused("reviewed provenance image refused", self.verify)

    def test_a_source_changed_after_the_reads_is_refused(self):
        self.project()
        real, calls = subject._current_network_contract, []

        def change(*arguments):
            answer = real(*arguments)
            calls.append(1)
            if len(calls) == 2:
                (self.world.repo / REMAP[0]).write_bytes(b"drift")
            return answer

        with mock.patch.object(subject, "_current_network_contract", change):
            self.refused("reviewed actual source input drift refused: " + REMAP[0], self.verify)

    def test_a_linked_repository_still_refuses_an_inside_folder(self):
        self.project()
        alias = self.world.root / "alias"
        alias.symlink_to(self.world.repo)
        inside = self.world.repo / "inside"
        inside.mkdir()
        world, repo = self.world, self.world.repo
        self.world.repo = alias
        self.addCleanup(setattr, world, "repo", repo)
        self.refused("outside regular projection required", self.verify, inside)
        self.refused(
            "fresh empty outside projection required",
            self.materialize,
            inside,
            world.fresh("e1"),
        )
        self.refused(
            "fresh separate outside evidence required",
            self.materialize,
            world.fresh("d2"),
            inside,
        )

    def test_nothing_is_written_when_the_mutation_is_refused(self):
        self.project()
        destination = self.world.fresh("second")
        with mock.patch.object(core, "TEST_SHA", "0" * 64):
            self.refused(
                "original producer/test source unavailable",
                self.materialize,
                destination,
                self.world.fresh("e2"),
            )
        self.assertEqual(list(destination.iterdir()), [])


class Admitted(FakeGit, unittest.TestCase):
    CORE = admission.Admission.CORE
    frame = admission.Admission.frame
    folder = admission.Admission.folder
    refused = admission.Admission.refused
    pinned = admission.Admission.setUp

    def setUp(self):
        super().setUp()
        self.pinned()

    def test_a_link_to_an_identical_file_inside_the_repository_is_refused(self):
        path = self.world.repo / subject.CORE_PATH
        (self.world.repo / "copy").write_bytes(self.CORE)
        path.unlink()
        path.symlink_to(self.world.repo / "copy")
        self.refused("original or companion committed source binding refused", self.frame)

    def test_the_loaded_core_keeps_its_own_name(self):
        loaded, _ = subject.load_core(self.world.repo, self.world.head, self.companion)
        self.assertEqual(loaded.__name__, "unchanged_number_row_causal_core")


class Reception(FakeGit, Composed):
    """The command line's refusals before and after the decoder runs."""

    def setUp(self):
        super().setUp()
        world = self.world
        composition = subject.create_current_network_composition(
            core,
            world.repo,
            world.head,
            world.recipe_path,
            self.base,
            self.base_sha,
            self.network,
            self.network_sha,
        )
        self.composition, digest = self.put("composition", composition)
        projection, files = world.fresh("projection"), world.fresh("files")
        common = {
            "recipe": world.recipe_path,
            "base-approval": self.base,
            "network-approval": self.network,
            "base-approval-sha256": self.base_sha,
            "network-approval-sha256": self.network_sha,
        }
        subject.materialize_current_network_projection(
            core,
            world.repo,
            world.head,
            world.recipe_path,
            self.base,
            self.base_sha,
            self.composition,
            digest,
            projection,
            world.fresh("evidence"),
            network_approval_path=self.network,
            network_approval_sha=self.network_sha,
        )
        self.generate_options = common
        self.projection, self.files = projection, files
        (files / "original").write_bytes(world.old[PRODUCER])
        (files / "tests").write_bytes(world.old[TEST_PATH])
        (files / "log").write_text("log")
        (files / "transport").write_bytes(b"t")
        self.options = {
            **common,
            "composition": self.composition,
            "composition-sha256": digest,
            "projection": projection,
            "original-producer": files / "original",
            "test-source": files / "tests",
            "log": files / "log",
            "transport": files / "transport",
            "tis-root": files / "tis",
            "receipt": files / "receipt",
            "tis-stdout": files / "out",
            "tis-stderr": files / "err",
            "node": "node",
            "session": "s",
            "swift-exit": 1,
            "capture-exit": 0,
        }

    def run_main(self, command, options, decoder=lambda: None):
        world = self.world
        argv = ["x", "--head", world.head, "--companion-sha256", "c" * 64, command]
        for key, value in options.items():
            argv += [f"--{key}", str(value)]
        real = subprocess.run

        def run(arguments, **keywords):
            if arguments[0] != "node":
                return real(arguments, **keywords)
            decoder()
            return subprocess.CompletedProcess([], 0, b"{}", b"")

        previous = os.getcwd()
        os.chdir(world.repo)
        try:
            with (
                mock.patch.object(subject, "__file__", str(world.repo / subject.COMPANION_PATH)),
                mock.patch.object(subject, "load_core", return_value=(core, {})),
                mock.patch.object(subject, "source_frame", return_value={}),
                mock.patch.object(subject.subprocess, "run", run),
                mock.patch.object(core, "TRANSPORT_SHA", sha(b"t")),
                mock.patch.object(core, "evaluate", return_value={}),
                mock.patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                return subject.main()
        finally:
            os.chdir(previous)

    def test_a_composition_is_not_written_inside_the_repository(self):
        output = self.world.repo / "composition.json"
        options = {**self.generate_options, "output": output}
        self.refused("new outside output file required", self.run_main, "generate", options)
        self.assertFalse(output.exists())

    def test_no_verdict_file_is_written_inside_the_repository(self):
        for name in ("receipt", "tis-stdout", "tis-stderr"):
            output = self.world.repo / name
            options = {**self.options, name: output}
            self.refused("new outside output file required", self.run_main, "receive", options)
            self.assertFalse(output.exists())

    def test_a_refused_projection_never_reaches_the_decoder(self):
        (self.projection / REMAP[0]).write_bytes(b"changed")
        self.assertEqual(self.run_main("receive", self.options, self.fail), 1)
        self.assertFalse((self.files / "out").exists())

    def test_a_projection_changed_by_the_decoder_is_refused(self):
        def change():
            (self.projection / REMAP[0]).write_bytes(b"changed")

        self.assertEqual(self.run_main("receive", self.options, change), 1)
        receipt = json.loads((self.files / "receipt").read_text())
        self.assertEqual(receipt["reason"], "composed projection source image refused: " + REMAP[0])


class Arguments(unittest.TestCase):
    COMMON = {
        "recipe": "r",
        "base-approval": "b",
        "network-approval": "n",
        "base-approval-sha256": "s",
        "network-approval-sha256": "t",
    }
    PROJECTION = {"composition": "c", "composition-sha256": "d", "projection": "p"}
    RECEIVE = (
        "original-producer test-source log transport tis-root receipt tis-stdout tis-stderr "
        "node session swift-exit capture-exit"
    ).split()

    def refused_by_the_parser(self, argv):
        errors = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["x", *argv]),
            mock.patch.object(subject, "load_core", side_effect=AssertionError("parsed")),
            contextlib.redirect_stderr(errors),
            self.assertRaises(SystemExit) as caught,
        ):
            subject.main()
        self.assertEqual(caught.exception.code, 2)
        self.assertIn("arguments are required", errors.getvalue())

    def test_every_option_of_every_command_is_required(self):
        commands = {
            "generate": {**self.COMMON, "output": "o"},
            "materialize": {**self.COMMON, **self.PROJECTION, "evidence": "e"},
            "receive": {**self.COMMON, **self.PROJECTION, **dict.fromkeys(self.RECEIVE, "1")},
        }
        top = {"head": "h", "companion-sha256": "c"}
        for command, options in commands.items():
            for missing in (*top, *options):
                argv = [f"--{k}={v}" for k, v in top.items() if k != missing]
                argv.append(command)
                argv += [f"--{k}={v}" for k, v in options.items() if k != missing]
                with self.subTest(command=command, missing=missing):
                    self.refused_by_the_parser(argv)

    def test_a_command_is_required(self):
        self.refused_by_the_parser(["--head=h", "--companion-sha256=c"])


class Module(unittest.TestCase):
    def test_the_base_approval_digest_is_the_committed_approval(self):
        data = (FIXTURES / "g5-source-approvals.json.raw").read_bytes()
        self.assertEqual(subject.CURRENT_NETWORK_BASE_APPROVAL_SHA, sha(data))

    def test_run_as_a_program_exits_with_the_status_of_main(self):
        source = Path(subject.__file__).read_text(encoding="utf-8")
        guard = ast.Module(body=[ast.parse(source).body[-1]], type_ignores=[])
        names = {"__name__": "__main__", "sys": sys, "main": lambda: 7}
        with self.assertRaises(SystemExit) as caught:
            exec(compile(guard, subject.__file__, "exec"), names)
        self.assertEqual(caught.exception.code, 7)


if __name__ == "__main__":
    unittest.main()
