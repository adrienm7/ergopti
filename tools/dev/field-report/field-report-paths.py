#!/usr/bin/env python3
# tools/dev/field-report/field-report-paths.py
"""Print the macOS driver's folders and file names as shell assignments.

The field report collector reads the logs and the personal hotstrings where
the driver writes them; spelling those paths in the collector would drift the
day a folder moves. Every name comes from its one declaration instead:
common/core/fs/data/paths/app_dirs.toml for the folders and the log file
names. The paths.toml the launcher keeps wins over both defaults, as it does in
the driver (settings/engine/paths.lua): its configuration and logs folder keys
move the personal hotstrings and the logs. The daily log is the only log: the
topical sub-files were retired on 2026-11-25.
"""

import argparse
import json
import os
import pathlib
import shlex
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402  (the generated projection)

# Beside this script, wherever it was loaded from.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import field_toml  # noqa: E402


def folder(base, segments, app):
    """Joins an environment root and its segments, naming the app folder.

    Args:
        base: The environment variable that holds the root.
        segments: The path segments, "{app}" standing for the app folder and
            "{xdg_app}" for its lower case form (the macOS configuration folder).
        app: The application folder name.

    Returns:
        The absolute folder, without a trailing separator.
    """
    root = os.environ.get(base, "")
    if not root:
        sys.exit(f"{base} is not set: the driver folders cannot be resolved.")
    names = {"{app}": app, "{xdg_app}": app.lower()}
    return os.path.join(root, *(names.get(s, s) for s in segments))


def override(paths, key):
    """Returns the folder a paths.toml key names, or None when it names none.

    Args:
        paths: The parsed paths.toml, or an empty dict when there is none.
        key: The key to read.

    Returns:
        The absolute folder, without a trailing separator, or None.
    """
    value = paths.get(key)
    if value is None or value == "":
        return None
    if not isinstance(value, str):
        sys.exit(f"{key} in paths.toml must be a string.")
    # Releases dev.108 to dev.117 wrote a home-relative value; the driver expands it.
    if value == "~" or value.startswith("~/"):
        value = os.path.expanduser(value)
    if not os.path.isabs(value):
        sys.exit(f"{key} in paths.toml must be an absolute path.")
    return value.rstrip("/") or "/"


def main():
    """Prints the assignments and returns the process exit status."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("shared", type=pathlib.Path, help="the common folder of the clone")
    arguments = parser.parse_args()
    dirs = field_toml.load(arguments.shared / "core/fs/data/paths/app_dirs.toml")
    # The folder is the application's file stem in the
    # manifest/products.json of the clone this script belongs to.
    products = json.loads((repo_root() / "manifest/products.json").read_text(encoding="utf-8"))
    app = products["products"]["app"]["current"][dirs["app"]["folder_name_field"]]
    logs = dirs["logs"]
    files = logs["files"]
    config = dirs["config"]
    paths_file = folder(config["macos"]["base"], config["macos"]["paths_file"], app)
    paths = field_toml.load(pathlib.Path(paths_file)) if os.path.isfile(paths_file) else {}
    config_dir = override(paths, config["override_key"]) or folder(
        config["macos"]["base"], config["macos"]["segments"], app
    )
    default_log_dir = folder(logs["macos"]["base"], logs["macos"]["segments"], app)
    log_dir = override(paths, logs["override_key"])
    # The driver appends the app folder to a LogsDirPath whose last folder is
    # not it (normalize_logs_dir_override in settings/engine/paths.lua); reading
    # the override as is copied yesterday's logs (field report 2026-11-05).
    # A folder already named after the app, or after a former name of it
    # (products.json app.former), is used as it is.
    former = {
        entry[field]
        for entry in products["products"]["app"]["former"]
        for field in ("file_stem", "folder")
        if field in entry
    }
    if log_dir is not None and os.path.basename(log_dir) not in {app, *former}:
        log_dir = os.path.join(log_dir, app)
    log_dir = log_dir or default_log_dir
    values = {
        "LOG_DIR": log_dir,
        "LOG_UNIFIED_PREFIX": files["unified_prefix"],
        "LOG_ERRORS_PREFIX": files["errors_prefix"],
        "LOG_EXTENSION": files["extension"],
        # The launcher writes these before any configuration is read, so they
        # stay in the default folder whatever LogsDirPath says.
        "LOG_DEFAULT_DIR": default_log_dir,
        "LOG_LAUNCHER": logs["macos"]["launcher_log"],
        "LOG_FATAL_REPORT": logs["macos"]["fatal_report"],
        # Always in the default folder, whatever LogsDirPath says, like launcher.log.
        "RELOAD_BREADCRUMB": os.path.join(default_log_dir, logs["macos"]["reload_breadcrumb"]),
        "PERSONAL_HOTSTRINGS": os.path.join(
            config_dir, config["hotstrings_dir"], config["personal_hotstrings_file"]
        ),
    }
    for name, value in values.items():
        print(f"{name}={shlex.quote(value)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
