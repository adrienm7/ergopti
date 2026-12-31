#!/usr/bin/env python3
# tools/diagnostics/updates/windows_update_proof_run_mutation_test.py
"""The update and run steps of windows_update_proof.py with Windows faked.

The published application, reg, certutil and the local GitHub are fakes.
"""

import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import windows_update_proof as proof


def folder(case):
    temporary = tempfile.TemporaryDirectory()
    case.addCleanup(temporary.cleanup)
    return Path(temporary.name)


class Updating(unittest.TestCase):
    """One published application, simulated through its files and logs."""

    def simulate(self, *, offers=True, opens=True, replaces=True, restarts=True, leaves=False,
                 keeps=True, windows=(), hurried=False, crashes=False,
                 exits=None):  # fmt: skip
        root = folder(self)
        archive = root / "Published.exe"
        archive.write_bytes(b"old")
        offered = root / "new.exe"
        offered.write_bytes(b"new")
        home = root / "homes" / "v1"
        profile = home / "profile"
        state = SimpleNamespace(popen=None, waits=[], alive=True, slowed=[], stacks=[])

        def popen(command, cwd, env):
            state.popen = (command, cwd, env)
            config = profile / "Ergopti/config"
            state.configuration = (config / "autohotkey/config.toml").read_text()
            state.personal = (config / "personal_hotstrings.toml").read_text()
            state.copied = Path(command[0]).read_bytes()
            log = "" if hurried else "Driver fully initialised\n"
            if offers:
                log += "New release available: v99.0.0\n"
            (profile / "app.log").write_text(log)
            return SimpleNamespace(poll=lambda: exits)

        def slow(process, percent):
            state.slowed.append(percent)
            return SimpleNamespace(release=lambda: state.slowed.append("released"))

        def accept(desktop, where, seconds, settle):
            self.assertEqual(where, home / "application")
            if not opens:
                return False
            # The updater first puts the new program beside the old one.
            (where / "Published.exe.1.candidate.exe").write_bytes(b"new")
            if replaces:
                (where / "Published.exe.1.candidate.exe").replace(where / "Published.exe")
            if leaves:
                (where / "Published.exe.bak").write_bytes(b"")
            if not keeps:
                (profile / "Ergopti/config/personal_hotstrings.toml").write_text("lost")
            return True

        def say(line):
            with (profile / "app.log").open("a") as log:
                log.write(line + "\n")

        def wait_for(condition, seconds):
            state.waits.append(seconds)
            if seconds == proof.REPLACEMENT_SECONDS:
                if hurried:
                    # The start that was going on ends after the click.
                    say("Driver fully initialised")
                if crashes:
                    say("Uncaught Error: Invalid memory read/write.")
                if replaces or not crashes:
                    say("Swap acknowledged; requesting guarded shutdown.")
            if seconds == proof.READY_SECONDS:
                self.assertFalse(condition(), "the old application's own line is not the new one's")
                if restarts:
                    say("Driver fully initialised")
            return condition()

        desktop = SimpleNamespace(
            windows=lambda processes: [w for w, _ in windows],
            class_of=lambda window: f"C{window}",
            text_of=lambda window: f"T{window}",
            user=SimpleNamespace(IsWindowVisible=lambda w: dict(windows)[w]),
        )
        with (
            mock.patch.object(proof, "Desktop", return_value=desktop),
            mock.patch.object(proof, "Slowed", side_effect=slow),
            mock.patch.object(proof.subprocess, "Popen", side_effect=popen),
            mock.patch.object(proof, "accept_update", side_effect=accept),
            mock.patch.object(proof, "print_stacks", side_effect=state.stacks.append),
            mock.patch.object(proof, "wait_for", side_effect=wait_for),
            mock.patch.object(
                proof,
                "running",
                side_effect=lambda where: {1: where / "Published.exe"},
            ),
        ):
            observed = proof.update(archive, offered, home, *([True] if hurried else []))
        state.home = home
        return observed, state

    def test_a_complete_update_reports_everything(self):
        observed, state = self.simulate(windows=((1, True), (2, False)))
        self.assertEqual(
            observed,
            {
                "hurried": False,
                "process": "still running",
                "offered": True,
                "timely": True,
                "asked": True,
                "replaced": True,
                "ready": True,
                "clean": True,
                "crash": None,
                "personal_file": True,
                "programs": ["Published.exe"],
                "folders": ["Ergopti", "app.log"],
                "windows": ["C1: T1", "C2: T2 (hidden)"],
            },
        )
        self.assertEqual(state.waits, [180, 180, 240, 120, 60])
        self.assertEqual((state.slowed, state.stacks), ([], []))
        command, cwd, environment = state.popen
        self.assertEqual(command, [str(state.home / "application/Published.exe")])
        self.assertEqual(cwd, state.home / "application")
        self.assertEqual(environment["LOCALAPPDATA"], str(state.home / "profile"))
        self.assertEqual(environment.get("PATH"), os.environ.get("PATH"))
        self.assertEqual(state.copied, b"old")
        self.assertEqual(state.configuration, proof.CONFIGURATION)
        self.assertEqual(state.personal, "# update proof\n")

    def test_each_stage_that_fails_stops_the_following_ones(self):
        stages = ("offered", "timely", "asked", "replaced", "ready", "clean")
        for reached, options in enumerate(
            (
                {"offers": False},
                {"opens": False},
                {"replaces": False},
                {"restarts": False},
                {"leaves": True},
            )
        ):
            observed, _ = self.simulate(**options)
            self.assertEqual(
                [observed[name] for name in stages],
                # A window that does not open was still asked for in time.
                [index < reached + (reached > 0) for index in range(len(stages))],
                options,
            )

    def test_a_hurried_update_is_slowed_until_its_click_and_reports_the_same(self):
        observed, state = self.simulate(hurried=True)
        self.assertEqual(proof.judge(observed), [])
        self.assertTrue(observed["hurried"])
        self.assertEqual(state.slowed, [proof.SLOWED_PERCENT, "released"])
        self.assertEqual(state.waits, [180, 240, 120, 60])
        self.assertEqual(self.simulate(hurried=True, restarts=False)[0]["ready"], False)

    def test_the_crash_of_an_update_that_did_not_end_is_reported(self):
        crash = "Uncaught Error: Invalid memory read/write."
        self.assertEqual(self.simulate(replaces=False, crashes=True)[0]["crash"], crash)
        self.assertIsNone(self.simulate(replaces=False)[0]["crash"])
        self.assertIsNone(self.simulate(crashes=True)[0]["crash"])

    def test_an_update_that_did_not_end_says_whether_the_application_crashed_or_waits(self):
        observed, state = self.simulate(replaces=False)
        self.assertEqual((observed["process"], len(state.stacks)), ("still running", 1))
        observed, state = self.simulate(replaces=False, exits=-1073741819)
        self.assertEqual((observed["process"], state.stacks), ("ended with 0xc0000005", []))
        self.assertIsNone(self.simulate(opens=False)[0]["process"])

    def test_the_threads_are_read_by_the_shared_debugger_script(self):
        for failure in (None, proof.subprocess.TimeoutExpired("powershell", 1)):
            output = io.StringIO()
            with (
                mock.patch.object(proof.subprocess, "run", side_effect=failure) as run,
                contextlib.redirect_stdout(output),
            ):
                proof.print_stacks(SimpleNamespace(pid=42))
            command = run.call_args.args[0]
            self.assertEqual(command[-2:], ["-Running", "42"])
            self.assertTrue(Path(command[-3]).is_file())
            self.assertEqual("could not be read" in output.getvalue(), failure is not None)

    def test_a_changed_personal_file_is_reported(self):
        self.assertFalse(self.simulate(keeps=False)[0]["personal_file"])


