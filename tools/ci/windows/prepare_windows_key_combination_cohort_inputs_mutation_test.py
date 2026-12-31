# tools/ci/windows/prepare_windows_key_combination_cohort_inputs_mutation_test.py

"""
==============================================================================
MODULE: Cohort Input Preparer Mutation Tests
DESCRIPTION:
Behavioral controls of prepare_windows_key_combination_cohort_inputs.py on a
constructed Git repository whose committed bundle builder is a small stand-in.
No AHK, Node or native build runs; everything is written to temporary folders.
==============================================================================
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from types import SimpleNamespace
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import prepare_windows_key_combination_cohort_inputs as owner  # noqa: E402

sys.path.insert(0, str(HERE.parents[1] / "lib"))
from paths import REPO_ROOT, repo  # noqa: E402


def at(path_id, *parts):
    """A repository-relative path named through the paths manifest."""
    return repo(path_id, *parts).relative_to(REPO_ROOT).as_posix()


WIN = at("ergoptia.windows") + "/"
SHARED = at("ergoptia.shared") + "/"
BUILDER = at("tools.build", "release/build_static_bundle.py")
BUNDLE_MANIFEST = at("tools.build", "windows/windows_bundle_manifest.json")
PRODUCED = [
    WIN + "vendor/ergopti_network_pac" + suffix for suffix in (".LICENSE.txt", ".exe", ".json")
]
ENROLLMENT = sorted(
    [
        at("tools.ci", "windows/run-windows-key-combination-cohorts.cjs"),
        at("tools.ci", "windows/prepare_windows_key_combination_cohort_inputs.py"),
        at("tools.test", "test-windows-key-combination-cohorts.cjs"),
        at("tools.test", "test_windows_key_combination_source_roster.py"),
        at("tools.test", "validate-ahk-suite-manifest.cjs"),
        at("tools.ci", "windows/windows-key-combination-cohort-original-inputs.json"),
        at("tools.test", "portable-control-inputs.json"),
    ]
)
BUILDS = [
    at("github.workflows", "ci-windows.yml"),
    ".node-version",
    "package.json",
    "package-lock.json",
    BUILDER,
    BUNDLE_MANIFEST,
    at("tools.build", "generators/build-features-manifest.js"),
    at("tools.lib", "paths.cjs"),
    at("tools.lib", "features/configuration-scopes.cjs"),
    at("tools.build", "windows/build_windows_nav_owner.ps1"),
    at("tools.build", "windows/build_windows_network_pac.ps1"),
    at("tools.build", "release/prepare_network_pac_sources.py"),
    SHARED + "core/network/data/linux_native_runtime.json",
    SHARED + "core/network/data/pac_helpers.js",
]

# The committed builder stand-in: a dataclass needs its module in sys.modules,
# as the real builder does.
BUILDER_SOURCE = """
import dataclasses, json, sys
from types import SimpleNamespace

@dataclasses.dataclass
class Include:
    source: str

