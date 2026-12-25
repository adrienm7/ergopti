#!/usr/bin/env python3
# tools/diagnostics/windows_update_proof.py
"""Update published Windows applications to the one this checkout builds, for real.

An installed copy updates with the code it already has, so no test of the new
code alone can show that it still can. Each published application is started
unmodified; its own background check finds the new release, and this proof then
does what a user does: it clicks the notification and the update window's
install button. The download, its check, the replacement and the restart are
the published code's.

GitHub is a local server that answers under GitHub's own names (local_github.py).
The names and the certificate are the machine's while the proof runs, so it
runs on a disposable machine only, as an administrator.

Verdict, for each published release:

1. its updater downloaded the new application and put it in the old one's place;
2. the new application runs from there and reached the end of its start;
3. a personal file of the previous version is where the new one reads it;
4. nothing but the new application is left in the folder.

Usage:
    windows_update_proof.py run [--disposable] <application.exe> <output>
"""

import argparse
import ctypes
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from local_github import HOSTS, NEW_TAG, command, prepare_github, serve  # noqa: E402
from repo_paths import rel, repo_root  # noqa: E402  (the generated path projection)

IDENTIFIERS = json.loads(
    (repo_root() / rel("ergoptia.shared", "core/text/data/identifiers.json")).read_text(
        encoding="utf-8"
    )
)
CURRENT_EXE = IDENTIFIERS["app"]["exe"]
# Both systems shared the former name.
FORMER_EXE = Path(IDENTIFIERS["macos_former"]["bundle"]).stem + ".exe"
# The names a release publishes the application under, the current one first.
ARCHIVES = (CURRENT_EXE, FORMER_EXE)

# The folder of LOCALAPPDATA the first published releases use; a later one moves it.
FORMER_FOLDER = "Ergopti"
# Where every release keeps the date of its last check, whatever its profile.
REGISTRY_KEYS = tuple(
    "HKCU\\Software\\" + name for name in (IDENTIFIERS["app"]["name"], FORMER_FOLDER)
)
PERSONAL_FILE = "personal_hotstrings.toml"
PERSONAL_TEXT = "# update proof\n"
# A configuration that exists skips the first-run wizard.
CONFIGURATION = (
    '[_meta]\nschema_version = 20\n\n[script]\nlocale = "en"\nshow_error_dialog = false\n'
)
OFFER_LINE = f"New release available: {NEW_TAG}"
READY_LINE = "Driver fully initialised"

# The background check runs boot_check_delay_sec (30 s) after the start.
OFFER_SECONDS = 180
WINDOW_SECONDS = 60
REPLACEMENT_SECONDS = 240
READY_SECONDS = 120
CLEAN_SECONDS = 60
POLL_SECONDS = 0.5
LOG_LINES = 80

# What Windows posts to the application when its notification is clicked.
TRAY_MESSAGE, NOTIFICATION_CLICKED = 0x404, 0x405
BUTTON_CLICK = 0x00F5
MAIN_WINDOW_CLASS, DIALOG_CLASS = "AutoHotkey", "AutoHotkeyGUI"
PROMPT_BUTTONS = 3


# ==========================================
# ======= 1/ Windows of the application ====
# ==========================================


class Desktop:
    """The windows and processes of this machine, through the Windows API."""

    def __init__(self):
        self.user = ctypes.windll.user32
        self.visit = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)
        self.user.PostMessageW.argtypes = [
            ctypes.c_void_p,
            ctypes.c_uint,
            ctypes.c_void_p,
            ctypes.c_void_p,
        ]
        self.user.GetWindowThreadProcessId.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        self.user.GetClassNameW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p, ctypes.c_int]
        self.user.GetWindowTextW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p, ctypes.c_int]
        self.user.EnumChildWindows.argtypes = [ctypes.c_void_p, self.visit, ctypes.c_void_p]
        self.user.EnumWindows.argtypes = [self.visit, ctypes.c_void_p]
        self.user.IsWindowVisible.argtypes = [ctypes.c_void_p]

    def class_of(self, window):
        """Return a window's class name."""
        text = ctypes.create_unicode_buffer(256)
        self.user.GetClassNameW(window, text, 256)
        return text.value

    def text_of(self, window):
        """Return a window's title or a button's label."""
        text = ctypes.create_unicode_buffer(256)
        self.user.GetWindowTextW(window, text, 256)
        return text.value

    def windows(self, processes):
        """Return the top-level windows of some processes."""
        found = []

        def keep(window, _):
            owner = ctypes.c_ulong()
            self.user.GetWindowThreadProcessId(window, ctypes.byref(owner))
            if owner.value in processes:
                found.append(window)
            return True

        self.user.EnumWindows(self.visit(keep), None)
        return found

    def buttons(self, window):
        """Return the buttons of a window, in the order they were created."""
        found = []

        def keep(child, _):
            if self.class_of(child) == "Button":
                found.append(child)
            return True

        self.user.EnumChildWindows(window, self.visit(keep), None)
        return found

    def post(self, window, message, detail=0):
        """Post one message, as Windows itself does for a click."""
        if not self.user.PostMessageW(window, message, 0, detail):
            raise RuntimeError("Windows refused a click on the application.")


