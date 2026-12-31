"""The installed-source module build, with the product roster and tools faked."""

import contextlib
import importlib.util
import io
import os
import runpy
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE

TOOL = HERE / "remap-runtime/publisher/build_installed_source_module.py"
SPEC = importlib.util.spec_from_file_location("installed_module", TOOL)
BUILD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BUILD)

NAME = "installed_physical_source.so"
ROWS = ["module_arm64", "module_x86_64", "module_universal"]


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve()

    def refused(self, reason, call, *arguments):
        with self.assertRaises(BUILD.ModuleBuildRefusal) as caught:
            call(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Product(Base):
    def test_roster_owner_is_loaded_from_the_named_repository(self):
        path = self.root / BUILD.PRODUCT_RELATIVE
        path.parent.mkdir(parents=True)
        path.write_text("OWNER = __name__\n")
        self.assertEqual(BUILD.load_product(str(self.root)).OWNER, "owned_runtime_product_build")
        for spec in (None, SimpleNamespace(loader=None)):
            with mock.patch.object(
                BUILD.importlib.util, "spec_from_file_location", return_value=spec
            ):
                self.refused("the product roster owner is missing", BUILD.load_product, self.root)

    def test_missing_rows_are_named(self):
        product = SimpleNamespace(
            ARCHITECTURES=["arm64", "x86_64"], compile_commands=lambda *a: [("other", [])]
        )
        self.refused(
            "the product roster has no rows module_arm64, module_x86_64, module_universal",
            BUILD.module_rows,
            product,
            1,
            2,
            3,
            4,
        )

    def test_sdk_path(self):
        sdk = self.root / "sdk"
        sdk.mkdir()
        seen = []

        def run(argv, **options):
            seen.append((argv, options))
            return SimpleNamespace(stdout=f"{sdk}\n")

        with mock.patch.object(BUILD.subprocess, "run", run):
            self.assertEqual(BUILD.sdk_path(), sdk)
        self.assertEqual(
            seen,
            [
                (
                    ["/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-path"],
                    {"check": True, "capture_output": True, "text": True},
                )
            ],
        )
        for output in (str(sdk), f"{sdk}\n\n", f"a\n{sdk}\n", f"{sdk}\nb", ""):
            with mock.patch.object(
                BUILD.subprocess, "run", return_value=SimpleNamespace(stdout=output)
            ):
                self.refused("xcrun did not return one SDK path", BUILD.sdk_path)
        with (
            mock.patch.object(
                BUILD.subprocess, "run", return_value=SimpleNamespace(stdout=f"{sdk}x\n")
            ),
            self.assertRaises(FileNotFoundError),
        ):
            BUILD.sdk_path()


class Build(Base):
    def setUp(self):
        super().setUp()
        self.lua = self.root / "lua"
        self.lua.mkdir()
        self.work = self.root / "deep/work"
        self.output = self.root / "stage/inner" / NAME
        self.runs = []
        self.universal = True

        def lua_headers(path):
            self.lua_build = path
            return "headers", None

        def commands(repository, work, sdk, headers):
            self.asked = (repository, work, sdk, headers)
            return [(name, ["cc", name]) for name in ["skip", *ROWS]]

        self.product = SimpleNamespace(
            ARCHITECTURES=["arm64", "x86_64"],
            _lua_headers=lua_headers,
            compile_commands=commands,
            architecture_check_command=lambda path: ["check", path],
        )

    def run_tool(self, argv, **options):
        self.runs.append((argv, options))
        if argv[-1] == "module_universal" and self.universal:
            (self.work / "module.so").write_bytes(b"universal")

    def build(self, platform="darwin", work=None, output=None, call=None):
        error = io.StringIO()
        with (
            mock.patch.object(BUILD.sys, "platform", platform),
            mock.patch.object(BUILD, "load_product", lambda repository: self.product),
            mock.patch.object(BUILD, "sdk_path", lambda: "sdk"),
            mock.patch.object(BUILD.subprocess, "run", self.run_tool),
            contextlib.redirect_stderr(error),
        ):
            if call:
                return call(), error.getvalue()
            result = BUILD.build(
                str(self.root), str(self.lua), str(work or self.work), str(output or self.output)
            )
        return result, error.getvalue()

    def test_compiles_checks_and_stages(self):
        result, log = self.build()
        self.assertEqual(result, self.output)
        self.assertEqual(self.output.read_bytes(), b"universal")
        self.assertEqual(stat.S_IMODE(self.output.stat().st_mode), 0o755)
        self.assertEqual(stat.S_IMODE(self.work.stat().st_mode), 0o700)
        self.assertEqual(log, "".join(f"[installed-source-module] {n}\n" for n in ROWS))
        self.assertEqual(
            self.runs,
            [(["cc", name], {"check": True}) for name in ROWS]
            + [(["check", self.work / "module.so"], {"check": True})],
        )
        self.assertEqual(self.asked, (self.root, self.work, "sdk", "headers"))
        self.assertEqual(self.lua_build, self.lua)

    def test_paths_are_resolved_strictly(self):
        (self.root / "real").mkdir()
        (self.root / "link").symlink_to(self.root / "real")
        self.work = self.root / "link/work"

        def run(argv, **options):
            self.runs.append((argv, options))
            if argv[-1] == "module_universal":
                (self.work / "module.so").write_bytes(b"u")

        self.run_tool = run
        self.build()
        self.assertEqual(self.asked[1], self.root / "real/work")
        for missing in ("repository", "lua"):
            self.lua = self.root / "absent" if missing == "lua" else self.lua
            self.work, self.output = self.root / missing, self.root / ("o" + missing) / NAME
            with self.subTest(missing=missing), self.assertRaises(FileNotFoundError):
                if missing == "lua":
                    self.build()
                else:
                    self.build(
                        call=lambda: BUILD.build(
                            str(self.root / "absent"), str(self.lua), self.work, self.output
                        )
                    )

    def test_stage_folders_are_world_readable(self):
        self.addCleanup(os.umask, os.umask(0))
        self.build()
        self.assertEqual(stat.S_IMODE(self.output.parent.stat().st_mode), 0o755)

    def test_existing_stage_folder_is_reused(self):
        self.output.parent.mkdir(parents=True)
        self.build()
        self.assertTrue(self.output.is_file())

    def test_refusals_happen_before_compiling(self):
        with self.assertRaises(BUILD.ModuleBuildRefusal) as caught:
            self.build(platform="linux")
        self.assertEqual(
            str(caught.exception), "the installed-source module is built on macOS only"
        )
        dangling = self.root / "dangling"
        dangling.symlink_to(self.root / "nowhere")
        for work in (self.lua, dangling):
            self.refused("the module work directory already exists", self.build, "darwin", work)
        self.refused(
            "the module output must be named " + NAME,
            self.build,
            "darwin",
            self.work,
            self.root / "other.so",
        )
        taken = self.root / "taken" / NAME
        taken.parent.mkdir()
        taken.symlink_to(self.root / "nowhere")
        for output in (taken, self.lua / NAME):
            if output.parent == self.lua:
                output.write_text("x")
            self.work = self.root / ("w" + output.parent.name)
            self.refused(
                "the module output already exists", self.build, "darwin", self.work, output
            )
        self.assertEqual(self.runs, [])

    def test_missing_or_linked_universal_is_refused(self):
        self.universal = False
        self.refused("the universal module is missing", self.build)
        self.work = self.root / "work2"
        real = self.run_tool

        def link(argv, **options):
            real(argv, **options)
            if argv[-1] == "module_universal":
                (self.work / "module.so").symlink_to(TOOL)

        self.run_tool = link
        self.refused("the universal module is missing", self.build)
        self.assertFalse(self.output.exists())

    def test_command_line(self):
        arguments = [
            "--repository",
            str(self.root),
            "--lua-build",
            str(self.lua),
            "--work",
            str(self.work),
            "--output",
            str(self.output),
        ]
        status, _ = self.build(call=lambda: BUILD.main(arguments))
        self.assertEqual(status, 0)
        self.assertTrue(self.output.is_file())
        for index in range(0, 8, 2):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as stop:
                BUILD.main(arguments[:index] + arguments[index + 2 :])
            self.assertEqual(stop.exception.code, 2)
        with (
            mock.patch.object(sys, "argv", [str(TOOL), "--help"]),
            contextlib.redirect_stdout(io.StringIO()) as out,
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 0)
        self.assertIn(
            "Compile the installed-source Lua module that the macOS app loads.", out.getvalue()
        )


if __name__ == "__main__":
    unittest.main()