class Machine(unittest.TestCase):
    def test_only_the_keys_reg_finds_are_listed(self):
        answers = {proof.REGISTRY_KEYS[0]: 1, proof.REGISTRY_KEYS[1]: 0}

        def reg(command, **options):
            self.assertEqual(command[:2], ["reg", "query"])
            self.assertEqual(options, {"capture_output": True, "check": False})
            return SimpleNamespace(returncode=answers[command[2]])

        with mock.patch.object(proof.subprocess, "run", side_effect=reg):
            self.assertEqual(proof.registry_keys(), [proof.REGISTRY_KEYS[1]])

    def test_the_names_and_authority_are_trusted_then_removed(self):
        root = folder(self)
        hosts = root / "System32/drivers/etc/hosts"
        hosts.parent.mkdir(parents=True)
        hosts.write_bytes(b"before")
        calls = []

        def command(*arguments):
            calls.append(arguments)
            return "serial=0A1B\n"

        authority = str(root / "work/certificate/authority.pem")
        with (
            mock.patch.object(proof, "command", side_effect=command),
            mock.patch.dict(proof.os.environ, {"SYSTEMROOT": str(root)}),
        ):
            undo = proof.trust(root / "work")
            self.assertEqual(
                hosts.read_bytes(),
                b"before\r\n127.0.0.1 api.github.com\r\n127.0.0.1 github.com\r\n"
                b"127.0.0.1 release-assets.githubusercontent.com\r\n",
            )
            self.assertEqual(
                calls,
                [("certutil", "-addstore", "-f", "Root", authority), ("ipconfig", "/flushdns")],
            )
            calls.clear()
            undo()
        self.assertEqual(hosts.read_bytes(), b"before")
        self.assertEqual(
            calls,
            [
                ("openssl", "x509", "-in", authority, "-noout", "-serial"),
                ("certutil", "-delstore", "Root", "0A1B"),
            ],
        )


