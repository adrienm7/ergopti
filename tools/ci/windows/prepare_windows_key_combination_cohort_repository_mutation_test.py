# tools/ci/windows/prepare_windows_key_combination_cohort_repository_mutation_test.py

"""
==============================================================================
MODULE: Cohort Input Preparer Command Mutation Tests
DESCRIPTION:
The whole preparation command on a constructed Git repository whose committed
bundle builder is a small stand-in. Everything is written to temporary folders.
==============================================================================
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import prepare_windows_key_combination_cohort_inputs as owner  # noqa: E402
import prepare_windows_key_combination_cohort_inputs_mutation_test as base  # noqa: E402


class Repository(unittest.TestCase):
    """The whole command on a real, constructed Git checkout."""

    FILES = {
        **{path: f"build input {path}\n" for path in base.BUILDS},
        base.BUILDER: base.BUILDER_SOURCE,
        base.BUNDLE_MANIFEST: '{"includes": ["runtime"]}',
        "runtime/asset": "asset\n",
        "legacy/one": "one\n",
    }

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="cohort-mutation-")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.checkout = self.base / "checkout"
        for path, text in self.FILES.items():
            target = self.checkout / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(text.encode())
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-qm", "fixture")
        self.commit = self.git("rev-parse", "HEAD")
        self.output = self.base / "output"
        self.legacy = {
            "cohorts": [{"planned": 16}, {"planned": 12}],
            "planned_total": 28,
            "expected_children": 4,
            "source_sha256": {"legacy/one": "stale"},
        }

    def git(self, *args):
        environment = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_AUTHOR_NAME="fixture",
            GIT_AUTHOR_EMAIL="fixture@example.invalid",
            GIT_COMMITTER_NAME="fixture",
            GIT_COMMITTER_EMAIL="fixture@example.invalid",
        )
        return subprocess.run(
            ["git", "-C", str(self.checkout), *args],
            env=environment,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()

    def arguments(self, *extra, commit=None, output=None):
        legacy = self.base / "legacy.json"
        legacy.write_text(json.dumps(self.legacy), encoding="utf-8")
        return [
            "--checkout",
            str(self.checkout),
            "--actual-commit",
            commit or self.commit,
            "--legacy-inputs",
            str(legacy),
            "--output",
            str(output or self.output),
            *extra,
        ]

    def prepare(self, *extra, pin=None, **kwargs):
        argv = self.arguments(*extra, **kwargs)
        frame = base.digest((self.base / "legacy.json").read_bytes())
        with (
            patch.object(sys, "argv", ["prepare", *argv]),
            patch.object(owner, "LEGACY_SHA", pin or frame),
        ):
            owner.main()
        return frame

    def refused(self, message, *extra, **kwargs):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            self.prepare(*extra, **kwargs)
        self.assertFalse((self.output / "source-provenance-receipt.json").exists())

    def test_the_generated_inputs_and_receipt_describe_the_committed_sources(self):
        frame = self.prepare()
        expected_order = ["legacy/one", *sorted([*base.BUILDS, "runtime/asset"])]
        hashes = {path: base.digest(self.FILES[path].encode()) for path in expected_order}
        generated = (self.output / "windows-key-combination-cohort-inputs.json").read_bytes()
        updated = dict(self.legacy, source_sha256=hashes)
        self.assertEqual(generated, (json.dumps(updated, indent=2) + "\n").encode())
        self.assertEqual(list(json.loads(generated)["source_sha256"]), expected_order)
        text = (self.output / "source-provenance-receipt.json").read_text()
        receipt = json.loads(text)
        self.assertEqual(text, json.dumps(receipt, indent=2) + "\n")
        sources = receipt.pop("sources")
        self.assertEqual(
            receipt,
            {
                "schema": 1,
                "role": "actual-git-source-provenance-not-behavioral-oracle",
                "source_commit": self.commit,
                "source_tree": self.git("rev-parse", "HEAD^{tree}"),
                "legacy_inputs_sha256": frame,
                "generated_inputs_sha256": base.digest(generated),
                "original_source_count": 1,
                "current_source_count": len(expected_order),
                "retained_original_path_order": True,
                "produced_native_artifacts": base.PRODUCED,
                "produced_native_receiving": "separate original PAC source/artifact receipt "
                "required; not qualified here",
                "native28": "UNRUN",
                "runtime_admission": False,
                "final_cohort_tools_required": False,
                "final_cohort_tools_present": [],
                "generated_inputs_self_hashed": False,
            },
        )
        self.assertEqual([item["path"] for item in sources], expected_order)
        self.assertEqual(
            sources[0],
            {
                "path": "legacy/one",
                "mode": "100644",
                "type": "blob",
                "git_blob": self.git("rev-parse", "HEAD:legacy/one"),
                "sha256": hashes["legacy/one"],
                "roles": ["retained-original-cohort-source"],
            },
        )

    def test_the_enrollment_flag_is_enforced_and_recorded(self):
        self.refused(
            "Final Git helper/preparer/control source enrollment is incomplete",
            "--require-enrollment",
        )
        for path in base.ENROLLMENT:
            target = self.checkout / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"tool\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "tools")
        self.commit = self.git("rev-parse", "HEAD")
        shutil.rmtree(self.output)
        self.prepare("--require-enrollment")
        receipt = json.loads((self.output / "source-provenance-receipt.json").read_text())
        self.assertIs(receipt["final_cohort_tools_required"], True)
        self.assertEqual(receipt["final_cohort_tools_present"], base.ENROLLMENT)

    def test_the_commit_must_be_a_full_lowercase_head(self):
        for commit in (self.commit[:39], self.commit + "0", self.commit.upper(), "HEAD"):
            with self.subTest(commit=commit):
                self.refused("Actual Git commit required", commit=commit)
        self.refused("HEAD is not actual received source", commit="0" * 40)
        self.assertFalse(self.output.exists())

    def test_the_checkout_must_exist(self):
        self.checkout = self.base / "absent"
        with self.assertRaises(FileNotFoundError):
            self.prepare()

    def test_each_part_of_the_behavioural_census_is_checked(self):
        self.refused("Original independent cohort frame changed", pin="0" * 64)
        for key, value in (
            ("cohorts", [{"planned": 15}, {"planned": 12}]),
            ("cohorts", [{"planned": 16}]),
            ("planned_total", 27),
            ("expected_children", 3),
        ):
            saved = self.legacy[key]
            self.legacy[key] = value
            with self.subTest(key=key, value=value):
                self.refused("Original behavioral census changed")
            self.legacy[key] = saved
        self.assertFalse(self.output.exists())

    def test_an_occupied_output_is_refused(self):
        self.output.mkdir()
        self.refused("Occupied output refused")
        dangling = self.base / "dangling"
        dangling.symlink_to(self.base / "nowhere")
        self.refused("Occupied output refused", output=dangling)

    def test_a_modified_working_file_is_refused(self):
        (self.checkout / "runtime/asset").write_bytes(b"changed")
        self.refused("Runtime/compiler source differs from committed Git")

    def test_a_tree_or_head_that_moves_during_the_read_is_refused(self):
        real_tree, real_git = owner.tree, owner.git
        calls = []

        def moving_tree(root, commit):
            calls.append(1)
            result = real_tree(root, commit)
            if len(calls) > 1:
                result["new"] = base.row()
            return result

        with patch.object(owner, "tree", moving_tree):
            self.refused("Git source identity changed")
        shutil.rmtree(self.output)
        heads = []

        def moving_head(root, *args, **kwargs):
            if args == ("rev-parse", "HEAD"):
                heads.append(1)
                if len(heads) > 1:
                    return b"1" * 40 + b"\n"
            return real_git(root, *args, **kwargs)

        with patch.object(owner, "git", moving_head):
            self.refused("Git source identity changed")

    def test_a_source_that_changes_after_its_first_read_is_refused(self):
        real = owner.disk_image
        seen = []

        def changing(root, path):
            seen.append(path)
            return b"later" if seen.count(path) > 1 else real(root, path)

        with patch.object(owner, "disk_image", changing):
            self.refused("Final source image changed")

    def test_the_script_runs_and_describes_the_enrollment_option(self):
        script = HERE / "prepare_windows_key_combination_cohort_inputs.py"
        result = subprocess.run(
            [sys.executable, str(script), "--help"], capture_output=True, text=True, check=True
        )
        self.assertIn(
            "Refuse unless the final helper/preparer/control files are committed; "
            "generated inputs never self-hash",
            " ".join(result.stdout.split()).replace("- ", "-"),
        )
        missing = subprocess.run(
            [sys.executable, str(script)], capture_output=True, text=True, check=False
        )
        self.assertEqual(missing.returncode, 2)
        self.assertIn(
            "the following arguments are required: "
            "--checkout, --actual-commit, --legacy-inputs, --output\n",
            missing.stderr,
        )
        self.assertNotIn("XX", result.stdout)


if __name__ == "__main__":
    unittest.main()
