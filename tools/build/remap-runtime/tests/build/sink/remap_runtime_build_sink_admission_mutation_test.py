# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_admission_mutation_test.py
"""What the packaging sink admits before it exists, and what it keeps current.

A private copy of the pinned sources lets each one be altered; no compiler,
signer or packager is started.

Covers: Admission, Currency, IdleControls, Records.
"""

import dataclasses
import shutil
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, REPOSITORY

COMPARATOR = BUILD.MACHO_RELATIVE
PACKAGER = BUILD.PRODUCTION_RELATIVE
FOLDER = Path(BUILD.ARTIFACT_RELATIVE).parents[1] / "tests"
FIXTURES = FOLDER.parents[1] / "fixtures"
IDLE_SCRIPT = (FOLDER / "remap_runtime_idle_test.py").as_posix()
CONTROLS = (
    IDLE_SCRIPT,
    (FOLDER / "remap_runtime_queue_test.py").as_posix(),
    *(
        (FIXTURES / name).as_posix()
        for name in (
            "owned_runtime_idle_test.cpp",
            "owned_runtime_queue_test.cpp",
            "owned_runtime_queue_ports.hpp",
            "owned_runtime_dispatcher_test.cpp",
        )
    ),
)
PINNED = (BUILD.ARTIFACT_RELATIVE, COMPARATOR, PACKAGER, *CONTROLS)


class SinkCase(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        base = Path(temporary.name).resolve()
        self.repository = base / "repository"
        self.owner = base / "owner"
        self.owner.mkdir(mode=0o700)
        for relative in PINNED:
            leaf = self.repository / relative
            leaf.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPOSITORY / relative, leaf)
        self.lua_build = self.repository.joinpath("build", "macos", "luasocket-build")
        self.deadline = time.monotonic() + 120

    def sink(self, lua_build=None):
        info = self.owner.lstat()
        return BUILD._ProductionSink(
            self.repository,
            self.owner,
            self.deadline,
            (info.st_dev, info.st_ino, info.st_uid, info.st_mode),
            "identity",
            "keychain",
            "leaf",
            self.lua_build if lua_build is None else lua_build,
        )

    @staticmethod
    def alter(path):
        path.write_bytes(path.read_bytes() + b"\n# altered\n")

    def refusal(self, operation):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            operation()
        return caught.exception.code, str(caught.exception)


class Admission(SinkCase):
    def test_an_admitted_sink_has_packaged_nothing_and_holds_no_claim(self):
        sink = self.sink(str(self.lua_build))
        self.assertEqual(sink.packaged, BUILD.ProductionFailure("handoff_required"))
        self.assertIsNone(sink._distribution_claim)
        self.assertEqual(sink.lua_build, self.lua_build)
        self.assertIsInstance(sink.lua_build, Path)
        self.assertEqual(sink.credentials, ("identity", "keychain", "leaf"))
        self.assertEqual([row.path for row in sink.macho_source.files], [COMPARATOR])
        self.assertEqual([row.path for row in sink.production_source.files], [PACKAGER])
        self.assertEqual(sorted(row.path for row in sink.control_source.files), sorted(CONTROLS))
        self.assertTrue(callable(sink.production_module._package_live))
        self.assertTrue(callable(sink.macho.compare_macho))

    def test_another_lua_folder_than_the_bundle_one_is_refused_first(self):
        shutil.rmtree(self.repository)
        self.assertEqual(
            self.refusal(lambda: self.sink(self.repository.joinpath("build", "macos", "other"))),
            ("unsafe_path", "Production Lua input must be the original bundle owner"),
        )

    def test_each_pinned_source_must_be_the_reviewed_one(self):
        for relative in PINNED:
            with self.subTest(relative=relative):
                self.setUp()
                self.alter(self.repository / relative)
                self.assertEqual(self.refusal(self.sink)[0], "source_identity")

    def test_a_source_altered_while_the_sink_is_built_is_refused(self):
        load = BUILD._load
        for relative, loaded in (
            (COMPARATOR, "four_target_fixed_macho_comparator"),
            (PACKAGER, "fixed_native_product_packaging"),
        ):
            with self.subTest(relative=relative):
                self.setUp()

                def loading(name, *arguments, relative=relative, loaded=loaded):
                    module = load(name, *arguments)
                    if name == loaded:
                        self.alter(self.repository / relative)
                    return module

                with patch.object(BUILD, "_load", loading):
                    self.assertEqual(self.refusal(self.sink)[0], "source_identity")


class Currency(SinkCase):
    def test_every_pinned_source_stays_current_after_admission(self):
        for relative in PINNED:
            with self.subTest(relative=relative):
                self.setUp()
                sink = self.sink()
                sink.current(self.deadline)
                self.alter(self.repository / relative)
                code, _ = self.refusal(lambda: sink.current(self.deadline))
                self.assertIn(code, ("source_identity", "identity_changed"))


class IdleControls(SinkCase):
    def run_controls(self, phase):
        sink = self.sink()
        calls = []

        def run_phase(*arguments):
            calls.append(arguments)
            return phase()

        with patch.object(BUILD, "_observed_run_phase", run_phase):
            return sink.core_idle_controls(Path("/pristine/tree"), self.deadline), calls

    def test_the_controls_run_once_against_the_pristine_tree(self):
        result, calls = self.run_controls(lambda: {"phase": "finished"})
        self.assertEqual(result, {"phase": "finished"})
        script = str(self.repository / IDLE_SCRIPT)
        self.assertEqual(
            calls,
            [
                (
                    "production_core_idle_controls",
                    [sys.executable, script, "--upstream", "/pristine/tree"],
                    self.owner,
                    self.owner,
                    self.deadline,
                )
            ],
        )

    def test_a_control_altered_before_the_run_is_never_started(self):
        sink = self.sink()
        self.alter(self.repository / CONTROLS[0])
        started = []
        with patch.object(BUILD, "_observed_run_phase", lambda *arguments: started.append(1)):
            code, _ = self.refusal(
                lambda: sink.core_idle_controls(Path("/pristine"), self.deadline)
            )
        self.assertEqual((code, started), ("source_identity", []))

    def test_a_control_altered_by_the_run_refuses_its_result_passed_or_failed(self):
        for failing in (False, True):
            with self.subTest(failing=failing):
                self.setUp()

                def phase(failing=failing):
                    self.alter(self.repository / CONTROLS[2])
                    if failing:
                        raise RuntimeError("child failed")
                    return {}

                code, _ = self.refusal(lambda phase=phase: self.run_controls(phase))
                self.assertEqual(code, "source_identity")


class Records(unittest.TestCase):
    def test_a_packaging_refusal_is_a_frozen_record_without_custody_by_default(self):
        failure = BUILD.ProductionFailure("code")
        self.assertEqual(
            (failure.code, failure.status, failure.resource_failure), ("code", "refused", None)
        )
        production = BUILD.CompilationProduction({}, None, None, failure)
        self.assertIs(production.packaging, failure)
        for record, name in ((failure, "code"), (production, "packaging")):
            with self.assertRaises(dataclasses.FrozenInstanceError):
                setattr(record, name, None)


if __name__ == "__main__":
    unittest.main()
