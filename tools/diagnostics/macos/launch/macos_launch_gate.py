#!/usr/bin/env python3
# tools/diagnostics/macos/launch/macos_launch_gate.py
"""Launch an installed Ergoptia.app over one realistic user state and judge it.

Three packaged-app launch failures escaped a green CI because every smoke test
started from a pristine runner: an arm64-only launcher, a legacy tilde value in
paths.toml, and a configuration folder reached through a symbolic link. Each
scenario below rebuilds one state a real user can have before the application
starts, then applies the same machine-checked verdict:

1. the native launcher acknowledged the Lua logger configuration;
2. launcher.log carries no FATAL line;
3. the driver log appears in the configured logs folder (~/Library/Logs/
   Ergopti, or LogsDirPath) with a completed startup marker and no ERROR line;
4. both exact processes are still alive after the observation window;
5. a normal application Quit ends both processes within a bounded time.

Hosted runners cannot grant Accessibility without interactive approval. A state
that contains config.toml boots completely all the same, its event taps waiting
for the grant. Every other healthy scenario omits config.toml and completes at
the first-run wizard, which sits after config-path resolution, the logger
handshake, and the factory-reset recovery that all of these user states exercise.

v0.0.0-dev.128 passed every such scenario and still vanished on a real Mac
with a completed config.toml: the post-onboarding boot died after the logger
handshake, and the launcher took Hammerspoon's exit status 0 for a Quit. The
configured_symlink scenario rebuilds that user (completed config.toml in a
symlinked, Git-versioned folder). Without the runner's Accessibility the boot
must complete and the application keep running, never exit: a user whose grant
went stale with a new build was otherwise told to relaunch into the same
refusal, then had an app that did nothing until the grant. plain_open launches the way
a double-click does, without `open -n`.

symlinked_applications, spaced_accented_path and translocated launch the same
installed bundle from another location (macos_app_relocation.py): through a
linked application folder, from a folder named with a space and an accent, and
from an App Translocation mount. The exact-path launcher helper proof of
keyboard/adapters/karabiner/lease_helper.lua compares paths derived from the bundle path
macOS reports, so every healthy scenario must log that the helper resolved to
the launcher it actually runs, and none may log its refusal.

karabiner_config uses the real packaged Hammerspoon JSON runtime and production
build, merge and conditional file publication owners for eight preset/switch
vectors. It preserves personal rules and restores the exact private source
bytes. It never initializes a remap lease, registers a guardian, installs a
Karabiner driver or publishes an active configuration to the user's file.
This qualifies private file generation, not live driver activation.

clean and karabiner_config also qualify the installed native runtime without
any Automation consent, because hosted runners leave every consent request
unanswered and an osascript transport there only ever timed out:

1. the first AppleEvent the gate sends to the launched runtime comes from the
   owned C sender with kAEDoNotPromptForUserConsent and kAENeverInteract, and
   must answer exactly errAEEventWouldRequireUserConsent (-1744): the kernel-PID
   target is addressable and delivery reaches the consent step, which nobody is
   asked to answer;
2. the managed boot journal must report the runtime's scripting getter as
   allowed=true with a callable bridge, matching HSAppleScriptEnabledKey;
3. once the managed launch has quit, the startup-file bootstrap
   (hs_native_bootstrap_probe.py) runs the delayed-timer feature (clean), or the
   Karabiner build/merge and Script SDK/participant features (karabiner_config),
   on fresh exact owners of the same verified installed product. Every feature
   runs whatever failed before it.

A source-bound deferral receipt defers only the AppleEvent boundary of item 1.

`--print-matrix {ci,release}` prints the scenario list of one gate profile as
the GitHub Actions output line that feeds the workflow matrix. It takes no
other argument and runs on any host, because it launches nothing.
"""

import argparse
import datetime
import gzip
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import time
import uuid

import macos_app_dirs as app_dirs
import macos_app_relocation as relocation
import macos_engine

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hammerspoon"))

from hs_delayed_timer_probe import (
    AppleScriptPreference,
    INSTALLED_EXECUTABLE,
    validate_summary,
)
from hs_karabiner_config_probe import validate_summary as validate_karabiner_summary
from hs_native_bootstrap_probe import (
    NativeStartupBootstrap,
    bounded_refusal,
    installed_product,
    CONTRACT as BOOTSTRAP_CONTRACT,
    QUALIFICATION as BOOTSTRAP_QUALIFICATION,
)
from hs_script_scope_probe import require_summary

READY_MARKER = "Onboarding wizard opened."
# The configured boot completes on a runner without Accessibility: only the
# event taps wait for the grant (keyboard/adapters/event_tap_gate.lua).
BOOT_COMPLETE_MARKER = "Hammerspoon boot SUCCESSFUL."
# The launcher's own fatal line; the Lua runtime writes "... FATAL at boot stage".
LAUNCHER_FATAL = "FATAL:"
LUA_FATAL = "FATAL at boot stage"
# FATAL as a word, not inside an identifier such as ERGOPTI_FATAL_REPORT_FILE,
# which the boot log names when it lists the launcher environment.
FATAL_WORD = re.compile(r"(?<![A-Za-z0-9_])FATAL(?![A-Za-z0-9_])")
# The default logs folder: launcher.log, the fallback boot log and, without a
# LogsDirPath override, the driver's own logs (_shared/core/fs/data/paths/app_dirs.toml).
LOGS_RELATIVE = app_dirs.LOGS_RELATIVE
LAUNCHER_LOG_NAME = app_dirs.LAUNCHER_LOG_NAME
FALLBACK_BOOT_LOG_NAME = app_dirs.BOOT_JOURNAL_NAME
CONFIG_TEMPLATE = (
    Path(__file__).resolve().parents[4] / "apps/ergoptia/src/macos/_generated/config_template.toml"
)
CONFIGURED_MARKER = "embedded Hammerspoon bootstrap logger configured"
# init.lua's boot note of the exact-path launcher helper proof (MLC-005).
HELPER_RESOLVED = re.compile(r"Launcher helper resolved: ([/~].+)\.$")
HELPER_REFUSED = "Launcher helper refused:"
# How long the gate waits for one candidate bundle's launcher to appear.
RUNNING_BUNDLE_SECONDS = 15
# The launcher copies its whole bundle first: 6 s on an Intel runner (run 51520535953).
OWN_COPY_SECONDS = 45
STARTUP_TIMEOUT_SECONDS = 90
ALIVE_WINDOW_SECONDS = 15
QUIT_TIMEOUT_SECONDS = 10
HS_DOMAIN = "fr.ergopti.ergoptia.hammerspoon"
# The personal files an older release shipped, by their path under its app
# root. The seed tag predates the move of that root (static/ergopti_plus became
# apps/ergoptia), so the full path is read from the tag's own tree, never
# spelled in today's layout.
OLD_PERSONAL_SHORTCUTS = "macos/lib/personal_shortcuts.lua"
OLD_PERSONAL_INFO = "shared/config_schema/examples/personal_info.example.toml"
# Values an older release stored under its unprefixed preference keys.
LEGACY_SETTINGS = (
    ("i18n_locale", "-string", "fr"),
    ("llm.enabled", "-bool", "false"),
    ("llm_backend", "-string", "mlx"),
    ("llm_max_words", "-int", "20"),
    ("magickey_repeat_enabled", "-bool", "true"),
    ("ergopti_menubar_logo_variant", "-string", "default"),
)
SCENARIOS = (
    "clean",
    "karabiner_config",
    "upgraded",
    "source_logs",
    "symlink_config",
    "symlink_config_documents",
    "symlink_hammerspoon",
    "symlink_logs",
    "symlink_logs_dir",
    "tilde_paths",
    "dangling_logs",
    "configured_symlink",
    "plain_open",
    *relocation.SCENARIOS,
)
# The pull-request and plain-push gate has always launched every scenario but
# these two on one runner. Each repeats a state that a CI scenario already
# seeds (source-run logs: symlink_logs; a symlinked configuration root:
# symlink_config), so they stay with the release gate, which launches every
# scenario on Apple silicon and Intel. A new scenario joins both profiles.
RELEASE_ONLY_SCENARIOS = ("source_logs", "symlink_config_documents")
# The one source of the launch-gate matrix: ci-macos.yml reads a profile
# through --print-matrix instead of repeating scenario names.
PROFILES = {
    "ci": tuple(name for name in SCENARIOS if name not in RELEASE_ONLY_SCENARIOS),
    "release": SCENARIOS,
}
# Scenarios launched like a Finder double-click instead of `open -n`.
PLAIN_OPEN_SCENARIOS = {"plain_open"}
# A state that must be refused, and the launcher text that proves the refusal
# names the folder and its reason instead of a bare child exit code.
EXPECTED_REFUSALS = {
    "dangling_logs": (f"gitcfg/{app_dirs.FOLDER_NAME}", "symbolic link"),
}
# The completed-startup marker of a scenario that does not reach the wizard.
READY_MARKERS = {
    "configured_symlink": BOOT_COMPLETE_MARKER,
}


