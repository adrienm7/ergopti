#!/usr/bin/env python3
# tools/diagnostics/updates/windows_update_proof.py
"""Update published Windows applications to the one this checkout builds, for real.

An installed copy updates with the code it already has, so no test of the new
code alone can show that it still can. Each published application is started
unmodified; its own background check finds the new release, and this proof then
does what a user does: it clicks the notification and the update window's
install button. The download, its check, the replacement and the restart are
the published code's.

The user's click comes at two moments, and each has its proof:

- an update of a published release is accepted once that release has finished its
  start. Known limit: published releases have crashed while they updated (v1.1.5 and
  v1.2.1-dev.7, « Invalid memory read/write »), and a binary already published cannot
  be repaired. What a hurried user of an old release meets is not proven here. A
  published release that its own log shows crashed so, before it gave its place, is
  started again, as its user would do: CRASH_STARTS starts at most, each crash is
  printed, and any other failure is a failure at once;
- an update of the application of this checkout is accepted as soon as it is offered,
  while its start is still going on, slowed to last long enough. This is the hurried
  user of every coming release, and it must succeed too.

GitHub is a local server that answers under GitHub's own names (local_github.py).
The names and the certificate are the machine's while the proof runs, so it
runs on a disposable machine only, as an administrator.

Verdict, for each published release:

1. its updater downloaded the new application, and the program that runs from its folder
   afterwards is the new one. A file of the new application is not enough: the updater
   puts one beside the old program first, and starts the old one again when it cannot
   replace it;
2. the new application reached the end of its start;
3. a personal file of the previous version is where the new one reads it;
4. nothing but the new application is left in the folder;
5. the click came at the moment its proof is about.

Usage:
    windows_update_proof.py run [--disposable] <application.exe> <output>
"""

import argparse
import ctypes
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from application_logs import read_logs  # noqa: E402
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
# The last thing the old application says: what starts after it is another one.
SWAP_LINE = "requesting guarded shutdown"

# The background check runs boot_check_delay_sec (30 s) after the start.
OFFER_SECONDS = 180
START_SECONDS = 180
WINDOW_SECONDS = 60
# The time a user who waits takes to read the release notes. A hurried one takes none.
SETTLE_SECONDS = 5
REPLACEMENT_SECONDS = 240
READY_SECONDS = 120
CLEAN_SECONDS = 60
POLL_SECONDS = 0.5
# The debugger first downloads the symbols of Windows.
STACKS_SECONDS = 180
LOG_LINES = 80

# The share of the processors a slowed start may use, in percent: its first start then
# lasts well past the background check. Only the click ends it.
SLOWED_PERCENT = 0.5
# How many starts may be held before one is clicked in time. Only a click that could not
# be made is tried again: an update that fails after it is a failure at once.
HURRIED_TRIES = 3
# The crash of the published releases, and how many starts one of them may take.
CRASH_LINE = "Invalid memory read/write"
CRASH_STARTS = 3
# A slowed application opens its window slowly too.
SLOWED_WINDOW_SECONDS = 240
# What makes the installed copy of this build another file than the one it is offered.
# A program ignores what follows its last section.
INSTALLED_MARK = b"\nupdate proof: the installed copy\n"

# What Windows posts to the application when its notification is clicked.
TRAY_MESSAGE, NOTIFICATION_CLICKED = 0x404, 0x405
BUTTON_CLICK = 0x00F5
# FILE_SHARE_READ, FILE_SHARE_WRITE and FILE_SHARE_DELETE.
SHARE_EVERYTHING = 0x1 | 0x2 | 0x4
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


class Slowed:
    """One process held to a small share of the processors, until it is released.

    A job of Windows holds it; the programs it starts stay outside the job.
    """

    # JOBOBJECTINFOCLASS and its flags, from winnt.h.
    LIMITS, CPU_RATE = 9, 15
    SILENT_BREAKAWAY = 0x1000
    ENABLED_HARD_CAP = 0x1 | 0x4
    # The extended limits of a job on 64-bit Windows, and where their flags stand.
    LIMITS_SIZE, LIMIT_FLAGS_AT = 144, 16

    def __init__(self, process, percent):
        self.kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        self.kernel.CreateJobObjectW.restype = ctypes.c_void_p
        self.kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
        self.kernel.SetInformationJobObject.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.c_void_p,
            ctypes.c_ulong,
        ]
        self.kernel.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        self.job = self.checked(self.kernel.CreateJobObjectW(None, None))
        limits = bytearray(self.LIMITS_SIZE)
        struct.pack_into("<I", limits, self.LIMIT_FLAGS_AT, self.SILENT_BREAKAWAY)
        self.describe(self.LIMITS, bytes(limits))
        # The rate counts hundredths of a percent.
        self.describe(
            self.CPU_RATE, struct.pack("<II", self.ENABLED_HARD_CAP, round(percent * 100))
        )
        self.checked(self.kernel.AssignProcessToJobObject(self.job, int(process._handle)))

    def checked(self, answer):
        """Return what Windows answered, or raise its error."""
        if not answer:
            raise ctypes.WinError(ctypes.get_last_error())
        return answer

    def describe(self, kind, value):
        """Set one description of the job."""
        self.checked(self.kernel.SetInformationJobObject(self.job, kind, value, len(value)))

    def release(self):
        """Give the process every processor again."""
        self.describe(self.CPU_RATE, struct.pack("<II", 0, 0))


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


