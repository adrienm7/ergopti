"""A source folder that is away when it is checked is never sealed."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_mutation_support import SUBJECT, soon  # noqa: E402


class VanishingFolder(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.base = Path(owner.name).resolve()
        self.root = self.base / "checkout"
        (self.root / "folder").mkdir(parents=True)
        (self.root / "folder" / "leaf").write_bytes(b"leaf\n")
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "fixture")
        self.pin = self.git("rev-parse", "HEAD")

    def git(self, *arguments):
        environment = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        environment.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        identity = ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid"]
        return subprocess.run(
            ["git", "-C", str(self.root), *identity, *arguments],
            env=environment,
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()

    def test_a_folder_back_only_at_the_read_is_not_admitted(self):
        folder, away = self.root / "folder", self.base / "away"
        ask, read = SUBJECT._git, SUBJECT._read_original

        def asked(root, arguments, deadline):
            answer = ask(root, arguments, deadline)
            if arguments[0] == "ls-tree":
                folder.rename(away)
            return answer

        def reading(path, deadline):
            away.rename(folder)
            return read(path, deadline)

        with (
            mock.patch.object(SUBJECT, "_git", asked),
            mock.patch.object(SUBJECT, "_read_original", reading),
        ):
            with self.assertRaises((OSError, SUBJECT.PatchRefusal)):
                SUBJECT._inventory(self.root, Path(), self.pin, soon())


if __name__ == "__main__":
    unittest.main()
