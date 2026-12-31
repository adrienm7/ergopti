#!/usr/bin/env python3
# tools/diagnostics/macos/launch/macos_app_relocation.py
"""Run the installed application from the install locations users really have.

The launcher exports its executable path and the driver accepts its Karabiner
lease, uninstall and automatic-startup helper only when that path equals the
one derived from the Lua tree it runs (keyboard/adapters/karabiner/lease_helper.lua). Both
derive from the bundle path macOS reports, so a location where the reported
path differs from the opened path can break the proof at the first lease
while the first launch looks healthy (MLC-005). Each location below is entered
for one launch-gate scenario and left exactly as it was found:

1. symlinked_applications: the application folder is reached through a link;
2. spaced_accented_path: a folder whose name holds a space and an accent;
3. translocated: macOS App Translocation. A download whose quarantine the user
   approved at the Gatekeeper prompt, opened where it was downloaded, runs
   from a read-only nullfs mount under .../AppTranslocation/<UUID>/d/. A hosted
   runner cannot answer that prompt, so the gate writes the approved
   quarantine flags itself; LaunchServices then mounts and runs the bundle
   exactly as for a user (probe run 43189848716). The private
   SecTranslocateCreateSecureDirectoryForURL is refused there with EPERM. The
   mount is read-only, so the account could never update that copy: the
   launcher copies itself to ~/Applications and hands over to the copy
   (UserOwnedLocationRelocation.swift), which is the one that must then live.

Every location lives under ~/gitcfg, which the runner reset owns, but the copy
the launcher makes of itself; leave() removes that one.

macOS reports a bundle path in its decomposed file-system spelling (NFD): the
precomposed "Léa" the gate opens runs as "e" plus U+0301 in ps(1) and in the
paths the launcher exports. APFS treats both spellings as one name, so paths
are compared under one normalization (same_path_text) and the bundle is named
as it runs (CI run 43923292049 never found the running launcher).
"""

import os
from pathlib import Path
import re
import shutil
import subprocess
import time
import unicodedata
import uuid

# Folder names below the home folder; "Léa" is written precomposed (NFC), the
# form Finder and the shell produce for a typed accent.
LOCATIONS = {
    "symlinked_applications": ("gitcfg/Applications", "gitcfg/LinkedApplications"),
    "spaced_accented_path": ("gitcfg/Applications de Léa", None),
    "translocated": ("gitcfg/Downloads", None),
}
SCENARIOS = tuple(LOCATIONS)
# Quarantine flags of a browser download the user approved at the Gatekeeper
# prompt; the pending 0083 of the install step would open that prompt instead.
APPROVED_QUARANTINE_FLAGS = "00c3"
LAUNCHER_RELATIVE = "Contents/MacOS/Ergoptia"
# macOS releases a translocation mount some time after the app quit: umount
# answered "Operation not permitted" right after a healthy Quit (CI run
# 44000968901), then "not currently mounted" once macOS had released it itself.
# It is tried again for a bounded time, and a mount no longer listed is undone.
UMOUNT_ATTEMPTS = 10
UMOUNT_RETRY_SECONDS = 0.5
TRANSLOCATION_MARKER = "/AppTranslocation/"
NULLFS_MOUNT = re.compile(r"^(?P<source>.+) on (?P<target>.+) \(nullfs, ")


def same_path_text(left, right):
    """Whether two path spellings name one APFS path, precomposed or decomposed."""
    return unicodedata.normalize("NFC", str(left)) == unicodedata.normalize("NFC", str(right))


def commands_of(process_table):
    """The commands of a `ps -axo pid=,command=` table."""
    rows = (line.strip().split(None, 1) for line in process_table.splitlines())
    return [row[1] for row in rows if len(row) == 2]


def quarantine_stamp(flags=APPROVED_QUARANTINE_FLAGS, now=time.time, identifier=uuid.uuid4):
    """A browser-download quarantine value carrying the given flags."""
    return f"{flags};{int(now()):x};Safari;{str(identifier()).upper()}"


