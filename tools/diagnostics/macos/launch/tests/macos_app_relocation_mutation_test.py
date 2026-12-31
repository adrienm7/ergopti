#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_app_relocation_mutation_test.py
"""Relocation edges: what may be moved, found, unmounted and removed.

mount, umount and xattr are strict fakes that answer only as asked (captured,
decoded, checked); every folder lives in a temporary home.
"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_relocation as relocation  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]

LAUNCHER = f"Contents/MacOS/{APP}"


class Tools:
    """mount, umount and xattr, as subprocess.run would answer them."""

    def __init__(self):
        self.calls = []
        self.mounts = []
        self.busy = set()
        self.refused = None

    def __call__(self, command, **options):
        self.calls.append(command)
        code, out, err = 0, "", ""
        if command[0] == "mount":
            out = "".join(f"{source} on {target} (nullfs, x)\n" for source, target in self.mounts)
        elif command[0] == "umount":
            if command[1] in self.busy:
                code, err = 1, f"{command[1]}: Resource busy\n"
            else:
                self.mounts = [m for m in self.mounts if m[1] != command[1]]
        if command[0] == self.refused:
            code, err = 1, "refused\n"
        if code and options.get("check"):
            raise subprocess.CalledProcessError(code, command)
        if not options.get("capture_output"):
            return SimpleNamespace(returncode=code, stdout=None, stderr=None)
        if not options.get("text"):
            out, err = out.encode(), err.encode()
        return SimpleNamespace(returncode=code, stdout=out, stderr=err)


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.home = root / "home"
        self.home.mkdir()
        self.installed = root / f"Applications/{APP}.app"
        (self.installed / "Contents/MacOS").mkdir(parents=True)
        (self.installed / LAUNCHER).write_text("launcher", encoding="utf-8")
        self.tools = Tools()
        self.sleeps = []

    def make(self, scenario):
        return relocation.Relocation(
            scenario, self.installed, self.home, runner=self.tools, sleep=self.sleeps.append
        )


class Entering(Base):
    def test_an_unknown_scenario_is_refused_by_name(self):
        with self.assertRaisesRegex(ValueError, "^Unknown relocation scenario 'elsewhere'$"):
            self.make("elsewhere")

    def test_the_bundle_itself_is_moved_not_copied(self):
        before = self.installed.stat().st_ino
        opened = self.make("spaced_accented_path").enter()
        self.assertEqual(opened.stat().st_ino, before)
        self.assertFalse(self.installed.exists())

    def test_a_refused_quarantine_write_fails_the_entry(self):
        self.tools.refused = "xattr"
        with self.assertRaises(subprocess.CalledProcessError):
            self.make("translocated").enter()

    def test_only_a_translocation_has_a_copy_of_its_own(self):
        users = self.home / f"Applications/{APP}.app"
        users.mkdir(parents=True)
        for scenario in ("spaced_accented_path", "symlinked_applications"):
            with self.subTest(scenario=scenario):
                moved = self.make(scenario)
                moved.enter()
                moved.leave()
                self.assertTrue(users.is_dir())
                self.assertTrue((self.installed / LAUNCHER).is_file())

    def test_leaving_what_was_never_entered_changes_nothing(self):
        (self.home / "Applications").mkdir()
        for scenario in relocation.SCENARIOS:
            with self.subTest(scenario=scenario):
                self.make(scenario).leave()
                self.assertTrue((self.home / "Applications").is_dir())
                self.assertTrue((self.installed / LAUNCHER).is_file())
        self.assertNotIn("xattr", [call[0] for call in self.tools.calls])


class Finding(Base):
    def table(self, *commands):
        rows = "".join(f"{pid} {command}\n" for pid, command in enumerate(commands, 1))
        return rows + "99\n\n"

    def test_a_process_table_row_without_a_command_is_ignored(self):
        self.assertEqual(relocation.commands_of("  1 /a b\n2\n\n"), ["/a b"])

    def test_a_translocated_launch_needs_the_marker_and_this_bundle(self):
        moved = self.make("translocated")
        mount = "/private/var/T/AppTranslocation/AB12/d"
        other = self.table(
            f"{mount}/Other.app/{LAUNCHER}",
            f"/Volumes/d/{APP}.app/{LAUNCHER}",
            f"{mount}/{APP}.app/Contents/MacOS/Helper",
        )
        self.assertIsNone(moved.find_running(moved.moved, other))
        running = self.table(f"{mount}/{APP}.app/{LAUNCHER}")
        self.assertEqual(moved.find_running(moved.moved, running), Path(f"{mount}/{APP}.app"))

    def test_the_own_copy_counts_only_as_the_single_launcher(self):
        moved = self.make("translocated")
        own = f"{self.home}/Applications/{APP}.app/{LAUNCHER}"
        table = self.table(own, "/usr/bin/true", f"/x/Other.app/Contents/MacOS/{APP}")
        self.assertEqual(moved.find_own_copy(table), moved.own_copy)
        second = self.table(own, f"/x/{APP}.app/{LAUNCHER}")
        self.assertIsNone(moved.find_own_copy(second))
        self.assertIsNone(moved.find_own_copy(self.table(f"/x/{APP}.app/{LAUNCHER}")))


class Leaving(Base):
    def entered(self):
        moved = self.make("translocated")
        moved.enter()
        return moved

    def test_a_busy_mount_is_retried_for_a_bounded_time_and_reported(self):
        moved = self.entered()
        self.tools.mounts = [(str(moved.moved), "/m/one"), (str(moved.moved), "/m/two")]
        self.tools.busy = {"/m/one", "/m/two"}
        with self.assertRaises(RuntimeError) as caught:
            moved.leave()
        self.assertEqual(
            str(caught.exception),
            "umount /m/one failed after 10 attempts: /m/one: Resource busy; "
            "umount /m/two failed after 10 attempts: /m/two: Resource busy",
        )
        # Nine waits of half a second between the ten attempts on each mount.
        self.assertEqual(self.sleeps, [0.5] * 18)
        self.assertTrue((self.installed / LAUNCHER).is_file())

    def test_only_the_mounts_of_the_moved_bundle_are_unmounted(self):
        moved = self.entered()
        self.tools.mounts = [("/elsewhere", "/m/other"), (str(moved.moved), "/m/own")]
        moved.leave()
        unmounted = [call[1] for call in self.tools.calls if call[0] == "umount"]
        self.assertEqual(unmounted, ["/m/own"])

    def test_a_refused_unquarantine_fails_the_leave(self):
        moved = self.entered()
        self.tools.refused = "xattr"
        with self.assertRaises(subprocess.CalledProcessError):
            moved.leave()

    def test_a_refused_mount_listing_fails_the_leave(self):
        moved = self.entered()
        self.tools.refused = "mount"
        with self.assertRaises(subprocess.CalledProcessError):
            moved.leave()
        self.assertTrue(moved.moved.is_dir())


if __name__ == "__main__":
    unittest.main()
