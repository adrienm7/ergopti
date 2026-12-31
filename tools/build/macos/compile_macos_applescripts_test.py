"""The AppleScript builder: what it compiles, proves and refuses.

The two Apple tools exist on a Mac only, so a stand-in answers for them: it
"compiles" a source into a marked copy and "decompiles" it back.
"""

import contextlib
import io
import os
import runpy
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, TempCase, load

TOOL = HERE / "macos/compile-macos-applescripts.py"
SCRIPTS = load(TOOL, "compile_macos_applescripts")
SOURCE = "main.applescript"
COMPILED = "main.scpt"
MARK = b"SCPT:"
USAGE = "usage: compile-macos-applescripts.py compile|verify <folder>\n"


class Apple:
    """Stands for osacompile and osadecompile behind subprocess.run."""

    def __init__(self):
        self.calls, self.options, self.fail, self.silent = [], [], {}, False

    def __call__(self, arguments, **options):
        self.calls.append(list(arguments))
        self.options.append(options)
        tool = arguments[0]
        if tool in self.fail and arguments[-1].endswith(self.fail[tool]):
            return subprocess.CompletedProcess(arguments, 3, b"", b"boom \xff\n")
        if tool == "osadecompile":
            text = Path(arguments[1]).read_bytes().removeprefix(MARK)
            return subprocess.CompletedProcess(arguments, 0, text, b"")
        target = Path(arguments[2])
        assert not target.exists(), "osacompile cannot update the file it is given"
        if not self.silent:
            target.write_bytes(MARK + Path(arguments[3]).read_bytes())
        return subprocess.CompletedProcess(arguments, 0, b"", b"")


