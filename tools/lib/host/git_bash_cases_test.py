# tools/lib/host/git_bash_cases_test.py

"""
==============================================================================
MODULE: Spawned Bash Resolution Cases
DESCRIPTION:
Which bash a Python tool is given on each system, and the refusal when there is
none. A stand-in git on PATH answers for Git for Windows.
==============================================================================
"""

from __future__ import annotations

import os
from pathlib import Path
import shlex
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import git_bash as owner  # noqa: E402

# Written in two parts: this is the resolver's own test, not a second resolver.
WINDOWS_BASH = "bin/bash" + ".exe"


def touch(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"")
    return path


class Scratch(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="git-bash-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()


@unittest.skipIf(sys.platform == "win32", "the stand-in git is a shell script")
class GitForWindows(Scratch):
    def answer(self, output, status=0, error=""):
        """Put a git on PATH that answers `--exec-path` only."""
        script = touch(self.root / "stand-in" / "git")
        script.write_text(
            '#!/bin/sh\n[ "$1" = --exec-path ] || exit 9\nprintf %s {}\nprintf %s {} >&2\n'
            "exit {}\n".format(shlex.quote(output), shlex.quote(error), status),
            encoding="utf-8",
        )
        script.chmod(0o755)
        patcher = patch.dict(os.environ, {"PATH": str(script.parent)})
        patcher.start()
        self.addCleanup(patcher.stop)

    def windows(self):
        return patch.object(owner, "os", SimpleNamespace(name="nt"))

    def install(self, *names):
        for name in names:
            touch(self.root / "Git" / name)
        exec_path = self.root / "Git" / "mingw64" / "libexec" / "git-core"
        exec_path.mkdir(parents=True, exist_ok=True)
        return exec_path

    def test_the_bash_of_the_installation_above_the_exec_path_is_used(self):
        exec_path = self.install("usr/bin/sh.exe", WINDOWS_BASH)
        self.answer(f"{exec_path}\n")
        self.assertEqual(owner.git_for_windows_root(), self.root / "Git")
        with self.windows():
            self.assertEqual(owner.bash_executable(), str(self.root / "Git" / WINDOWS_BASH))

    def test_the_exec_path_itself_may_be_the_installation(self):
        touch(self.root / "usr" / "bin" / "sh.exe")
        self.answer(f"{self.root}\n")
        self.assertEqual(owner.git_for_windows_root(), self.root)

    def test_an_installation_without_bash_is_refused(self):
        self.answer(str(self.install("usr/bin/sh.exe")))
        with self.windows(), self.assertRaises(RuntimeError) as caught:
            owner.bash_executable()
        self.assertEqual(
            str(caught.exception),
            "Git for Windows has no " + str(self.root / "Git" / WINDOWS_BASH),
        )

    def test_a_git_without_its_shell_above_it_is_refused(self):
        exec_path = self.install("usr/bin/sh.exe/not-a-file")
        self.answer(str(exec_path))
        with self.assertRaises(RuntimeError) as caught:
            owner.git_for_windows_root()
        self.assertEqual(
            str(caught.exception), f"no Git for Windows MSYS userland above {exec_path}"
        )

    def test_a_failing_or_silent_git_is_refused_with_what_it_said(self):
        usable = str(self.install("usr/bin/sh.exe"))
        for output, status, error in ((usable, 1, "broken git"), (" \n", 0, "no answer")):
            with self.subTest(status=status):
                self.answer(output, status, error)
                with self.assertRaises(RuntimeError) as caught:
                    owner.git_for_windows_root()
                self.assertEqual(
                    str(caught.exception),
                    "git --exec-path failed, so Git for Windows' bash cannot be located: " + error,
                )


class Elsewhere(Scratch):
    def resolve(self, system_bash, on_path):
        asked = []

        def which(name):
            asked.append(name)
            return on_path

        with (
            patch.object(owner, "os", SimpleNamespace(name="posix")),
            patch.object(owner, "SYSTEM_BASH", str(system_bash)),
            patch.object(owner.shutil, "which", which),
        ):
            return owner.bash_executable(), asked

    def test_the_interpreter_of_the_shebangs_wins_over_path(self):
        system = touch(self.root / "bash")
        self.assertEqual(self.resolve(system, "/opt/other/bash"), (str(system), []))

    def test_without_it_the_bash_on_path_is_used(self):
        found = self.resolve(self.root / "absent", "/opt/other/bash")
        self.assertEqual(found, ("/opt/other/bash", ["bash"]))

    def test_without_any_bash_it_says_so(self):
        with self.assertRaises(RuntimeError) as caught:
            self.resolve(self.root / "absent", None)
        self.assertEqual(str(caught.exception), "bash is not on PATH")

    def test_the_system_interpreter_is_bin_bash(self):
        self.assertEqual(owner.SYSTEM_BASH, "/bin/bash")


if __name__ == "__main__":
    unittest.main()
