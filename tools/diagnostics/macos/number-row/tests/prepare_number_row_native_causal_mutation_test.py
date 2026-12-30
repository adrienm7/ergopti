#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/prepare_number_row_native_causal_mutation_test.py
"""Run the prepare_number_row_native_causal.py script against a fake Git and fixtures.

The script's pins name reviewed images, so controlled images stand in through a
fake digest and a fake Git. Swift is never executed.
"""

import hashlib
import json
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import rel

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
SCRIPT = str(Path(__file__).parents[1] / "prepare_number_row_native_causal.py")
POSITIVE_NAME = "keyboard_geometry_xctest_receipt"
DIAGNOSTICS = rel("tools", "diagnostics")
RECEIVER = f"{DIAGNOSTICS}/macos/number-row/number_row_native_causal.py"
POSITIVE = f"{DIAGNOSTICS}/macos/number-row/{POSITIVE_NAME}.py"
RECIPE = (
    f"{DIAGNOSTICS}/fixtures/number-row-native-causal/projection-manifest.original-c15.json.raw"
)
PINS = {
    RECIPE: "fdba3bfb4fa7475818991f8bdd78d1f6bac1335adca28896bd65781fd5127471",
    RECEIVER: "8163e2f3794b502a84ab7745592c995efe5d8e7edc9cf38693c84f9b159f302e",
    POSITIVE: "9cef4f9256f3604ac07d710d77c95424718012f23c6a8b472f9e5936253ac094",
    f"{DIAGNOSTICS}/macos/xctest/tis_evidence_transport.cjs": "3a42ce490161c63efcabd75154bceec8c2c1f26ec7900a66692b41ab0c8d2fc8",
    f"{DIAGNOSTICS}/macos/number-row/tests/test_number_row_native_causal.py": "09adb69fe289a38fd468b54632a199d8a7fe7f3b2a6095a2d37b135ba7cce275",
    f"{DIAGNOSTICS}/fixtures/number-row-native-causal/fixture-manifest.json.raw": "282f28cb2a621d32090f2a410f7c529b198ab1323cb68392088aae4b7bd9513d",
}
HEAD = "a" * 40
NEEDLE = b"Data(bytes: currentBytes, count: CFDataGetLength(currentData)) == originalBytes"
PRODUCER = "pkg/Producer.swift"
MODULE = b"""import builtins
import sys
import keyboard_geometry_xctest_receipt as positive

def materialize_composed_projection(*arguments):
    builtins._py9_calls.append(("composed", arguments, positive.MARK, __file__, positive.__file__))

def materialize_historical_controls(*arguments):
    builtins._py9_calls.append(("historical", arguments))
"""


def blob(path):
    return hashlib.sha1(path.encode()).hexdigest()


