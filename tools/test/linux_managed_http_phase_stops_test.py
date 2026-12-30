# tools/test/linux_managed_http_phase_stops_test.py
"""A phase of the native Linux tests stopped at each of its moments.

Beside the plain ends of linux_managed_http_phase_test.py, whose doubles serve here:
a stop that comes between two steps, a leader the kernel tells differently from one
reading to the next, and what a program can learn of the phase that runs it.
"""

import importlib.util
import os
import signal
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

SPEC = importlib.util.spec_from_file_location(
    "managed_http_phase_facts", Path(__file__).with_name("linux_managed_http_phase_test.py")
)
facts = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(facts)
tool = facts.tool
ARCHIVE = "run_updater_archive_pipeline.py"


class Commands(facts.Folder):
    """The command of a phase, its leader told differently from one reading to the next."""

    run_command = facts.Commands.run_command

    def facts_in_turn(self, kernel, *births):
        """The leader's birth, one answer after another, then the last one again."""
        answers = list(births)

        def fact(_pid):
            birth = answers.pop(0) if len(answers) > 1 else answers[0]
            if isinstance(birth, BaseException):
                raise birth
            return {**kernel.fact, "birth": birth}

        kernel.process_fact = fact
        return kernel

    def test_a_leader_is_held_to_its_first_birth(self):
        kernel = self.facts_in_turn(facts.Kernel(), 7, 8, 7)
        self.assertEqual(self.run_command(kernel), 1)
        kernel = self.facts_in_turn(facts.Kernel(), facts.Refused("unread"), 7)
        self.assertEqual(self.run_command(kernel), 1)
        self.assertEqual(kernel.reaped, [kernel.LEADER], "it is still waited for")

    def test_a_leader_is_read_a_hundred_times_a_second_and_its_end_is_seen(self):
        kernel = facts.Kernel(ends=4)
        self.assertEqual(self.run_command(kernel, seconds=0.045), 0)
        self.assertEqual(self.run_command(facts.Kernel(ends=9), seconds=0.045), 1)

    def test_a_reaper_given_back_late_ends_the_phase_all_the_same(self):
        kernel = facts.Kernel()
        given = []

        def subreaper(enabled=None):
            given.append(enabled)
            if len(given) == 2:
                raise facts.Refused("busy")
            return 5

        kernel.subreaper = subreaper
        self.assertEqual(self.run_command(kernel), 1)
        self.assertEqual(given, [True, 5, 5])

    def test_children_without_a_leader_are_waited_for(self):
        kernel = facts.Kernel(ends=0)
        listed = [[], [8], [9], [9], []]
        kernel.direct_children = lambda: listed.pop(0)
        waited = []

        def waitpid(pid, _options):
            waited.append(pid)
            return pid, 0

        clock = SimpleNamespace(monotonic=lambda: 1.0, sleep=lambda _duration: None)
        with (
            mock.patch.object(tool.subprocess, "Popen", side_effect=OSError("absent")),
            mock.patch.object(tool.os, "waitpid", waitpid),
            mock.patch.object(tool, "time", clock),
        ):
            self.assertEqual(tool.command(kernel, ["absent"], 30, lambda: False), 1)
        self.assertEqual((waited, listed), ([8, 9], []), "until none is left")


class Receipts(facts.Folder):
    """What a receipt and a cause are held to."""

    def test_a_receipt_is_on_the_disk_and_at_its_own_place(self):
        protocol = tool.Protocol(self.receipt, "command")
        kept = []
        with mock.patch.object(tool.os, "fsync", kept.append):
            protocol.publish("started", None, False)
        self.assertEqual(len(kept), 1)

        def elsewhere(_descriptor):
            path = self.receipt / "closed.json"
            path.rename(self.work / "moved")
            path.symlink_to(self.work / "moved")

        with mock.patch.object(tool.os, "fsync", elsewhere):
            with self.assertRaisesRegex(RuntimeError, "identity changed"):
                protocol.publish("closed", 0, False)

    def test_a_source_that_grows_past_the_most_is_refused(self):
        path = self.work / "source"
        data = b"x" * 1048576
        path.write_bytes(data)
        real = tool.os.fstat

        def grown(descriptor):
            fact = real(descriptor)
            with path.open("ab") as more:
                more.write(b"y")
            return fact

        protocol = tool.Protocol(self.receipt, "command")
        with mock.patch.object(tool.os, "fstat", grown):
            with self.assertRaisesRegex(RuntimeError, "identity refused"):
                tool.source(path, facts.sha(data), protocol)

    def test_a_long_way_down_is_told_up_to_its_sixty_fourth_place(self):
        names = {}
        text = "def go(steps):\n    if steps: steps[0](steps[1:])\n    else: raise ValueError\n"
        steps = []
        for index in range(70):
            exec(compile(text, f"step{index}.py", "exec"), names)
            steps.append(names["go"])
        try:
            steps[0](steps[1:])
        except ValueError as error:
            frames = tool.private_primary(error)["frames"]
        # The first place is this test.
        self.assertEqual([one["file"] for one in frames], [f"step{n}.py" for n in range(57, 63)])


