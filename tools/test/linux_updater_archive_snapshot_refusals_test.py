# tools/test/linux_updater_archive_snapshot_refusals_test.py
"""What the snapshot of the update archive copies, and everything it refuses.

The native update tests run on this copy: a file left out, a mode lost or a
source that moved while it was read would prove another program than the one
published. Each case captures a real Git repository into a real clone.
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TOOL = Path(__file__).with_name("prepare-linux-updater-archive-snapshot.py")
_spec = importlib.util.spec_from_file_location("updater_archive_snapshot", TOOL)
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

ENVIRONMENT = {
    **{key: value for key, value in os.environ.items() if not key.startswith("GIT_")},
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_NOSYSTEM": "1",
}


def git(root, *arguments):
    """Run Git in a fixture, without the settings of this account."""
    return subprocess.run(
        ["git", "-C", str(root), *arguments], env=ENVIRONMENT, check=True, capture_output=True
    ).stdout


def sha(data):
    """The digest the receipts write."""
    return hashlib.sha256(data).hexdigest()


class Snapshot(unittest.TestCase):
    """A repository of three files, its clone and a place for the snapshot."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name).resolve()
        self.repository = self.work / "original"
        self.repository.mkdir()
        git(self.repository, "init", "-q")
        self.write("a.txt", b"one\n")
        self.write("deep/tool.sh", b"#!/bin/sh\n", 0o755)
        self.write("deep/kept.txt", b"kept\n")
        self.head = self.commit()
        self.private = self.work / "private"
        self.private.mkdir(mode=0o700)
        self.clone = self.private / "clone"
        self.reclone()
        self.output = self.private / "snapshot"

    def write(self, name, data, mode=0o644):
        """Lay one source file down."""
        path = self.repository / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(mode)
        return path

    def commit(self):
        """Commit everything and return the commit."""
        git(self.repository, "add", "-A")
        name = ("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid")
        git(self.repository, *name, "commit", "-qm", "fixture")
        return git(self.repository, "rev-parse", "HEAD").decode().strip()

    def reclone(self):
        """Clone the repository as it is."""
        subprocess.run(["rm", "-rf", str(self.clone)], check=True)
        git(self.work, "clone", "-q", str(self.repository), str(self.clone))

    def capture(self, **changes):
        """Capture, with some arguments changed."""
        given = {
            "repository": self.repository,
            "clone": self.clone,
            "output": self.output,
            "expected": self.head,
            **changes,
        }
        tool.capture(**given)

    def refuses(self, sentence, **changes):
        """The capture stops with one exact sentence."""
        with self.assertRaises(RuntimeError) as refusal:
            self.capture(**changes)
        self.assertEqual(str(refusal.exception), sentence)

    def on_git(self, act, *words, after=False):
        """Do something once, just before (or after) the Git call that holds these words."""
        real, state = subprocess.run, {"done": False}

        def run(command, **options):
            hit = not state["done"] and all(word in command for word in words)
            state["done"] = state["done"] or hit
            if hit and not after:
                act()
            result = real(command, **options)
            if hit and after:
                act()
            return result

        return mock.patch.object(tool.subprocess, "run", run)

    # ------------------------------------------------------------ what it copies

    def test_the_working_bytes_reach_the_clone_with_their_modes(self):
        self.write("a.txt", b"changed\n")
        self.write("new/place/b.txt", b"added\n", 0o600)
        git(self.repository, "add", "new/place/b.txt")
        self.write("not-listed.txt", b"never copied\n")
        before = git(self.repository, "status", "--porcelain=v1", "-z")
        index = git(self.repository, "ls-files", "--stage", "-z")
        self.capture()
        expected = [
            ("a.txt", 0o644, b"changed\n"),
            ("deep/kept.txt", 0o644, b"kept\n"),
            ("deep/tool.sh", 0o755, b"#!/bin/sh\n"),
            ("new/place/b.txt", 0o600, b"added\n"),
        ]
        for name, mode, data in expected:
            for root in (self.clone, self.output / "files"):
                self.assertEqual((root / name).read_bytes(), data)
                self.assertEqual((root / name).stat().st_mode & 0o7777, mode, name)
        self.assertFalse((self.clone / "not-listed.txt").exists())
        rows = [{"path": name, "mode": mode, "sha256": sha(data)} for name, mode, data in expected]
        raw = (self.output / "SOURCE-FILES.json").read_bytes()
        self.assertEqual(
            raw, (json.dumps(rows, sort_keys=True, separators=(",", ":")) + "\n").encode()
        )
        admission = (self.output / "ADMISSION.json").read_text(encoding="utf-8")
        self.assertEqual(
            admission,
            json.dumps(
                {
                    "schema": 1,
                    "source_head": self.head,
                    "phase": "working-tree-snapshot",
                    "inventory_sha256": sha(raw),
                    "index_sha256": sha(index),
                    "status_sha256": sha(before),
                    "files": 4,
                    "original_mutated": False,
                },
                sort_keys=True,
            )
            + "\n",
        )
        self.assertEqual(
            sorted(git(self.clone, "ls-files", "-z").split(b"\0")),
            [b"", b"a.txt", b"deep/kept.txt", b"deep/tool.sh", b"new/place/b.txt"],
        )
        self.assertEqual(git(self.repository, "status", "--porcelain=v1", "-z"), before)
        for path, mode in ((self.output, 0o700), (self.output / "files", 0o700)):
            self.assertEqual(path.stat().st_mode & 0o777, mode)
        self.assertEqual((self.output / "PATHS.nul").stat().st_mode & 0o777, 0o600)

    def test_a_name_with_a_star_is_one_file_and_an_ignored_one_is_kept(self):
        self.write(".gitignore", b"*.log\n")
        self.write("[a]*.txt", b"star\n")
        self.write("run.log", b"forced\n")
        git(self.repository, "add", "--", ".gitignore")
        git(self.repository, "--literal-pathspecs", "add", "-f", "--", "[a]*.txt", "run.log")
        self.capture()
        listed = git(self.clone, "ls-files", "-z").split(b"\0")
        self.assertIn(b"[a]*.txt", listed)
        self.assertIn(b"run.log", listed)

    def test_the_git_settings_of_the_account_are_left_out(self):
        seen = []
        real = subprocess.run

        def run(command, **options):
            seen.append(options["env"])
            return real(command, **options)

        with (
            mock.patch.dict(os.environ, {"GIT_DIR": "/nowhere", "KEPT": "yes"}),
            mock.patch.object(tool.subprocess, "run", run),
        ):
            self.capture()
        for environment in seen:
            self.assertNotIn("GIT_DIR", environment)
            self.assertEqual(environment["KEPT"], "yes")
            self.assertEqual(environment["GIT_CONFIG_GLOBAL"], "/dev/null")
            self.assertEqual(environment["GIT_CONFIG_NOSYSTEM"], "1")
            self.assertEqual(environment["GIT_OPTIONAL_LOCKS"], "0")
        self.assertEqual(
            [one for one in seen if "GIT_LITERAL_PATHSPECS" in one][0]["GIT_LITERAL_PATHSPECS"], "1"
        )

    # ------------------------------------------------------------ where it works

    def test_a_relative_place_is_refused(self):
        relative = Path("somewhere")
        for name, value in (
            ("repository", relative),
            ("clone", relative),
            ("output", relative / "snapshot"),
        ):
            with self.subTest(name=name):
                self.refuses("Absolute snapshot roots required", **{name: value})

    def test_a_place_reached_through_a_link_is_refused(self):
        link = self.work / "link"
        link.symlink_to(self.private)
        plain = self.work / "plain"
        plain.write_text("file")
        self.refuses("Literal source kind refused", repository=plain)
        self.refuses("Literal source kind refused", output=link / "snapshot")
        self.refuses("Literal source ancestry refused", clone=link / "clone")

    def test_the_clone_stands_in_a_folder_of_ours_alone(self):
        for mode in (0o755, 0o750, 0o600 | 0o110):
            with self.subTest(mode=oct(mode)):
                self.private.chmod(mode)
                self.refuses("Private clone namespace refused")
        self.private.chmod(0o700)
        with mock.patch.object(tool.os, "geteuid", lambda: os.getuid() + 1):
            self.refuses("Private clone namespace refused")

    def test_the_clone_and_the_original_never_hold_each_other(self):
        self.work.chmod(0o700)
        inside = self.repository / "inside"
        inside.mkdir(mode=0o700)
        self.repository.chmod(0o700)
        for repository, clone in (
            (self.repository, self.repository),
            (self.repository, inside),
            (inside, self.repository),
        ):
            with self.subTest(clone=clone.name):
                self.refuses(
                    "Distinct original and owned clone required", repository=repository, clone=clone
                )

    def test_a_snapshot_never_replaces_anything(self):
        self.output.symlink_to(self.work / "missing")
        self.refuses("Fresh snapshot namespace required")

    def test_both_repositories_stand_at_the_expected_commit(self):
        self.refuses("Original genuine Git HEAD refused", expected="0" * 40)
        self.write("a.txt", b"two\n")
        self.head = self.commit()
        self.refuses("Original genuine Git HEAD refused")
        self.assertFalse(self.output.exists())

    def test_a_git_that_fails_or_warns_is_refused(self):
        for answer in (
            SimpleNamespace(returncode=1, stdout=b"", stderr=b""),
            SimpleNamespace(returncode=0, stdout=(self.head + "\n").encode(), stderr=b"warning"),
        ):
            with (
                self.subTest(answer=answer),
                mock.patch.object(tool.subprocess, "run", lambda *_a, _r=answer, **_k: _r),
            ):
                self.refuses("Snapshot Git admission refused")

    def test_a_time_that_is_over_starts_no_git(self):
        instants = iter([0.0])
        with (
            mock.patch.object(tool.time, "monotonic", lambda: next(instants, 150.0)),
            mock.patch.object(tool.subprocess, "run") as run,
        ):
            self.refuses("Snapshot original deadline refused")
        run.assert_not_called()

    # ------------------------------------------------------------ what it admits

    def test_a_link_a_conflict_or_a_module_in_the_index_is_refused(self):
        blob = git(self.repository, "hash-object", "a.txt").decode().strip()
        for entry in (
            f"120000 {blob} 0\tlink",
            f"160000 {self.head} 0\tmodule",
            f"100644 {blob} 1\tx",
        ):
            with self.subTest(entry=entry[:6]):
                git(self.repository, "read-tree", "HEAD")
                subprocess.run(
                    ["git", "-C", str(self.repository), "update-index", "--index-info"],
                    input=(entry + "\n").encode(),
                    env=ENVIRONMENT,
                    check=True,
                )
                self.refuses("Ordinary exact index entry required")

    def listed(self, *entries):
        """Make the original list these raw entries, the clone nothing."""
        real = subprocess.run

        def run(command, **options):
            if "ls-files" in command:
                ours = str(self.repository) in command
                data = b"\0".join(entries) + b"\0" if ours and "--stage" in command else b""
                return SimpleNamespace(returncode=0, stdout=data, stderr=b"")
            return real(command, **options)

        return mock.patch.object(tool.subprocess, "run", run)

    def test_a_name_that_leaves_the_repository_is_refused(self):
        head = b"100644 " + b"a" * 40 + b" 0\t"
        for name in (
            b"/etc/passwd",
            b"a/" + b"../" * 2 + b"b",
            b"",
            b".git/config",
            b"deep/.git/x",
        ):
            with self.subTest(name=name), self.listed(head + name):
                self.refuses("Literal repository-relative index name refused")

    def test_an_index_entry_is_read_to_its_last_character(self):
        good = b"100644 " + b"a" * 40 + b" 0\ta.txt"
        for blob in (b"a" * 39, b"a" * 41, b"a" * 63, b"g" * 40, b"A" * 40, b"a" * 65):
            with self.subTest(blob=blob), self.listed(b"100644 " + blob + b" 0\ta.txt"):
                self.refuses("Ordinary exact index entry required")
        # A tab in a name belongs to the name; SHA-256 repositories have longer blobs.
        with (
            self.listed(b"100755 " + b"b" * 64 + b" 0\tx\ty"),
            self.assertRaises(FileNotFoundError),
        ):
            self.capture()
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        with self.listed(good, good):
            self.refuses("Finite unique index inventory required")
        with self.listed():
            self.refuses("Finite unique index inventory required")
        with self.listed(good), mock.patch.object(tool, "MOST_FILES", 0):
            self.refuses("Finite unique index inventory required")

    def test_the_bounds_admit_what_reaches_them_exactly(self):
        size = len(b"one\n" + b"#!/bin/sh\n" + b"kept\n")
        with mock.patch.object(tool, "MOST_BYTES", size - 1):
            self.refuses("Snapshot source inventory bound refused")
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        with mock.patch.object(tool, "MOST_BYTES", size), mock.patch.object(tool, "MOST_FILES", 3):
            self.capture()
        self.assertEqual((tool.MOST_FILES, tool.MOST_BYTES), (200_000, 4_294_967_296))

    def test_one_file_holds_thirty_two_mebibytes_at_most(self):
        limit = 32 * 1024 * 1024
        big = self.write("a.txt", b"")
        os.truncate(big, limit + 1)
        self.refuses("Snapshot individual source bound refused")
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        os.truncate(big, limit)
        self.capture()
        self.assertEqual((self.clone / "a.txt").stat().st_size, limit)

    def test_a_file_with_a_special_mode_is_refused(self):
        for bit in (0o4000, 0o2000, 0o1000):
            with self.subTest(bit=oct(bit)):
                subprocess.run(["rm", "-rf", str(self.output)], check=True)
                (self.repository / "a.txt").chmod(0o644 | bit)
                self.refuses("Snapshot individual source bound refused")

    def test_a_file_missing_or_turned_into_a_link_is_refused(self):
        path = self.repository / "a.txt"
        path.unlink()
        with self.assertRaises(FileNotFoundError):
            self.capture()
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        path.symlink_to(self.repository / "deep/kept.txt")
        self.refuses("Literal source kind refused")

    def test_a_file_removed_from_the_index_is_refused(self):
        git(self.repository, "rm", "-q", "--cached", "a.txt")
        self.refuses("Staged deletion requires separate exact private prune ownership")
        self.assertFalse(self.output.exists())

    # ------------------------------------------------------------ what moves meanwhile

    def test_a_source_that_changes_while_it_is_copied_is_refused(self):
        path = self.repository / "a.txt"
        for change in (lambda: path.write_bytes(b"two\n"), lambda: path.chmod(0o600)):
            real = Path.chmod
            state = {"done": False}

            def chmod(target, mode, _real=real, _state=state, _change=change, **options):
                _real(target, mode, **options)
                if not _state["done"] and target == self.output / "files/deep/tool.sh":
                    _state["done"] = True
                    _change()

            with self.subTest(change=change), mock.patch.object(Path, "chmod", chmod):
                self.refuses("Working source changed during capture")
            subprocess.run(["rm", "-rf", str(self.output)], check=True)
            path.write_bytes(b"one\n")
            path.chmod(0o644)

    def test_a_copy_that_changes_before_the_end_is_refused(self):
        places = {
            "original": lambda: self.repository,
            "frozen": lambda: self.output / "files",
            "clone": lambda: self.clone,
        }
        for name, place in places.items():
            for change in ("bytes", "mode"):

                def act(_place=place, _change=change):
                    path = _place() / "a.txt"
                    if _change == "bytes":
                        path.write_bytes(b"two\n")
                    else:
                        path.chmod(0o600)

                with (
                    self.subTest(place=name, change=change),
                    self.on_git(act, str(self.clone), "add", after=True),
                ):
                    self.refuses("Snapshot final bytes/mode changed")
                subprocess.run(["rm", "-rf", str(self.output)], check=True)
                self.write("a.txt", b"one\n")
                self.reclone()

    def test_a_clone_whose_index_is_not_the_list_is_refused(self):
        def forget():
            git(self.clone, "rm", "-q", "--cached", "a.txt")

        with self.on_git(forget, str(self.clone), "add", after=True):
            self.refuses("Private copied Git index differs")

    def test_an_original_that_moved_at_the_end_is_refused(self):
        def staged():
            git(self.repository, "update-index", "--chmod=+x", "a.txt")

        def untracked():
            self.write("late.txt", b"late\n")

        def committed():
            name = ("-c", "user.name=F", "-c", "user.email=f@example.invalid")
            git(self.repository, *name, "commit", "-q", "--allow-empty", "-m", "late")

        def cloned():
            name = ("-c", "user.name=F", "-c", "user.email=f@example.invalid")
            git(self.clone, *name, "commit", "-q", "--allow-empty", "-m", "late")

        for act in (staged, untracked, committed, cloned):
            with (
                self.subTest(act=act.__name__),
                self.on_git(act, str(self.clone), "add", after=True),
            ):
                self.refuses("Original index/status/HEAD changed")
            subprocess.run(["rm", "-rf", str(self.output)], check=True)
            (self.repository / "late.txt").unlink(missing_ok=True)
            git(self.repository, "reset", "-q", "--hard", self.head)
            self.reclone()
        self.assertFalse((self.output / "ADMISSION.json").exists())

    def test_the_whole_capture_ends_within_its_time(self):
        clock = {"now": 1000.0}
        waits = []
        real = subprocess.run

        def run(command, **options):
            waits.append(options["timeout"])
            return real(command, **options)

        times = SimpleNamespace(monotonic=lambda: clock["now"])
        with (
            mock.patch.object(tool, "time", times),
            mock.patch.object(tool.subprocess, "run", run),
        ):
            self.capture()
        self.assertEqual(set(waits), {30})
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        self.reclone()
        for late, sentence in ((149.0, None), (150.0, "Snapshot original deadline refused")):
            steps = iter([1000.0])
            times = SimpleNamespace(monotonic=lambda _s=steps, _l=late: next(_s, 1000.0 + _l))
            waits.clear()
            with (
                self.subTest(late=late),
                mock.patch.object(tool, "time", times),
                mock.patch.object(tool.subprocess, "run", run),
            ):
                if sentence:
                    self.refuses(sentence, output=self.private / "late")
                else:
                    self.capture()
                    self.assertEqual(set(waits), {1.0})

    def test_a_folder_that_is_no_repository_is_refused_in_the_same_words(self):
        empty = self.private / "empty"
        empty.mkdir()
        self.refuses("Snapshot Git admission refused", clone=empty)

    def test_a_name_that_is_no_text_is_refused(self):
        name = os.fsdecode(b"\xff.txt")
        (self.clone / name).write_bytes(b"odd\n")
        git(self.clone, "add", "--", name)
        with self.assertRaises(UnicodeDecodeError):
            self.capture()
        self.reclone()
        self.write(name, b"odd\n")
        git(self.repository, "add", "--", name)
        with self.assertRaises(UnicodeDecodeError):
            self.capture()

    def test_every_folder_of_the_copy_is_ours_alone(self):
        git(self.repository, "rm", "-q", "a.txt")
        self.head = self.commit()
        self.reclone()
        self.capture()
        for folder in ("files", "files/deep"):
            self.assertEqual((self.output / folder).stat().st_mode & 0o777, 0o700, folder)
        self.assertEqual((self.output / "PATHS.nul").read_bytes(), b"deep/kept.txt\0deep/tool.sh\0")

    def after_mode(self, path, act):
        """Do something once, just after this file received its mode."""
        real, state = Path.chmod, {"done": False}

        def chmod(target, mode, **options):
            real(target, mode, **options)
            if not state["done"] and target == path:
                state["done"] = True
                act()

        return mock.patch.object(Path, "chmod", chmod)

    def linked(self, path):
        """Replace a file by a link to the same bytes elsewhere."""
        twin = self.work / "twin"
        twin.write_bytes(path.read_bytes())
        path.unlink()
        path.symlink_to(twin)

    def test_a_copy_altered_as_it_is_written_is_refused(self):
        frozen = self.output / "files/a.txt"
        with self.after_mode(frozen, lambda: frozen.write_bytes(b"other\n")):
            self.refuses("Copied snapshot bytes refused")
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        target = self.clone / "a.txt"
        with self.after_mode(target, lambda: target.write_bytes(b"other\n")):
            self.refuses("Private clone overlay bytes refused")

    def test_a_source_turned_into_a_link_never_reaches_the_clone(self):
        source = self.write("a.txt", b"two\n", 0o777)
        last = self.output / "files/deep/tool.sh"
        with self.after_mode(last, lambda: self.linked(source)):
            self.refuses("Literal source kind refused")
        self.assertEqual((self.clone / "a.txt").read_bytes(), b"one\n")

    def test_nothing_is_written_through_a_link_of_the_clone(self):
        self.write("a.txt", b"two\n")
        self.write("deep/kept.txt", b"changed\n")
        victim = self.work / "victim.txt"
        victim.write_bytes(b"mine\n")
        (self.clone / "a.txt").unlink()
        (self.clone / "a.txt").symlink_to(victim)
        self.refuses("Literal source kind refused")
        self.assertEqual(victim.read_bytes(), b"mine\n")
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        self.reclone()
        outside = self.work / "outside"
        outside.mkdir()
        subprocess.run(["rm", "-rf", str(self.clone / "deep")], check=True)
        (self.clone / "deep").symlink_to(outside)
        self.refuses("Literal source kind refused")
        self.assertEqual(list(outside.iterdir()), [])

    def test_a_link_planted_where_a_new_file_goes_is_not_written_through(self):
        self.write("new.txt", b"added\n")
        git(self.repository, "add", "new.txt")
        victim = self.work / "victim.txt"
        victim.write_bytes(b"mine\n")
        target = self.clone / "new.txt"
        real, looks = os.path.lexists, []

        def lexists(path):
            found = real(path)
            if Path(path) == target:
                looks.append(found)
                if len(looks) == 2:
                    target.symlink_to(victim)
            return found

        with mock.patch.object(tool.os.path, "lexists", lexists):
            with self.assertRaises(FileExistsError):
                self.capture()
        self.assertEqual((looks, victim.read_bytes()), ([False, False], b"mine\n"))

    def test_a_target_turned_into_a_link_stops_the_overlay(self):
        self.write("a.txt", b"two\n", 0o777)
        self.write("deep/kept.txt", b"changed\n")
        target = self.clone / "a.txt"
        with self.after_mode(target, lambda: self.linked(target)):
            self.refuses("Literal source kind refused")
        self.assertEqual((self.clone / "deep/kept.txt").read_bytes(), b"kept\n")

    def test_a_link_at_the_end_is_refused_whatever_it_leads_to(self):
        self.write("a.txt", b"two\n", 0o777)
        frozen = self.output / "files/a.txt"
        with self.on_git(lambda: self.linked(frozen), str(self.clone), "add", after=True):
            self.refuses("Literal source kind refused")

    def late_once(self, reached):
        """A clock that passes the deadline as soon as something is true."""
        times = SimpleNamespace(monotonic=lambda: 2000.0 if reached() else 1000.0)
        return mock.patch.object(tool, "time", times)

    def test_past_its_time_the_capture_does_no_further_step(self):
        late = "Snapshot original deadline refused"
        self.write("a.txt", b"two\n")
        frozen = self.output / "files"
        state = {"late": False}

        def pass_time():
            state["late"] = True

        with (
            self.late_once(lambda: state["late"]),
            self.on_git(pass_time, str(self.clone), "ls-files", after=True),
        ):
            self.refuses(late)
        self.assertFalse(self.output.exists(), "nothing is laid down after a late answer")
        with self.late_once((frozen / "a.txt").exists):
            self.refuses(late)
        self.assertFalse((frozen / "deep").exists(), "no further source is copied")
        subprocess.run(["rm", "-rf", str(self.output)], check=True)
        state["late"] = False
        with (
            self.late_once(lambda: state["late"]),
            self.after_mode(frozen / "deep/tool.sh", pass_time),
        ):
            self.refuses(late)
        self.assertEqual((self.clone / "a.txt").read_bytes(), b"one\n", "the clone is left alone")

    def test_a_late_check_says_so_before_anything_else(self):
        state = {"late": False, "added": False}

        def added():
            state["added"] = True

        real_literal = tool.literal

        def literal(path, directory=False):
            # The first final reading: time passes and the source changes at once.
            if state["added"] and not state["late"] and path == self.repository / "a.txt":
                state["late"] = True
                self.write("deep/kept.txt", b"changed\n")
            real_literal(path, directory)

        with (
            self.late_once(lambda: state["late"]),
            self.on_git(added, str(self.clone), "add", after=True),
            mock.patch.object(tool, "literal", literal),
        ):
            self.refuses("Snapshot original deadline refused")

    def test_an_admission_written_late_is_refused(self):
        for name, admitted in (("SOURCE-FILES.json", False), ("ADMISSION.json", True)):
            with self.subTest(name=name), self.late_once((self.output / name).exists):
                self.refuses("Snapshot original deadline refused")
            self.assertEqual((self.output / "ADMISSION.json").exists(), admitted)
            subprocess.run(["rm", "-rf", str(self.output)], check=True)
            self.reclone()

    # ------------------------------------------------------------ the command

    def command(self, *arguments):
        """Run the script itself, with its standard error read."""
        errors = io.StringIO()
        with (
            mock.patch.object(sys, "argv", [str(TOOL), *map(str, arguments)]),
            contextlib.redirect_stderr(errors),
        ):
            try:
                runpy.run_path(str(TOOL), run_name="__main__")
            except SystemExit as end:
                return end.code, errors.getvalue()
        return 0, errors.getvalue()

    def places(self, head=None):
        """The four arguments of the command."""
        return (
            *("--repository", self.repository),
            *("--clone", self.clone),
            *("--output", self.output),
            *("--expected-head", head or self.head),
        )

    def test_the_command_captures_and_says_nothing(self):
        self.assertEqual(self.command(*self.places()), (0, ""))
        self.assertTrue((self.output / "ADMISSION.json").is_file())

    def test_the_command_names_its_refusal_but_no_foreign_words(self):
        prefix = "Snapshot refused; original untouched and private evidence retained: "
        for head in ("0" * 39, "0" * 41, "G" * 40):
            self.assertEqual(
                self.command(*self.places(head)), ("Snapshot source identity refused.", "")
            )
        self.assertEqual(
            self.command(*self.places("0" * 40))[0], prefix + "Original genuine Git HEAD refused"
        )
        (self.repository / "a.txt").unlink()
        self.assertEqual(self.command(*self.places())[0], prefix + "FileNotFoundError")

    def test_the_command_asks_for_each_of_its_places(self):
        whole = self.places()
        for start in range(0, len(whole), 2):
            with self.subTest(missing=whole[start]):
                code, said = self.command(*whole[:start], *whole[start + 2 :])
                self.assertEqual(code, 2)
                self.assertIn(f"required: {whole[start]}", said)


if __name__ == "__main__":
    unittest.main()