class World(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        previous = os.getcwd()
        os.chdir(self.repo)
        self.addCleanup(os.chdir, previous)
        self.sources = {f"pkg/File{i}.swift": f"file {i}\n".encode() for i in range(98)}
        self.sources[PRODUCER] = b"if " + NEEDLE + b" {} // " + b"tail"
        self.recipe = None
        self.images = {path: f"# {path}\n".encode() for path in PINS}
        self.images[RECEIVER] = MODULE
        self.images[POSITIVE] = b"MARK = 'admitted'\n"
        self.head = HEAD
        self.committed = {}
        self.projection, self.evidence = self.root / "projection", self.root / "evidence"
        self.projection.mkdir()
        self.evidence.mkdir()
        self.calls = []

    def rows(self):
        return [
            {"path": path, "git_blob": blob(path), "sha256": hashlib.sha256(data).hexdigest()}
            for path, data in self.sources.items()
        ]

    def publish(self):
        recipe = self.recipe or {
            "original_head": "c" * 40,
            "permitted_omission": {"path": PRODUCER},
            "paths": self.rows(),
        }
        self.images[RECIPE] = json.dumps(recipe).encode()
        for path, data in self.images.items():
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            if not (self.repo / path).is_symlink():
                (self.repo / path).write_bytes(data)

    def run_script(self, argv, drift=None, recipe_digest_once=False):
        self.publish()
        pinned = {data: PINS[path] for path, data in self.images.items()}
        real = hashlib.sha256
        seen = []

        def sha256(data=b""):
            if data in pinned:
                seen.append(pinned[data])
                if (
                    recipe_digest_once
                    and pinned[data] == PINS[RECIPE]
                    and seen.count(PINS[RECIPE]) > 1
                ):
                    return real(data)
                return SimpleNamespace(hexdigest=lambda: pinned[data])
            return real(data)

        def git(command, text=False):
            if command[:3] == ["git", "rev-parse", "HEAD"]:
                return self.head + "\n"
            self.assertEqual(command[0], "git")
            commit, path = command[2].split(":", 1)
            self.assertEqual(commit, HEAD)
            if command[1] == "rev-parse":
                return blob(path) + "\n"
            self.assertEqual(command[1], "show")
            if path == drift:
                return b"drifted"
            return self.sources.get(path, self.images.get(path))

        import builtins

        builtins._py9_calls = self.calls
        self.addCleanup(vars(builtins).pop, "_py9_calls", None)
        with (
            mock.patch.object(hashlib, "sha256", sha256),
            mock.patch.object(subprocess, "check_output", git),
            mock.patch.object(sys, "argv", ["prepare", *argv]),
        ):
            runpy.run_path(SCRIPT, run_name="__main__")

    def reset(self):
        for folder in (self.projection, self.evidence):
            shutil.rmtree(folder)
            folder.mkdir()

    def refused(self, argv, message, **options):
        with self.assertRaises(SystemExit) as caught:
            self.run_script(argv, **options)
        self.assertEqual(caught.exception.code, message)

    def plain(self, **changes):
        values = {
            "head": HEAD,
            "recipe": RECIPE,
            "projection": str(self.projection),
            "evidence": str(self.evidence),
            "receiver": RECEIVER,
            **changes,
        }
        return list(values.values())


class Counterfactual(World):
    """The five-argument form writes the one-omission projection."""

    def test_the_projection_omits_one_predicate_and_keeps_the_original_as_evidence(self):
        self.run_script(self.plain())
        for path, data in self.sources.items():
            expected = data.replace(NEEDLE, b"true") if path == PRODUCER else data
            self.assertEqual((self.projection / path).read_bytes(), expected, path)
        self.assertEqual(
            (self.evidence / "NumberRowSourceProbe.original.swift").read_bytes(),
            self.sources[PRODUCER],
        )
        report = json.loads((self.evidence / "actual-git-projection.json").read_text())
        self.assertEqual(
            {k: report[k] for k in ("actual_commit", "recipe_historical_head", "image_role")},
            {
                "actual_commit": HEAD,
                "recipe_historical_head": "c" * 40,
                "image_role": "private-counterfactual-not-canonical-product",
            },
        )
        rows = {row["path"]: row for row in report["paths"]}
        self.assertEqual(len(rows), 99)
        plain = rows["pkg/File0.swift"]
        self.assertEqual(plain["projected_git_blob"], blob("pkg/File0.swift"))
        self.assertEqual(plain["projected_sha256"], plain["sha256"])
        self.assertEqual(plain["actual_commit"], HEAD)
        producer = rows[PRODUCER]
        self.assertIsNone(producer["projected_git_blob"])
        self.assertEqual(
            producer["projected_sha256"],
            hashlib.sha256((self.projection / PRODUCER).read_bytes()).hexdigest(),
        )

    def test_the_arity_is_exactly_five(self):
        for argv in ([], self.plain()[:4], [*self.plain(), "more"]):
            self.refused(argv, "head recipe projection evidence receiver required")

    def test_another_commit_is_refused(self):
        self.head = "b" * 40
        self.refused(self.plain(), "actual CI source commit refused")

    def test_each_reviewed_input_must_match_its_pin_and_its_commit(self):
        message = "reviewed receiver/input image drift refused"
        for path in PINS:
            with self.subTest(path=path):
                self.refused(self.plain(), message, drift=path)
        other = self.repo / "other.json"
        other.write_bytes(b"{}")
        self.refused(self.plain(recipe="other.json"), message, drift="none")

    def test_the_recipe_is_checked_again_when_it_is_read(self):
        self.refused(self.plain(), "reviewed source-image recipe refused", recipe_digest_once=True)

    def test_the_projection_must_be_a_fresh_outside_directory(self):
        inside = self.repo / "p"
        inside.mkdir()
        self.refused(self.plain(projection=str(inside)), "outside projection required")
        self.refused(self.plain(projection=str(self.root)), "outside projection required")
        fresh = "fresh owned projection refused"
        (self.root / "link").symlink_to(self.projection)
        self.refused(self.plain(projection=str(self.root / "link")), fresh)
        self.refused(self.plain(projection=str(self.root / "absent")), fresh)
        (self.projection / "x").write_text("x")
        self.refused(self.plain(), fresh)

    def test_the_census_is_ninety_nine_distinct_inputs(self):
        message = "exact reviewed package input census refused"
        for rows in (self.rows()[:98], self.rows()[:98] + self.rows()[:1]):
            self.recipe = {
                "original_head": HEAD,
                "permitted_omission": {"path": PRODUCER},
                "paths": rows,
            }
            self.refused(self.plain(), message)

    def with_row(self, index, **changes):
        rows = self.rows()
        rows[index].update(changes)
        self.recipe = {
            "original_head": HEAD,
            "permitted_omission": {"path": PRODUCER},
            "paths": rows,
        }

    def test_paths_that_leave_the_projection_are_refused(self):
        for path in ("/abs/file", "a/" + "../" * 2 + "b"):
            self.reset()
            self.with_row(0, path=path)
            self.refused(self.plain(), "unsafe package input path refused")

    def test_a_row_that_differs_from_git_is_named(self):
        for change in ({"git_blob": "0" * 40}, {"sha256": "0" * 64}):
            self.reset()
            self.with_row(0, **change)
            self.refused(self.plain(), "reviewed source input drift refused: pkg/File0.swift")

    def test_the_omitted_predicate_must_be_unique(self):
        for data in (b"nothing", NEEDLE + NEEDLE):
            self.reset()
            self.sources[PRODUCER] = data
            self.refused(self.plain(), "unique final-byte omission refused")

    def test_a_recipe_without_the_producer_is_refused(self):
        self.recipe = {
            "original_head": HEAD,
            "permitted_omission": {"path": "absent"},
            "paths": self.rows(),
        }
        self.refused(self.plain(), "original producer absent")


class Composition(World):
    """The composition forms load the reviewed receiver from the admitted bytes."""

    def argv(self, flag="--composition", **changes):
        values = {
            "head": HEAD,
            "recipe": RECIPE,
            "projection": "proj",
            "evidence": "evid",
            "receiver": RECEIVER,
            "receiver_sha": PINS[RECEIVER],
            "composition": "comp",
            "composition_sha": "d" * 64,
            "approval": "appr",
            "approval_sha": "e" * 64,
            **changes,
        }
        extra = ["controls"] if flag == "--composition-controls" else []
        return [flag, *values.values(), *extra]

    def completed(self, argv):
        with self.assertRaises(SystemExit) as caught:
            self.run_script(argv)
        self.assertEqual(caught.exception.code, 0)

    def expected(self, destination, evidence="evid"):
        return (
            self.repo,
            HEAD,
            Path(RECIPE),
            Path("appr"),
            "e" * 64,
            Path("comp"),
            "d" * 64,
            Path(destination),
            Path(evidence),
        )

    def test_the_composed_projection_receives_every_argument(self):
        before = sys.modules.get(POSITIVE_NAME)
        self.completed(self.argv())
        self.assertEqual(
            self.calls,
            [
                (
                    "composed",
                    self.expected("proj"),
                    "admitted",
                    str(self.repo / RECEIVER),
                    str(self.repo / POSITIVE),
                )
            ],
        )
        self.assertIs(sys.modules.get(POSITIVE_NAME), before)

    def test_the_controls_form_adds_the_historical_projection(self):
        self.completed(self.argv("--composition-controls"))
        self.assertEqual([call[0] for call in self.calls], ["composed", "historical"])
        self.assertEqual(self.calls[1][1], (*self.expected("controls"), Path("proj")))

    def test_the_previous_positive_module_is_restored_or_left_absent(self):
        marker = SimpleNamespace()
        with mock.patch.dict(sys.modules, {POSITIVE_NAME: marker}):
            self.completed(self.argv())
            self.assertIs(sys.modules[POSITIVE_NAME], marker)
        with mock.patch.dict(sys.modules):
            sys.modules.pop(POSITIVE_NAME, None)
            self.completed(self.argv())
            self.assertNotIn(POSITIVE_NAME, sys.modules)

    def test_the_arity_of_each_form_is_exact(self):
        message = (
            "composition requires head recipe projection evidence receiver receiverSHA composition "
            "compositionSHA approval approvalSHA [historicalControlsProjection for "
            "--composition-controls]"
        )
        for argv in (
            self.argv()[:-1],
            [*self.argv(), "x"],
            self.argv("--composition-controls")[:-1],
            [*self.argv("--composition-controls"), "x"],
        ):
            self.refused(argv, message)

    def test_only_the_reviewed_receiver_and_recipe_are_accepted(self):
        receiver = "exact reviewed composition receiver required"
        self.refused(self.argv(receiver="other.py"), receiver)
        self.refused(self.argv(receiver_sha="0" * 64), receiver)
        self.refused(self.argv(recipe="other"), "original historical recipe path required")

    def test_another_commit_or_a_drifted_control_is_refused(self):
        message = "reviewed composition control source drift refused"
        for path in PINS:
            with self.subTest(path=path):
                self.refused(self.argv(), message, drift=path)
        path = self.repo / f"{DIAGNOSTICS}/macos/xctest/tis_evidence_transport.cjs"
        self.publish()
        data = path.read_bytes()
        path.unlink()
        (self.root / "real").write_bytes(data)
        path.symlink_to(self.root / "real")
        self.refused(self.argv(), message)
        self.head = "b" * 40
        self.refused(self.argv(), "actual source commit refused")
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()
