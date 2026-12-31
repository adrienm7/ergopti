#!/usr/bin/env python3
# tools/diagnostics/updates/linux_update_proof_verdict_test.py
"""What a Linux run reads of the daemon, and what reaches the CI log as it happens."""

import contextlib
import io
import json
import runpy
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import linux_update_proof as proof


def folder(case):
    temporary = tempfile.TemporaryDirectory()
    case.addCleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


class Stream(io.StringIO):
    """Keeps what had been printed at each flush, as a CI log would receive it."""

    def __init__(self):
        super().__init__()
        self.sent = []

    def flush(self):
        self.sent.append(self.getvalue())


class Daemon(unittest.TestCase):
    def test_every_log_below_the_state_folder_of_the_user_is_read(self):
        state = folder(self)
        (state / "a").mkdir()
        (state / "a/x.log").write_text("one")
        (state / "a/x.txt").write_text("no")
        self.assertEqual(proof.daemon_logs({"XDG_STATE_HOME": str(state)}), "one")


class Installation(unittest.TestCase):
    """What the published code is run with, and what it must keep."""

    def test_the_personal_file_is_the_one_the_application_reads(self):
        home = folder(self)
        config = home / "config"

        def command(*arguments, **options):
            if "install.sh" in arguments:
                stamp = home / ".local/lib/ergopti/_shared"
                stamp.mkdir(parents=True)
                (stamp / "build_stamp.txt").write_text("version=99.0.0\n")
            return ""

        # The installer has already made the folder the personal file goes in.
        config.mkdir()
        with (
            mock.patch.object(proof, "command", side_effect=command),
            mock.patch.object(proof, "config_folder", return_value=config),
            mock.patch.object(proof.subprocess, "run"),
            mock.patch.object(proof.time, "sleep"),
        ):
            observed = proof.update(Path("a.tar.gz"), home)
        self.assertTrue(observed["personal_file"])
        written = (config / "personal_hotstrings.toml").read_text()
        self.assertIn('trigger = "zzproof"\nreplacement = "kept"\n', written)

    def test_the_published_interpreter_runs_with_the_installation_environment(self):
        root = folder(self)
        (root / "linux/runtime/bin").mkdir(parents=True)
        (root / "linux/network-runtime-env.sh").write_text('export ERGOPTI_RUNTIME_PREFIX="$1"\n')
        luajit = root / "linux/runtime/bin/luajit"
        luajit.write_text('#!/bin/sh\nprintf "%s|" "$@" "$LUA_PATH"\n')
        luajit.chmod(0o755)
        output = proof.command(
            proof.bash_executable(), "-c", proof.RUN_IN_INSTALLATION, "proof", str(root),
            "probe.lua", "argument",
        )  # fmt: skip
        first, second, path, _ = output.split("|")
        self.assertEqual((first, second), ("probe.lua", "argument"))
        self.assertTrue(path.startswith(f"{root}/linux/?.lua;{root}/linux/?/init.lua;"), path)
        self.assertIn(f"{root}/linux/runtime/share/lua/5.1/?.lua;", path)


class Offer(unittest.TestCase):
    def test_a_tree_left_by_an_earlier_run_is_never_packed_again(self):
        work = folder(self)
        (work / "package").mkdir()
        (work / "package/stale").write_text("old")
        with self.assertRaises(FileExistsError):
            proof.make_offered_package(work / "absent.tar.gz", work / "offered")
        self.assertFalse((work / "offered").exists())


class Progress(unittest.TestCase):
    """Each line is sent at once: the next step may hang or be killed."""

    def assert_sent(self, output, *lines):
        for line in lines:
            with self.subTest(line):
                self.assertTrue(any(sent.endswith(line + "\n") for sent in output.sent))

    def verdict(self, reasons):
        output = Stream()
        with (
            mock.patch.object(proof, "update", return_value={}),
            mock.patch.object(proof, "judge", return_value=reasons),
            mock.patch.object(proof, "read_logs", return_value="the last line"),
            contextlib.redirect_stdout(output),
        ):
            proof.one(Path("a"), folder(self) / "home")
        return output

    def test_a_refused_update_sends_its_reason_and_the_log(self):
        self.assert_sent(self.verdict(["why"]), "  FAIL why", "the last line")

    def test_an_accepted_update_sends_its_line(self):
        self.assert_sent(self.verdict([]), "  ok   updated to 99.0.0 and restarted")

    def test_the_release_is_named_before_it_runs(self):
        work = folder(self)
        (work / "certificate").mkdir()
        (work / "certificate/authority.pem").write_text("A\n")
        system = work / "system.crt"
        system.write_text("S\n")
        (work / "chosen.json").write_text(json.dumps([{"tag": "v1", "archive": "a.tgz"}]))
        output = Stream()

        def run(arguments, **options):
            self.assert_sent(output, "v1 (a.tgz)")
            return SimpleNamespace(returncode=0)

        with (
            mock.patch.object(proof, "SYSTEM_CERTIFICATES", system),
            mock.patch.object(proof, "command"),
            mock.patch.object(proof, "serve"),
            mock.patch.object(proof.subprocess, "run", side_effect=run) as child,
            contextlib.redirect_stdout(output),
        ):
            self.assertEqual(proof.isolated(work, "someone"), 0)
        child.assert_called_once()


class Script(unittest.TestCase):
    def test_the_script_runs_its_command_line(self):
        output = io.StringIO()
        with (
            mock.patch("sys.argv", ["x", "--help"]),
            contextlib.redirect_stdout(output),
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(proof.__file__, run_name="__main__")
        self.assertEqual(ended.exception.code, 0)
        self.assertIn("Update published Linux installations", output.getvalue())


if __name__ == "__main__":
    unittest.main()
