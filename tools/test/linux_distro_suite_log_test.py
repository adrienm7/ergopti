# tools/test/linux_distro_suite_log_test.py
"""What a distribution row says of its suite's log, line by line.

A row of the Linux lane is green on the word of this reader alone: a log cut
short, another suite's groups or a summary that contradicts the exit must never
become an evidence record. Each case gives a whole log and reads the exact
annotations, the exit and what the next step receives.
"""

import contextlib
import importlib.util
import io
import os
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

READER = Path(__file__).with_name("linux_distro_suite_diagnostic.py")
_spec = importlib.util.spec_from_file_location("linux_distro_suite_diagnostic", READER)
reader = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(reader)

BAR = "=" * 40
RUNNER = (
    'print(string.format("\\n'
    + BAR
    + "\\nOVERALL RESULTS:\\nTotal modules: %d\\nPassed tests:  %d\\nFailed tests:  %d\\n"
    + BAR
    + '", modules, passed, failed))\n'
)
GROUPS = '{ name = "integration" },\n{ name = "core" },\n{ name = "text_input" },\n'


def summary(modules, passed, failed):
    """One group's summary, as the native runner prints it."""
    return (
        f"\n{BAR}\nOVERALL RESULTS:\nTotal modules: {modules}\n"
        f"Passed tests:  {passed}\nFailed tests:  {failed}\n{BAR}\n"
    )


def group(name, *counts, before="", after=""):
    """One group's whole log under its header."""
    return f"distro-unit-group {name}\n{before}{summary(*counts)}{after}"


GREEN = "LuaJIT 2.1.17\n" + group("core", 3, 40, 0) + group("text_input", 2, 5, 0)


