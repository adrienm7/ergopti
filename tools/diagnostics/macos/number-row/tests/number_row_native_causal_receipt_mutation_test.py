#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_receipt_mutation_test.py
"""The historical projection and the receiver command line of number_row_native_causal.py.

The node decoder is a fake.
"""

import contextlib
import io
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import number_row_native_causal as core
from number_row_causal_mutation_support import (
    AUXILIARY,
    NEEDLE,
    PRODUCER,
    REMAP,
    TEST_PATH,
    WithWorld,
    sha,
)


class Unpinned(WithWorld):
    """The historical projection that copies the original commit only."""

    def setUp(self):
        super().setUp()
        for path in self.world.old:
            self.world.write(path, self.world.old[path])
        self.world.git("reset", "-q", "--hard", self.world.original_head)
        self.destination = self.world.root / "out"

    def materialize(self, head=None, destination=None, manifest=None):
        return core.materialize_projection(
            self.world.repo,
            head or self.world.original_head,
            manifest or self.world.recipe_path,
            destination or self.destination,
        )

    def test_the_projection_is_written_and_verified(self):
        world = self.world
        proof = self.materialize()
        mutated = world.old[PRODUCER].replace(NEEDLE, b"true")
        for path, data in world.old.items():
            self.assertEqual(
                (self.destination / path).read_bytes(), mutated if path == PRODUCER else data
            )
        self.assertEqual(proof["counterfactual_producer_sha256"], sha(mutated))

    def test_recipe_destination_and_head_are_checked(self):
        self.refused(
            "pinned projection recipe refused",
            self.materialize,
            manifest=self.world.put("other.json", {}),
        )
        fresh = "fresh outside projection required"
        for destination in (self.world.fresh("exists"), self.world.repo / "x"):
            self.refused(fresh, self.materialize, destination=destination)
        self.refused("original source head refused", self.materialize, "0" * 40)
        self.world.commit()
        self.refused("actual current Git source changed", self.materialize)
        self.assertFalse(self.destination.exists())

    def test_a_destination_holding_the_repository_is_refused(self):
        with mock.patch.object(Path, "exists", lambda path: False):
            self.refused(
                "fresh outside projection required",
                self.materialize,
                destination=self.world.root,
            )

    def test_an_input_that_differs_from_the_recipe_is_refused(self):
        for key in ("git_blob", "sha256"):
            recipe = json.loads(json.dumps(self.world.recipe))
            recipe["paths"][3][key] = "0"
            manifest = self.world.put(f"{key}.json", recipe)
            with mock.patch.object(core, "MANIFEST_SHA", sha(manifest.read_bytes())):
                self.refused("original Git input refused", self.materialize, manifest=manifest)

    def test_verification_refuses_a_changed_recipe_root_census_or_image(self):
        self.materialize()
        original = self.world.old[PRODUCER]

        def verify(root=self.destination, manifest=self.world.recipe_path):
            return core.verify_projection(manifest, root, original)

        self.refused(
            "pinned projection recipe refused",
            verify,
            manifest=self.world.put("other.json", {}),
        )
        (self.world.root / "link").symlink_to(self.destination)
        for root in (self.world.root / "link", self.world.root / "absent"):
            self.refused("projection root refused", verify, root)
        link = self.destination / "link"
        link.symlink_to(self.destination / PRODUCER)
        self.refused("projection symlink refused", verify)
        link.unlink()
        link.write_bytes(b"")
        self.refused("exact projection input census refused", verify)
        link.unlink()
        (self.destination / AUXILIARY).write_bytes(b"x")
        self.refused("projection source image refused: " + AUXILIARY, verify)


