# tools/lib/git_bash_mutation_test.py

"""
==============================================================================
MODULE: Git Bash Resolver Mutation Tests
DESCRIPTION:
Behavioural controls of the Bash resolver with git, PATH and the host OS
stubbed, so every branch (Windows included) is decided on any host.
==============================================================================
"""

from __future__ import annotations

from pathlib import Path
import sys
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import git_bash as owner  # noqa: E402


class WindowsOs:
    """Only the attribute the resolver reads; patching os.name itself breaks pathlib."""

    name = "nt"


class PosixOs:
    name = "posix"


class GitForWindowsRoot(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="git-bash-mutation-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.calls = []

    def git(self, stdout, returncode=0, stderr=""):
        def run(argv, **kwargs):
            self.calls.append((argv, kwargs))
            return SimpleNamespace(returncode=returncode, stdout=stdout, stderr=stderr)

        return patch.object(owner.subprocess, "run", run)

    def userland(self, *parts):
        directory = self.root.joinpath(*parts, "usr", "bin")
        directory.mkdir(parents=True)
        (directory / "sh.exe").write_bytes(b"")

    def test_the_nearest_ancestor_with_an_msys_shell_is_the_root(self):
        exec_path = self.root / "Git" / "mingw64" / "libexec" / "git-core"
        exec_path.mkdir(parents=True)
        self.userland("Git")
        self.userland()
        with self.git(str(exec_path) + "\n"):
            self.assertEqual(owner.git_for_windows_root(), self.root / "Git")
        argv, kwargs = self.calls[0]
        self.assertEqual(argv, ["git", "--exec-path"])
        self.assertEqual(kwargs, {"capture_output": True, "text": True, "check": False})

    def test_the_exec_path_itself_may_carry_the_shell(self):
        self.userland("Git")
        with self.git(str(self.root / "Git")):
            self.assertEqual(owner.git_for_windows_root(), self.root / "Git")

    def test_a_failed_or_silent_git_is_loud_with_its_stderr(self):
        self.userland()
        for stdout, returncode in ((str(self.root), 1), ("  \n", 0), ("", 128)):
            with self.subTest(stdout=stdout, returncode=returncode):
                with self.git(stdout, returncode, "fatal: broken"):
                    with self.assertRaises(RuntimeError) as caught:
                        owner.git_for_windows_root()
                self.assertEqual(
                    str(caught.exception),
                    "git --exec-path failed, so Git for Windows' bash cannot be located: "
                    "fatal: broken",
                )

    def test_no_userland_above_the_exec_path_is_loud(self):
        exec_path = self.root / "mingw64"
        exec_path.mkdir()
        (self.root / "usr" / "bin" / "sh.exe").mkdir(parents=True)  # a directory is no shell
        with self.git(str(exec_path)):
            with self.assertRaises(RuntimeError) as caught:
                owner.git_for_windows_root()
        self.assertEqual(
            str(caught.exception), "no Git for Windows MSYS userland above " + str(exec_path)
        )


class BashExecutable(unittest.TestCase):
    def test_a_posix_host_takes_the_shebang_interpreter_before_path(self):
        with (
            patch.object(owner, "os", PosixOs),
            patch.object(owner.Path, "is_file", lambda path: str(path) == "/bin/bash"),
            patch.object(owner.shutil, "which", side_effect=AssertionError("PATH consulted")),
        ):
            self.assertEqual(owner.bash_executable(), "/bin/bash")

    def test_without_bin_bash_the_path_bash_is_used_or_the_failure_is_loud(self):
        asked = []

        def which(name):
            asked.append(name)
            return "/opt/bin/bash"

        with (
            patch.object(owner, "os", PosixOs),
            patch.object(owner.Path, "is_file", lambda path: False),
            patch.object(owner.shutil, "which", which),
        ):
            self.assertEqual(owner.bash_executable(), "/opt/bin/bash")
        self.assertEqual(asked, ["bash"])
        with (
            patch.object(owner, "os", PosixOs),
            patch.object(owner.Path, "is_file", lambda path: False),
            patch.object(owner.shutil, "which", return_value=None),
        ):
            with self.assertRaisesRegex(RuntimeError, "^bash is not on PATH$"):
                owner.bash_executable()

    def test_windows_takes_git_bash_and_refuses_an_installation_without_it(self):
        with tempfile.TemporaryDirectory(prefix="git-bash-mutation-") as folder:
            root = Path(folder)
            with (
                patch.object(owner, "os", WindowsOs),
                patch.object(owner, "git_for_windows_root", return_value=root),
                patch.object(owner.shutil, "which", side_effect=AssertionError("PATH consulted")),
            ):
                with self.assertRaises(RuntimeError) as caught:
                    owner.bash_executable()
                expected = root / "bin" / "bash.exe"
                self.assertEqual(str(caught.exception), "Git for Windows has no " + str(expected))
                expected.parent.mkdir()
                expected.write_bytes(b"")
                self.assertEqual(owner.bash_executable(), str(expected))


if __name__ == "__main__":
    unittest.main()
