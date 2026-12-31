#!/usr/bin/env python3
# tools/diagnostics/updates/linux_update_proof_mutation_test.py
"""Drive every step of linux_update_proof.py with its system tools stubbed.

No namespace, mount, installer or daemon is touched.
"""

import contextlib
import hashlib
import io
import json
import os
import tarfile
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import linux_update_proof as proof
from repo_paths import PRODUCTS

PACKAGE = PRODUCTS["app.tarball_stem"] + "-linux.tar.gz"


def folder(case):
    temporary = tempfile.TemporaryDirectory()
    case.addCleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


def quiet():
    return contextlib.redirect_stdout(io.StringIO())


class Pieces(unittest.TestCase):
    def test_the_two_archive_names_come_from_the_release_aliases(self):
        with mock.patch.object(proof, "command", return_value="former.tar.gz more\n") as command:
            self.assertEqual(proof.linux_archives("new.tar.gz"), ("new.tar.gz", "former.tar.gz"))
        arguments = command.call_args.args
        self.assertEqual((arguments[0], arguments[2:]), ("node", ("names", "new.tar.gz")))
        self.assertTrue(arguments[1].endswith("linux-release-aliases.cjs"))

    def test_only_the_version_line_of_the_stamp_changes(self):
        self.assertEqual(
            proof.stamp_version("a=1\nversion=1.0\nversionX=2"),
            "a=1\nversionX=2\nversion=99.0.0\n",
        )

    def test_the_offered_package_keeps_every_entry_and_drops_the_scratch_tree(self):
        root = folder(self)
        source = root / "source"
        (source / "_shared").mkdir(parents=True)
        (source / "_shared/build_stamp.txt").write_text("version=1\n")
        (source / "linux").mkdir()
        (source / "linux/run").write_text("code")
        package = root / PACKAGE
        with tarfile.open(package, "w:gz") as archive:
            archive.add(source, ".")
        proof.make_offered_package(package, root / "offered")
        self.assertFalse((root / "package").exists())
        offered = root / "offered" / PACKAGE
        with tarfile.open(offered) as archive:
            names = sorted(n for n in archive.getnames())
            self.assertEqual(names, ["_shared", "_shared/build_stamp.txt", "linux", "linux/run"])
        digest = hashlib.sha256(offered.read_bytes()).hexdigest()
        self.assertEqual(
            (root / "offered" / f"{PACKAGE}.sha256").read_text(), f"{digest}  {PACKAGE}\n"
        )

    def test_the_user_environment_lives_entirely_in_the_home(self):
        home = folder(self)
        user = home.owner()
        self.assertEqual(
            proof.user_environment(home),
            {
                "HOME": str(home),
                "USER": user,
                "LOGNAME": user,
                "LANG": "C.UTF-8",
                "PATH": "/usr/local/bin:/usr/bin:/bin",
                "XDG_CONFIG_HOME": f"{home}/.config",
                "XDG_DATA_HOME": f"{home}/.local/share",
                "XDG_CACHE_HOME": f"{home}/.cache",
                "XDG_STATE_HOME": f"{home}/.local/state",
                "XDG_RUNTIME_DIR": f"{home}/runtime",
            },
        )

    def test_each_reason_has_its_own_words(self):
        good = {
            "installed": True, "version": "99.0.0", "backup": True, "started": True,
            "fast_start": True, "personal_file": True,
        }  # fmt: skip
        for name, value, reason in (
            ("installed", False, "the published updater did not install the new package"),
            ("version", "1", "the installation carries version 1"),
            ("backup", False, "the previous installation was not kept as a backup"),
            ("started", False, "the published updater did not start the new daemon"),
            (
                "fast_start",
                False,
                "the new daemon does not load the modules prepared at installation",
            ),
            (
                "personal_file",
                False,
                "the user's personal file is not where the new version reads it",
            ),
        ):
            self.assertEqual(proof.judge({**good, name: value}), [reason])

    def test_the_configuration_folder_is_the_first_part_the_installation_names(self):
        environment = {"XDG_CONFIG_HOME": "/c"}
        with (
            mock.patch.object(proof, "command", return_value="Named/logs") as command,
            mock.patch.object(proof, "bash_executable", return_value="bash"),
        ):
            self.assertEqual(proof.config_folder(environment, Path("/r")), Path("/c/Named"))
        self.assertEqual(
            command.call_args.args[:6],
            ("bash", "-c", proof.RUN_IN_INSTALLATION, "proof", "/r", "-e"),
        )
        self.assertIn(
            'require("core.fs._generated.app_dirs").linux.relative', command.call_args.args[6]
        )
        self.assertEqual(command.call_args.kwargs, {"env": environment})

    def test_every_log_below_the_state_folder_is_read(self):
        state = folder(self)
        (state / "a").mkdir()
        (state / "a/x.log").write_bytes(b"one\xff")
        (state / "a/x.txt").write_text("no")
        self.assertEqual(proof.daemon_logs({"XDG_STATE_HOME": str(state)}), "one\ufffd")
        (state / "y.log").write_text("two")
        os.utime(state / "a/x.log", (2, 2))
        os.utime(state / "y.log", (1, 1))
        # Oldest first, whatever the folder or the name.
        self.assertEqual(proof.daemon_logs({"XDG_STATE_HOME": str(state)}), "two\none\ufffd")

    def test_the_bounds(self):
        self.assertEqual(
            (proof.UPDATE_SECONDS, proof.START_SECONDS, proof.LOG_LINES), (420, 40, 60)
        )
        self.assertEqual(proof.SYSTEM_CERTIFICATES, Path("/etc/ssl/certs/ca-certificates.crt"))


