# tools/test/linux_managed_http_snapshot_test.py
"""What the snapshot of the Linux network tests copies, and what it refuses.

The managed HTTP tests load the driver from this copy and hold it to the digests
written beside it. A source that moved, a link followed or a copy altered would
let them pass on code nobody publishes.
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
from pathlib import Path, PurePosixPath
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

TOOL = Path(__file__).with_name("prepare-linux-managed-http-snapshot.py")
_spec = importlib.util.spec_from_file_location("managed_http_snapshot", TOOL)
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

SOURCE = str(PurePosixPath(rel("ergoptia.shared")).parent)
CLIENT = f"{SOURCE}/linux/core/network/adapters/curl_http_client.lua"
SHARED = f"{SOURCE}/common/a.lua"
FILES = {SHARED: b"return 1\n", CLIENT: b"return {}\n"}
ENVIRONMENT = {
    **{key: value for key, value in os.environ.items() if not key.startswith("GIT_")},
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_NOSYSTEM": "1",
}


def sha(data):
    """The digest the receipts write."""
    return hashlib.sha256(data).hexdigest()


def pretty(value):
    """A receipt as the tool writes it."""
    return json.dumps(value, indent=2) + "\n"


class Snapshot(unittest.TestCase):
    """A repository of two driver files, and a private place for the snapshot."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name).resolve()
        self.root = self.work / "repository"
        self.root.mkdir()
        self.git("init", "-q")
        for name, data in {**FILES, "README.md": b"outside the driver\n"}.items():
            self.write(name, data)
        self.head = self.commit()
        self.private = self.work / "private"
        self.private.mkdir(mode=0o700)
        self.out = self.private / "snapshot"

    def git(self, *arguments):
        """Run Git in the repository, without the settings of this account."""
        return subprocess.run(
            ["git", "-C", str(self.root), *arguments],
            env=ENVIRONMENT,
            check=True,
            capture_output=True,
        ).stdout

    def commit(self):
        """Commit everything and return the commit."""
        self.git("add", "-A")
        name = ("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid")
        self.git(*name, "commit", "-q", "--allow-empty", "-m", "fixture")
        return self.git("rev-parse", "HEAD").decode().strip()

    def write(self, name, data):
        """Lay one file down."""
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def capture(self, **changes):
        """Capture and return what the tool printed."""
        given = {"root": self.root, "out": self.out, "expected_head": self.head, **changes}
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            tool.capture(**given)
        return printed.getvalue()

    def refuses(self, sentence, **changes):
        """The capture stops with one exact sentence and admits nothing."""
        with self.assertRaises(RuntimeError) as refusal:
            self.capture(**changes)
        self.assertEqual(str(refusal.exception), sentence)
        self.assertFalse((self.out / "ADMISSION.json").exists())
        subprocess.run(["rm", "-rf", str(self.out)], check=True)

    def test_the_driver_is_copied_and_every_digest_binds_it(self):
        self.write(SHARED, b"return 2\n")
        self.write(f"{SOURCE}/common/new.lua", b"return 3\n")
        printed = self.capture()
        contents = {
            SHARED: b"return 2\n",
            f"{SOURCE}/common/new.lua": b"return 3\n",
            CLIENT: b"return {}\n",
        }
        copy = self.out / "dependencies"
        found = {
            path.relative_to(copy).as_posix(): path.read_bytes()
            for path in copy.rglob("*")
            if path.is_file()
        }
        receipt = found.pop("SOURCE-RECEIPT.json").decode()
        self.assertEqual(found, contents)
        entries = [
            {"path": name, "kind": "file", "sha256": sha(data)}
            for name, data in sorted(contents.items())
        ]
        phase = {"phase": "working-tree-snapshot"}
        self.assertEqual(
            receipt,
            pretty(
                {
                    "dependency_commit": self.head,
                    **phase,
                    "git_status_sha256": sha(self.git("status", "--porcelain=v1", "-z")),
                    "git_index_sha256": sha(self.git("ls-files", "--stage", "-z", SOURCE)),
                    "files": 3,
                }
            ),
        )
        inventory = (self.out / "DEPENDENCY-FILES.json").read_text(encoding="utf-8")
        self.assertEqual(inventory, pretty({"commit": self.head, **phase, "entries": entries}))
        manifest = (self.out / "FINAL-SOURCE-MANIFEST.json").read_text(encoding="utf-8")
        self.assertEqual(
            manifest,
            pretty(
                {
                    "files": [
                        {"path": "dependencies/" + one["path"], "sha256": one["sha256"]}
                        for one in entries
                    ]
                }
            ),
        )
        self.assertEqual(
            (self.out / "ADMISSION.json").read_text(encoding="utf-8"),
            pretty(
                {
                    "expected_manifest": sha(manifest.encode()),
                    "expected_inventory_sha256": sha(inventory.encode()),
                    "expected_native_sha256": sha(b"return {}\n"),
                    "expected_dependency_commit": self.head,
                    "expected_dependency_phase": "working-tree-snapshot",
                    "source_files": 3,
                }
            ),
        )
        self.assertEqual(
            printed,
            json.dumps(
                {
                    **phase,
                    "source_files": 3,
                    "inventory_sha256": sha(inventory.encode()),
                    "native_execution": False,
                }
            )
            + "\n",
        )

    def test_the_copy_belongs_to_this_account_alone(self):
        self.capture()
        for path in (self.out, *self.out.rglob("*")):
            if path.is_file():
                self.assertEqual(path.stat().st_mode & 0o777, 0o600, path)
        for path in (self.out, self.out / "dependencies"):
            self.assertEqual(path.stat().st_mode & 0o777, 0o700, path)
        leaf = self.out / "dependencies" / SOURCE / "common"
        self.assertEqual(leaf.stat().st_mode & 0o777, 0o700)

    def test_a_link_or_a_pipe_in_the_driver_is_refused(self):
        odd = self.root / SOURCE / "common/odd"
        odd.symlink_to(self.root / "README.md")
        self.refuses("Symlink or special source refused")
        odd.unlink()
        os.mkfifo(odd)
        self.refuses("Symlink or special source refused")

    def test_a_driver_folder_that_is_a_link_is_refused(self):
        for name in (SOURCE, str(PurePosixPath(SOURCE).parent)):
            with self.subTest(name=name):
                real = self.root / name
                moved = self.work / "moved"
                real.rename(moved)
                real.symlink_to(moved)
                self.refuses("Literal source root required")
                real.unlink()
                moved.rename(real)

    def test_the_repository_itself_is_no_link_and_no_file(self):
        link = self.work / "link"
        link.symlink_to(self.root)
        self.refuses("Literal source directory required", root=link)
        self.refuses("Literal source directory required", root=self.root / "README.md")
        with self.assertRaises(RuntimeError) as refusal:
            tool.inventory(link, float("inf"))
        self.assertEqual(str(refusal.exception), "Literal source root required")

    def test_the_snapshot_stands_in_a_new_private_place(self):
        relative = "Literal source and absolute private output required"
        self.refuses(relative, out=Path("snapshot"))
        for mode in (0o710, 0o701, 0o740):
            with self.subTest(mode=oct(mode)):
                self.private.chmod(mode)
                self.refuses("Owned private snapshot parent required")
        self.private.chmod(0o700)
        link = self.work / "link"
        link.symlink_to(self.private)
        self.refuses("Owned private snapshot parent required", out=link / "snapshot")
        with mock.patch.object(tool.os, "getuid", lambda: os.geteuid() + 1):
            self.refuses("Owned private snapshot parent required")
        self.out.symlink_to(self.work / "missing")
        with self.assertRaises(RuntimeError) as refusal:
            self.capture()
        self.assertEqual(str(refusal.exception), "New private snapshot destination required")

    def test_another_commit_is_refused_before_anything_is_written(self):
        with self.assertRaises(RuntimeError) as refusal:
            self.capture(expected_head="0" * 40)
        self.assertEqual(str(refusal.exception), "Expected source HEAD differs")
        self.assertFalse(self.out.exists())

    def test_the_bounds_admit_what_reaches_them_exactly(self):
        size = sum(map(len, FILES.values()))
        for name, exact in (("MAX_FILES", 2), ("MAX_SOURCE_BYTES", size)):
            with self.subTest(name=name):
                with mock.patch.object(tool, name, exact - 1):
                    self.refuses("Snapshot source inventory bound refused")
                with mock.patch.object(tool, name, exact):
                    self.capture()
                subprocess.run(["rm", "-rf", str(self.out)], check=True)
        self.assertEqual((tool.MAX_FILES, tool.MAX_SOURCE_BYTES), (20_000, 536_870_912))

    # ------------------------------------------------------------ what moves meanwhile

    def once(self, owner, name, when, act):
        """Do something once, just after a call of the tool's libraries that fits."""
        real, state = getattr(owner, name), {"done": False}

        def call(*arguments, **options):
            result = real(*arguments, **options)
            if not state["done"] and when(*arguments):
                state["done"] = True
                act()
            return result

        return mock.patch.object(owner, name, call)

    def test_a_source_that_grows_as_it_is_read_is_refused(self):
        path = self.root / SHARED
        real = Path.read_bytes

        def read(target):
            return real(target) + (b"more" if target == path else b"")

        with mock.patch.object(Path, "read_bytes", read):
            self.refuses("Source kind or size changed")

    def test_a_source_that_turns_into_a_link_as_it_is_read_is_refused(self):
        path = self.root / SHARED

        def act():
            path.unlink()
            path.symlink_to(self.root / "README.md")

        with self.once(Path, "read_bytes", lambda target: target == path, act):
            self.refuses("Source kind or size changed")

    def test_a_folder_that_turns_into_a_link_is_refused(self):
        folder = self.root / SOURCE / "common"
        moved = self.work / "moved"

        def act():
            folder.rename(moved)
            folder.symlink_to(moved)

        # Both folders were listed; the first one read says the other is a link by now.
        with self.once(Path, "lstat", lambda path: path == self.root / SOURCE / "linux", act):
            self.refuses("Source directory kind changed")

    def test_a_source_replaced_before_its_copy_is_refused(self):
        path = self.root / SHARED

        def act():
            path.unlink()
            path.symlink_to(self.root / "README.md")

        with self.once(Path, "mkdir", lambda target: target.name == "dependencies", act):
            self.refuses("Literal source kind changed")

    def test_a_copy_that_differs_is_refused(self):
        path = self.root / SHARED
        dependencies = (Path, "mkdir", lambda target: target.name == "dependencies")
        with self.once(*dependencies, lambda: path.write_bytes(b"return 9\n")):
            self.refuses("Copied source bytes changed")

    def test_a_cohort_that_moved_at_the_end_is_refused(self):
        copied = self.out / "dependencies" / CLIENT

        def staged():
            self.git("update-index", "--chmod=+x", SHARED)

        acts = {
            "source": lambda: self.write(f"{SOURCE}/common/late.lua", b"late\n"),
            "copy": lambda: (self.out / "dependencies" / SHARED).write_bytes(b"return 9\n"),
            "commit": self.commit,
            "status": lambda: self.write("untracked.txt", b"late\n"),
            "index": staged,
        }
        for name, act in acts.items():
            with (
                self.subTest(name=name),
                self.once(Path, "chmod", lambda target, *_mode: target == copied, act),
            ):
                self.refuses("Source cohort changed during snapshot")
            self.git("reset", "-q", "--hard", self.head)
            self.git("clean", "-qfd")

    def test_an_index_that_moved_alone_is_refused(self):
        real = tool.git
        answers = []

        def git(root, *arguments):
            data = real(root, *arguments)
            if arguments[0] == "ls-files":
                answers.append(data)
                return data + (b"moved" if len(answers) > 1 else b"")
            return data

        with mock.patch.object(tool, "git", git):
            self.refuses("Source cohort changed during snapshot")

    def test_past_its_time_the_capture_does_no_further_step(self):
        state = {"late": False}
        times = SimpleNamespace(monotonic=lambda: 1120.0 if state["late"] else 1000.0)

        def pass_time():
            state["late"] = True

        reads = []
        copies = self.out / "dependencies"
        steps = (
            ((tool, "git", lambda _root, *words: words[0] == "ls-files"), [], False),
            ((Path, "read_bytes", lambda *_: True), [CLIENT], False),
            ((Path, "chmod", lambda path, _mode: path == copies / SHARED), [CLIENT, SHARED], True),
        )
        real = Path.read_bytes

        def read(path):
            if self.root in path.parents:
                reads.append(path.relative_to(self.root).as_posix())
            return real(path)

        for step, wanted, copied in steps:
            state["late"] = False
            reads.clear()
            with (
                self.subTest(step=step[1]),
                mock.patch.object(tool, "time", times),
                mock.patch.object(Path, "read_bytes", read),
                self.once(*step, pass_time),
                self.assertRaises(RuntimeError) as refusal,
            ):
                self.capture()
            self.assertEqual(str(refusal.exception), "Snapshot deadline expired")
            self.assertEqual(reads, wanted, "no source is read past the time")
            self.assertEqual((copies / SHARED).exists(), copied)
            self.assertFalse((copies / CLIENT).exists(), "no source is copied past the time")
            subprocess.run(["rm", "-rf", str(self.out)], check=True)
        steady = SimpleNamespace(monotonic=iter([1000.0] + [1119.0] * 99).__next__)
        with mock.patch.object(tool, "time", steady):
            self.capture()

    def test_past_its_time_the_next_file_of_a_folder_is_not_read(self):
        self.write(str(Path(CLIENT).with_name("a_first")), b"one")
        state = {"now": 1000.0}
        reads = []
        real = Path.read_bytes

        def read(path):
            reads.append(path.name)
            state["now"] = 1120.0
            return real(path)

        with (
            mock.patch.object(tool, "time", SimpleNamespace(monotonic=lambda: state["now"])),
            mock.patch.object(Path, "read_bytes", read),
            self.assertRaisesRegex(RuntimeError, "Snapshot deadline expired"),
        ):
            tool.inventory(self.root, 1120.0)
        self.assertEqual(reads, ["a_first"])

    def test_git_has_half_a_minute_for_each_answer(self):
        seen = []
        real = subprocess.check_output

        def check_output(command, **options):
            seen.append((options["timeout"], options["stderr"]))
            return real(command, **options)

        with mock.patch.object(tool.subprocess, "check_output", check_output):
            self.capture()
        self.assertEqual(set(seen), {(30, subprocess.PIPE)})

    # ------------------------------------------------------------ the command

    def command(self, *arguments):
        """Run the script itself: its end, then its two outputs."""
        printed, errors = io.StringIO(), io.StringIO()
        code = 0
        with (
            mock.patch.object(sys, "argv", [str(TOOL), *map(str, arguments)]),
            contextlib.redirect_stdout(printed),
            contextlib.redirect_stderr(errors),
        ):
            try:
                runpy.run_path(str(TOOL), run_name="__main__")
            except SystemExit as end:
                code = end.code
        return code, printed.getvalue(), errors.getvalue()

    def places(self, head=None):
        """The three arguments of the command."""
        return (
            *("--repository", self.root),
            *("--output", self.out),
            *("--expected-head", head or self.head),
        )

    def test_the_command_captures(self):
        code, printed, errors = self.command(*self.places())
        self.assertEqual((code, errors), (0, ""))
        self.assertEqual(json.loads(printed)["source_files"], 2)

    def test_the_command_refuses_without_a_private_word(self):
        self.assertEqual(
            self.command(*self.places("0" * 40)),
            ("Source snapshot refused; private unadmitted copy retained.", "", ""),
        )
        for head in ("0" * 39, "0" * 41, "G" * 40):
            code, _, errors = self.command(*self.places(head))
            self.assertEqual(code, 2)
            self.assertIn("error: Exact expected Git HEAD required\n", errors)

    def test_the_command_asks_for_each_of_its_places(self):
        whole = self.places()
        for start in range(0, len(whole), 2):
            code, _, errors = self.command(*whole[:start], *whole[start + 2 :])
            self.assertEqual(code, 2)
            self.assertIn(f"required: {whole[start]}", errors)


if __name__ == "__main__":
    unittest.main()