class Phases(facts.Phases):
    """A whole phase, stopped between two of its steps."""

    def empty(self):
        """Forget the receipts, for the next phase."""
        for path in self.receipt.iterdir():
            path.unlink()

    def test_a_program_is_asked_for_in_full(self):
        path, digest = self.fixture("pass\n")
        given = ("--fixture-sha256", digest, "--")
        for words in (("python3", "-S", str(path)), ("python3", "-B", path.name)):
            before = os.getcwd()
            os.chdir(self.work)
            try:
                self.assertEqual(self.run_main("public30", *given, *words)[0], 1)
            finally:
                os.chdir(before)
            self.empty()
        with mock.patch.object(tool, "private_primary", lambda error: str(error)):
            for words, sentence in (
                (("python3", "-B"), "Literal Python fixture command required"),
                (("python3", "-B", path.name), "Literal fixture source identity required"),
                (("python3", "-B", str(path)), "Literal archive fixture required"),
            ):
                self.run_main("archive", *given, *words)
                told = (self.receipt / "diagnostic.json").read_text(encoding="ascii")
                self.assertIn(f'"primary": "{sentence}"', told)
                self.empty()

    def test_a_program_knows_its_name_and_its_folder(self):
        text = (
            "from phase_owner_double import tests\nimport sys\n"
            "tests.known = (__name__, __file__, sys.path[0])\n"
            "def reap_available(child, state): pass\nretire_remaining = reap_available\n"
            "def main(arguments): return 0\n"
        )
        path = str(self.work / "fixture.py")
        self.assertEqual(self.run_fixture("output18", text)[0], 0)
        self.assertEqual(self.known[:2], ("owned_original_output_guardian", path))
        self.empty()
        self.assertEqual(self.run_fixture("archive", text, name=ARCHIVE)[0], 0)
        self.assertEqual(self.known, ("__main__", str(self.work / ARCHIVE), str(self.work)))

    def test_a_stop_while_a_program_is_read_starts_it_never(self):
        real = tool.source

        def source(path, expected, protocol):
            data = real(path, expected, protocol)
            if path != self.owner:
                os.kill(os.getpid(), signal.SIGTERM)
            return data

        text = (
            "from phase_owner_double import tests\n"
            "def reap_available(child, state): pass\nretire_remaining = reap_available\n"
            "def main(arguments): tests.ran = True\n"
            "if __name__ == '__main__': main([])\n"
        )
        for kind, name in (
            ("public30", "fixture.py"),
            ("archive", ARCHIVE),
            ("output18", "fixture.py"),
        ):
            self.ran = False
            with self.subTest(kind=kind), mock.patch.object(tool, "source", source):
                self.assertEqual(self.run_fixture(kind, text, name=name)[0], 1)
                self.assertEqual((self.ran, self.receipts()["closed"]), (False, (1, True)))
            self.empty()

    def test_a_stop_ends_a_public_program_where_it_is(self):
        text = (
            "from phase_owner_double import tests\nimport os, signal\n"
            "try:\n    os.kill(os.getpid(), signal.{})\n    tests.went_on = True\n"
            "except KeyboardInterrupt as stop:\n    tests.said = str(stop)\n"
        )
        for name in ("SIGTERM", "SIGINT"):
            self.went_on = False
            with self.subTest(signal=name):
                self.assertEqual(self.run_fixture("public30", text.format(name))[0], 1)
                self.assertEqual(
                    (self.went_on, self.said, self.receipts()["closed"]),
                    (False, "Owned public phase cancelled", (1, True)),
                )
            self.empty()

    def test_a_program_that_stops_itself_is_a_stopped_phase(self):
        self.assertEqual(self.run_fixture("public30", "raise KeyboardInterrupt\n")[0], 1)
        self.assertEqual(self.receipts()["closed"], (1, True))

    def test_a_diagnostic_already_there_is_a_debt(self):
        (self.receipt / "diagnostic.json").write_text(
            '{"schema": 1, "state": "diagnostic", "status": 1, "cancelled": false}'
        )
        with self.assertRaisesRegex(AssertionError, "waits for ever"):
            self.run_fixture("archive", "raise ValueError\n", name=ARCHIVE)
        self.assertNotIn("closed", self.receipts())
        self.assertIn("retained", self.receipts())

    STOP = "os.kill(os.getpid(), signal.SIGTERM)\n"
    READ = "try:\n    {}(1, 'a')\nexcept KeyboardInterrupt as stop:\n    tests.calls.append(str(stop))\n"

    def test_an_archive_guardian_is_stopped_until_it_gives_its_children_back(self):
        again = "".join(f"    {line}\n" for line in self.READ.format("reap_available").splitlines())
        body = "    retire_remaining(1, 'a')\n" + f"    {self.STOP}" + again
        self.run_archive(body, "guardian['main']([])\n")
        self.assertEqual(self.calls, [("retire", 1, "a"), ("reap", 1, "a")])
        # A second guardian is stopped again, though the first gave its children back.
        body = (
            "    if arguments:\n        return retire_remaining(1, 'a')\n"
            + f"    {self.STOP}"
            + again
        )
        self.run_archive(body, "guardian['main'](['one'])\nguardian['main']([])\n")
        self.assertEqual(self.calls[1:], [("reap", 1, "a"), "Owned archive phase cancelled"])
        # Its reading is stopped as well when the program asks for it by itself.
        self.run_archive("    pass\n", self.STOP + self.READ.format("guardian['reap_available']"))
        self.assertEqual(self.calls, [("reap", 1, "a"), "Owned archive phase cancelled"])

    def test_a_stopped_program_is_told_which_phase_was_cancelled(self):
        guardian = (
            self.GUARDIAN
            + f"    {self.STOP}"
            + "".join(f"    {line}\n" for line in self.READ.format("reap_available").splitlines())
        )
        self.calls = []
        self.assertEqual(self.run_fixture("output18", guardian)[0], 1)
        self.assertEqual(self.calls, [("reap", 1, "a"), "Owned output phase cancelled"])
        self.empty()
        late = self.STOP + (
            "try:\n    guardian['main']([])\n"
            "except KeyboardInterrupt as stop:\n    tests.calls.append(str(stop))\n"
        )
        self.run_archive("    pass\n", late)
        self.assertEqual(self.calls, ["Owned archive cancelled before original child admission"])

    def test_a_stop_while_the_last_child_is_waited_for_is_said(self):
        for name in (signal.SIGTERM, signal.SIGINT):
            self.children = [[], [9], []]
            self.on_sleep = lambda _count, _name=name: os.kill(os.getpid(), _name)
            with self.subTest(signal=name):
                self.assertEqual(self.run_fixture("public30", "pass\n")[0], 1)
                self.assertEqual(self.receipts()["closed"], (1, True))
            self.empty()

    def test_a_retained_receipt_already_there_is_a_debt(self):
        self.children = [[], [9], []]
        (self.receipt / "retained.json").write_text(
            '{"schema": 1, "state": "retained", "status": 1, "cancelled": false}'
        )
        with self.assertRaisesRegex(AssertionError, "waits for ever"):
            self.run_fixture("public30", "pass\n")
        self.assertNotIn("closed", self.receipts())

    def test_a_refused_preparation_no_longer_answers_a_stop(self):
        seen = []

        def look(_duration):
            for name in (signal.SIGTERM, signal.SIGINT):
                os.kill(os.getpid(), name)
                seen.append(signal.getsignal(name))
            for protocol in tool.retained_protocols:
                protocol.debt = False

        def source(_path, _expected, protocol):
            protocol.debt = True
            for name in (signal.SIGTERM, signal.SIGINT):
                signal.signal(name, signal.default_int_handler)
            raise RuntimeError("private")

        self.on_sleep = look
        with mock.patch.object(tool, "source", source):
            self.assertEqual(self.run_main("command", "--", "x")[0], 1)
        self.assertEqual(len(seen), 2)


# The cases of the class that is extended run in its own file.
for case in [name for name in dir(facts.Phases) if name.startswith("test_")]:
    if case not in vars(Phases):
        setattr(Phases, case, None)

if __name__ == "__main__":
    sys.exit(unittest.main())