class Case(TempCase):
    def setUp(self):
        super().setUp()
        self.apple = Apple()
        self.app = self.tmp / "app"
        self.app.mkdir()
        # The system temporary folder of the run, to see what stays in it.
        self.scratch = self.tmp / "scratch"
        self.scratch.mkdir()
        for patch in (
            mock.patch.object(SCRIPTS.subprocess, "run", self.apple),
            mock.patch.object(tempfile, "tempdir", str(self.scratch)),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def droplet(self, name, source=b"say 1\n", compiled=None):
        folder = self.app / name
        folder.mkdir(parents=True)
        if source is not None:
            (folder / SOURCE).write_bytes(source)
        if compiled is not None:
            (folder / COMPILED).write_bytes(compiled)
        return folder

    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = SCRIPTS.main(["tool", *map(str, argv)])
        return status, out.getvalue(), err.getvalue()

    def line(self, verb, name):
        return f"{verb} {os.path.join(name, COMPILED)}\n"

    def failure(self, name, reason):
        return f"scpt_failed:{os.path.join(name, COMPILED)}:{reason}\n"


class Compile(Case):
    def test_every_script_is_compiled_in_order(self):
        second = self.droplet("b", b"say 2\n", compiled=b"stale")
        first = self.droplet("a")
        (self.app / "plain").mkdir()
        self.assertEqual(
            self.run_main("compile", self.app),
            (0, self.line("compiled", "a") + self.line("compiled", "b"), ""),
        )
        self.assertEqual((first / COMPILED).read_bytes(), MARK + b"say 1\n")
        self.assertEqual((second / COMPILED).read_bytes(), MARK + b"say 2\n")
        self.assertEqual(sorted(p.name for p in first.iterdir()), [SOURCE, COMPILED])
        program, flag, target, source = self.apple.calls[0]
        self.assertEqual((program, flag, source), ("osacompile", "-o", str(first / SOURCE)))
        # Built beside its destination, so the replacement is atomic.
        self.assertEqual((Path(target).parent, Path(target).suffix), (first, ".scpt"))
        self.assertEqual(self.apple.options[0], {"capture_output": True, "timeout": 60})

    @unittest.skipIf(os.name == "nt", "Windows has no permission bits to set")
    def test_the_compiled_script_is_readable_by_all(self):
        folder = self.droplet("a")
        self.run_main("compile", self.app)
        self.assertEqual(stat.S_IMODE((folder / COMPILED).stat().st_mode), 0o644)

    def test_no_handle_is_held_on_the_file_the_tool_writes(self):
        # A Mac does not mind; a handle left open would add up over every script.
        self.droplet("a")
        opened, held = [], []
        make = tempfile.mkstemp

        def record(**options):
            made = make(**options)
            opened.append(made[0])
            return made

        def tool(arguments, **options):
            for descriptor in opened:
                with contextlib.suppress(OSError):
                    os.fstat(descriptor)
                    held.append(descriptor)
            return self.apple(arguments, **options)

        with (
            mock.patch.object(SCRIPTS.tempfile, "mkstemp", record),
            mock.patch.object(SCRIPTS.subprocess, "run", tool),
        ):
            self.assertEqual(self.run_main("compile", self.app)[0], 0)
        self.assertEqual((len(opened), held), (1, []))

    def test_a_refusal_keeps_the_old_script_and_goes_on(self):
        orphan = self.droplet("a", source=None, compiled=b"old")
        broken = self.droplet("b", compiled=b"old")
        self.droplet("c")
        self.apple.fail["osacompile"] = os.path.join("b", SOURCE)
        self.assertEqual(
            self.run_main("compile", self.app),
            (
                1,
                self.failure("a", "compiled_without_source")
                + self.failure("b", "osacompile_exit_3")
                + self.line("compiled", "c"),
                "boom �\n",
            ),
        )
        for folder in (orphan, broken):
            self.assertEqual((folder / COMPILED).read_bytes(), b"old")
        self.assertEqual(sorted(p.name for p in broken.iterdir()), [SOURCE, COMPILED])

    def test_a_tool_that_writes_nothing(self):
        folder = self.droplet("a")
        self.apple.silent = True
        self.assertEqual(
            self.run_main("compile", self.app),
            (1, self.failure("a", "osacompile_wrote_nothing"), ""),
        )
        self.assertEqual([p.name for p in folder.iterdir()], [SOURCE])

    def test_a_failed_tool_leaves_no_partial_script(self):
        folder = self.droplet("a")

        def partial(arguments, **options):
            Path(arguments[2]).write_bytes(b"half")
            return subprocess.CompletedProcess(arguments, 1, b"", b"")

        with mock.patch.object(SCRIPTS.subprocess, "run", partial):
            self.assertEqual(
                self.run_main("compile", self.app),
                (1, self.failure("a", "osacompile_exit_1"), ""),
            )
        self.assertEqual([p.name for p in folder.iterdir()], [SOURCE])


class Verify(Case):
    def verified(self, compiled, source=b"say 1\n"):
        self.droplet("a", source, compiled)
        return self.run_main("verify", self.app)

    def test_a_script_of_its_source(self):
        # What the decompiler reformats is no difference.
        compiled = MARK + b"tell app\r\n\r\n    say 1\r  end tell"
        source = b"tell app\nsay 1\nend tell\n"
        self.assertEqual(self.verified(compiled, source), (0, self.line("verified", "a"), ""))
        self.assertEqual((self.app / "a" / COMPILED).read_bytes(), compiled)
        self.assertEqual(sorted(p.name for p in (self.app / "a").iterdir()), [SOURCE, COMPILED])
        self.assertEqual(list(self.scratch.iterdir()), [])
        self.assertEqual(Path(self.apple.calls[0][2]).parent, self.scratch)

    def test_a_script_that_is_not_utf8_is_still_judged(self):
        source = b"say \xff\n"
        self.assertEqual(self.verified(MARK + source, source), (0, self.line("verified", "a"), ""))

    def test_a_script_of_another_source(self):
        self.assertEqual(
            self.verified(MARK + b"say 2\n"),
            (1, self.failure("a", "differs_from_source"), ""),
        )
        self.assertEqual(list(self.scratch.iterdir()), [])

    def test_a_line_break_is_a_difference(self):
        self.assertEqual(
            self.verified(MARK + b"say 1say 2\n", b"say 1\rsay 2\n")[0],
            1,
        )

    def test_missing_files(self):
        self.droplet("a")
        self.droplet("b", source=None, compiled=MARK)
        self.assertEqual(
            self.run_main("verify", self.app),
            (
                1,
                self.failure("a", "not_compiled") + self.failure("b", "compiled_without_source"),
                "",
            ),
        )
        self.assertEqual(self.apple.calls, [])

    def test_each_failed_tool_refuses_and_leaves_nothing(self):
        self.droplet("a", compiled=MARK + b"say 1\n")
        for tool, ending, calls in (
            ("osacompile", SOURCE, 1),
            ("osadecompile", ".scpt", 2),
            ("osadecompile", os.path.join("a", COMPILED), 3),
        ):
            self.apple.calls.clear()
            self.apple.fail = {tool: ending}
            self.assertEqual(
                self.run_main("verify", self.app)[:2],
                (1, self.failure("a", f"{tool}_exit_3")),
            )
            self.assertEqual(len(self.apple.calls), calls)
            self.assertEqual(list(self.scratch.iterdir()), [])


class Command(Case):
    def test_unavailable_tools(self):
        self.droplet("a")
        for error in (OSError("absent"), subprocess.TimeoutExpired("osacompile", 60)):
            with mock.patch.object(SCRIPTS.subprocess, "run", side_effect=error):
                self.assertEqual(
                    self.run_main("compile", self.app),
                    (1, self.failure("a", "osacompile_unavailable"), ""),
                )

    def test_a_folder_without_a_script(self):
        self.assertEqual(
            self.run_main("verify", self.app),
            (1, f"scpt_failed:{self.app}:no_script_found\n", ""),
        )

    def test_wrong_arguments(self):
        for argv in ((), ("compile",), ("sign", self.app), ("compile", self.app, "x")):
            self.assertEqual(self.run_main(*argv), (2, "", USAGE))
        self.assertEqual(self.run_main("verify", self.tmp / "absent"), (2, "", USAGE))

    def test_run_as_a_script(self):
        with (
            mock.patch.object(sys, "argv", [str(TOOL)]),
            contextlib.redirect_stderr(io.StringIO()) as err,
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual((stop.exception.code, err.getvalue()), (2, USAGE))


if __name__ == "__main__":
    unittest.main()