class Updating(unittest.TestCase):
    """One published installation, simulated through the files it leaves."""

    def simulate(self, *, updated=True, stamp="version=99.0.0\n", backup=True, starts_after=2,
                 fast=True, personal=None):  # fmt: skip
        home = folder(self) / "home"
        home.mkdir()
        root = home / ".local/lib/ergopti"
        config = home / ".config/App"
        state = SimpleNamespace(commands=[], run=None, sleeps=[], now=10.0)
        log = home / ".local/state/d.log"

        def command(*arguments, **options):
            state.commands.append((arguments, options))
            if "install.sh" in arguments:
                (root / "_shared").mkdir(parents=True)
                (root / proof.STAMP).write_text("version=1.0\n")
            return ""

        def run(arguments, **options):
            state.run = (arguments, options)
            log.parent.mkdir(parents=True)
            log.write_text("")
            (root / proof.STAMP).write_text(stamp)
            if backup:
                (home / ".local/lib/ergopti.old/_shared").mkdir(parents=True)
                (home / ".local/lib/ergopti.old" / proof.STAMP).write_text("old")
            if personal is not None:
                (config / proof.PERSONAL_FILE).write_text(personal)
            if updated:
                (home / "result").write_text("ok")

        def sleep(seconds):
            state.sleeps.append(seconds)
            assert len(state.sleeps) < 500, "the wait never ends"
            state.now += seconds
            if len(state.sleeps) == starts_after:
                text = "daemon starting (version 99.0.0, x\n"
                if fast:
                    text += "load from the installed bytecode package\n"
                log.write_text(text)

        with (
            mock.patch.object(proof, "command", side_effect=command),
            mock.patch.object(proof, "config_folder", return_value=config),
            mock.patch.object(proof, "bash_executable", return_value="bash"),
            mock.patch.object(proof.subprocess, "run", side_effect=run),
            mock.patch.multiple(proof.time, sleep=sleep, monotonic=lambda: state.now),
        ):
            observed = proof.update(Path("/a.tar.gz"), home)
        state.home, state.root, state.config = home, root, config
        return observed, state

    def test_a_complete_update_and_how_it_is_run(self):
        observed, state = self.simulate()
        self.assertEqual(
            observed,
            {
                "installed": True,
                "version": "99.0.0",
                "backup": True,
                "started": True,
                "fast_start": True,
                "personal_file": True,
            },
        )
        home, root = state.home, state.root
        environment = proof.user_environment(home)
        for name in ("unpacked", ".cache", "runtime"):
            self.assertEqual((home / name).stat().st_mode & 0o777, 0o700, name)
        self.assertEqual(
            state.commands,
            [
                (("tar", "-xzf", "/a.tar.gz", "-C", str(home / "unpacked")), {}),
                (
                    ("bash", "install.sh", "--no-deps", "--no-service"),
                    {"cwd": home / "unpacked", "env": environment},
                ),
            ],
        )
        self.assertEqual((state.config / proof.PERSONAL_FILE).read_text(), proof.PERSONAL_TEXT)
        arguments, options = state.run
        self.assertEqual(
            arguments,
            [
                "bash", "-c", proof.RUN_IN_INSTALLATION, "proof", str(root),
                str(Path(proof.__file__).with_suffix(".lua")), str(root / "linux"), "v99.0.0",
                str(home / "result"),
            ],
        )  # fmt: skip
        self.assertEqual(
            options,
            {"env": environment, "cwd": root / "linux", "timeout": 420, "check": False},
        )
        # Polled until the daemon wrote, then left three seconds to stop.
        self.assertEqual(state.sleeps, [0.5, 0.5, 3])

    def test_a_daemon_that_never_starts_is_waited_for_forty_seconds(self):
        observed, state = self.simulate(starts_after=0)
        self.assertFalse(observed["started"])
        self.assertFalse(observed["fast_start"])
        self.assertEqual(sum(state.sleeps), 43)

    def test_without_a_result_no_start_is_awaited(self):
        observed, state = self.simulate(updated=False, starts_after=0)
        self.assertFalse(observed["installed"])
        self.assertEqual(state.sleeps, [3])

    def test_each_missing_part_is_observed(self):
        self.assertIsNone(self.simulate(stamp="x\n")[0]["version"])
        self.assertEqual(self.simulate(stamp="c=1\nversion=1.0\n")[0]["version"], "1.0")
        self.assertFalse(self.simulate(backup=False)[0]["backup"])
        self.assertFalse(self.simulate(fast=False)[0]["fast_start"])
        self.assertFalse(self.simulate(personal="changed")[0]["personal_file"])