def running(folder):
    """Return the programs running from a folder, by process id."""
    query = (
        "Get-CimInstance Win32_Process | Where-Object ExecutablePath | "
        "Select-Object ProcessId, ExecutablePath | ConvertTo-Json -Compress"
    )
    rows = json.loads(command("powershell", "-NoProfile", "-Command", query))
    found = {}
    for row in rows if isinstance(rows, list) else [rows]:
        program = Path(row["ExecutablePath"])
        if folder in program.parents:
            found[row["ProcessId"]] = program
    return found


def stop(folder):
    """Stop what still runs from the proof's own folder."""
    for process in running(folder):
        subprocess.run(
            ["taskkill", "/F", "/T", "/PID", str(process)], capture_output=True, check=False
        )


# ==========================================
# ======= 2/ One published release =========
# ==========================================


def wait_for(condition, seconds):
    """Return what a condition answers as soon as it holds, or its last answer."""
    deadline = time.monotonic() + seconds
    while True:
        answer = condition()
        if answer or time.monotonic() > deadline:
            return answer
        time.sleep(POLL_SECONDS)


def digest(file):
    """Return a file's SHA-256, or nothing while it is being replaced."""
    try:
        return hashlib.sha256(file.read_bytes()).hexdigest()
    except OSError:
        return None


def read_logs(profile):
    """Return everything the application logged for this profile."""
    logs = sorted(profile.rglob("*.log"), key=lambda log: log.stat().st_mtime)
    return "\n".join(log.read_text(encoding="utf-8", errors="replace") for log in logs)


def judge(observed):
    """Return every reason one update is refused, none when it is accepted."""
    reasons = []
    if not observed["offered"]:
        reasons.append("the published application did not find the new release")
    elif not observed["asked"]:
        reasons.append("the published application did not open its update window")
    elif not observed["replaced"]:
        reasons.append("the published updater did not put the new application in place")
    elif not observed["ready"]:
        reasons.append("the new application did not finish its start")
    elif not observed["clean"]:
        reasons.append(f"files are left beside the application: {observed['programs']}")
    if not observed["personal_file"]:
        reasons.append("the user's personal file is not where the new version reads it")
    return reasons


def accept_update(desktop, folder):
    """Click the notification, then the update window's install button.

    Args:
        desktop: The machine's windows.
        folder: The folder the application runs from.

    Returns:
        Whether the window opened.
    """
    processes = running(folder)
    mains = [w for w in desktop.windows(processes) if desktop.class_of(w) == MAIN_WINDOW_CLASS]
    for window in mains:
        desktop.post(window, TRAY_MESSAGE, NOTIFICATION_CLICKED)

    def prompt():
        for window in desktop.windows(running(folder)):
            if desktop.class_of(window) != DIALOG_CLASS or not desktop.user.IsWindowVisible(window):
                continue
            buttons = desktop.buttons(window)
            if len(buttons) == PROMPT_BUTTONS:
                print(f"  window « {desktop.text_of(window)} »", flush=True)
                return buttons
        return None

    buttons = wait_for(prompt, WINDOW_SECONDS)
    if not buttons:
        return False
    # The window finishes loading its release notes before it takes a click.
    time.sleep(5)
    print(f"  click « {desktop.text_of(buttons[0])} »", flush=True)
    desktop.post(buttons[0], BUTTON_CLICK)
    return True