class Relocation:
    """Moves the installed bundle to one scenario location and back."""

    def __init__(self, scenario, installed, home, runner=subprocess.run, sleep=time.sleep):
        if scenario not in LOCATIONS:
            raise ValueError(f"Unknown relocation scenario {scenario!r}")
        self.scenario = scenario
        self.installed = Path(installed)
        self.home = Path(home)
        self.runner = runner
        self.sleep = sleep
        folder, link = LOCATIONS[scenario]
        self.folder = self.home / folder
        self.link = self.home / link if link else None
        self.moved = self.folder / self.installed.name
        # Where the launcher puts itself when the account cannot update it in place.
        self.own_copy = (
            self.home / "Applications" / self.installed.name if scenario == "translocated" else None
        )
        self.own_folder_existed = True
        # What enter() did itself; leave() undoes that and nothing else.
        self.made_folder = self.made_link = self.bundle_moved = self.copy_is_ours = False

    def enter(self):
        """Return the bundle path to open; the installed path is empty until leave()."""
        if self.folder.exists() or self.folder.is_symlink():
            raise RuntimeError(f"The relocation folder already exists: {self.folder}")
        if self.own_copy is not None:
            # The launcher would start that copy instead of making its own.
            if self.own_copy.exists() or self.own_copy.is_symlink():
                raise RuntimeError(f"The user already has a copy: {self.own_copy}")
            self.own_folder_existed = self.own_copy.parent.is_dir()
            self.copy_is_ours = True
        self.folder.mkdir(parents=True)
        self.made_folder = True
        shutil.move(str(self.installed), str(self.moved))
        self.bundle_moved = True
        if self.link is not None:
            self.link.symlink_to(self.folder, target_is_directory=True)
            self.made_link = True
            return self.link / self.installed.name
        if self.scenario == "translocated":
            self.runner(
                ["xattr", "-r", "-w", "com.apple.quarantine", quarantine_stamp(), str(self.moved)],
                check=True,
            )
        return self.moved

    def candidates(self, opened):
        """Bundle paths macOS may report for the opened one: as opened, or resolved."""
        found = [Path(opened)]
        resolved = Path(os.path.realpath(opened))
        if resolved not in found:
            found.append(resolved)
        return found

    def find_running(self, opened, process_table):
        """The bundle whose launcher runs in a `ps -axo pid=,command=` table, or None.

        A translocated launch runs from a mount whose name macOS chooses, so it
        is found by shape; it must be a translocation of this bundle's name.
        """
        commands = commands_of(process_table)
        if self.scenario == "translocated":
            suffix = f"/d/{self.installed.name}/{LAUNCHER_RELATIVE}"
            for command in commands:
                if TRANSLOCATION_MARKER in command and command.endswith(suffix):
                    return Path(command[: -len("/" + LAUNCHER_RELATIVE)])
            return None
        # Named as it runs, so later exact-path checks see macOS's own spelling.
        for bundle in self.candidates(opened):
            for command in commands:
                if same_path_text(command, bundle / LAUNCHER_RELATIVE):
                    return Path(command[: -len("/" + LAUNCHER_RELATIVE)])
        return None

    def find_own_copy(self, process_table):
        """The copy the launcher made of itself, once it alone runs, or None."""
        launchers = [
            command
            for command in commands_of(process_table)
            if command.endswith(f"/{self.installed.name}/{LAUNCHER_RELATIVE}")
        ]
        if len(launchers) == 1 and same_path_text(launchers[0], self.own_copy / LAUNCHER_RELATIVE):
            return self.own_copy
        return None

    def translocation_mounts(self):
        """The nullfs mount points macOS made for the moved bundle."""
        listing = self.runner(["mount"], capture_output=True, text=True, check=True).stdout
        return [
            match.group("target")
            for match in (NULLFS_MOUNT.match(line) for line in listing.splitlines())
            if match and match.group("source") == str(self.moved)
        ]

    def leave(self):
        """Undo what enter() did: unmount, unquarantine, move back, remove its folders.

        The gate also leaves a refused entry, whose paths may hold the user's own files.
        """
        problems = []
        if self.scenario == "translocated" and self.bundle_moved:
            for target in self.translocation_mounts():
                for attempt in range(UMOUNT_ATTEMPTS):
                    result = self.runner(["umount", target], capture_output=True, text=True)
                    # Released by macOS itself: umount then answers "not currently
                    # mounted" (verify run 44012261707), and nothing is left to undo.
                    if result.returncode == 0 or target not in self.translocation_mounts():
                        break
                    if attempt + 1 < UMOUNT_ATTEMPTS:
                        self.sleep(UMOUNT_RETRY_SECONDS)
                else:
                    problems.append(
                        f"umount {target} failed after {UMOUNT_ATTEMPTS} attempts: "
                        f"{result.stderr.strip()}"
                    )
            if self.moved.exists():
                self.runner(["xattr", "-dr", "com.apple.quarantine", str(self.moved)], check=True)
        if self.copy_is_ours:
            if self.own_copy.exists():
                shutil.rmtree(self.own_copy)
            if not self.own_folder_existed and self.own_copy.parent.is_dir():
                self.own_copy.parent.rmdir()
        if self.bundle_moved and self.moved.exists():
            shutil.move(str(self.moved), str(self.installed))
        if self.made_link and self.link.is_symlink():
            self.link.unlink()
        if self.made_folder and self.folder.is_dir():
            self.folder.rmdir()
        if problems:
            raise RuntimeError("; ".join(problems))
