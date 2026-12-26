#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_current_network_causal_admission_mutation_test.py
"""Source admission and command line of number_row_current_network_causal.py.

The node decoder is a fake.
"""

import contextlib
import io
import json
import os
import subprocess
import sys
import unittest
from types import ModuleType
from unittest import mock

from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import number_row_current_network_causal as subject
import number_row_native_causal as core
from number_row_causal_mutation_support import (
    PRODUCER,
    TEST_PATH,
    Composed,
    Refusals,
    World,
    sha,
)


class Admission(Refusals):
    """The committed source images the companion executes."""

    CORE = b"import keyboard_geometry_xctest_receipt as positive\nSEEN = positive.MARK\n"

    def setUp(self):
        self.world = world = World(self.folder())
        self.files = {path: f"# {path}\n".encode() for path in subject.FIXED_SOURCE_PINS}
        self.files[subject.CORE_PATH] = self.CORE
        self.files[subject.POSITIVE_PATH] = b"MARK = 'admitted'\n"
        self.pins = {path: sha(data) for path, data in self.files.items()}
        self.files[subject.COMPANION_PATH] = b"companion\n"
        for path, data in self.files.items():
            world.write(path, data)
        world.head = world.commit()
        self.companion = sha(b"companion\n")
        patch = mock.patch.object(subject, "FIXED_SOURCE_PINS", self.pins)
        patch.start()
        self.addCleanup(patch.stop)

    def frame(self, head=None, companion=None):
        return subject.source_frame(
            self.world.repo, self.world.head if head is None else head, companion or self.companion
        )

    def test_every_pinned_image_is_returned(self):
        self.assertEqual(self.frame(), self.files)

    def test_the_bindings_are_full_and_current(self):
        message = "actual committed source and independently received companion binding required"
        for head, companion in (
            (self.world.head[:39], None),
            (7, None),
            (self.world.original_head, None),
            (None, "a" * 63),
            (None, 7),
        ):
            self.refused(message, self.frame, head, companion)

    def test_a_drifted_linked_redirected_or_irregular_image_is_refused(self):
        path = self.world.repo / subject.CORE_PATH
        message = "original or companion committed source binding refused"
        path.write_bytes(b"drift")
        self.refused(message, self.frame)
        path.write_bytes(self.CORE)
        with mock.patch.dict(self.pins, {subject.CORE_PATH: "0" * 64}):
            self.refused(message, self.frame)
        path.unlink()
        (self.world.root / "real").write_bytes(self.CORE)
        path.symlink_to(self.world.root / "real")
        self.refused(message, self.frame)
        path.unlink()
        path.write_bytes(self.CORE)
        path.chmod(0o755)
        self.world.head = self.world.commit()
        self.refused(message, self.frame)

    def test_an_image_differing_from_its_commit_is_refused(self):
        path = self.world.repo / subject.CORE_PATH
        path.write_bytes(b"drift")
        with mock.patch.dict(self.pins, {subject.CORE_PATH: sha(b"drift")}):
            self.refused("original or companion committed source binding refused", self.frame)

    def test_an_uncommitted_image_is_refused(self):
        self.world.git("rm", "-q", "--cached", subject.CORE_PATH)
        self.world.git("commit", "-qm", "d")
        self.world.head = self.world.git("rev-parse", "HEAD").strip()
        self.refused("one exact source image required", self.frame)

    def test_a_head_that_moves_while_images_are_read_is_refused(self):
        real, answers = subprocess.check_output, iter([self.world.head + "\n", "x\n"])

        def check(command, **options):
            return next(answers) if command[1] == "rev-parse" else real(command, **options)

        with mock.patch.object(subject.subprocess, "check_output", side_effect=check):
            self.refused("source changed during image admission", self.frame)

    def test_the_core_is_executed_from_the_admitted_bytes(self):
        for previous in (None, ModuleType("previous")):
            with mock.patch.dict(sys.modules):
                sys.modules.pop("keyboard_geometry_xctest_receipt", None)
                if previous:
                    sys.modules["keyboard_geometry_xctest_receipt"] = previous
                loaded, images = subject.load_core(self.world.repo, self.world.head, self.companion)
                self.assertIs(sys.modules.get("keyboard_geometry_xctest_receipt"), previous)
            self.assertEqual((loaded.SEEN, images), ("admitted", self.files))
            self.assertEqual(loaded.__file__, str(self.world.repo / subject.CORE_PATH))

    def test_images_changing_during_the_load_are_refused(self):
        real = subject.source_frame
        answers = iter([lambda *a: real(*a), lambda *a: {}])
        with mock.patch.object(subject, "source_frame", lambda *a: next(answers)(*a)):
            self.refused(
                "admitted source changed during retained-byte load",
                subject.load_core,
                self.world.repo,
                self.world.head,
                self.companion,
            )

    def test_outputs_are_new_files_outside_the_repository(self):
        repo, root = self.world.repo, self.world.root
        subject.new_outside_file(repo, root / "new")
        (root / "old").write_bytes(b"")
        (root / "dangling").symlink_to(root / "nowhere")
        for path in (root / "old", root / "dangling", root / "no/x", repo / "x"):
            self.refused("new outside output file required", subject.new_outside_file, repo, path)