class SuiteLog(unittest.TestCase):
    """Runs the reader over a log laid down with its runner and its groups."""

    def read(self, log, status="0", suite="unit", runner=RUNNER, groups=GROUPS):
        """Return the exit, the printed lines and what the next step receives."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "support").mkdir()
            (root / "support" / "module_groups.lua").write_text(groups, encoding="utf-8")
            (root / "run.lua").write_text(runner, encoding="utf-8")
            data = log if isinstance(log, bytes) else log.encode()
            (root / "suite.log").write_bytes(data)
            output = root / "output"
            output.write_text("earlier=1\n", encoding="utf-8")
            printed = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"GITHUB_OUTPUT": str(output)}),
                contextlib.redirect_stdout(printed),
            ):
                code = reader.main(
                    [str(root / "suite.log"), str(root / "run.lua"), "debian", status, suite]
                )
            return code, printed.getvalue().splitlines(), output.read_bytes().decode()

    def said(self, kind, text, suite="unit"):
        """One annotation of the reader."""
        return f"::{kind} title=Linux distro {suite} suite::{text}"

    def refused(self, answer, text, suite="unit"):
        """The reader refused with one last sentence and recorded nothing."""
        code, lines, output = answer
        self.assertEqual(code, 2)
        self.assertEqual(lines[-1], self.said("error", text, suite))
        self.assertEqual(output, "earlier=1\n")

    def test_a_green_suite_hands_its_count_and_its_interpreter(self):
        self.assertEqual(
            self.read(GREEN),
            (
                0,
                [
                    self.said(
                        "notice", "debian: native exit 0; groups=2, modules=5, passed=45, failed=0"
                    )
                ],
                "earlier=1\npassed=45\ninterpreter=LuaJIT 2.1.17\n",
            ),
        )

    def test_the_integration_suite_is_its_group_alone(self):
        log = "LuaJIT 2.1.17\n" + group("integration", 1, 9, 0)
        code, _, output = self.read(log, suite="integration")
        self.assertEqual((code, output[10:]), (0, "passed=9\ninterpreter=LuaJIT 2.1.17\n"))
        self.refused(
            self.read(GREEN, suite="integration"),
            "debian: native exit 0; expected the groups integration, "
            "received core, text_input; inspect the raw artifact",
            "integration",
        )

    def test_an_unknown_suite_is_refused_before_its_log_is_read(self):
        code, lines, output = self.read(GREEN, suite="smoke")
        self.assertEqual((code, output), (2, "earlier=1\n"))
        self.assertEqual(lines, [self.said("error", "debian: unknown suite smoke", "unknown")])

    def test_groups_missing_reordered_or_unknown_are_refused(self):
        core, text = group("core", 3, 40, 0), group("text_input", 2, 5, 0)
        for log, received in (
            (core, "core"),
            (text + core, "text_input, core"),
            (core + text + text, "core, text_input, text_input"),
            ("", ""),
        ):
            with self.subTest(received=received):
                self.refused(
                    self.read("LuaJIT 2.1.17\n" + log),
                    "debian: native exit 0; expected the groups core, text_input, "
                    f"received {received}; inspect the raw artifact",
                )

    def test_a_list_of_groups_that_does_not_begin_with_integration_is_unknown(self):
        for groups in ('{ name = "core" },\n{ name = "text_input" },\n', ""):
            with self.subTest(groups=groups):
                self.refused(
                    self.read(GREEN, groups=groups),
                    "debian: native exit 0; expected the groups , "
                    "received core, text_input; inspect the raw artifact",
                )
        self.assertIsNone(reader.expected_groups([], "unit"))
        # Nothing but the integration group leaves the unit suite without any.
        self.refused(
            self.read("LuaJIT 2.1.17\n", groups='{ name = "integration" }'),
            "debian: native exit 0; expected the groups , received ; inspect the raw artifact",
        )

    def test_a_runner_that_prints_another_summary_is_refused(self):
        text = "debian: native runner summary format is unavailable; inspect the raw artifact"
        for runner in (
            "",
            RUNNER.replace("Passed", "Good"),
            RUNNER + RUNNER,
            RUNNER.replace(BAR + '"', BAR + '."'),
            RUNNER.replace('"\\n', '".\\n'),
        ):
            with self.subTest(runner=len(runner)):
                self.refused(self.read(GREEN, runner=runner), text)

    def test_a_group_without_one_whole_summary_is_refused(self):
        whole = group("core", 3, 40, 0)
        cut = "distro-unit-group core\nOVERALL RESULTS:\nTotal modules: 3\n"
        for first, count in (
            ("distro-unit-group core\n", 0),
            (cut, 0),
            (whole.replace(BAR, "=" + BAR, 1), 0),
            (
                whole.replace(BAR + "\n" * 1, BAR + ".\n").replace(
                    BAR + ".\nOVERALL", BAR + "\nOVERALL"
                ),
                0,
            ),
            (whole + summary(1, 1, 0), 2),
            (whole + "OVERALL RESULTS:\n", 1),
        ):
            with self.subTest(count=count, first=first[-30:]):
                self.refused(
                    self.read("LuaJIT 2.1.17\n" + first + group("text_input", 2, 5, 0)),
                    "debian core: native exit 0; expected one complete summary, "
                    f"received {count}; inspect the raw artifact",
                )

    def test_a_summary_that_contradicts_the_exit_is_refused(self):
        for counts in ((0, 4, 0), (3, 0, 0), (3, 4, 1)):
            with self.subTest(counts=counts):
                self.refused(
                    self.read(
                        "LuaJIT 2.1.17\n" + group("core", *counts) + group("text_input", 1, 1, 0)
                    ),
                    "debian core: native exit/summary contradiction; inspect the raw artifact",
                )

    def test_the_smallest_suite_is_one_module_with_one_test(self):
        log = "LuaJIT 2.1.17\n" + group("core", 1, 1, 0) + group("text_input", 1, 1, 0)
        self.assertEqual(self.read(log)[0], 0)
        # On a red run a group whose only test fails is a whole answer too.
        self.assertEqual(
            self.read(
                log.replace("Passed tests:  1", "Passed tests:  0").replace(
                    "Failed tests:  0", "Failed tests:  1"
                ),
                status="1",
            )[0],
            0,
        )

    def test_a_red_suite_names_each_failure_with_its_group(self):
        log = (
            "tests/run.lua: cannot open\nluajit: bad\nother: line\n"
            + group(
                "core",
                3,
                40,
                2,
                before="  ! load error in a.lua\n  - not a failure yet\n",
                after="  - fails 100%\r\n    replay: lua x\n  ! load error in late\nend\n",
            )
            + group("text_input", 2, 5, 0)
        )
        code, lines, output = self.read(log, status="1")
        self.assertEqual((code, output), (0, "earlier=1\n"))
        self.assertEqual(
            lines,
            [
                self.said("error", text)
                for text in (
                    "debian: tests/run.lua: cannot open",
                    "debian: luajit: bad",
                    "debian core: ! load error in a.lua",
                    "debian core: - fails 100%25",
                    "debian core: replay: lua x",
                    "debian: native exit 1; groups=2, modules=5, passed=45, failed=2",
                )
            ],
        )

    def test_a_green_suite_repeats_no_line_of_its_log(self):
        log = (
            "LuaJIT 2.1.17\ntests/run.lua: note\nluajit: note\n"
            + group(
                "core",
                3,
                40,
                0,
                before="  ! load error in a.lua\n",
                after="  - item\n    replay: x\n",
            )
            + group("text_input", 2, 5, 0)
        )
        code, lines, _ = self.read(log)
        self.assertEqual((code, len(lines)), (0, 1))

    def test_a_green_suite_names_exactly_one_interpreter_before_its_groups(self):
        for head, count in (("", 0), ("LuaJIT 2.1.17\nLuaJIT 2.1.18\n", 2), ("a LuaJIT 2.1\n", 0)):
            with self.subTest(head=head):
                self.refused(
                    self.read(
                        head
                        + group("core", 3, 40, 0)
                        + group("text_input", 2, 5, 0, after="LuaJIT 9\n")
                    ),
                    f"debian: expected one admitted LuaJIT version, received {count}; "
                    "inspect the raw artifact",
                )

    def test_a_byte_that_is_no_text_does_not_stop_the_reading(self):
        self.assertEqual(self.read(b"\xff\xfe\n" + GREEN.encode())[0], 0)

    def test_an_annotation_stays_on_one_line(self):
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            reader.annotation("unit", "error", "50%\r\nnext")
        self.assertEqual(printed.getvalue(), self.said("error", "50%25%0D%0Anext") + "\n")

    def test_the_command_takes_five_arguments_and_ends_with_the_answer(self):
        errors, printed = io.StringIO(), io.StringIO()

        def run(*arguments):
            with (
                mock.patch.object(sys, "argv", [str(READER), *arguments]),
                contextlib.redirect_stderr(errors),
                contextlib.redirect_stdout(printed),
                self.assertRaises(SystemExit) as end,
            ):
                runpy.run_path(str(READER), run_name="__main__")
            return end.exception.code

        self.assertEqual(run("log", "run.lua", "debian", "0"), 64)
        self.assertEqual(
            errors.getvalue(),
            "Usage: linux_distro_suite_diagnostic.py LOG RUN_LUA DISTRO NATIVE_STATUS SUITE\n",
        )
        self.assertEqual(run("log", "run.lua", "debian", "0", "smoke"), 2)
        self.assertIn("unknown suite smoke", printed.getvalue())


if __name__ == "__main__":
    unittest.main()