# The startup-file features each native scenario requires, in execution order.
NATIVE_FEATURES = {
    "clean": ("delayed_timer",),
    "karabiner_config": ("karabiner_config", "script_scope"),
}
# The evidence key desktop-ci-evidence.cjs reads for each scenario's feature proof.
FEATURE_PROOF_KEYS = {
    "clean": "native_delayed_timer",
    "karabiner_config": "native_karabiner_config",
}
CONSENT_SENDER_SOURCE = (
    Path(__file__).resolve().parents[1] / "apple-events/native_appleevent_probe_sender.c"
)
CONSENT_CONTRACT = "hs.appleevent.consent-boundary"
# The sender mode whose only admitted outcome is errAEEventWouldRequireUserConsent.
CONSENT_SENDER_MODE = "consent-required"
CONSENT_REQUIRED_STATUS = -1744
CONSENT_EXPECTED_STDOUT = f"native_appleevent_status={CONSENT_REQUIRED_STATUS}\n"
CONSENT_BUILD_TIMEOUT_SECONDS = 180
# A no-prompt send answers at once; the bound only catches a wedged sender.
CONSENT_SEND_TIMEOUT_SECONDS = 30
CONSENT_DIAGNOSTIC_LIMIT = 4000
# core/logger/adapters/boot_journal.lua writes this line before onboarding can defer boot.
SCRIPTING_STATE = re.compile(
    r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \[INFO\] \[init\] Native scripting server: "
    r"pid=(\d+); getter=(\w+); allowed=(\w+); bridge=(\w+); "
    r"handler_registration=unobserved; handler_entry=unobserved\."
)
# The gate writes HSAppleScriptEnabledKey=true before launch.
EXPECTED_SCRIPTING_STATE = ("boolean", "true", "callable")


def ready_marker(scenario):
    """Return the driver-log line that proves this scenario's startup completed."""
    return READY_MARKERS.get(scenario, READY_MARKER)


# ===================================
# ===================================
# ======= 1/ User state seeding =====
# ===================================
# ===================================


def git_show(revision, path):
    """Return one historical file exactly as an older release shipped it."""
    return subprocess.run(
        ["git", "show", f"{revision}:{path}"], capture_output=True, text=True, check=True
    ).stdout