class CommandLine(Composed):
    def setUp(self):
        super().setUp()
        world = self.world
        companion = world.repo / subject.COMPANION_PATH
        companion.parent.mkdir(parents=True, exist_ok=True)
        companion.write_bytes(b"companion\n")
        self.files = world.fresh("files")
        self.count = 0
        self.frames = [{"same": b""}]

    def run_main(self, command, options, frame=None, where=None, node=None):
        world = self.world
        argv = ["x", "--head", world.head, "--companion-sha256", "c" * 64, command]
        for key, value in options.items():
            if value is not None:
                argv += [f"--{key}", str(value)]
        real = subprocess.run

        def run(arguments, **keywords):
            if arguments[0] != "node":
                return real(arguments, **keywords)
            self.node = (arguments, keywords)
            return node

        output = io.StringIO()
        previous = os.getcwd()
        os.chdir(world.repo)
        try:
            with (
                mock.patch.object(
                    subject, "__file__", str(where or world.repo / subject.COMPANION_PATH)
                ),
                mock.patch.object(subject, "load_core", return_value=(core, {"a": b"1"})) as load,
                mock.patch.object(subject, "source_frame", return_value=frame or {"a": b"1"}),
                mock.patch.object(subject.subprocess, "run", side_effect=run),
                mock.patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(output),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                status = subject.main()
        finally:
            os.chdir(previous)
        load.assert_called_once_with(world.repo, world.head, "c" * 64)
        return status, output.getvalue()

    def contract_options(self):
        return {
            "recipe": self.world.recipe_path,
            "base-approval": self.base,
            "network-approval": self.network,
            "base-approval-sha256": self.base_sha,
            "network-approval-sha256": self.network_sha,
        }

    def generate(self):
        output = self.files / "composition.json"
        status, printed = self.run_main("generate", {**self.contract_options(), "output": output})
        self.composed = output
        return status, json.loads(printed)

    def test_generate_materialize_and_receive(self):
        status, report = self.generate()
        data = self.composed.read_bytes()
        self.assertEqual(
            data.decode(), json.dumps(json.loads(data), indent=2, sort_keys=True) + "\n"
        )
        self.assertEqual(
            (status, report),
            (
                0,
                {
                    "actual_commit": self.world.head,
                    "composition_sha256": sha(data),
                    "native_execution": "UNRUN",
                },
            ),
        )
        common = {
            **self.contract_options(),
            "composition": self.composed,
            "composition-sha256": sha(data),
            "projection": self.world.fresh("projection"),
        }
        status, printed = self.run_main(
            "materialize", {**common, "evidence": self.world.fresh("evidence")}
        )
        self.assertEqual(
            (status, json.loads(printed)),
            (0, {"actual_commit": self.world.head, "native_execution": "UNRUN"}),
        )
        self.receive(common)

    def receive(self, common):
        world, files = self.world, self.files
        (files / "original").write_bytes(world.old[PRODUCER])
        (files / "tests").write_bytes(world.old[TEST_PATH])
        (files / "log").write_text("log")
        (files / "transport").write_bytes(b"t")
        (files / "other").write_bytes(b"o")

        def options(**changes):
            self.count += 1
            return {
                **common,
                "original-producer": files / "original",
                "test-source": files / "tests",
                "log": files / "log",
                "transport": files / "transport",
                "tis-root": files / "tis",
                "receipt": files / f"receipt{self.count}",
                "tis-stdout": files / f"out{self.count}",
                "tis-stderr": files / f"err{self.count}",
                "node": "node",
                "session": "s",
                "swift-exit": 1,
                "capture-exit": 0,
                **changes,
            }

        def receipt(values, returncode=0, frame=None):
            node = subprocess.CompletedProcess([], returncode, b'{"k": 1}', b"e")
            status, _ = self.run_main("receive", values, frame=frame, node=node)
            text = values["receipt"].read_text()
            self.assertTrue(text.endswith("}\n"))
            self.assertEqual(list(json.loads(text)), sorted(json.loads(text)))
            return status, json.loads(text)

        with (
            mock.patch.object(core, "TRANSPORT_SHA", sha(b"t")),
            mock.patch.object(core, "evaluate", return_value={"ok": 1}) as evaluate,
        ):
            values = options()
            status, value = receipt(values)
            self.assertEqual((status, value["ok"]), (0, 1))
            self.assertEqual(value["projection_proof"]["actual_commit"], world.head)
            evaluate.assert_called_with(world.old[TEST_PATH], "log", 1, 0, {"k": 1}, 0)
            self.assertEqual(
                self.node[0],
                ["node", "-e", core.TIS_SCRIPT, str(files / "transport"), str(files / "tis"), "s"],
            )
            self.assertEqual(self.node[1], {"capture_output": True, "timeout": 15, "check": False})
            self.assertEqual(values["tis-stdout"].read_bytes(), b'{"k": 1}')
            self.assertEqual(values["tis-stderr"].read_bytes(), b"e")
            receipt(options(), returncode=2)
            evaluate.assert_called_with(world.old[TEST_PATH], "log", 1, 0, None, 2)
            for values, frame, reason in (
                (
                    options(**{"test-source": files / "other"}),
                    None,
                    "test source detached from actual projection",
                ),
                (options(transport=files / "other"), None, "original TIS transport changed"),
                (
                    options(),
                    {"z": b""},
                    "original or companion source changed after native verdict",
                ),
            ):
                self.assertEqual(
                    receipt(values, frame=frame),
                    (
                        1,
                        {
                            "schema": 1,
                            "expected_red_received": False,
                            "reason": reason,
                            "canonical_product_source_qualified": False,
                            "physical_keyboard_qualified": False,
                            "application_launch_qualified": False,
                        },
                    ),
                )

    def test_a_source_changing_after_generation_or_materialization_is_refused(self):
        output = self.files / "c.json"
        self.refused(
            "source changed before composition publication",
            self.run_main,
            "generate",
            {**self.contract_options(), "output": output},
            frame={"z": b""},
        )
        self.assertFalse(output.exists())
        self.generate()
        common = {
            **self.contract_options(),
            "composition": self.composed,
            "composition-sha256": sha(self.composed.read_bytes()),
            "projection": self.world.fresh("projection"),
            "evidence": self.world.fresh("evidence"),
        }
        self.refused(
            "source changed after projection materialization",
            self.run_main,
            "materialize",
            common,
            frame={"z": b""},
        )

    def test_only_the_committed_companion_path_may_run(self):
        link = self.files / "link"
        link.symlink_to(self.world.repo / subject.COMPANION_PATH)
        for where in (self.files / "elsewhere", link):
            with self.assertRaises(ValueError) as caught:
                self.run_main(
                    "generate",
                    {**self.contract_options(), "output": self.files / "o"},
                    where=where,
                )
            self.assertEqual(str(caught.exception), "exact committed companion path required")


if __name__ == "__main__":
    unittest.main()