class Running(unittest.TestCase):
    def run_proof(
        self,
        verdicts,
        *,
        used=(),
        crash=False,
        early=(),
        timely=("current",),
        broken=(),
        judge=None,
    ):
        root = folder(self)
        application = root / "built.exe"
        application.write_bytes(b"built")
        work = root / "out"
        events = []
        keys = iter([list(used)] + [["KEY"]] * (len(verdicts) + 3))

        def prepare(where, archives):
            events.append(("prepare", where, archives))
            entries = [{"tag": f"t{i}", "archive": "A.exe"} for i in range(len(verdicts))]
            (where / "chosen.json").write_text(json.dumps(entries))

        def update(archive, offered, home, hurried):
            events.append(("update", archive, offered, home, hurried))
            if crash:
                raise OSError("boom")
            (home / "profile").mkdir(parents=True)
            (home / "profile/x.log").write_text("".join(f"line{i}\n" for i in range(100)))
            return {
                "timely": home.name in timely,
                "crash": "the crash" if home.name in broken else None,
                "verdict": early if hurried else verdicts[int(home.name[1:].partition("-")[0])],
            }

        output = io.StringIO()
        with (
            mock.patch.object(proof, "registry_keys", side_effect=lambda: next(keys)),
            mock.patch.object(proof, "prepare_github", side_effect=prepare),
            mock.patch.object(proof, "trust", return_value=lambda: events.append(("undo",))),
            mock.patch.object(proof, "serve", side_effect=lambda w: events.append(("serve", w))),
            mock.patch.object(proof, "update", side_effect=update),
            mock.patch.object(proof, "stop", side_effect=lambda h: events.append(("stop", h))),
            mock.patch.object(proof, "command", side_effect=lambda *a: events.append(a)),
            mock.patch.object(proof, "judge", side_effect=judge or (lambda o: o["verdict"])),
            contextlib.redirect_stdout(output),
        ):
            try:
                status = proof.run(application, work, False)
            except (OSError, RuntimeError) as error:
                status = error
        return status, events, output.getvalue(), work

    def test_each_release_is_updated_stopped_and_cleaned(self):
        status, events, output, work = self.run_proof([[], []])
        self.assertEqual(status, 0)
        for name in proof.ARCHIVES:
            self.assertEqual((work / "offered" / name).read_bytes(), b"built")
        self.assertEqual(events[0], ("prepare", work, proof.ARCHIVES))
        self.assertEqual(events[1], ("serve", work))
        home = work / "homes/t0"
        self.assertEqual(
            events[2:5],
            [
                (
                    "update",
                    work / "published/t0/A.exe",
                    work / "offered" / proof.CURRENT_EXE,
                    home,
                    False,
                ),
                ("stop", home),
                ("reg", "delete", "KEY", "/f"),
            ],
        )
        current = work / "current" / proof.CURRENT_EXE
        self.assertEqual(
            events[8],
            ("update", current, work / "offered" / proof.CURRENT_EXE, work / "homes/current", True),
        )
        # Another file than the one it is offered, which begins with the same program.
        self.assertEqual(current.read_bytes(), b"built" + proof.INSTALLED_MARK)
        self.assertTrue(proof.INSTALLED_MARK)
        self.assertEqual(events[-1], ("undo",))
        self.assertEqual(output.count("  ok   updated and restarted"), 3)
        self.assertIn("t1 (A.exe)\n", output)
        self.assertIn('  {"timely": false, "crash": null, "verdict": []}\n', output)
        self.assertNotIn("line99", output)

    def test_a_refusal_prints_its_reasons_and_the_last_eighty_log_lines(self):
        status, _, output, _ = self.run_proof([["why"], []])
        self.assertEqual(status, 1)
        self.assertIn("  FAIL why\n", output)
        self.assertIn("\nline20\n", output)
        self.assertNotIn("line19\n", output)
        self.assertEqual(output.count("  ok   "), 2)

    def test_a_hurried_click_that_fails_is_a_refusal_too(self):
        status, _, output, _ = self.run_proof([[]], early=("crashed",))
        self.assertEqual(status, 1)
        self.assertIn("this build, clicked early", output)
        self.assertIn("  FAIL crashed\n", output)

    def test_only_a_click_that_came_too_late_is_tried_again(self):
        status, events, output, _ = self.run_proof([[]], timely=("current-2",))
        self.assertEqual(status, 0)
        homes = [event[3].name for event in events if event[0] == "update"]
        self.assertEqual(homes, ["t0", "current", "current-2"])
        self.assertIn("  not clicked during the start: try 2 of 3\n", output)
        status, events, output, _ = self.run_proof([[]], timely=(), early=("late",))
        self.assertEqual(status, 1)
        self.assertEqual(
            [event[3].name for event in events if event[0] == "update"][-1], "current-3"
        )
        self.assertEqual(output.count("  FAIL late\n"), 1)

    def homes(self, events):
        return [event[3].name for event in events if event[0] == "update"]

    def test_a_published_release_that_crashed_is_started_again(self):
        # Refused while it crashes; its verdict is good once it does not.
        verdicts = [["not replaced"]]

        def judge(observed):
            return ["no"] if observed["crash"] else []

        for broken, status, homes in (
            (("t0",), 0, ["t0", "t0-2", "current"]),
            (("t0", "t0-2"), 0, ["t0", "t0-2", "t0-3", "current"]),
            (("t0", "t0-2", "t0-3"), 1, ["t0", "t0-2", "t0-3", "current"]),
        ):
            with self.subTest(broken):
                got, events, output, _ = self.run_proof(verdicts, broken=broken, judge=judge)
                self.assertEqual((got, self.homes(events)), (status, homes))
                self.assertEqual(
                    output.count("  the published version crashed: the crash\n"), len(broken)
                )
                self.assertIn("  started again: 2 of 3\n", output)
                self.assertEqual(output.count("  FAIL no\n"), status)

    def test_any_other_failure_is_red_at_once(self):
        status, events, output, _ = self.run_proof([["why"]])
        self.assertEqual((status, self.homes(events)), (1, ["t0", "current"]))
        self.assertNotIn("started again", output)
        # An update that succeeded is not started again, whatever its log holds.
        status, events, _, _ = self.run_proof([[]], broken=("t0",))
        self.assertEqual((status, self.homes(events)), (0, ["t0", "current"]))
        # Nor is this build, which has no such excuse.
        status, events, output, _ = self.run_proof([[]], early=("bad",), broken=("current",))
        self.assertEqual((status, self.homes(events)), (1, ["t0", "current"]))
        self.assertNotIn("crashed", output)

    def test_a_crash_still_stops_the_application_and_restores_the_machine(self):
        status, events, _, _work = self.run_proof([[]], crash=True)
        self.assertIsInstance(status, OSError)
        self.assertEqual([e[0] for e in events[-3:]], ["stop", "reg", "undo"])

    def test_a_machine_where_the_application_was_used_is_refused_untouched(self):
        status, events, _, work = self.run_proof([[]], used=["KEY"])
        self.assertIsInstance(status, RuntimeError)
        self.assertIn("disposable machine", str(status))
        self.assertEqual(events, [])
        self.assertFalse(work.exists())

    def test_the_command_line_runs_one_application(self):
        for flags, disposable in (([], False), (["--disposable"], True)):
            with (
                mock.patch("sys.argv", ["x", "run", *flags, "a.exe", "out"]),
                mock.patch.object(proof, "run", return_value=1) as run,
            ):
                self.assertEqual(proof.main(), 1)
            run.assert_called_once_with(Path("a.exe"), Path("out"), disposable)
        for argv in (["x"], ["x", "run", "a.exe"]):
            with (
                mock.patch("sys.argv", argv),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit),
            ):
                proof.main()


if __name__ == "__main__":
    unittest.main()