class CommandLine(WithWorld):
    """The receiver's receipt, with the node decoder replaced by a fake."""

    def setUp(self):
        super().setUp()
        world = self.world
        for path in REMAP + world.network:
            world.write(path, world.old[path])
        world.head = world.commit()
        self.files = world.fresh("files")
        self.projection = self.files / "projection"
        mutated = world.old[PRODUCER].replace(NEEDLE, b"true")
        for path, data in world.old.items():
            target = self.projection / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(mutated if path == PRODUCER else data)
        (self.files / "original").write_bytes(world.old[PRODUCER])
        (self.files / "tests").write_bytes(world.old[TEST_PATH])
        (self.files / "log").write_text("log text", encoding="utf-8")
        (self.files / "transport").write_bytes(b"transport")
        patch = mock.patch.object(core, "TRANSPORT_SHA", sha(b"transport"))
        patch.start()
        self.addCleanup(patch.stop)
        self.count = 0

    def options(self, **changes):
        self.count += 1
        files = self.files
        values = {
            "manifest": self.world.recipe_path,
            "projection": self.projection,
            "original-producer": files / "original",
            "test-source": files / "tests",
            "log": files / "log",
            "transport": files / "transport",
            "tis-root": files / "tis",
            "receipt": files / f"receipt{self.count}",
            "tis-stdout": files / f"stdout{self.count}",
            "tis-stderr": files / f"stderr{self.count}",
            "node": "/fake/node",
            "session": "session-1",
            "swift-exit": 1,
            "capture-exit": 0,
            **changes,
        }
        return values

    def run_main(self, values, returncode=0, stdout=b'{"complete": true}', error=None):
        argv = ["x"] + [w for k, v in values.items() if v is not None for w in (f"--{k}", str(v))]
        real = subprocess.run
        self.node_calls = []

        def run(command, **options):
            if command[0] != "/fake/node":
                return real(command, **options)
            self.node_calls.append((command, options))
            if error:
                raise error
            return SimpleNamespace(returncode=returncode, stdout=stdout, stderr=b"err")

        previous = os.getcwd()
        os.chdir(self.world.repo)
        try:
            with (
                mock.patch.object(core.subprocess, "run", side_effect=run),
                mock.patch.object(core, "evaluate", return_value={"ok": 1}) as evaluate,
                mock.patch.object(sys, "argv", argv),
            ):
                status = core.main()
        finally:
            os.chdir(previous)
        self.evaluate = evaluate
        text = Path(values["receipt"]).read_text()
        self.assertTrue(text.endswith("}\n"))
        receipt = json.loads(text)
        self.assertEqual(list(receipt), sorted(receipt))
        return status, receipt

    def test_a_received_verdict_is_written_with_its_projection_proof(self):
        values = self.options()
        status, receipt = self.run_main(values)
        self.assertEqual((status, receipt["ok"]), (0, 1))
        self.assertEqual(
            receipt["projection_proof"]["original_producer_sha256"],
            sha(self.world.old[PRODUCER]),
        )
        command, options = self.node_calls[0]
        self.assertEqual(
            command,
            [
                "/fake/node",
                "-e",
                core.TIS_SCRIPT,
                str(self.files / "transport"),
                str(self.files / "tis"),
                "session-1",
            ],
        )
        self.assertEqual(options, {"capture_output": True, "timeout": 15, "check": False})
        self.evaluate.assert_called_once_with(
            self.world.old[TEST_PATH], "log text", 1, 0, {"complete": True}, 0
        )
        self.assertEqual(values["tis-stdout"].read_bytes(), b'{"complete": true}')
        self.assertEqual(values["tis-stderr"].read_bytes(), b"err")

    def test_a_failed_decoder_hands_no_closures_on(self):
        self.run_main(self.options(), returncode=3, stdout=b"junk")
        self.assertEqual(self.evaluate.call_args.args[4:], (None, 3))

    def refusal(self, reason, values=None, **options):
        status, receipt = self.run_main(values or self.options(), **options)
        self.assertEqual(
            (status, receipt),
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

    def test_detached_tests_changed_transport_and_errors_are_receipted(self):
        (self.files / "other").write_bytes(b"x")
        self.refusal(
            "test source detached from projection",
            self.options(**{"test-source": self.files / "other"}),
        )
        self.refusal("original TIS transport changed", self.options(transport=self.files / "other"))
        for error in (OSError("o"), subprocess.TimeoutExpired("node", 15)):
            self.refusal(str(error), error=error)

    def test_a_composition_needs_all_five_inputs_and_is_joined_twice(self):
        record = self.world.record(AUXILIARY)
        for path in (AUXILIARY,):
            (self.projection / path).write_bytes(self.world.new[path])
        approval, approval_sha = self.approval(record)
        composition = core.create_composition(
            self.world.repo, self.world.head, self.world.recipe_path, approval, approval_sha
        )
        composed = self.world.put("composition.json", composition)
        extra = {
            "composition": composed,
            "source-approval": approval,
            "composition-sha256": sha(composed.read_bytes()),
            "source-approval-sha256": approval_sha,
            "source-head": self.world.head,
        }
        real = core.verify_composed_projection
        with mock.patch.object(core, "verify_composed_projection", side_effect=real) as verify:
            status, receipt = self.run_main(self.options(**extra))
        self.assertEqual((status, verify.call_count), (0, 2), receipt)
        self.assertEqual(receipt["projection_proof"]["actual_commit"], self.world.head)
        for missing in extra:
            self.refusal(
                "complete separately received composition inputs required",
                self.options(**{**extra, missing: None}),
            )

    def test_the_required_options(self):
        for name in self.options():
            with (
                self.subTest(name),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as caught,
            ):
                self.run_main(self.options(**{name: None}))
            self.assertEqual(caught.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