def update(archive, offered, home):
    """Start one published application, accept its update and return what is left.

    Args:
        archive: The published application.
        offered: The new application the local GitHub serves.
        home: The empty folder that holds the application and its profile.
    """
    folder, profile = home / "application", home / "profile"
    folder.mkdir(parents=True)
    installed = folder / archive.name
    shutil.copyfile(archive, installed)
    config = profile / FORMER_FOLDER / "config"
    (config / "autohotkey").mkdir(parents=True)
    (config / "autohotkey/config.toml").write_text(CONFIGURATION, encoding="utf-8")
    (config / PERSONAL_FILE).write_text(PERSONAL_TEXT, encoding="utf-8")
    environment = {**os.environ, "LOCALAPPDATA": str(profile)}
    subprocess.Popen([str(installed)], cwd=folder, env=environment)
    desktop, expected = Desktop(), digest(offered)
    observed = {"offered": False, "asked": False, "replaced": False, "ready": False, "clean": False}
    observed["offered"] = bool(wait_for(lambda: OFFER_LINE in read_logs(profile), OFFER_SECONDS))
    starts = read_logs(profile).count(READY_LINE)
    if observed["offered"]:
        observed["asked"] = accept_update(desktop, folder)
    if observed["asked"]:
        observed["replaced"] = bool(
            wait_for(
                lambda: expected in {digest(p) for p in folder.glob("*.exe")}, REPLACEMENT_SECONDS
            )
        )
    if observed["replaced"]:
        observed["ready"] = bool(
            wait_for(
                lambda: read_logs(profile).count(READY_LINE) > starts and running(folder),
                READY_SECONDS,
            )
        )
    if observed["ready"]:
        observed["clean"] = bool(wait_for(lambda: len(list(folder.iterdir())) == 1, CLEAN_SECONDS))
    kept = [file.read_text(encoding="utf-8") for file in profile.glob(f"*/config/{PERSONAL_FILE}")]
    observed["personal_file"] = kept == [PERSONAL_TEXT]
    observed["programs"] = sorted(file.name for file in folder.glob("*"))
    observed["folders"] = sorted(entry.name for entry in profile.glob("*"))
    observed["windows"] = [
        f"{desktop.class_of(window)}: {desktop.text_of(window)}"
        for window in desktop.windows(running(folder))
        if desktop.user.IsWindowVisible(window)
    ]
    return observed


# ==========================================
# ======= 3/ The run =======================
# ==========================================


def registry_keys():
    """Return the application's registry keys this user has."""
    return [
        key
        for key in REGISTRY_KEYS
        if subprocess.run(["reg", "query", key], capture_output=True, check=False).returncode == 0
    ]


def clear_registry(disposable):
    """Forget what an earlier start left, on a machine that says it is disposable alone."""
    keys = registry_keys()
    if keys and not disposable:
        raise RuntimeError("The application was used here: run this on a disposable machine.")
    for key in keys:
        command("reg", "delete", key, "/f")


def trust(work):
    """Point GitHub's names here and trust the throwaway authority; return how to undo it."""
    authority = work / "certificate/authority.pem"
    hosts = Path(os.environ["SYSTEMROOT"]) / "System32/drivers/etc/hosts"
    before = hosts.read_bytes()
    command("certutil", "-addstore", "-f", "Root", str(authority))
    hosts.write_bytes(
        before + b"\r\n" + b"".join(f"127.0.0.1 {host}\r\n".encode() for host in HOSTS)
    )
    command("ipconfig", "/flushdns")

    def undo():
        hosts.write_bytes(before)
        serial = (
            command("openssl", "x509", "-in", str(authority), "-noout", "-serial")
            .split("=")[1]
            .strip()
        )
        command("certutil", "-delstore", "Root", serial)

    return undo


def run(application, output, disposable):
    """Prove every chosen published release against one built application."""
    clear_registry(disposable)
    work = output.resolve()
    offered = work / "offered"
    offered.mkdir(parents=True)
    for name in ARCHIVES:
        shutil.copyfile(application, offered / name)
    prepare_github(work, ARCHIVES)
    undo = trust(work)
    failures = 0
    try:
        serve(work)
        for entry in json.loads((work / "chosen.json").read_text(encoding="utf-8")):
            print(f"{entry['tag']} ({entry['archive']})", flush=True)
            home = work / "homes" / entry["tag"]
            archive = work / "published" / entry["tag"] / entry["archive"]
            try:
                observed = update(archive, offered / CURRENT_EXE, home)
            finally:
                stop(home)
                clear_registry(disposable=True)
            reasons = judge(observed)
            print(f"  {json.dumps(observed)}", flush=True)
            for reason in reasons:
                print(f"  FAIL {reason}", flush=True)
            if reasons:
                failures += 1
                print("\n".join(read_logs(home / "profile").splitlines()[-LOG_LINES:]), flush=True)
            else:
                print("  ok   updated and restarted", flush=True)
    finally:
        undo()
    return 1 if failures else 0


def main():
    """Read the command line and run the proof."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    step = parser.add_subparsers(dest="step", required=True).add_parser("run")
    step.add_argument("application", type=Path)
    step.add_argument("output", type=Path)
    step.add_argument(
        "--disposable",
        action="store_true",
        help="this machine is thrown away: delete the registry keys earlier starts left",
    )
    arguments = parser.parse_args()
    return run(arguments.application, arguments.output, arguments.disposable)


if __name__ == "__main__":
    sys.exit(main())