class Steps(unittest.TestCase):
    def test_prepare_builds_the_offer_then_the_local_github(self):
        order = []
        with (
            mock.patch.object(proof, "make_offered_package", lambda *a: order.append(a)),
            mock.patch.object(proof, "linux_archives", return_value=("a", "b")) as names,
            mock.patch.object(proof, "prepare_github", lambda *a: order.append(a)),
        ):
            proof.prepare(Path("/x/pkg.tgz"), Path("/w"))
        names.assert_called_once_with("pkg.tgz")
        self.assertEqual(
            order, [(Path("/x/pkg.tgz"), Path("/w/offered")), (Path("/w"), ("a", "b"))]
        )

    def isolated(self, codes):
        work = folder(self)
        (work / "certificate").mkdir()
        (work / "certificate/authority.pem").write_text("AUTHORITY\n")
        system = work / "system.crt"
        system.write_text("SYSTEM\n")
        entries = [{"tag": f"v{i}", "archive": "a.tgz"} for i in range(len(codes))]
        (work / "chosen.json").write_text(json.dumps(entries))
        calls, runs = [], []
        results = iter(codes)

        def run(arguments, **options):
            runs.append((arguments, options))
            return SimpleNamespace(returncode=next(results))

        with (
            mock.patch.object(proof, "SYSTEM_CERTIFICATES", system),
            mock.patch.object(proof, "command", lambda *a: calls.append(a)),
            mock.patch.object(proof, "serve", lambda w: calls.append(("serve", w))),
            mock.patch.object(proof.subprocess, "run", side_effect=run),
            quiet() as output,
        ):
            status = proof.isolated(work, "someone")
        return status, work, system, calls, runs, output.getvalue()

    def test_the_names_are_bound_then_each_release_runs_as_the_user(self):
        status, work, system, calls, runs, output = self.isolated([0, 0])
        self.assertEqual(status, 0)
        self.assertEqual(
            (work / "hosts").read_text(),
            "127.0.0.1 localhost\n127.0.0.1 api.github.com\n127.0.0.1 github.com\n"
            "127.0.0.1 release-assets.githubusercontent.com\n",
        )
        self.assertEqual((work / "certificates.crt").read_text(), "SYSTEM\nAUTHORITY\n")
        for name in ("hosts", "certificates.crt"):
            self.assertEqual((work / name).stat().st_mode & 0o777, 0o644)
        self.assertEqual(
            calls,
            [
                ("ip", "link", "set", "lo", "up"),
                ("mount", "--bind", str(work / "hosts"), str(Path("/etc/hosts").resolve())),
                ("mount", "--bind", str(work / "certificates.crt"), str(system)),
                ("serve", work),
            ],
        )
        self.assertEqual(
            runs[0],
            (
                [
                    "runuser", "-u", "someone", "--", proof.sys.executable, "-B", proof.__file__,
                    "one", str(work / "published/v0/a.tgz"), str(work / "homes/v0"),
                ],
                {"check": False},
            ),
        )  # fmt: skip
        self.assertEqual(len(runs), 2)
        self.assertEqual(output, "v0 (a.tgz)\nv1 (a.tgz)\n")

    def test_one_refused_release_fails_the_run_after_all_were_tried(self):
        status, *_, runs, _ = self.isolated([1, 0])
        self.assertEqual((status, len(runs)), (1, 2))

    def one(self, reasons):
        home = folder(self) / "h"
        observed = {"k": 1}
        logs = "\n".join(f"line{i}" for i in range(100))
        with (
            mock.patch.object(proof, "update", return_value=observed) as update,
            mock.patch.object(proof, "judge", return_value=reasons),
            mock.patch.object(proof, "read_logs", return_value=logs),
            quiet() as output,
        ):
            status = proof.one(Path("a"), home)
        update.assert_called_once_with(Path("a"), home)
        self.assertEqual(home.stat().st_mode & 0o777, 0o700)
        self.assertEqual((home / "verdict.json").read_text(), '{\n  "k": 1\n}\n')
        return status, output.getvalue()

    def test_an_accepted_release_prints_one_line(self):
        self.assertEqual(self.one([]), (0, "  ok   updated to 99.0.0 and restarted\n"))

    def test_a_refused_release_prints_reasons_and_the_last_sixty_lines(self):
        status, output = self.one(["a", "b"])
        self.assertEqual(status, 1)
        self.assertEqual(
            output, "  FAIL a\n  FAIL b\n" + "".join(f"line{i}\n" for i in range(40, 100))
        )

    def elevated(self, uid):
        root = folder(self)
        output = root / "a/b"
        with (
            mock.patch.object(proof, "prepare") as prepare,
            mock.patch.object(proof.os, "geteuid", return_value=uid),
            mock.patch.object(
                proof.subprocess, "run", return_value=SimpleNamespace(returncode=6)
            ) as run,
        ):
            self.assertEqual(proof.run(root / "p", output), 6)
        prepare.assert_called_once_with(root / "p", output)
        self.assertTrue((output / "homes").is_dir())
        self.assertEqual(run.call_args.kwargs, {"check": False})
        return run.call_args.args[0], output

    def test_the_namespaces_are_opened_with_sudo_only_when_not_root(self):
        for uid, elevate in ((0, []), (1000, ["sudo"])):
            command, output = self.elevated(uid)
            self.assertEqual(
                command,
                [
                    *elevate, "unshare", "--net", "--mount", "--pid", "--fork", "--mount-proc",
                    "--kill-child", proof.sys.executable, "-B", proof.__file__, "isolated",
                    str(output), output.owner(),
                ],
            )  # fmt: skip

    def test_each_step_of_the_command_line(self):
        for argv, name, arguments in (
            (["run", "p", "o"], "run", (Path("p"), Path("o"))),
            (["isolated", "w", "u"], "isolated", (Path("w"), "u")),
            (["one", "a", "h"], "one", (Path("a"), Path("h"))),
        ):
            with (
                mock.patch("sys.argv", ["x", *argv]),
                mock.patch.object(proof, name, return_value=3) as step,
            ):
                self.assertEqual(proof.main(), 3)
            step.assert_called_once_with(*arguments)
        for argv in (["x"], ["x", "run", "p"], ["x", "one", "a"], ["x", "isolated", "w"]):
            with (
                mock.patch("sys.argv", argv),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit),
            ):
                proof.main()


if __name__ == "__main__":
    unittest.main()
