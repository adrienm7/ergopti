# tools/test/linux_nix_git_inventory_test.py
"""Where the Nix run writes the list of the sources, and what it says of the file.

The Nix package is built from this list. The launcher writes it into a file only
its owner can read, says which file before a single name is written, and becomes
Git: a list written elsewhere, or a file another account made, is refused.
"""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TOOL = Path(__file__).with_name("run-linux-nix-git-inventory.py")
_spec = importlib.util.spec_from_file_location("nix_git_inventory", TOOL)
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

REFUSED = "Git inventory creation identity refused"


class Inventory(unittest.TestCase):
    """A repository of two files and a private folder for its list."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name).resolve()
        self.root = self.work / "repository"
        self.root.mkdir()
        for name in ("a b.txt", "z.txt"):
            (self.root / name).write_text("x")
        for words in (("init", "-q"), ("add", "-A")):
            subprocess.run(["git", "-C", str(self.root), *words], check=True)
        self.private = self.work / "private"
        self.private.mkdir(mode=0o700)
        self.target = self.private / "index.nul"

    def run_tool(self, *arguments):
        """Run the launcher as its owner does."""
        return subprocess.run(
            [sys.executable, str(TOOL), *map(str, arguments)], capture_output=True, check=False
        )

    def refuses(self, sentence, *arguments):
        """The launcher ends with this sentence and says nothing of a file."""
        answer = self.run_tool(*arguments)
        self.assertEqual((answer.returncode, answer.stdout), (1, b""))
        self.assertEqual(answer.stderr.decode().splitlines()[-1], sentence)

    def test_the_list_goes_to_the_file_and_its_identity_to_the_owner(self):
        answer = self.run_tool(self.root, self.target)
        self.assertEqual((answer.returncode, answer.stderr), (0, b""))
        self.assertEqual(self.target.read_bytes(), b"a b.txt\0z.txt\0")
        fact = self.target.stat()
        self.assertEqual(fact.st_mode & 0o7777, 0o600)
        receipt = {
            "schema": 1,
            "dev": str(fact.st_dev),
            "ino": str(fact.st_ino),
            "uid": str(os.geteuid()),
            "mode": 0o600,
            "nlink": 1,
        }
        self.assertEqual(
            answer.stdout, (json.dumps(receipt, separators=(",", ":")) + "\n").encode()
        )

    def test_git_ends_the_launcher_with_its_own_status(self):
        answer = self.run_tool(self.private, self.target)
        self.assertEqual(answer.returncode, 128)
        self.assertIn(b"not a git repository", answer.stderr)

    def test_two_absolute_places_are_asked_for(self):
        sentence = "ValueError: Absolute Git inventory arguments required"
        for arguments in (
            (self.root,),
            (self.root, self.target, self.target),
            ("repository", self.target),
            (self.root, "index.nul"),
        ):
            with self.subTest(count=len(arguments)):
                self.refuses(sentence, *arguments)

    def test_the_folder_of_the_list_is_ours_alone_and_no_link(self):
        for mode in (0o750, 0o705, 0o500 | 0o020):
            self.private.chmod(mode)
            self.refuses(
                "ValueError: Private Git inventory directory required", self.root, self.target
            )
        self.private.chmod(0o700)
        link = self.work / "link"
        link.symlink_to(self.private)
        plain = self.work / "plain"
        plain.write_text("x")
        for folder in (link, plain):
            answer = self.run_tool(self.root, folder / "index.nul")
            self.assertEqual((answer.returncode, answer.stdout), (1, b""))
            self.assertIn(b"NotADirectoryError", answer.stderr)
        self.assertEqual(list(self.private.iterdir()), [])

    def test_a_list_never_replaces_a_file_nor_follows_a_link(self):
        victim = self.work / "victim"
        for make in (
            lambda: self.target.write_text("mine"),
            lambda: self.target.symlink_to(victim),
        ):
            make()
            answer = self.run_tool(self.root, self.target)
            self.assertEqual((answer.returncode, answer.stdout), (1, b""))
            self.assertIn(b"FileExistsError", answer.stderr)
            self.target.unlink()
        self.assertFalse(victim.exists())

    # ------------------------------------------------------------ what changes meanwhile

    def inside(self, **ports):
        """Run main() here, some calls of the system replaced; Git is never started."""
        with tempfile.TemporaryFile() as standard:
            output = SimpleNamespace(fileno=standard.fileno)
            opened = []
            real_open = os.open

            def remember(*arguments, **options):
                opened.append(real_open(*arguments, **options))
                return opened[-1]

            replaced = {"execv": lambda *words: words, "open": remember, **ports}
            fake = SimpleNamespace(**{**vars(os), **replaced})
            with (
                mock.patch.object(tool, "os", fake),
                mock.patch.object(tool.sys, "argv", ["tool", str(self.root), str(self.target)]),
                mock.patch.object(tool.sys, "stdout", output),
            ):
                try:
                    tool.main()
                    refusal = None
                except (OSError, ValueError) as error:
                    refusal = str(error)
            for descriptor in opened:
                with self.assertRaises(OSError):
                    os.fstat(descriptor)
            return refusal

    def altered(self, call, **changes):
        """A reading of the system whose answer is changed for one call out of its calls."""
        real = os.fstat
        seen = []

        def fstat(descriptor):
            fact = real(descriptor)
            seen.append(fact)
            if len(seen) != call:
                return fact
            names = ("st_mode", "st_uid", "st_nlink", "st_size", "st_dev", "st_ino")
            return SimpleNamespace(**{**{name: getattr(fact, name) for name in names}, **changes})

        return fstat

    def test_every_file_it_opened_is_closed_before_git_starts(self):
        self.assertIsNone(self.inside())
        self.target.unlink()
        self.assertIsNone(self.inside(fstat=self.altered(0)))

    def test_a_folder_or_a_file_of_another_account_is_refused(self):
        stranger = os.geteuid() + 1
        self.assertEqual(
            self.inside(fstat=self.altered(1, st_uid=stranger)),
            "Private Git inventory directory required",
        )
        self.assertFalse(self.target.exists())
        kinds = {
            "a pipe": {"st_mode": 0o010600},
            "another account": {"st_uid": stranger},
            "two names": {"st_nlink": 2},
            "a wider mode": {"st_mode": 0o100640},
            "not empty": {"st_size": 1},
        }
        for name, change in kinds.items():
            with self.subTest(kind=name):
                self.assertEqual(self.inside(fstat=self.altered(2, **change)), REFUSED)
            self.target.unlink()

    def test_a_folder_replaced_meanwhile_is_refused(self):
        real = os.stat
        for name in ("st_dev", "st_ino", "st_mode", "st_uid"):

            def stat(path, _name=name, **options):
                self.assertEqual(options, {"follow_symlinks": False})
                fact = real(path, **options)
                values = {
                    key: getattr(fact, key) for key in ("st_dev", "st_ino", "st_mode", "st_uid")
                }
                return SimpleNamespace(**{**values, _name: values[_name] + 1})

            with self.subTest(name=name):
                self.assertEqual(self.inside(stat=stat), REFUSED)
            self.target.unlink()

    def test_an_identity_said_by_half_is_refused(self):
        self.assertEqual(
            self.inside(write=lambda _descriptor, data: len(data) - 1),
            "Git inventory creation receipt incomplete",
        )


if __name__ == "__main__":
    unittest.main()