def shared_bytes(file):
    """Return a file's bytes without keeping anyone from replacing it meanwhile.

    Python's own open() refuses to share the deletion on Windows: the updater's swap
    then failed because this proof was reading the program.
    """
    if sys.platform != "win32":
        return file.read_bytes()
    import _winapi
    import msvcrt

    handle = _winapi.CreateFile(
        str(file), _winapi.GENERIC_READ, SHARE_EVERYTHING, 0, _winapi.OPEN_EXISTING, 0, 0
    )
    with os.fdopen(msvcrt.open_osfhandle(handle, os.O_RDONLY), "rb") as opened:
        return opened.read()


def digest(file):
    """Return a file's SHA-256, or nothing while it is being replaced."""
    try:
        return hashlib.sha256(shared_bytes(file)).hexdigest()
    except OSError:
        return None


def judge(observed):
    """Return every reason one update is refused, none when it is accepted."""
    reasons = []
    if not observed["offered"]:
        reasons.append("the published application did not find the new release")
    elif not observed["timely"]:
        reasons.append(
            "the start had ended before the click: a hurried click is not proven"
            if observed["hurried"]
            else "the published application did not finish its start before the click"
        )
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


def accept_update(desktop, folder, seconds, settle):
    """Click the notification, then the update window's install button.

    Args:
        desktop: The machine's windows.
        folder: The folder the application runs from.
        seconds: How long the window may take to open.
        settle: How long the user reads the window before the click.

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

    buttons = wait_for(prompt, seconds)
    if not buttons:
        return False
    time.sleep(settle)
    print(f"  click « {desktop.text_of(buttons[0])} »", flush=True)
    desktop.post(buttons[0], BUTTON_CLICK)
    return True


def click(desktop, folder, profile, slowed):
    """Accept the update that was just offered, at the moment its proof is about.

    Args:
        desktop: The machine's windows.
        folder: The folder the application runs from.
        profile: The folder of its logs.
        slowed: The held start of a hurried user's application, or nothing.

    Returns:
        Whether the click came at that moment, and whether the update window opened.
    """

    def started():
        return READY_LINE in read_logs(profile)

    if slowed is None:
        timely = wait_for(started, START_SECONDS)
        return timely, timely and accept_update(desktop, folder, WINDOW_SECONDS, SETTLE_SECONDS)
    asked = accept_update(desktop, folder, SLOWED_WINDOW_SECONDS, 0)
    timely = not started()
    slowed.release()
    return timely, asked


def restarted(profile):
    """Whether a start ended after the old application gave its place.

    Asked once the new program runs. The log of v1.1.5 leaves with it: what is there
    without that line is the new application's.
    """
    return READY_LINE in read_logs(profile).rpartition(SWAP_LINE)[2]


def crashed(profile):
    """Return the log line of a crash that came before the application gave its place."""
    log = read_logs(profile)
    if SWAP_LINE in log:
        return None
    return next((line for line in log.splitlines() if CRASH_LINE in line), None)


def end_of(process):
    """Return how the application first started stands: running, or its exit code."""
    code = process.poll()
    # Windows writes a crash as an unsigned status, 0xC0000005 for a freed memory.
    return "still running" if code is None else f"ended with {code & 0xFFFFFFFF:#x}"


def print_stacks(process):
    """Print where each thread of a program that no longer moves stands."""
    script = repo_root() / rel("tools", "ci/windows/driver-crash-dumps.ps1")
    arguments = ["-ExecutionPolicy", "Bypass", "-File", str(script), "-Running", str(process.pid)]
    try:
        subprocess.run(
            ["powershell", "-NoProfile", *arguments], check=False, timeout=STACKS_SECONDS
        )
    except subprocess.TimeoutExpired:
        print("  its threads could not be read in time", flush=True)


def update(archive, offered, home, hurried=False):
    """Start one application, accept its update and return what is left.

    Args:
        archive: The application to start from.
        offered: The new application the local GitHub serves.
        home: The empty folder that holds the application and its profile.
        hurried: Whether its start is slowed and the click comes before the start ends.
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
    process = subprocess.Popen([str(installed)], cwd=folder, env=environment)
    slowed = Slowed(process, SLOWED_PERCENT) if hurried else None
    desktop, expected = Desktop(), digest(offered)
    stages = ("offered", "timely", "asked", "replaced", "ready", "clean")
    observed = {"hurried": hurried, "process": None, **dict.fromkeys(stages, False)}
    observed["offered"] = bool(wait_for(lambda: OFFER_LINE in read_logs(profile), OFFER_SECONDS))
    if observed["offered"]:
        observed["timely"], observed["asked"] = click(desktop, folder, profile, slowed)
    if observed["asked"]:
        observed["replaced"] = bool(
            wait_for(
                lambda: expected in {digest(program) for program in running(folder).values()},
                REPLACEMENT_SECONDS,
            )
        )
        observed["process"] = end_of(process)
        if not observed["replaced"] and process.poll() is None:
            print_stacks(process)
    if observed["replaced"]:
        observed["ready"] = bool(
            wait_for(lambda: restarted(profile) and running(folder), READY_SECONDS)
        )
    if observed["ready"]:
        observed["clean"] = bool(wait_for(lambda: len(list(folder.iterdir())) == 1, CLEAN_SECONDS))
    observed["crash"] = None if observed["replaced"] else crashed(profile)
    kept = [file.read_text(encoding="utf-8") for file in profile.glob(f"*/config/{PERSONAL_FILE}")]
    observed["personal_file"] = kept == [PERSONAL_TEXT]
    observed["programs"] = sorted(file.name for file in folder.glob("*"))
    observed["folders"] = sorted(entry.name for entry in profile.glob("*"))
    observed["windows"] = [
        f"{desktop.class_of(window)}: {desktop.text_of(window)}"
        + ("" if desktop.user.IsWindowVisible(window) else " (hidden)")
        for window in desktop.windows(running(folder))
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


def reason_to_start_again(observed, reasons, hurried, start):
    """Return why this start proves nothing and another is allowed, or nothing.

    Args:
        observed: What update() returned.
        reasons: Why judge() refuses it.
        hurried: Whether the click had to come before the start ended.
        start: The number of this start, from 1.
    """
    if hurried:
        if observed["timely"] or start >= HURRIED_TRIES:
            return None
        return f"not clicked during the start: try {start + 1} of {HURRIED_TRIES}"
    if not reasons or not observed["crash"]:
        return None
    print(f"  the published version crashed: {observed['crash']}", flush=True)
    return f"started again: {start + 1} of {CRASH_STARTS}" if start < CRASH_STARTS else None


def attempt(name, archive, offered, home, hurried):
    """Update one application in its own folder and report it.

    Returns:
        What was observed, and the reasons it is refused.
    """
    print(f"{name} ({archive.name})", flush=True)
    try:
        observed = update(archive, offered, home, hurried)
    finally:
        stop(home)
        clear_registry(disposable=True)
    print(f"  {json.dumps(observed)}", flush=True)
    return observed, judge(observed)


def run(application, output, disposable):
    """Prove every chosen published release, and this build itself, against this build."""
    clear_registry(disposable)
    work = output.resolve()
    offered = work / "offered"
    offered.mkdir(parents=True)
    current = work / "current" / CURRENT_EXE
    current.parent.mkdir()
    current.write_bytes(application.read_bytes() + INSTALLED_MARK)
    for name in ARCHIVES:
        shutil.copyfile(application, offered / name)
    prepare_github(work, ARCHIVES)
    undo = trust(work)
    failures = 0
    try:
        serve(work)
        chosen = json.loads((work / "chosen.json").read_text(encoding="utf-8"))
        proofs = [
            (entry["tag"], work / "published" / entry["tag"] / entry["archive"], False)
            for entry in chosen
        ]
        for name, archive, hurried in [*proofs, ("this build, clicked early", current, True)]:
            home = work / "homes" / archive.parent.name
            observed, reasons = attempt(name, archive, offered / CURRENT_EXE, home, hurried)
            start = 1
            while again := reason_to_start_again(observed, reasons, hurried, start):
                start += 1
                print(f"  {again}", flush=True)
                home = work / "homes" / f"{archive.parent.name}-{start}"
                observed, reasons = attempt(name, archive, offered / CURRENT_EXE, home, hurried)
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
