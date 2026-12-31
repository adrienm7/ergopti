"""Behaviour of the unsigned helper compile check, with macOS tools faked."""

import contextlib
import importlib.util
import io
import runpy
import stat
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE, ROOT

SPEC = importlib.util.spec_from_file_location(
    "helper_check", HERE / "remap-runtime/product/owned_runtime_helper_compile_check.py"
)
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)

NAMES = [
    "lifecycle_a",
    "report_b",
    "installer_c",
    "validator_d",
    "module_e",
    "x_lifecycle_f",
]


class Run(unittest.TestCase):
    def drive(self, platform="darwin", failing=None, sdk=ROOT, screen=None):
        calls = []
        state = {}

        def run(argv, **options):
            calls.append((argv, options))
            if argv[0] == "/usr/bin/xcrun":
                return SimpleNamespace(stdout=f"  {sdk}\n", returncode=0)
            work = options["cwd"]
            state["work"] = work
            state["modes"] = [
                stat.S_IMODE(work.stat().st_mode),
                stat.S_IMODE((work.parent / "unused-lua-headers").stat().st_mode),
            ]
            state["map"] = (work / "report.modulemap").read_bytes()
            return SimpleNamespace(returncode=7 if argv[1] == failing else 0)

        def commands(*args, **options):
            state["commands"] = (args, options)
            return [(name, ["cc", name]) for name in NAMES]

        product = SimpleNamespace(
            compile_commands=commands, report_module_map=lambda repo: b"map:" + repo.name.encode()
        )
        out, err = screen or io.StringIO(), io.StringIO()
        with (
            mock.patch.object(CHECK.sys, "platform", platform),
            mock.patch.object(CHECK.subprocess, "run", run),
            mock.patch.object(CHECK, "load_product", lambda: product),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            status = CHECK.main()
        return status, out.getvalue(), err.getvalue(), calls, state

    def test_only_helper_rows_compile_in_order(self):
        status, out, err, calls, state = self.drive()
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(
            out,
            "compile lifecycle_a\ncompile report_b\ncompile installer_c\n"
            "owned runtime helper compile check: 3 commands passed\n",
        )
        self.assertEqual(
            calls[0],
            (
                ["/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-path"],
                {"capture_output": True, "text": True, "check": True},
            ),
        )
        work = state["work"]
        self.assertEqual(
            calls[1:],
            [
                (["cc", name], {"cwd": work, "check": False})
                for name in ("lifecycle_a", "report_b", "installer_c")
            ],
        )
        self.assertEqual(work.name, "work")
        self.assertTrue(work.parent.name.startswith("ergopti-helper-compile-"))
        self.assertNotIn("Z", work.parent.name)
        self.assertFalse(work.parent.exists())
        self.assertEqual(state["modes"], [0o700, 0o700])
        self.assertEqual(state["map"], b"map:" + ROOT.name.encode())
        args, options = state["commands"]
        self.assertEqual(args, (ROOT, work, ROOT, work.parent / "unused-lua-headers"))
        self.assertEqual(options, {"daemon_report": True})

    def test_first_failure_stops_and_names_the_command(self):
        status, out, err, calls, _ = self.drive(failing="report_b")
        self.assertEqual(status, 1)
        self.assertEqual(out, "compile lifecycle_a\ncompile report_b\n")
        self.assertEqual(err, "owned runtime helper compile check: report_b failed with exit 7\n")
        self.assertEqual(len(calls), 3)

    def test_other_hosts_are_refused_before_any_command(self):
        status, out, err, calls, _ = self.drive(platform="linux")
        self.assertEqual((status, out, calls), (1, "", []))
        self.assertEqual(err, "owned runtime helper compile check: requires macOS\n")

    def test_each_command_is_announced_before_it_runs(self):
        flushed = []

        class Screen(io.StringIO):
            def flush(inner):
                flushed.append(inner.getvalue().splitlines()[-1])

        self.drive(screen=Screen())
        self.assertEqual(
            flushed, ["compile lifecycle_a", "compile report_b", "compile installer_c"]
        )

    def test_a_missing_sdk_is_refused(self):
        with self.assertRaises(FileNotFoundError):
            self.drive(sdk=ROOT / "no-such-sdk")

    def test_script_exits_with_the_status(self):
        with (
            mock.patch.object(CHECK.sys, "platform", "linux"),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(CHECK.__file__, run_name="__main__")
        self.assertEqual(stop.exception.code, 1)

    def test_the_real_product_owner_is_loaded(self):
        product = CHECK.load_product()
        self.assertEqual(
            Path(product.__file__), HERE / "remap-runtime/product/owned_runtime_product_build.py"
        )
        self.assertTrue(callable(product.compile_commands))


if __name__ == "__main__":
    unittest.main()