def seed_path(revision, app_path):
    """Return the one path of the revision's tree that is app_path under its app root.

    Raises ValueError when the revision holds no such file or more than one.
    """
    names = subprocess.run(
        ["git", "ls-tree", "-r", "--name-only", revision],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.splitlines()
    matches = [name for name in names if name.endswith("/" + app_path)]
    if len(matches) != 1:
        raise ValueError(f"{revision} holds {len(matches)} file(s) at */{app_path}: {matches}")
    return matches[0]


def git_show_seed(revision, app_path):
    """Return one personal file as the release of the revision shipped it, at its own path."""
    return git_show(revision, seed_path(revision, app_path))


def extract_lua_template(source):
    """Extract the long-string starter an older release wrote for the user."""
    start = source.index("local TEMPLATE = [[\n") + len("local TEMPLATE = [[\n")
    return source[start : source.index("\n]]", start) + 1]


def write_source_run_logs(logs, today):
    """Leave the files a source-tree driver writes with plain Lua io (0644, no lock)."""
    logs.mkdir(parents=True, exist_ok=True)
    (logs / f"Ergoptia_{today}.log").write_text(
        "\n===== source driver session =====\n2026-01-01 [INFO] [init] source run\n",
        encoding="utf-8",
    )
    (logs / f"Ergoptia_errors_{today}.log").write_text("", encoding="utf-8")
    # A topical sub-file an older release wrote; the retention sweep retires it.
    (logs / "ErgoptiPlus_gestures.log").write_text("source topical line\n", encoding="utf-8")
    (logs / "Ergoptia_2020-01-01.log").write_text("stale dated archive\n", encoding="utf-8")
    for entry in logs.iterdir():
        entry.chmod(0o644)


def seed_personal_files(config_dir, seed_tag):
    """Write the personal files an older release left, but never config.toml."""
    driver = config_dir / "hammerspoon"
    driver.mkdir(parents=True, exist_ok=True)
    if seed_tag:
        (driver / "personal_shortcuts.lua").write_text(
            extract_lua_template(git_show_seed(seed_tag, OLD_PERSONAL_SHORTCUTS)),
            encoding="utf-8",
        )
        (config_dir / "personal_info.toml").write_text(
            git_show_seed(seed_tag, OLD_PERSONAL_INFO), encoding="utf-8"
        )
    (config_dir / "wrap_symbols.toml").write_text("", encoding="utf-8")


def logs_folder(home):
    """Return the default logs folder, which launcher.log never leaves."""
    return home / LOGS_RELATIVE


def write_paths_toml(home, value=None, logs_value=None):
    """Write the launcher-managed bootstrap file; with only the configuration
    folder given, exactly as older releases did."""
    managed = home / app_dirs.PATHS_FILE_RELATIVE
    managed.parent.mkdir(parents=True, exist_ok=True)
    text = (
        "# Custom paths — auto-generated by ErgoptiPlus.\n"
        "# Edit this file to point to your personal configuration folder.\n"
        f"# If absent or commented out, files are looked up in: {home}/{app_dirs.CONFIG_RELATIVE}/\n\n"
    )
    if value is not None:
        text += f'ConfigDirPath = "{value}"\n'
    if logs_value is not None:
        text += f'LogsDirPath = "{logs_value}"\n'
    managed.write_text(text, encoding="utf-8")
    return managed


def seed(scenario, home, seed_tag, today):
    """Create one user state and return what the verdict needs to know about it."""
    default = home / app_dirs.CONFIG_RELATIVE
    repo = home / "gitcfg"
    state = {"config_dir": default, "logs_dir": logs_folder(home), "symlinks": []}

    def link(path, target):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to(target, target_is_directory=True)
        state["symlinks"].append(str(path))

    # A relocation moves only the bundle (macos_app_relocation.py); the user's
    # own state stays the clean one so the launch proves the location alone.
    if scenario in ("clean", "plain_open", "karabiner_config", *relocation.SCENARIOS):
        return state
    if scenario == "upgraded":
        seed_personal_files(default, seed_tag)
        for key, kind, value in LEGACY_SETTINGS:
            subprocess.run(["defaults", "write", HS_DOMAIN, key, kind, value], check=True)
    elif scenario == "source_logs":
        # A source-tree run leaves 0644 files without locks in the default folder.
        seed_personal_files(default, seed_tag)
        write_source_run_logs(logs_folder(home), today)
    elif scenario == "symlink_config":
        # A versioned folder where logs/ is gitignored and therefore absent.
        seed_personal_files(repo / "ergopti_plus", seed_tag)
        link(default, repo / "ergopti_plus")
    elif scenario == "symlink_config_documents":
        target = home / "Documents/GitHub/config/ergopti_plus"
        seed_personal_files(target, seed_tag)
        write_source_run_logs(target / "hammerspoon/logs", today)
        link(default, target)
    elif scenario == "symlink_hammerspoon":
        seed_personal_files(default, seed_tag)
        repo.mkdir(parents=True, exist_ok=True)
        shutil.move(str(default / "hammerspoon"), str(repo / "hammerspoon"))
        link(default / "hammerspoon", repo / "hammerspoon")
    elif scenario == "symlink_logs":
        # The legacy logs folder, versioned through a link: logs no longer go
        # there, and the application must leave the user's link alone.
        seed_personal_files(default, seed_tag)
        write_source_run_logs(repo / "logs", today)
        link(default / "hammerspoon/logs", repo / "logs")
    elif scenario == "symlink_logs_dir":
        # LogsDirPath names a folder the user picked, reached through a link:
        # the logs go to an application subfolder inside the link's target,
        # and the picked folder keeps its own permissions.
        seed_personal_files(default, seed_tag)
        target = repo / "synced-logs"
        target.mkdir(parents=True, exist_ok=True)
        target.chmod(0o755)
        link(home / "SyncedLogs", target)
        state["paths_toml"] = write_paths_toml(home, logs_value=f"{home}/SyncedLogs")
        state["logs_dir"] = home / "SyncedLogs" / app_dirs.FOLDER_NAME
        state["foreign_folder"] = (target, 0o755)
    elif scenario == "tilde_paths":
        seed_personal_files(repo / "ergopti_plus", seed_tag)
        state["config_dir"] = repo / "ergopti_plus"
        state["paths_toml"] = write_paths_toml(home, "~/gitcfg/ergopti_plus/")
    elif scenario == "configured_symlink":
        # The reporting user: a Git-versioned folder that already holds a
        # completed config.toml, so the wizard is skipped and boot continues.
        target = home / "Documents/GitHub/config/ergopti_plus"
        seed_personal_files(target, seed_tag)
        # The driver reads <config dir>/hammerspoon/config.toml, not the root.
        shutil.copyfile(CONFIG_TEMPLATE, target / "hammerspoon/config.toml")
        link(default, target)
    elif scenario == "dangling_logs":
        # LogsDirPath names the application folder through a link to nothing.
        seed_personal_files(default, seed_tag)
        link(repo / app_dirs.FOLDER_NAME, repo / "missing-logs")
        state["paths_toml"] = write_paths_toml(
            home, logs_value=f"{home}/gitcfg/{app_dirs.FOLDER_NAME}"
        )
    else:
        raise RuntimeError(f"Unknown scenario {scenario!r}")
    return state


# ===================================
# ===================================
# ======= 2/ Verdict ================
# ===================================
# ===================================


def validate_consent_boundary(receipt, pid):
    """Require the sender's exact -1744 answer from the launched runtime's PID."""
    fields = {"schema_version", "contract", "mode", "pid", "executable", "exit_status"}
    fields |= {"stdout", "stderr"}
    if not isinstance(receipt, dict) or set(receipt) != fields:
        raise ValueError("the consent boundary receipt is incomplete")
    if (
        receipt["schema_version"] != 1
        or receipt["contract"] != CONSENT_CONTRACT
        or receipt["mode"] != CONSENT_SENDER_MODE
        or type(pid) is not int
        or type(receipt["pid"]) is not int
        or receipt["pid"] != pid
        or receipt["executable"] != INSTALLED_EXECUTABLE
    ):
        raise ValueError("the consent boundary receipt does not name the launched runtime")
    if (
        receipt["exit_status"] != 0
        or receipt["stdout"] != CONSENT_EXPECTED_STDOUT
        or receipt["stderr"] != ""
    ):
        answer = str(receipt["stdout"]).strip().splitlines()
        raise ValueError(
            f"the no-prompt send did not stop at the consent step (status {CONSENT_REQUIRED_STATUS} "
            f"expected): exit {receipt['exit_status']}, " + (answer[0] if answer else "no status")
        )
    return receipt


def scripting_state_failures(boot_log, pid):
    """Require the launched runtime's journaled scripting getter to match its preference."""
    rows = []
    for line in boot_log.splitlines():
        match = SCRIPTING_STATE.fullmatch(line)
        if match and type(pid) is int and match[1] == str(pid):
            rows.append(match.groups()[1:])
    if len(rows) != 1:
        return ["the boot journal has no single native scripting state for the launched runtime"]
    if rows[0] != EXPECTED_SCRIPTING_STATE:
        getter, allowed, bridge = rows[0]
        return [
            "the native scripting state does not reflect HSAppleScriptEnabledKey=true: "
            f"getter={getter}; allowed={allowed}; bridge={bridge}"
        ]
    return []


def native_failures(scenario, observation, defer_transport):
    """Judge the consent-free AppleEvent boundary and every startup-file feature."""
    failures = []
    product = observation.get("installed_product")
    if observation.get("installed_product_error"):
        failures.append(
            "the installed native product was not verified: "
            + observation["installed_product_error"]
        )
    elif not isinstance(product, dict):
        failures.append("the installed native product was never verified")
    if observation.get("native_scripting_preference_error"):
        failures.append(
            "the native scripting preference owner failed: "
            + observation["native_scripting_preference_error"]
        )
    failures.extend(
        scripting_state_failures(
            observation.get("boot_log", ""), observation.get("native_child_pid")
        )
    )
    if not defer_transport:
        if observation.get("appleevent_consent_boundary_error"):
            failures.append(
                "the consent-free AppleEvent boundary probe failed: "
                + observation["appleevent_consent_boundary_error"]
            )
        else:
            try:
                validate_consent_boundary(
                    observation.get("appleevent_consent_boundary"),
                    observation.get("native_child_pid"),
                )
            except ValueError as error:
                failures.append(
                    f"the consent-free AppleEvent boundary proof is incomplete: {error}"
                )
    bootstrap = observation.get("native_startup_bootstrap")
    if observation.get("native_startup_bootstrap_error"):
        failures.append(
            "the native startup-file bootstrap failed: "
            + observation["native_startup_bootstrap_error"]
        )
    elif not isinstance(bootstrap, dict) or bootstrap.get("installed_product") != product:
        failures.append("the native startup-file bootstrap is not bound to the verified product")
    if scenario == "clean":
        try:
            validate_summary(observation.get("native_delayed_timer"))
        except ValueError as error:
            failures.append(f"the native delayed-timer proof is incomplete: {error}")
        return failures
    try:
        validate_karabiner_summary(observation.get("native_karabiner_config"))
    except ValueError as error:
        failures.append(f"the native Karabiner build/merge proof is incomplete: {error}")
    script = observation.get("native_script_scope")
    refusal = observation.get("native_script_scope_error")
    if not refusal:
        try:
            require_summary(
                script, INSTALLED_EXECUTABLE, HS_DOMAIN, BOOTSTRAP_CONTRACT, BOOTSTRAP_QUALIFICATION
            )
            if script["installed_product"] != product:
                raise ValueError("the Script owner observed another installed product")
        except ValueError as error:
            refusal = str(error)
    if refusal:
        failures.append("Required native Script SDK/participant qualification refused: " + refusal)
    return failures


def evaluate(scenario, observation, *, defer_native=False):
    """Return every failed criterion for one scenario; an empty list is a pass.

    defer_native names a source-bound deferral receipt. It defers only the
    consent-free AppleEvent boundary; every startup-file feature stays required.
    """
    failures = []
    if scenario in NATIVE_FEATURES:
        failures.extend(native_failures(scenario, observation, defer_native))
    launcher = observation.get("launcher_log", "")
    fatal = [line for line in launcher.splitlines() if FATAL_WORD.search(line)]
    expected = EXPECTED_REFUSALS.get(scenario)
    if expected is not None:
        launcher_fatal = [line for line in fatal if LAUNCHER_FATAL in line]
        if not launcher_fatal:
            failures.append("the refused state produced no FATAL launcher diagnostic")
        elif not all(part in launcher_fatal[-1] for part in expected):
            failures.append(
                f"the FATAL diagnostic does not name {expected!r}: {launcher_fatal[-1]}"
            )
        if LUA_FATAL not in observation.get("boot_log", ""):
            failures.append("the fatal abort never reached the fallback boot log")
        if observation.get("alive_after_window"):
            failures.append("the application kept running over a refused state")
        return failures

    if CONFIGURED_MARKER not in launcher:
        failures.append("the launcher never acknowledged the Lua logger configuration")
    if fatal:
        failures.append("launcher.log carries a FATAL line: " + fatal[-1])
    driver_log = observation.get("driver_log", "")
    if not driver_log:
        failures.append("no driver log appeared under the configured logs folder")
    elif ready_marker(scenario) not in driver_log:
        failures.append("the driver log has no completed startup marker")
    errors = [line for line in driver_log.splitlines() if "[ERROR]" in line]
    if errors:
        failures.append("the driver logged an ERROR: " + errors[0])
    failures.extend(helper_failures(observation))
    if not observation.get("alive_after_window"):
        failures.append(
            "the launcher and embedded Hammerspoon did not both survive the observation window"
        )
    if observation.get("quit_seconds") is None:
        failures.append(
            f"Quit did not end both processes within {QUIT_TIMEOUT_SECONDS} s"
            + quit_evidence_detail(observation.get("quit_evidence"))
        )
    for problem in observation.get("state_problems", []):
        failures.append(problem)
    return failures


def helper_failures(observation):
    """Require the boot note that the launcher helper resolved to a running launcher."""
    driver_log = observation.get("driver_log", "")
    refused = [line for line in driver_log.splitlines() if HELPER_REFUSED in line]
    if refused:
        return ["the exact-path launcher helper was refused: " + refused[0]]
    resolved = [
        match.group(1)
        for match in (HELPER_RESOLVED.search(line) for line in driver_log.splitlines())
        if match
    ]
    if len(resolved) != 1:
        return [f"the driver log holds {len(resolved)} launcher helper resolutions, not one"]
    expected = observation.get("launcher_helpers", [])
    # The driver logs the path macOS reports, in its decomposed spelling.
    if not any(relocation.same_path_text(resolved[0], spelling) for spelling in expected):
        return [f"the launcher helper resolved to {resolved[0]}, not one of {expected}"]
    return []


def helper_spellings(executables, home):
    """Each launcher path as logged: raw, or with the home folder redacted to "~"."""
    spellings = []
    for executable in executables:
        text = str(executable)
        spellings.append(text)
        if text.startswith(str(home) + "/"):
            spellings.append("~" + text[len(str(home)) :])
    return spellings


def running_bundle(find, timeout=RUNNING_BUNDLE_SECONDS, sleep=time.sleep):
    """Return the bundle `find` sees in the process table, or None after the timeout."""
    deadline = time.monotonic() + timeout
    while True:
        table = subprocess.run(
            ["ps", "-axo", "pid=,command="], capture_output=True, text=True, check=True
        ).stdout
        bundle = find(table)
        if bundle is not None:
            return bundle
        if time.monotonic() >= deadline:
            return None
        sleep(0.25)


def quit_evidence_detail(evidence):
    """Name the processes that outlived Quit and when the others left; empty without evidence."""
    if not evidence or "survivors" not in evidence:
        return ""
    gone = ", ".join(
        f"{name} left after {seconds} s" for name, seconds in evidence["exits"].items()
    )
    still = ", ".join(evidence["survivors"]) or "none by the final check"
    answer = "; the Quit AppleEvent was never answered" if evidence.get("unanswered") else ""
    return f" (still running: {still}" + (f"; {gone}" if gone else "") + answer + ")"


def check_state(scenario, state, home):
    """Report user-state damage the application must never cause."""
    problems = []
    for path in state["symlinks"]:
        if not Path(path).is_symlink():
            problems.append(f"the user's symbolic link {path} was replaced")
    if scenario == "tilde_paths":
        text = state["paths_toml"].read_text(encoding="utf-8")
        if f'ConfigDirPath = "{home}/gitcfg/ergopti_plus/"' not in text:
            problems.append("the legacy tilde ConfigDirPath was not persisted as an absolute path")
    foreign = state.get("foreign_folder")
    if foreign is not None:
        folder, mode = foreign
        if (folder.stat().st_mode & 0o777) != mode:
            problems.append(f"the folder {folder} the user picked lost its permissions")
    return problems


# ===================================
# ===================================
# ======= 3/ Launch and observe =====
# ===================================
# ===================================


def processes(executable):
    """Resolve only the exact executable command belonging to this fixture."""
    result = subprocess.run(
        ["ps", "-axo", "pid=,command="], capture_output=True, text=True, check=True
    )
    found = []
    for line in result.stdout.splitlines():
        parts = line.strip().split(None, 1)
        # ps(1) spells an accented path decomposed, as macOS reports it.
        if len(parts) == 2 and relocation.same_path_text(parts[1], executable):
            found.append(int(parts[0]))
    return found


def read_text(path):
    """Read one diagnostic file, tolerating its absence."""
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def driver_logs(state):
    """Return the unified driver log text under the configured logs folder."""
    logs = state["logs_dir"]
    try:
        files = sorted(
            p
            for p in logs.glob("Ergoptia_*.log")
            if not p.name.startswith("Ergoptia_errors_")
            and p.name[len("Ergoptia_") : len("Ergoptia_") + 1].isdigit()
        )
    except OSError:
        return ""
    return "\n".join(read_text(p) for p in files)


def quit_application(bundle_id, executables, evidence=None):
    """Send the ordinary application Quit and time both processes' exit.

    When evidence is a dict it receives "exits" (seconds at which each executable
    was first seen gone) and, on a timeout, "survivors" (those still running), so
    a slow Quit names which process held it instead of only that the budget ended.
    """
    started = time.monotonic()
    exits = {}
    if evidence is not None:
        evidence["exits"] = exits
    try:
        subprocess.run(
            ["osascript", "-e", f'tell application id "{bundle_id}" to quit'],
            capture_output=True,
            text=True,
            timeout=QUIT_TIMEOUT_SECONDS,
        )
    except subprocess.TimeoutExpired:
        # An application that never answers the AppleEvent is a different failure from
        # one that answers and then lingers; record which, and keep timing the exits.
        if evidence is not None:
            evidence["unanswered"] = True
    while time.monotonic() - started < QUIT_TIMEOUT_SECONDS:
        alive = [executable for executable in executables if processes(executable)]
        for executable in executables:
            if executable not in alive:
                exits.setdefault(Path(executable).name, round(time.monotonic() - started, 3))
        if not alive:
            return round(time.monotonic() - started, 3)
        time.sleep(0.25)
    if evidence is not None:
        evidence["survivors"] = [
            Path(executable).name for executable in executables if processes(executable)
        ]
    return None


def collect_owned_windows(output, executables):
    """Inspect owned live application PIDs; unavailable UI is diagnostic evidence.

    Window inspection needs Accessibility, which hosted runners cannot grant.
    It is independent of the five required application launch criteria. A
    refused query cannot prove that the application's windows are absent.
    """
    if not executables:
        raise ValueError("Owned window collection requires exact executable identities")
    deadline = time.monotonic() + 30
    owners = [{"executable": str(path), "pids": processes(path)} for path in executables]
    observations = []
    for owner in owners:
        for pid in owner["pids"]:
            row = {"pid": pid, "executable": owner["executable"], "status": "unavailable"}
            observations.append(row)
            try:
                if pid not in processes(Path(owner["executable"])):
                    row["cause"] = "Owned process exited before its window query"
                    continue
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Owned window collection exhausted its 30 s budget")
                # Bind the process before extracting properties: `whose` on
                # {name, window names} instead filters the materialized lists.
                script = (
                    'tell application "System Events"\n'
                    f"set ownedProcess to first process whose unix id is {pid}\n"
                    "tell ownedProcess\n"
                    "set ownedName to name\n"
                    "set ownedWindowTitles to name of every window\n"
                    "end tell\n"
                    "return {ownedName, ownedWindowTitles}\n"
                    "end tell"
                )
                result = subprocess.run(
                    ["osascript", "-e", script],
                    capture_output=True,
                    text=True,
                    timeout=remaining,
                )
                row.update(
                    exit_status=result.returncode, stdout=result.stdout, stderr=result.stderr
                )
                if result.returncode:
                    row["cause"] = f"Owned window query refused (exit {result.returncode})"
                elif pid not in processes(Path(owner["executable"])):
                    row["cause"] = "Owned process changed before window evidence admission"
                else:
                    row["status"] = "observed"
            except (OSError, subprocess.TimeoutExpired, TimeoutError) as error:
                row["cause"] = f"{type(error).__name__}: {error}"
                if isinstance(error, subprocess.TimeoutExpired):
                    row["stdout"] = (
                        (error.stdout or b"").decode(errors="replace")
                        if isinstance(error.stdout, bytes)
                        else error.stdout or ""
                    )
                    row["stderr"] = (
                        (error.stderr or b"").decode(errors="replace")
                        if isinstance(error.stderr, bytes)
                        else error.stderr or ""
                    )
    status = (
        "not_running"
        if not observations
        else (
            "observed"
            if all(row["status"] == "observed" for row in observations)
            else "unavailable"
        )
    )
    receipt = {
        "status": status,
        "ui_qualified": status == "observed",
        "owners": owners,
        "observations": observations,
        "timeout_seconds": 30,
    }
    text = json.dumps(receipt, indent=2) + "\n"
    (output / "windows.json").write_text(text, encoding="utf-8")
    (output / "windows.txt").write_text(text, encoding="utf-8")
    return receipt


def collect_unified_logs(output, specifications):
    """Retain default-redacted bounded system logs without qualifying a native result."""
    unified_logs = []
    for filename, predicate in specifications:
        receipt = {"file": filename, "status": "unavailable"}
        unified_logs.append(receipt)
        try:
            unified = subprocess.run(
                [
                    "log",
                    "show",
                    "--style",
                    "syslog",
                    "--info",
                    "--debug",
                    "--last",
                    "4m",
                    "--predicate",
                    predicate,
                ],
                capture_output=True,
                text=True,
                timeout=120,
            )
            receipt.update(exit_status=unified.returncode, stderr=unified.stderr[-4000:])
            # The tail is a preview: verbose TCC traffic can otherwise discard
            # the initial consent request that explains a later native timeout.
            receipt.update(
                characters=len(unified.stdout),
                preview_truncated=len(unified.stdout) > 400000,
            )
            archive_file = filename + ".gz"
            with gzip.open(output / archive_file, "wt", encoding="utf-8") as handle:
                handle.write(unified.stdout)
            receipt["archive_file"] = archive_file
            (output / filename).write_text(unified.stdout[-400000:], encoding="utf-8")
            if unified.returncode == 0:
                receipt["status"] = "captured"
        except (OSError, subprocess.TimeoutExpired) as error:
            receipt["cause"] = f"{type(error).__name__}: {error}"
            try:
                (output / filename).write_text(receipt["cause"] + "\n", encoding="utf-8")
            except OSError as write_error:
                receipt["preview_error"] = f"{type(write_error).__name__}: {write_error}"
    (output / "unified-log-collection.json").write_text(
        json.dumps(unified_logs, indent=2) + "\n", encoding="utf-8"
    )
    return unified_logs


def collect_security_logs(output):
    """Observe existing CI security failures without running any trust or UI operation."""
    if sys.platform != "darwin" or os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError("Security log observation requires a disposable macOS CI runner")
    output = Path(output).resolve()
    output.mkdir(parents=True, exist_ok=False)
    return collect_unified_logs(
        output,
        (
            (
                "security-system.log",
                'process == "security" OR process == "securityd" OR process == "trustd" '
                'OR process == "authd" OR process == "SecurityAgent" '
                'OR process == "authorizationhost"',
            ),
        ),
    )


def collect(output, state, home, executables):
    """Retain every early log location and the state tree for the artifact."""
    errors = []
    for path in (
        logs_folder(home) / LAUNCHER_LOG_NAME,
        home / app_dirs.PATHS_FILE_RELATIVE,
    ):
        if path.is_file():
            shutil.copyfile(path, output / path.name)
    # Lines logged before the driver re-points its logger land in the default folder.
    for path in logs_folder(home).glob("Ergoptia_*.log"):
        if path.is_file() and not (output / path.name).exists():
            shutil.copyfile(path, output / path.name)
    logs = state["logs_dir"]
    if logs.is_dir():
        shutil.copytree(logs, output / "driver-logs")
    tree = subprocess.run(
        [
            "ls",
            "-laR",
            str(home / app_dirs.SUPPORT_RELATIVE),
            str(home / ".config"),
            str(home / "gitcfg"),
            str(home / "Documents/GitHub"),
        ],
        capture_output=True,
        text=True,
    )
    (output / "state-tree.txt").write_text(tree.stdout + tree.stderr, encoding="utf-8")
    # A screenshot remains useful even when Accessibility cannot qualify UI.
    subprocess.run(
        ["screencapture", "-x", str(output / "desktop.png")], capture_output=True, timeout=30
    )
    windows = collect_owned_windows(output, executables)
    # Application-only logs omit the system service handling an AppleEvent
    # authorization request. Keep its evidence separate on this disposable CI
    # host, with the system's default privacy redaction and the same time bound.
    unified_logs = collect_unified_logs(
        output,
        (
            (
                "unified.log",
                f'process == "Ergoptia" OR process == "{macos_engine.EXECUTABLE_NAME}"',
            ),
            (
                "appleevents-system.log",
                'process == "tccd" OR process == "appleeventsd" '
                'OR subsystem == "com.apple.TCC" OR subsystem == "com.apple.appleevents"',
            ),
        ),
    )
    for folder in (
        home / "Library/Logs/DiagnosticReports",
        Path("/Library/Logs/DiagnosticReports"),
    ):
        if folder.is_dir():
            for report in folder.iterdir():
                if report.is_file() and (
                    macos_engine.EXECUTABLE_NAME in report.name or "Ergoptia" in report.name
                ):
                    (output / "crash-reports").mkdir(exist_ok=True)
                    shutil.copyfile(report, output / "crash-reports" / report.name)
    return {"errors": errors, "windows": windows, "unified_logs": unified_logs}


def print_native_diagnostics(report):
    """Keep the consent boundary's sender output readable beyond the annotation limit."""
    receipt = report.get("appleevent_consent_boundary")
    if not isinstance(receipt, dict):
        return
    print(
        "native AppleEvent consent boundary: "
        f"exit={receipt.get('exit_status')}; expected status {CONSENT_REQUIRED_STATUS}"
    )
    for stream in ("stdout", "stderr"):
        for line in str(receipt.get(stream, "")).splitlines():
            # The prefix keeps a sender line from being parsed as a workflow command.
            print(f"native AppleEvent consent boundary {stream}: {line}")


def print_tails(output):
    """Print the relevant log tails into the job log so a red gate is readable."""
    for name in (LAUNCHER_LOG_NAME, FALLBACK_BOOT_LOG_NAME):
        text = read_text(output / name)
        if text:
            print(f"----- tail {name}")
            print("\n".join(text.splitlines()[-25:]))
    for path in (
        sorted((output / "driver-logs").glob("*.log")) if (output / "driver-logs").is_dir() else []
    ):
        print(f"----- tail driver-logs/{path.name}")
        print("\n".join(read_text(path).splitlines()[-25:]))


def launch_command(scenario, app):
    """Return how a scenario opens the application."""
    if scenario in PLAIN_OPEN_SCENARIOS:
        return ["open", str(app)]
    return ["open", "-n", str(app)]


def read_launch_qualification(receipt_path, scenario):
    """Validate the explicit CLI record before profile mutation; ambient profile is insufficient."""
    helper = Path(__file__).resolve().parents[3] / "ci/release/dev-release-qualification.cjs"
    result = subprocess.run(
        [
            "node",
            str(helper),
            "--scope",
            "macos-launch-appleevents",
            "--scenario",
            scenario,
            "--runner",
            os.environ.get("MATRIX_RUNNER", ""),
            "--validate-launch-receipt",
            str(receipt_path),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(result.stdout)


def build_consent_sender(output):
    """Compile the owned C sender; the boundary never goes through osascript or JXA."""
    root = output / "appleevent-consent"
    root.mkdir(mode=0o700)
    sender = root / "owned-appleevent-sender"
    result = subprocess.run(
        [
            "/usr/bin/xcrun",
            "--sdk",
            "macosx",
            "clang",
            "-std=c11",
            "-O2",
            "-x",
            "objective-c",
            "-fobjc-arc",
            "-framework",
            "ApplicationServices",
            "-framework",
            "Carbon",
            "-framework",
            "AppKit",
            "-framework",
            "Security",
            str(CONSENT_SENDER_SOURCE),
            "-o",
            str(sender),
        ],
        capture_output=True,
        text=True,
        timeout=CONSENT_BUILD_TIMEOUT_SECONDS,
    )
    if result.returncode or not sender.is_file():
        raise RuntimeError(
            "The owned AppleEvent sender did not compile: "
            + result.stderr[-CONSENT_DIAGNOSTIC_LIMIT:]
        )
    return sender


def observe_consent_boundary(sender, pid, executable):
    """Send one no-prompt event to the exact runtime PID and keep the sender's answer."""
    if processes(executable) != [pid]:
        raise RuntimeError("The consent boundary target is not the launcher's exact live runtime")
    result = subprocess.run(
        [str(sender), str(pid), str(uuid.uuid4()), CONSENT_SENDER_MODE],
        cwd=str(sender.parent),
        capture_output=True,
        text=True,
        timeout=CONSENT_SEND_TIMEOUT_SECONDS,
    )
    if processes(executable) != [pid]:
        raise RuntimeError("The consent boundary target changed during the send")
    return {
        "schema_version": 1,
        "contract": CONSENT_CONTRACT,
        "mode": CONSENT_SENDER_MODE,
        "pid": pid,
        "executable": INSTALLED_EXECUTABLE,
        "exit_status": result.returncode,
        "stdout": result.stdout[-CONSENT_DIAGNOSTIC_LIMIT:],
        "stderr": result.stderr[-CONSENT_DIAGNOSTIC_LIMIT:],
    }


def feature_proof(summary):
    """Project a startup-file summary into the evidence record's feature proof."""
    measurement = summary.get("measurement") if isinstance(summary, dict) else None
    if not isinstance(measurement, dict):
        return None
    restored = summary.get("process_retired") is True and summary.get("preference_restored") is True
    return dict(measurement, preference_restored=restored)


def qualify_native_features(app, output, scenario, executables, preference_settled):
    """Run every required startup-file feature on a fresh exact owner, in order.

    Each feature runs whatever failed before it: an earlier refusal must never
    turn a later required qualification into an unexecuted pass. Live managed
    processes or an unrestored scripting key still refuse, as recorded failures.
    """
    results = {}
    for feature in NATIVE_FEATURES[scenario]:
        key = "native_script_scope" if feature == "script_scope" else "native_startup_bootstrap"
        try:
            if not preference_settled or any(processes(path) for path in executables):
                raise RuntimeError("Managed launch owner debt refuses the native startup bootstrap")
            results[key] = NativeStartupBootstrap(app, output, HS_DOMAIN, processes).observe(
                feature
            )
        except Exception as error:
            results[key + "_error"] = bounded_refusal(error)
    return results


def run(app, output, scenario, seed_tag, qualification_receipt=None):
    """Seed one state, launch the application, and return the complete report."""
    qualification = (
        read_launch_qualification(qualification_receipt, scenario)
        if qualification_receipt is not None
        else None
    )
    defer_transport = qualification is not None
    home = Path.home()
    launcher = app / "Contents/MacOS/Ergoptia"
    child = macos_engine.engine_executable(app)
    if not launcher.is_file() or not child.is_file():
        raise RuntimeError("Installed application is missing its executables")
    launcher_log = logs_folder(home) / LAUNCHER_LOG_NAME
    if launcher_log.exists() or processes(launcher) or processes(child):
        raise RuntimeError("The launch gate requires a fresh runner")
    with (app / "Contents/Info.plist").open("rb") as handle:
        bundle_id = plistlib.load(handle)["CFBundleIdentifier"]
    arch = subprocess.run(["uname", "-m"], capture_output=True, text=True).stdout.strip()
    report = {"scenario": scenario, "machine": arch, "samples": []}
    if defer_transport:
        report["qualification"] = qualification
        report["native_qualified"] = False
    state = seed(scenario, home, seed_tag, datetime.date.today().isoformat())
    observation = {}
    diagnostic_errors = []
    moved = None
    opened = app
    candidates = [app]
    if scenario in relocation.SCENARIOS:
        moved = relocation.Relocation(scenario, app, home)
        try:
            opened = moved.enter()
        except Exception:
            # A half-entered location must not outlive the scenario that made it.
            moved.leave()
            raise
        candidates = moved.candidates(opened)
        report["opened_bundle"] = str(opened)
        launcher = opened / "Contents/MacOS/Ergoptia"
        child = macos_engine.engine_executable(opened)
    observation["launcher_helpers"] = helper_spellings(
        [bundle / "Contents/MacOS/Ergoptia" for bundle in candidates], home
    )
    started = time.monotonic()
    native = scenario in NATIVE_FEATURES
    scripting = AppleScriptPreference(HS_DOMAIN) if native else None
    preference_settled = not native
    sender = None
    if native:
        try:
            observation["installed_product"] = installed_product(app, HS_DOMAIN)
        except Exception as error:
            observation["installed_product_error"] = bounded_refusal(error)
        try:
            sender = build_consent_sender(output)
        except Exception as error:
            observation["appleevent_consent_boundary_error"] = bounded_refusal(error)
        try:
            # The journaled getter must then read true, not a constant default.
            scripting.enable()
        except Exception as error:
            observation["native_scripting_preference_error"] = bounded_refusal(error)
    try:
        result = subprocess.run(
            launch_command(scenario, opened), capture_output=True, text=True, timeout=15
        )
        report["open"] = {"code": result.returncode, "stderr": result.stderr}
        if moved is not None:
            # macOS may run the bundle as opened, at its resolved path or from a
            # translocation mount; follow the one that runs, so every later
            # check names the real processes and the helper path they export.
            bundle = running_bundle(lambda table: moved.find_running(opened, table))
            report["running_bundle"] = str(bundle) if bundle is not None else None
            if bundle is not None:
                launcher = bundle / "Contents/MacOS/Ergoptia"
                child = macos_engine.engine_executable(bundle)
                observation["launcher_helpers"] = helper_spellings(
                    [launcher] + [b / "Contents/MacOS/Ergoptia" for b in candidates], home
                )
            elif scenario == "translocated":
                observation["launch_gate_error"] = (
                    "macOS did not run the approved download from an App Translocation mount"
                )
            if bundle is not None and moved.own_copy is not None:
                own_copy = running_bundle(moved.find_own_copy, OWN_COPY_SECONDS)
                report["own_copy"] = str(own_copy) if own_copy is not None else None
                if own_copy is None:
                    raise RuntimeError(
                        "the application did not hand over to its own copy in ~/Applications"
                    )
                launcher = own_copy / relocation.LAUNCHER_RELATIVE
                child = macos_engine.engine_executable(own_copy)
                observation["launcher_helpers"] = helper_spellings([launcher], home)
        ready_at = None
        while time.monotonic() - started < STARTUP_TIMEOUT_SECONDS:
            alive = bool(processes(launcher)) and bool(processes(child))
            report["samples"].append(
                {"seconds": round(time.monotonic() - started, 1), "alive": alive}
            )
            if ready_at is None and ready_marker(scenario) in driver_logs(state):
                ready_at = time.monotonic()
            if ready_at is not None and time.monotonic() - ready_at >= ALIVE_WINDOW_SECONDS:
                break
            if not processes(launcher) and time.monotonic() - started > 5:
                break
            # Wait for the launcher's own verdict, which follows the Lua line.
            if LAUNCHER_FATAL in read_text(launcher_log):
                break
            time.sleep(1)
        observation["alive_after_window"] = bool(processes(launcher)) and bool(processes(child))
        if native and observation["alive_after_window"]:
            child_pids = processes(child)
            if len(child_pids) == 1:
                observation["native_child_pid"] = child_pids[0]
            if sender is not None:
                # The first and only event the gate sends to the runtime before Quit.
                try:
                    if len(child_pids) != 1:
                        raise RuntimeError(
                            "The consent boundary requires the launcher's single exact child"
                        )
                    observation["appleevent_consent_boundary"] = observe_consent_boundary(
                        sender, child_pids[0], child
                    )
                except Exception as error:
                    observation["appleevent_consent_boundary_error"] = bounded_refusal(error)
        quit_evidence = {}
        observation["quit_evidence"] = quit_evidence
        observation["quit_seconds"] = (
            quit_application(bundle_id, (launcher, child), quit_evidence)
            if observation["alive_after_window"]
            else None
        )
    except Exception as error:
        observation["launch_gate_error"] = f"{type(error).__name__}: {error}"
    finally:
        try:
            observation["launcher_log"] = read_text(launcher_log)
            observation["boot_log"] = read_text(logs_folder(home) / FALLBACK_BOOT_LOG_NAME)
            observation["driver_log"] = driver_logs(state)
            observation["state_problems"] = check_state(scenario, state, home)
            try:
                collected = collect(output, state, home, (launcher, child))
                diagnostic_errors.extend(collected["errors"])
                report["owned_windows"] = collected["windows"]
            except Exception as error:
                diagnostic_errors.append(
                    f"Evidence collection failed: {type(error).__name__}: {error}"
                )
            for name, executable in (("launcher", launcher), ("hammerspoon", child)):
                for pid in processes(executable):
                    try:
                        subprocess.run(
                            ["sample", str(pid), "2", "-file", str(output / f"sample-{name}.txt")],
                            capture_output=True,
                            timeout=60,
                            check=True,
                        )
                    except Exception as error:
                        diagnostic_errors.append(
                            f"{name} sample failed: {type(error).__name__}: {error}"
                        )
            for executable in (launcher, child):
                for pid in processes(executable):
                    try:
                        os.kill(pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
            if moved is not None:
                try:
                    deadline = time.monotonic() + QUIT_TIMEOUT_SECONDS
                    while processes(launcher) or processes(child):
                        if time.monotonic() >= deadline:
                            raise RuntimeError("the relocated application did not stop")
                        time.sleep(0.05)
                    moved.leave()
                except Exception as error:
                    diagnostic_errors.append(
                        f"Relocation could not be undone: {type(error).__name__}: {error}"
                    )
        finally:
            if scripting is not None:
                try:
                    # Evidence collection can itself fail. Reap the exact writer
                    # before restoring its key even when that earlier cleanup aborted.
                    for pid in processes(child):
                        try:
                            os.kill(pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                    deadline = time.monotonic() + QUIT_TIMEOUT_SECONDS
                    while processes(child):
                        if time.monotonic() >= deadline:
                            raise RuntimeError(
                                "The native preference writer did not stop before restoration"
                            )
                        time.sleep(0.05)
                    scripting.restore()
                    preference_settled = True
                except Exception as error:
                    previous = observation.get("native_scripting_preference_error", "")
                    observation["native_scripting_preference_error"] = (
                        previous + "; " if previous else ""
                    ) + f"preference restoration failed: {error}"
    if native:
        # The startup-file features need no AppleEvent, so they run in every
        # profile, after the managed launch and its scripting key have retired.
        observation.update(
            qualify_native_features(app, output, scenario, (launcher, child), preference_settled)
        )
        observation[FEATURE_PROOF_KEYS[scenario]] = feature_proof(
            observation.get("native_startup_bootstrap")
        )
        for key in (
            "installed_product",
            "installed_product_error",
            "native_child_pid",
            "native_scripting_preference_error",
            "appleevent_consent_boundary",
            "appleevent_consent_boundary_error",
            "native_startup_bootstrap",
            "native_startup_bootstrap_error",
            "native_script_scope",
            "native_script_scope_error",
            FEATURE_PROOF_KEYS[scenario],
        ):
            if key in observation:
                report[key] = observation[key]
    report["quit_seconds"] = observation.get("quit_seconds")
    report["alive_after_window"] = observation.get("alive_after_window", False)
    report["failures"] = evaluate(scenario, observation, defer_native=defer_transport)
    if observation.get("launch_gate_error"):
        report["failures"].append(observation["launch_gate_error"])
    if diagnostic_errors:
        report["diagnostic_errors"] = diagnostic_errors
        report["failures"].extend(diagnostic_errors)
    return report


# ===================================
# ===================================
# ======= 4/ Command line ===========
# ===================================
# ===================================


def matrix_line(profile):
    """Return the GitHub Actions output line that feeds the launch matrix of one profile."""
    return "scenarios=" + json.dumps(list(PROFILES[profile]), separators=(",", ":"))


def failure_annotations(scenario, failures):
    """Retain native refusal causes in GitHub annotations when artifacts are unavailable."""

    def escape(value):
        return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")

    return [f"::error::macOS launch gate [{escape(scenario)}] failed"] + [
        "::error::" + escape(failure) for failure in failures
    ]


def parse_arguments(argv):
    """Parse either the matrix mode or the launch mode, rejecting any mix of the two."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--print-matrix",
        choices=tuple(PROFILES),
        help="print the scenarios=[...] output line of one profile and exit; takes no other argument "
        "and runs on any host",
    )
    parser.add_argument("app", nargs="?", help="installed application to launch (launch mode)")
    parser.add_argument("output", nargs="?", help="new evidence folder (launch mode)")
    parser.add_argument(
        "scenario",
        nargs="?",
        choices=SCENARIOS,
        metavar="scenario",
        help="user state to seed (launch mode): " + ", ".join(SCENARIOS),
    )
    parser.add_argument(
        "--seed-tag", default="", help="older release whose files seed personal state"
    )
    parser.add_argument(
        "--qualification-receipt",
        help="explicit source-bound missing-proof record; default runs every native probe",
    )
    args = parser.parse_args(argv)
    launch_arguments = (args.app, args.output, args.scenario)
    if args.print_matrix is not None:
        if (
            any(value is not None for value in launch_arguments)
            or args.seed_tag
            or args.qualification_receipt
        ):
            parser.error("--print-matrix takes no launch argument")
    elif any(value is None for value in launch_arguments):
        parser.error("the launch mode needs app, output and scenario")
    return args


def main(argv=None):
    """Print one matrix profile, or run one scenario and exit non-zero on any failure."""
    args = parse_arguments(argv)
    if args.print_matrix is not None:
        print(matrix_line(args.print_matrix))
        return 0
    if sys.platform != "darwin" or os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError(
            "The launch gate mutates the user profile and needs a disposable macOS runner"
        )
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=False)
    report = run(
        Path(args.app).resolve(), output, args.scenario, args.seed_tag, args.qualification_receipt
    )
    (output / "result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if report["failures"]:
        for annotation in failure_annotations(args.scenario, report["failures"]):
            print(annotation)
        print_native_diagnostics(report)
        print_tails(output)
        return 1
    if report.get("qualification"):
        print(
            f"[DEFERRED] macos-launch-appleevents: {args.scenario}; AppleEvent consent boundary "
            "qualified=false. Lifecycle checks and every startup-file native feature passed."
        )
        return 0
    print(
        f"macOS launch gate [{args.scenario}] passed on {report['machine']}; "
        f"quit in {report['quit_seconds']} s"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
