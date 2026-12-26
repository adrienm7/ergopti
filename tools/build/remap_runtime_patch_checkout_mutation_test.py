# tools/build/remap_runtime_patch_checkout_mutation_test.py
"""A plan is built only from a checkout identical to its pins, and writes nothing.

Each test works on a small real Git checkout with the reduced originals, one
executable, one link and both pinned submodules.
"""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from remap_runtime_patch_mutation_support import (  # noqa: E402
    FIXTURES,
    SUBJECT,
    pinned_to_fixtures,
    repin,
    sha256,
    soon,
)

CPM_PATH = "modules/cpm"
VHD_PATH = "modules/vhd"
TOOL = "bin/tool.sh"
LINK = "bin/link"
NOTE = "notes/a\tnote.txt"
ENVIRONMENT = dict(
    GIT_AUTHOR_NAME="t",
    GIT_AUTHOR_EMAIL="t@example.invalid",
    GIT_COMMITTER_NAME="t",
    GIT_COMMITTER_EMAIL="t@example.invalid",
)


def git(root, *args):
    run = subprocess.run(
        ["git", "-C", str(root), *args],
        env=dict(os.environ, **ENVIRONMENT),
        capture_output=True,
        check=True,
    )
    return run.stdout.decode().strip()


def commit(root, files):
    for name, data in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes(data)
    git(root, "init", "-q")
    git(root, "config", "core.autocrlf", "false")
    git(root, "add", "-A")
    git(root, "commit", "-q", "-m", "pin")
    return git(root, "rev-parse", "HEAD")


class Checkout(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        self.root = self.base / "checkout"
        cpm = commit(self.root / CPM_PATH, {"lock.cmake": b"cpm\n"})
        vhd = commit(self.root / VHD_PATH, {"driver.cpp": b"vhd\n"})
        files = {path: FIXTURES[path] for path, _ in SUBJECT.PREIMAGES}
        files.update({TOOL: b"#!/bin/sh\n", NOTE: b"note\n", ".gitignore": b"*.log\n"})
        (self.root / "bin").mkdir(parents=True)
        (self.root / TOOL).write_bytes(b"")
        (self.root / TOOL).chmod(0o755)
        (self.root / LINK).symlink_to("tool.sh")
        head = commit(self.root, files)
        self.pins = dict(UPSTREAM=head, CPM=cpm, VHD=vhd)
        for context in (pinned_to_fixtures(), mock.patch.multiple(SUBJECT, **self.pins)):
            context.__enter__()
            self.addCleanup(context.__exit__, None, None, None)

    def plan(self):
        return SUBJECT.plan_namespace(self.root, soon())

    def refused(self, code, message, operation=None):
        with self.assertRaises(SUBJECT.PatchRefusal) as caught:
            (operation or self.plan)()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))

    def differs(self, name):
        self.refused("inventory", "Actual source leaf differs from its pin: " + name)

    def snapshot(self):
        return {
            str(path.relative_to(self.root)): (path.lstat().st_mode, path.lstat().st_mtime_ns)
            for path in self.root.rglob("*")
            if ".git" not in path.parts
        }

    def hide(self, name):
        """Keep Git's status silent about a change to one tracked file."""
        git(self.root, "update-index", "--assume-unchanged", name)


