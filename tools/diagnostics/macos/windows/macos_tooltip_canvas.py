# tools/diagnostics/macos/windows/macos_tooltip_canvas.py
"""Observe twelve real Hammerspoon tooltip canvases with a reserved native child.

This qualifies rendering only. It does not measure physical input, keyboard
watchers, installed application startup or TCC approval. Runtime provisioning
must separately retain the official HTTPS archive digest and publisher evidence.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "launch"))
import macos_engine

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "processes"))
import macos_owned_process as owner
from repo_paths import rel  # macos_engine made it importable
from macos_webview_binding import qualify as qualify_webview_binding
from macos_action_picker_pool import qualify as qualify_action_picker_pool
from macos_layout_manager_pool import qualify as qualify_layout_manager_pool
from macos_permission_dialog_pool import qualify as qualify_permission_dialog_pool
from macos_metrics_apps_page import qualify as qualify_metrics_apps_page

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hammerspoon"))
# The sources copied into the probe, as they are keyed in the identity fences.
MACOS_SOURCES = "ergoptia.macos"
SOURCE_PREFIX = os.path.dirname(rel(MACOS_SOURCES)) + "/"


def require(condition, message):
    """Refuse a missing native qualification prerequisite."""
    if not condition:
        raise ValueError(message)


def digest(path):
    """Capture exact file bytes without passing machine output through RTK."""
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def identities(repo):
    """Fence every copied Mac/shared source and the actual ownership helper."""
    paths = []
    for name in ("macos", "common"):
        directory = repo / rel("ergoptia", "src") / name
        require(directory.is_dir() and not directory.is_symlink(), "Source root unavailable")
        for path in directory.rglob("*"):
            require(not path.is_symlink(), "Redirected production snapshot input: " + str(path))
            if path.is_file():
                paths.append(path)
    paths += [
        repo / rel("tools", "diagnostics/macos/processes/macos_owned_process.py"),
        repo / rel("tools.build", "macos/build_macos_app.sh"),
    ]
    return {str(path.relative_to(repo)): digest(path) for path in sorted(paths)}


def selected_version(repo):
    """Read the unchanged repository-selected runtime rather than inventing a fallback."""
    source = (repo / rel("tools.build", "macos/build_macos_app.sh")).read_text(encoding="utf-8")
    versions = re.findall(
        r'^HAMMERSPOON_VERSION="\$\{HAMMERSPOON_VERSION:-([^}]+)\}"$', source, re.MULTILINE
    )
    require(len(versions) == 1, "Repository-selected Hammerspoon version ambiguous or absent")
    return versions[0]


def admit_runtime(app, version, output, label):
    """Retain actual strict signature and signer replies without asserting publisher trust."""
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    require(
        info.get("CFBundleShortVersionString") == version,
        "App differs from repository-selected Hammerspoon version",
    )
    executable = app / "Contents/MacOS/Hammerspoon"
    require(executable.is_file() and not executable.is_symlink(), "Native executable unavailable")
    require(os.access(executable, os.X_OK), "Native executable not executable")
    replies = {}
    for operation, arguments in (
        ("verify", ["--verify", "--strict", "--deep"]),
        ("signer", ["--display", "--verbose=4"]),
    ):
        result = subprocess.run(
            ["/usr/bin/codesign", *arguments, str(app)],
            capture_output=True,
            timeout=30,
            check=False,
        )
        for name in ("stdout", "stderr"):
            path = output / f"{label}-signature-{operation}.{name}"
            path.write_bytes(getattr(result, name))
            replies[f"{operation}_{name}_sha256"] = digest(path)
        require(result.returncode == 0, "Actual runtime signature " + operation + " refused")
    return {
        "version": version,
        "executable_sha256": digest(executable),
        "signature_integrity": "strict codesign verified",
        "publisher_authenticated_by_supervisor": False,
        "signature_replies": replies,
    }


def supervise(group, output, expected_version, unchanged, timeout=120):
    """Accept real native output only while the exact direct child remains reserved and live."""
    from macos_tooltip_canvas_observer import observe

    deadline = time.monotonic() + timeout
    while True:
        require(group.observe_exit() is None, "Exact native Hammerspoon exited before observation")
        result_path = output / "result.json"
        if result_path.exists():
            require(not result_path.is_symlink(), "Redirected native result refused")
            result = json.loads(result_path.read_text(encoding="utf-8"))
            require(
                type(result.get("pid")) is int and result["pid"] == group.process.pid,
                "Native receipt did not originate from the exact acquired child",
            )
            require(
                result.get("version") == expected_version, "Actual native runtime version differs"
            )
            pixels = observe(result, output)
            require(group.observe_exit() is None, "Native owner exited during pixel observation")
            unchanged()
            return {
                "native_execution": "executed",
                "native_process_observed": True,
                "painted_captures": 12 + len(pixels["glyphs"]),
                "result": result,
                "pixels": pixels,
            }
        require(time.monotonic() < deadline, "Actual paint observation exceeded its deadline")
        time.sleep(0.05)


def owned_observation(executable, config, output, operation, native):
    """Register before cancellation, preserve failure, retire the reserved inherited PGID."""
    group = None
    failure = None
    result = None
    handlers = {}
    cleanup_errors = []

    def interrupted(_signal, _frame):
        raise owner.OwnedProcessInterrupted("Native canvas observation interrupted")

    def register(acquired):
        nonlocal group
        group = acquired

    try:
        for sig in (signal.SIGTERM, signal.SIGINT):
            previous = signal.getsignal(sig)
            signal.signal(sig, interrupted)
            handlers[sig] = previous
        with (
            (output / "launch.stdout").open("xb") as out,
            (output / "launch.stderr").open("xb") as err,
        ):
            owner.acquire_owned(
                [str(executable), "-MJConfigFile", str(config)],
                native,
                register,
                cwd=config.parent,
                stdout=out,
                stderr=err,
            )
        require(group is not None, "Native child acquisition did not register an owner")
        result = operation(group)
    except BaseException as error:
        failure = str(error) or type(error).__name__
    finally:
        # Cancellation cannot interrupt the ownership proof/reap and leave an
        # apparently successful receipt. Original handlers are restored below.
        for sig in handlers:
            try:
                signal.signal(sig, signal.SIG_IGN)
            except Exception as error:
                cleanup_errors.append("Signal masking: " + str(error))
        try:
            if group is not None:
                require(group.settle(), "Native canvas retains inherited-PGID retirement debt")
        except BaseException as error:
            cleanup_errors.append("Retirement: " + (str(error) or type(error).__name__))
        finally:
            for sig, previous in handlers.items():
                try:
                    signal.signal(sig, previous)
                except Exception as error:
                    cleanup_errors.append("Signal restoration: " + str(error))
    receipt = dict(result or {})
    receipt.update(
        {
            "status": "error" if failure or cleanup_errors else "ok",
            "operation_error": failure,
            "cleanup_errors": cleanup_errors,
            "native_owner": group.receipt() if group is not None else None,
            "application_cleanup": "confirmed inherited PGID retired"
            if group is not None and group.reaped
            else "unconfirmed; inputs retained",
        }
    )
    return receipt


def qualify_script_scope(copied_app, source_root, scratch, output, version, canvas, unchanged):
    """Run the existing native SDK/participant owner after exact canvas retirement.

    This diagnostic overlay contains actual frozen production sources and a copy
    of the authentic signed runtime. It cannot qualify an installed release app.
    """
    from hs_native_bootstrap_probe import (
        NativeStartupBootstrap,
        CONTRACT,
        QUALIFICATION,
    )
    from hs_script_scope_probe import require_summary
    from macos_launch_gate import processes

    require(
        canvas.get("status") == "ok" and canvas.get("cleanup_errors") == [],
        "Canvas failure blocks native Script qualification",
    )
    retired = canvas.get("native_owner")
    require(
        type(retired) is dict
        and retired.get("closed") is True
        and retired.get("reservation_lost") is False
        and retired.get("live_group_members") == []
        and type(retired.get("worker_pid")) is int
        and retired["worker_pid"] > 0
        and type(retired.get("group_id")) is int
        and retired["group_id"] == retired["worker_pid"],
        "Canvas native reservation has not settled",
    )
    unchanged()
    overlay = scratch / "script-native-overlay.app"
    overlay.mkdir(mode=0o700)
    embedded = macos_engine.engine_bundle(overlay)
    embedded.parent.mkdir(parents=True)
    # A symlink would permit executable identity to canonicalize to another
    # owner. Preserve the selected signed app bytes with the existing ditto copy.
    subprocess.run(["/usr/bin/ditto", str(copied_app), str(embedded)], check=True, timeout=60)
    native = admit_runtime(embedded, version, output, "script-overlay")
    require(
        native["executable_sha256"] == digest(copied_app / "Contents/MacOS/Hammerspoon"),
        "Native Script overlay executable differs",
    )
    with (embedded / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    domain = info.get("CFBundleIdentifier")
    require(
        type(domain) is str and domain != "",
        "Native Script runtime has no actual preference domain",
    )
    destination = overlay / f"Contents/Resources/{rel('ergoptia')}/src"
    destination.parent.mkdir(parents=True)
    shutil.copytree(source_root / rel("ergoptia", "src"), destination)
    copied = {
        str(path.relative_to(source_root / rel("ergoptia", "src"))): digest(path)
        for path in (source_root / rel("ergoptia", "src")).rglob("*")
        if path.is_file()
    }
    for relative, expected in copied.items():
        require(
            digest(destination / relative) == expected,
            "Native Script source copy differs: " + relative,
        )
    unchanged()
    script_output = output / "script-scope"
    script_output.mkdir(mode=0o700)
    executable = embedded / "Contents/MacOS/Hammerspoon"
    summary = NativeStartupBootstrap(
        overlay, script_output, domain, processes, executable=executable
    ).observe("script_scope")
    summary = require_summary(summary, executable, domain, CONTRACT, QUALIFICATION)
    require(processes(executable) == [], "Native Script overlay process remains live")
    unchanged()
    for relative, expected in copied.items():
        require(
            digest(destination / relative) == expected,
            "Native Script source drifted: " + relative,
        )
    require(
        digest(executable) == native["executable_sha256"],
        "Native Script overlay executable drifted",
    )
    return {
        "status": "ok",
        "native_execution": "executed",
        "source_layout": "private diagnostic overlay",
        "installed_package": "unmeasured",
        "runtime": native,
        "measurement": summary,
    }


def run(repo, app, output):
    """Snapshot real sources and execute only the unique copied signed app executable."""
    require(sys.platform == "darwin", "Requires native macOS, a GUI login and actual Hammerspoon")
    require(
        sys.version_info >= (3, 13), "Requires macOS CPython 3.13+ for native WNOWAIT ownership"
    )
    from PIL import __version__ as pillow_version

    require(pillow_version == "13.0.0", "Requires Pillow 13.0.0 for the independent pixel observer")
    repo, app = repo.resolve(strict=True), app.resolve(strict=True)
    output = output.absolute()
    output.mkdir(parents=True, exist_ok=False)
    output.chmod(0o700)
    scratch = Path(tempfile.mkdtemp(prefix="ergopti-tooltip-native-")).resolve()
    scratch.chmod(0o700)
    here = Path(__file__).resolve().parents[2]
    report = {
        "status": "error",
        "scratch": str(scratch),
        "native_execution": "unexecuted",
        "physical_input": "unmeasured",
        "watcher_orchestration": "unmeasured",
        "installed_package": "unmeasured",
        "pillow_version": pillow_version,
        "startup": "direct copied signed executable; Launch Services unmeasured",
    }
    try:
        before = identities(repo)
        require(
            Path(owner.__file__).resolve()
            == (
                repo / rel("tools", "diagnostics/macos/processes/macos_owned_process.py")
            ).resolve(),
            "Native ownership helper loaded from another source",
        )
        names = (
            "macos/windows/macos_tooltip_canvas.lua",
            "macos/windows/macos_tooltip_canvas.py",
            "macos/windows/macos_tooltip_canvas_observer.py",
            "macos/windows/macos_webview_binding.py",
            "macos/windows/macos_webview_binding.lua",
            "macos/windows/macos_webview_raw_delete.lua",
            "macos/windows/macos_action_picker_pool.py",
            "macos/windows/macos_action_picker_pool.lua",
            "macos/windows/macos_action_picker_pool_observer.lua",
            "macos/windows/macos_layout_manager_pool.py",
            "macos/windows/macos_layout_manager_pool.lua",
            "macos/windows/macos_layout_manager_pool_observer.lua",
            "macos/windows/macos_permission_dialog_pool.py",
            "macos/windows/macos_permission_dialog_pool.lua",
            "macos/windows/macos_permission_dialog_pool_observer.lua",
            "macos/windows/macos_metrics_apps_page.py",
            "macos/windows/macos_metrics_apps_page.lua",
            "macos/hammerspoon/hs_native_bootstrap_probe.py",
            "macos/hammerspoon/hs_native_bootstrap.lua",
            "macos/hammerspoon/hs_script_scope_native.lua",
            "macos/hammerspoon/hs_script_scope_probe.py",
            "macos/hammerspoon/hs_delayed_timer_probe.py",
            "macos/hammerspoon/hs_karabiner_config_probe.py",
            "macos/launch/macos_launch_gate.py",
            "macos/hammerspoon/hs_delayed_timer_contract.json",
            "macos/hammerspoon/hs_karabiner_config_contract.json",
        )
        probe_hashes = {Path(name).name: digest(here / name) for name in names}
        version = selected_version(repo)
        report["original_runtime"] = admit_runtime(app, version, output, "original")
        source_root = scratch / "source"
        for name in ("macos", "common"):
            shutil.copytree(
                repo / rel("ergoptia", "src") / name, source_root / rel("ergoptia", "src") / name
            )
        for relative, expected in before.items():
            if relative.startswith(SOURCE_PREFIX):
                require(
                    digest(source_root / relative) == expected, "Source copy differs: " + relative
                )
        require(identities(repo) == before, "Production source drifted during snapshot acquisition")
        owner.exclusive_receipt(
            output / "sources.json", {"production": before, "probe": probe_hashes}
        )
        copied_app = scratch / "Hammerspoon.app"
        subprocess.run(["/usr/bin/ditto", str(app), str(copied_app)], check=True, timeout=60)
        report["copied_runtime"] = admit_runtime(copied_app, version, output, "copied")
        executable = copied_app / "Contents/MacOS/Hammerspoon"
        require(
            digest(executable) == report["original_runtime"]["executable_sha256"],
            "Copied actual runtime executable changed",
        )
        config = scratch / "macos_tooltip_canvas.lua"
        shutil.copyfile(here / "macos/windows/macos_tooltip_canvas.lua", config)
        owner.exclusive_receipt(
            scratch / "probe-config.json",
            {
                "source_root": str(source_root),
                "output_dir": str(output.resolve()),
                "expected_version": version,
            },
        )

        def unchanged():
            require(
                identities(repo) == before, "Production sources drifted during native observation"
            )
            for relative, expected in before.items():
                if relative.startswith(SOURCE_PREFIX):
                    require(
                        digest(source_root / relative) == expected,
                        "Copied production source drifted during native observation: " + relative,
                    )
            require(
                {Path(name).name: digest(here / name) for name in names} == probe_hashes,
                "Diagnostic sources drifted during native observation",
            )
            require(
                digest(executable) == report["copied_runtime"]["executable_sha256"],
                "Copied executable drifted during native observation",
            )

        report.update(
            owned_observation(
                executable,
                config,
                output,
                lambda group: supervise(group, output, version, unchanged),
                owner.NativeProcessGroups(),
            )
        )
        report["native_script_scope"] = qualify_script_scope(
            copied_app, source_root, scratch, output, version, report, unchanged
        )
        report["native_webview_binding"] = qualify_webview_binding(
            repo,
            executable,
            scratch,
            output,
            version,
            unchanged,
            owned_observation,
            owner.NativeProcessGroups(),
        )
        report["native_action_picker_pool"] = qualify_action_picker_pool(
            repo,
            executable,
            scratch,
            output,
            version,
            unchanged,
            owned_observation,
            owner.NativeProcessGroups(),
        )
        report["native_layout_manager_pool"] = qualify_layout_manager_pool(
            repo,
            executable,
            scratch,
            output,
            version,
            unchanged,
            owned_observation,
            owner.NativeProcessGroups(),
        )
        report["native_permission_dialog_pool"] = qualify_permission_dialog_pool(
            repo,
            executable,
            scratch,
            output,
            version,
            unchanged,
            owned_observation,
            owner.NativeProcessGroups(),
        )
        report["native_metrics_apps_page"] = qualify_metrics_apps_page(
            repo,
            executable,
            scratch,
            output,
            version,
            unchanged,
            owned_observation,
            owner.NativeProcessGroups(),
        )
    except BaseException as error:
        report.update(status="error", error=str(error) or type(error).__name__)
    owner.exclusive_receipt(output / "supervisor.json", report)
    return report


def main():
    """Expose one native observation with fresh output and an exact source root."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    options = parser.parse_args()
    try:
        report = run(options.repo, options.app, options.output)
    except Exception as error:
        print("Native canvas admission failed: " + str(error), file=sys.stderr)
        return 1
    print(json.dumps(report))
    return 0 if report["status"] == "ok" else 1


if __name__ == "__main__":
    raise SystemExit(main())