def load_manifest(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    return SimpleNamespace(
        includes=[Include(s) for s in data["includes"]],
        excludes=[],
        not_shipped=data.get("not_shipped", []),
        required=[Include(s) for s in data.get("required", [])],
        loaded_from=path,
        module_file=__file__,
        registered=sys.modules[__name__].__dict__ is globals(),
    )
"""


def digest(data):
    return hashlib.sha256(data).hexdigest()


def row(mode="100644", kind="blob", blob="0" * 40):
    return (mode, kind, blob)


class Constants(unittest.TestCase):
    def test_the_pinned_inputs_are_the_committed_original_frame(self):
        original = HERE / "windows-key-combination-cohort-original-inputs.json"
        self.assertEqual(owner.LEGACY_SHA, digest(original.read_bytes()))

    def test_the_declared_closures_are_exactly_the_reviewed_paths(self):
        self.assertEqual(sorted(owner.ENROLLMENT_INPUTS), ENROLLMENT)
        self.assertEqual(sorted(owner.BUILD_INPUTS), sorted(BUILDS))
        self.assertEqual(sorted(owner.PRODUCED), PRODUCED)

    def test_demand_raises_the_given_message_only_when_false(self):
        owner.demand(True, "unused")
        with self.assertRaisesRegex(ValueError, "^why$"):
            owner.demand(False, "why")


class GitReceiving(unittest.TestCase):
    def test_git_is_read_only_bounded_and_refuses_status_or_stderr(self):
        seen = []

        def run(argv, **kwargs):
            seen.append((argv, kwargs))
            return SimpleNamespace(returncode=self.status, stderr=self.noise, stdout=b"out")

        with patch.object(owner.subprocess, "run", run):
            self.status, self.noise = 0, b""
            self.assertEqual(owner.git(Path("/r"), "cat-file", "x", data=b"in"), b"out")
            for self.status, self.noise in ((1, b""), (0, b"warning"), (1, b"fatal")):
                with self.assertRaisesRegex(ValueError, "^Read-only Git receiving failed$"):
                    owner.git(Path("/r"), "rev-parse", "HEAD")
        argv, kwargs = seen[0]
        self.assertEqual(argv, ["git", "-C", str(Path("/r")), "cat-file", "x"])
        self.assertEqual(kwargs["input"], b"in")
        self.assertEqual(kwargs["env"]["GIT_OPTIONAL_LOCKS"], "0")
        self.assertEqual(kwargs["env"]["PATH"], os.environ["PATH"])
        self.assertEqual(
            (kwargs["stdout"], kwargs["stderr"], kwargs["timeout"], kwargs["check"]),
            (subprocess.PIPE, subprocess.PIPE, 120, False),
        )

    def test_tree_rows_keep_mode_kind_blob_and_refuse_duplicates(self):
        listing = b"100644 blob aaa\ta b\0" + b"120000 blob bbb\tdir/\xc3\xa9\tz\0"
        with patch.object(owner, "git", return_value=listing) as git:
            self.assertEqual(
                owner.tree("root", "commit"),
                {"a b": ("100644", "blob", "aaa"), "dir/é\tz": ("120000", "blob", "bbb")},
            )
        git.assert_called_once_with("root", "ls-tree", "-r", "-z", "commit")
        # An empty record is skipped wherever it sits, and a path must be UTF-8.
        with patch.object(owner, "git", return_value=b"\x00100644 blob a\tp\x00"):
            self.assertEqual(list(owner.tree("root", "commit")), ["p"])
        with patch.object(owner, "git", return_value=b"100644 blob a\t\xff\x00"):
            with self.assertRaises(UnicodeDecodeError):
                owner.tree("root", "commit")
        with patch.object(owner, "git", return_value=b"100644 blob a\tp\0" * 2):
            with self.assertRaisesRegex(ValueError, "^Duplicate Git source path$"):
                owner.tree("root", "commit")

    def test_only_committed_regular_blobs_are_read(self):
        rows = {
            "plain": row(blob="p"),
            "exec": row("100755", blob="e"),
            "link": row("120000"),
            "submodule": row("100644", "commit"),
        }
        with patch.object(owner, "git", side_effect=lambda root, *args: " ".join(args)):
            self.assertEqual(owner.blob("root", rows, "plain"), "cat-file blob p")
            self.assertEqual(owner.blob("root", rows, "exec"), "cat-file blob e")
            for path in ("link", "submodule", "absent"):
                with self.subTest(path=path):
                    with self.assertRaisesRegex(
                        ValueError, "^Source must be a committed regular file$"
                    ):
                        owner.blob("root", rows, path)


class DiskImage(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="cohort-mutation-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "d").mkdir()
        (self.root / "d" / "f").write_bytes(b"bytes")

    def test_a_regular_file_is_returned(self):
        self.assertEqual(owner.disk_image(self.root, "d/f"), b"bytes")

    def test_unsafe_pieces_and_directories_are_refused(self):
        for path in ("/d/f", "d//f", "d/./f", "d/../d/f", "d\\f", "d/f/"):
            with self.subTest(path=path):
                with self.assertRaisesRegex(ValueError, "^Unsafe source path$"):
                    owner.disk_image(self.root, path)
        with self.assertRaisesRegex(ValueError, "^Source is not regular$"):
            owner.disk_image(self.root, "d")

    def test_a_link_at_any_level_is_refused(self):
        (self.root / "l").symlink_to(self.root / "d")
        (self.root / "d" / "lf").symlink_to(self.root / "d" / "f")
        for path in ("l/f", "d/lf"):
            with self.subTest(path=path):
                with self.assertRaisesRegex(ValueError, "^Source symlink refused$"):
                    owner.disk_image(self.root, path)

    def test_runtime_bytes_must_equal_committed_bytes(self):
        owner.validate_image(b"a", b"a")
        with self.assertRaisesRegex(
            ValueError, "^Runtime/compiler source differs from committed Git$"
        ):
            owner.validate_image(b"a", b"b")


class ManifestModel(unittest.TestCase):
    NAME = "_windows91_original_bundle_resolver"

    def model(self, evidence, builder=BUILDER_SOURCE):
        images = {BUILDER: builder.encode(), BUNDLE_MANIFEST: b'{"includes": ["a"]}'}
        with patch.object(owner, "blob", lambda root, rows, path: images[path]):
            return owner.manifest_model(Path("/checkout"), {}, evidence)

    def test_the_committed_resolver_runs_on_the_committed_manifest_copy(self):
        with tempfile.TemporaryDirectory(prefix="cohort-mutation-") as folder:
            manifest = self.model(Path(folder))
            copy = Path(folder) / "committed-windows-bundle-manifest.json"
            self.assertEqual(copy.read_bytes(), b'{"includes": ["a"]}')
            self.assertEqual(manifest.loaded_from, copy)
        self.assertEqual([include.source for include in manifest.includes], ["a"])
        self.assertEqual(manifest.module_file, str(Path("/checkout") / BUILDER))
        self.assertTrue(manifest.registered)
        self.assertNotIn(self.NAME, sys.modules)

    def test_the_resolver_runs_as_the_module_of_its_own_private_name(self):
        running = f"assert sys.modules[{self.NAME!r}].__dict__ is globals()"
        with tempfile.TemporaryDirectory(prefix="cohort-mutation-") as folder:
            self.model(Path(folder), f"{BUILDER_SOURCE}\n{running}\n")

    def test_a_prior_module_of_that_name_is_restored_even_on_failure(self):
        prior = types.ModuleType(self.NAME)
        with (
            patch.dict(sys.modules, {self.NAME: prior}),
            tempfile.TemporaryDirectory(prefix="cohort-mutation-") as folder,
        ):
            self.model(Path(folder))
            self.assertIs(sys.modules[self.NAME], prior)
            with self.assertRaises(ZeroDivisionError):
                self.model(Path(folder), "1 / 0")
            self.assertIs(sys.modules[self.NAME], prior)


class Group:
    def __init__(self, suffix):
        self.suffix = suffix

    def matches(self, path):
        return path.endswith(self.suffix)


class Selection(unittest.TestCase):
    def manifest(self, includes=(), excludes=(), not_shipped=(), required=()):
        return SimpleNamespace(
            includes=[SimpleNamespace(source=s) for s in includes],
            excludes=[Group(s) for s in excludes],
            not_shipped=list(not_shipped),
            required=[SimpleNamespace(source=s) for s in required],
        )

    def select(self, paths, manifest=None, legacy=(), require=False):
        rows = {path: row() for path in [*BUILDS, *paths]}
        return owner.selected_paths(
            {"source_sha256": {path: "x" for path in legacy}},
            rows,
            manifest or self.manifest(),
            require,
        )

    def roles(self, path, **kwargs):
        return self.select([path], **kwargs).get(path)

    def test_each_path_family_gets_its_own_role(self):
        for path, role in (
            (WIN + "a.ahk", "windows-compiler-test-native-build-source-superset"),
            (SHARED + "lib/a.ahk", "shared-ahk-include-source-superset"),
            (SHARED + "tests/f.json", "shared-registered-fixture-source-superset"),
            (SHARED + "core/network/native/p.c", "original-native-pac-build-source"),
            (at("tools.test", "portable-control-inputs.json"), "declared-cohort-tool-source"),
        ):
            with self.subTest(path=path):
                self.assertEqual(self.roles(path), [role])
        for path in (WIN + "README.md", SHARED + "lib/a.lua", "apps/other/a.ahk", *PRODUCED):
            with self.subTest(path=path):
                self.assertIsNone(self.roles(path))
        for path in BUILDS:
            with self.subTest(path=path):
                self.assertIn("declared-original-build-input", self.select([])[path])

    def test_retained_legacy_sources_come_first_in_their_own_order(self):
        result = self.select([WIN + "a"], legacy=["z/last", WIN + "a"])
        self.assertEqual(list(result)[:2], ["z/last", WIN + "a"])
        self.assertEqual(result["z/last"], ["retained-original-cohort-source"])
        self.assertEqual(
            result[WIN + "a"],
            [
                "retained-original-cohort-source",
                "windows-compiler-test-native-build-source-superset",
            ],
        )
        self.assertEqual(list(result)[2:], sorted(BUILDS))

    def test_bundle_includes_match_a_file_or_a_folder_but_not_a_prefix(self):
        manifest = self.manifest(includes=["runtime/data"], excludes=[".tmp"])
        result = self.select(
            ["runtime/data", "runtime/data2", "runtime/data/x", "runtime/data/y.tmp"], manifest
        )
        self.assertEqual(result["runtime/data"], ["original-bundle-runtime-source"])
        self.assertEqual(result["runtime/data/x"], ["original-bundle-runtime-source"])
        self.assertNotIn("runtime/data2", result)
        self.assertNotIn("runtime/data/y.tmp", result)

    def test_a_declared_source_that_is_not_shipped_is_refused(self):
        for blocked in ("runtime/a", "runtime"):
            manifest = self.manifest(includes=["runtime"], not_shipped=[blocked])
            with self.subTest(blocked=blocked):
                with self.assertRaisesRegex(
                    ValueError, "^Original bundle refuses declared source$"
                ):
                    self.select(["runtime/a"], manifest)
        manifest = self.manifest(includes=["runtime"], not_shipped=["runtime/ab"])
        self.assertIn("runtime/a", self.select(["runtime/a"], manifest))

    def test_required_assets_must_be_selected_or_produced(self):
        self.select([WIN + "a"], self.manifest(required=[WIN + "a", PRODUCED[0]]))
        with self.assertRaisesRegex(
            ValueError, "^Required runtime asset lacks source/produced classification$"
        ):
            self.select([], self.manifest(required=["missing"]))

    def test_a_produced_output_never_becomes_a_source_pin(self):
        with self.assertRaisesRegex(
            ValueError, "^Produced runtime output cannot become a Git source pin$"
        ):
            self.select([], legacy=[PRODUCED[1]])

    def test_every_build_input_is_needed(self):
        rows = {path: row() for path in BUILDS[1:]}
        with self.assertRaisesRegex(ValueError, "^Original build input missing$"):
            owner.selected_paths({"source_sha256": {}}, rows, self.manifest())

    def test_enrollment_is_required_only_on_request_and_is_optional_by_default(self):
        rows = {path: row() for path in [*BUILDS, *ENROLLMENT[1:]]}
        legacy = {"source_sha256": {}}
        owner.selected_paths(legacy, rows, self.manifest())
        with self.assertRaisesRegex(
            ValueError, "^Final Git helper/preparer/control source enrollment is incomplete$"
        ):
            owner.selected_paths(legacy, rows, self.manifest(), True)
        self.select(ENROLLMENT, require=True)
        # A tree of the tools alone is enrolled; it then lacks its build inputs.
        only = {path: row() for path in ENROLLMENT}
        with self.assertRaisesRegex(ValueError, "^Original build input missing$"):
            owner.selected_paths(legacy, only, self.manifest(), True)


if __name__ == "__main__":
    unittest.main()