class Planning(Checkout):
    def test_a_plan_seals_every_leaf_and_writes_nothing(self):
        before = self.snapshot()
        plan = self.plan()
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(plan.source_root, str(self.root))
        self.assertEqual(
            plan.pins,
            (
                ("upstream", self.pins["UPSTREAM"]),
                ("cpm", self.pins["CPM"]),
                ("vhd", self.pins["VHD"]),
            ),
        )
        self.assertEqual(plan.originals, SUBJECT.PREIMAGES)
        seals = {seal.path: seal for seal in plan.inventory}
        self.assertEqual(
            set(seals),
            {path for path, _ in SUBJECT.PREIMAGES}
            | {TOOL, LINK, NOTE, ".gitignore", CPM_PATH, VHD_PATH}
            | {CPM_PATH + "/lock.cmake", VHD_PATH + "/driver.cpp"},
        )
        self.assertEqual((seals[TOOL].mode, seals[LINK].mode), ("100755", "120000"))
        self.assertEqual(seals[LINK].sha256, sha256(b"tool.sh"))
        self.assertEqual(seals[NOTE].git_oid, git(self.root, "rev-parse", "HEAD:" + NOTE))
        pin = seals[VHD_PATH]
        self.assertEqual(
            (pin.mode, pin.git_oid, pin.sha256),
            ("160000", self.pins["VHD"], sha256(self.pins["VHD"].encode())),
        )
        expected = SUBJECT.assemble_namespace(
            {path: FIXTURES[path] for path, _ in SUBJECT.PREIMAGES}, soon()
        )
        self.assertEqual(
            [(row.path, row.original_sha256, row.output_bytes) for row in plan.replacements],
            [(path, wanted, expected[path]) for path, wanted in SUBJECT.PREIMAGES],
        )

    def test_the_callers_git_redirections_and_hooks_are_ignored(self):
        marker = self.base / "fsmonitor-ran"
        hook = self.base / "hook.sh"
        hook.write_text("#!/bin/sh\ntouch '%s'\n" % marker)
        hook.chmod(0o755)
        git(self.root, "config", "core.fsmonitor", str(hook))
        nowhere = str(self.base / "nowhere")
        redirections = (
            "GIT_DIR",
            "GIT_WORK_TREE",
            "GIT_COMMON_DIR",
            "GIT_INDEX_FILE",
            "GIT_OBJECT_DIRECTORY",
            "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_NAMESPACE",
            "GIT_CONFIG_PARAMETERS",
            "GIT_CONFIG_COUNT",
        )
        hostile = {name: nowhere for name in redirections}
        seen = []
        real = subprocess.run

        def recorded(command, **options):
            seen.append((command, options))
            return real(command, **options)

        with (
            mock.patch.dict(os.environ, hostile),
            mock.patch.object(SUBJECT.subprocess, "run", recorded),
        ):
            self.plan()
        self.assertFalse(marker.exists())
        for command, options in seen:
            self.assertIn("--no-optional-locks", command)
            environment = options["env"]
            self.assertEqual(set(redirections) & set(environment), set())
            self.assertEqual(environment["GIT_OPTIONAL_LOCKS"], "0")
            self.assertEqual(environment["GIT_TERMINAL_PROMPT"], "0")
            self.assertEqual(environment["PATH"], os.environ["PATH"])


class Refused(Checkout):
    DIRTY = "Source has changed, untracked or ignored inputs"

    def test_a_modified_extra_ignored_or_missing_file(self):
        for label, change in (
            ("modified", lambda: (self.root / NOTE).write_bytes(b"other\n")),
            ("untracked", lambda: (self.root / "extra").write_bytes(b"x")),
            ("ignored", lambda: (self.root / "extra.log").write_bytes(b"x")),
            ("missing", lambda: (self.root / NOTE).unlink()),
            ("submodule", lambda: (self.root / VHD_PATH / "extra").write_bytes(b"x")),
        ):
            with self.subTest(label=label):
                copy = self.base / ("saved-" + label)
                shutil.copytree(self.root, copy, symlinks=True)
                change()
                self.refused("inventory", self.DIRTY)
                shutil.rmtree(self.root)
                copy.rename(self.root)

    def test_a_missing_folder_git_status_was_told_to_overlook(self):
        folder = Path(TOOL).parent
        listed = git(self.root, "ls-files", "--", str(folder)).split()
        git(self.root, "update-index", "--skip-worktree", *listed)
        shutil.rmtree(self.root / folder)
        self.refused("unsafe_path", "Source ancestor is unavailable")

    def test_content_git_status_was_told_to_overlook(self):
        self.hide(NOTE)
        (self.root / NOTE).write_bytes(b"other\n")
        self.differs(NOTE)

    def test_a_link_retargeted_or_replaced_by_a_file(self):
        self.hide(LINK)
        (self.root / LINK).unlink()
        (self.root / LINK).symlink_to("other")
        self.differs(LINK)
        (self.root / LINK).unlink()
        (self.root / LINK).write_bytes(b"tool.sh")
        self.refused("inventory", "Pinned source link was replaced")

    def test_an_executable_bit_that_differs_from_the_pin(self):
        git(self.root, "config", "core.filemode", "false")
        for name, mode in (
            (NOTE, 0o744),
            (NOTE, 0o654),
            (NOTE, 0o645),
            (TOOL, 0o644),
        ):
            with self.subTest(name=name, mode=oct(mode)):
                before = (self.root / name).stat().st_mode
                (self.root / name).chmod(mode)
                self.refused("inventory", "Pinned source executable mode changed")
                (self.root / name).chmod(before)
        (self.root / NOTE).chmod(0o666)
        self.plan()

    def test_a_checkout_or_submodule_at_another_commit(self):
        message = "The actual source checkout is at another commit"
        with mock.patch.object(SUBJECT, "UPSTREAM", "0" * 40):
            self.refused("pin", message)
        with mock.patch.object(SUBJECT, "VHD", "0" * 40):
            self.refused("pin", "Unknown source submodule pin")

    def test_something_that_is_not_a_checkout_or_no_git_at_all(self):
        plain = self.base / "plain"
        plain.mkdir()
        self.refused(
            "pin",
            "A pinned Git source inspection failed",
            lambda: SUBJECT.plan_namespace(plain, soon()),
        )
        with mock.patch.dict(os.environ, PATH=str(plain)):
            self.refused("pin", "The actual Git source is unavailable")

    def test_a_root_that_is_not_an_ordinary_canonical_directory(self):
        (self.base / "alias").symlink_to(self.root)
        (self.base / "file").write_bytes(b"x")
        (self.base / "loop").symlink_to("loop")
        ordinary = "Source directory must be ordinary and canonical"
        for root in (self.base / "alias", self.base / "file", self.base / "loop", Path(".")):
            with self.subTest(root=root.name):
                self.refused(
                    "unsafe_path",
                    "Source directory is unavailable" if root.name == "loop" else ordinary,
                    lambda: SUBJECT.plan_namespace(root, soon()),
                )
        self.refused(
            "unsafe_path",
            "Source directory is unavailable",
            lambda: SUBJECT.plan_namespace(self.base / "absent", soon()),
        )

    def test_the_originals_must_be_the_pinned_ones(self):
        rows = repin(SUBJECT.PREIMAGES)[:-1] + ((SUBJECT.PREIMAGES[-1][0], "0" * 64),)
        with mock.patch.object(SUBJECT, "PREIMAGES", rows):
            self.refused("preimage", "A fixed original preimage changed: " + rows[-1][0])

    def test_an_inventory_that_changes_while_planning(self):
        real = SUBJECT._inventory
        calls = []

        def shifting(root, relative, pin, deadline):
            seals = real(root, relative, pin, deadline)
            if relative == Path():
                calls.append(1)
                return seals[: len(seals) - len(calls) + 1]
            return seals

        with mock.patch.object(SUBJECT, "_inventory", shifting):
            self.refused("source_changed", "The pinned source inventory changed during planning")


