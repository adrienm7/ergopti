# tools/diagnostics/macos/number-row/tests/number_row_causal_fake_git_support.py
"""In-memory Git for the NumberRow causal tests.

Not a test module. The working tree stays real files in a temporary folder; the
commits live in memory, so no Git process is started. Only the commands the
tools and their tests send are answered: any other one is an error.
"""

import hashlib
import os
import subprocess
from pathlib import Path
from unittest import mock

from number_row_causal_mutation_support import World

TREE_MODE, FILE_MODE, EXECUTABLE_MODE, LINK_MODE = "040000", "100644", "100755", "120000"


class Repository:
    """The commits of one working tree."""

    def __init__(self, root):
        self.root = root
        self.commits = {}
        self.head = None
        self.unstaged = set()

    def snapshot(self):
        tree = {}
        for folder, folders, files in os.walk(self.root):
            linked = [name for name in folders if Path(folder, name).is_symlink()]
            for name in files + linked:
                item = Path(folder, name)
                if item.is_symlink():
                    mode, data = LINK_MODE, os.readlink(item).encode()
                else:
                    executable = item.stat().st_mode & 0o100
                    mode = EXECUTABLE_MODE if executable else FILE_MODE
                    data = item.read_bytes()
                path = item.relative_to(self.root).as_posix()
                if path not in self.unstaged:
                    tree[path] = (mode, World.blob(data), data)
        return tree

    def record(self, parent, tree):
        entries = sorted((path, mode, blob) for path, (mode, blob, _) in tree.items())
        identity = hashlib.sha1(repr((len(self.commits), parent, entries)).encode()).hexdigest()
        self.commits[identity] = (parent, tree)
        return identity

    def commit(self):
        self.head = self.record(self.head, self.snapshot())
        return self.head

    def ancestors(self, commit):
        while commit is not None:
            yield commit
            commit = self.commits[commit][0]

    def object(self, spec):
        commit, _, path = spec.partition(":")
        return self.commits[commit][1][path]

    def listing(self, commit, path):
        tree = self.commits[commit][1]
        if path in tree:
            mode, blob, _ = tree[path]
            return f"{mode} blob {blob}\t{path}\0".encode()
        if any(name.startswith(path + "/") for name in tree):
            return f"{TREE_MODE} tree {'0' * 40}\t{path}\0".encode()
        return b""


class FakeGit:
    """A mixin answering every Git command of a test from memory."""

    def setUp(self):
        self.repositories = {}
        real_output, real_run = subprocess.check_output, subprocess.run

        def output(command, cwd=None, text=None, **options):
            if command[0] != "git":
                return real_output(command, cwd=cwd, text=text, **options)
            answer = self.answer(self.repositories[Path(cwd).resolve()], command[1:])
            return answer.decode() if text else answer

        def run(command, cwd=None, **options):
            if command[0] != "git":
                return real_run(command, cwd=cwd, **options)
            if command[1:3] != ["merge-base", "--is-ancestor"]:
                raise AssertionError(f"unexpected Git command: {command}")
            repository = self.repositories[Path(cwd).resolve()]
            found = command[3] in repository.ancestors(command[4])
            return subprocess.CompletedProcess(command, 0 if found else 1, b"", b"")

        def git(world, *arguments):
            return self.operate(world.repo, list(arguments))

        def commit(world):
            repository = self.repositories[world.repo]
            repository.unstaged.clear()
            return repository.commit()

        for patch in (
            mock.patch.object(subprocess, "check_output", output),
            mock.patch.object(subprocess, "run", run),
            mock.patch.object(World, "git", git),
            mock.patch.object(World, "commit", commit),
        ):
            patch.start()
            self.addCleanup(patch.stop)
        super().setUp()

    @staticmethod
    def answer(repository, arguments):
        match arguments:
            case ["rev-parse", "HEAD"]:
                return f"{repository.head}\n".encode()
            case ["rev-parse", spec]:
                return f"{repository.object(spec)[1]}\n".encode()
            case ["show", spec]:
                return repository.object(spec)[2]
            case ["ls-tree", "-z", commit, "--", path]:
                return repository.listing(commit, path)
        raise AssertionError(f"unexpected Git command: {arguments}")

    def operate(self, root, arguments):
        """The commands a test sends to prepare its repository."""
        repository = self.repositories.setdefault(root, Repository(root))
        match arguments:
            case ["init", "-q"]:
                return ""
            case ["rm", "-q", "--cached", path]:
                repository.unstaged.add(path)
                return ""
            case ["commit", "-qm", _]:
                repository.commit()
                return ""
            case ["commit-tree", spec, "-m", _]:
                tree = repository.commits[spec.removesuffix("^{tree}")][1]
                return repository.record(None, tree) + "\n"
            case ["reset", "-q", "--hard", commit]:
                for path in repository.commits[repository.head][1]:
                    (root / path).unlink(missing_ok=True)
                for path, (_, _, data) in repository.commits[commit][1].items():
                    (root / path).parent.mkdir(parents=True, exist_ok=True)
                    (root / path).write_bytes(data)
                repository.head = commit
                return ""
        return self.answer(repository, arguments).decode()


def faked(case):
    """The same test case, with Git answered from memory."""
    return type("Fake" + case.__name__, (FakeGit, case), {"__module__": case.__module__})