class Listing(Checkout):
    """Entries Git itself would not produce are still refused."""

    def listed(self, entry):
        real = SUBJECT._git

        def listing(root, args, deadline):
            if args[0] == "ls-tree":
                return entry.encode() + b"\x00"
            return real(root, args, deadline)

        return mock.patch.object(SUBJECT, "_git", listing)

    def test_an_entry_outside_the_checkout_or_of_unknown_kind(self):
        oid = "0" * 40
        for code, message, entry in (
            ("inventory", "Source path escapes its checkout", "100644 blob %s\t/etc/hosts"),
            ("unsafe_path", "Source ancestor redirects", "100644 blob %s\t../escaped"),
            ("inventory", "Unknown pinned source leaf mode", "100664 blob %s\t.gitignore"),
            ("inventory", "Unknown pinned source leaf mode", "100644 tag %s\t.gitignore"),
            ("inventory", "Unknown pinned source leaf mode", "160000 blob %s\tmodules"),
        ):
            with self.subTest(entry=entry), self.listed(entry % oid):
                self.refused(code, message)

    def test_the_root_itself_is_not_an_escape_but_is_not_a_file(self):
        with self.listed("100644 blob %s\t." % ("0" * 40)):
            self.refused("unsafe_path", "Source input is unavailable or redirected")

    def test_a_redirected_ancestor(self):
        (self.root / "alias").symlink_to("bin")
        real = SUBJECT._git

        def silent(root, args, deadline):
            if args[0] == "status":
                return b""
            if args[0] == "ls-tree":
                return ("100755 blob %s\talias/tool.sh" % ("0" * 40)).encode() + b"\x00"
            return real(root, args, deadline)

        with mock.patch.object(SUBJECT, "_git", silent):
            self.refused("unsafe_path", "Source ancestor redirects")

    def test_a_checkout_at_the_filesystem_root_holds_its_descendants(self):
        answers = [b"pin", b"", b"100644 blob %s\tetc/hostname\x00" % (b"0" * 40)]
        with (
            mock.patch.object(SUBJECT, "_git", side_effect=answers),
            mock.patch.object(Path, "resolve", lambda path, strict=False: path),
            mock.patch.object(SUBJECT, "_read_original", side_effect=LookupError("reached")),
        ):
            with self.assertRaises(LookupError):
                SUBJECT._inventory(Path("/"), Path(), "pin", soon())

    def test_a_listing_without_the_closing_separator(self):
        data = (self.root / ".gitignore").read_bytes()
        oid = hashlib.sha1(b"blob %d\x00" % len(data) + data).hexdigest()
        with mock.patch.object(
            SUBJECT,
            "_git",
            side_effect=[
                self.pins["UPSTREAM"].encode(),
                b"",
                b"\x00\x00100644 blob " + oid.encode() + b"\t.gitignore",
            ],
        ):
            seals = SUBJECT._inventory(self.root, Path(), self.pins["UPSTREAM"], soon())
        self.assertEqual([seal.path for seal in seals], [".gitignore"])


if __name__ == "__main__":
    unittest.main()
