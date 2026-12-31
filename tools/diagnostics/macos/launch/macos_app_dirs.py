#!/usr/bin/env python3
# tools/diagnostics/macos/launch/macos_app_dirs.py
"""The macOS driver's folders, read from their one declaration.

The launch diagnostics seed and inspect the folders the packaged application
writes: the logs folder, the configuration folder and the paths.toml beside
them. Spelling those paths here would drift the day a folder moves, so each
one comes from common/core/fs/data/paths/app_dirs.toml, like the drivers'
generated files and {tools}/dev/field-report/field-report-paths.py.
"""

import json
from pathlib import Path
import tomllib
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

APP_DIRS = repo_root() / rel("ergoptia.shared", "core/fs/data/paths/app_dirs.toml")

with APP_DIRS.open("rb") as _handle:
    DATA = tomllib.load(_handle)

# The application's names, from manifest/products.json: [app] names the fields.
_APP = json.loads((repo_root() / "manifest/products.json").read_text(encoding="utf-8"))["products"][
    "app"
]["current"]
# The folder named after the application on macOS.
FOLDER_NAME = _APP[DATA["app"]["folder_name_field"]]
# The lower case folder the macOS configuration shares with the XDG convention.
XDG_FOLDER_NAME = _APP[DATA["app"]["xdg_folder_name_field"]]


def home_relative(segments):
    """Joins the segments of one app_dirs.toml folder below the home folder.

    Args:
        segments: The path segments, "{app}" standing for the application folder
            and "{xdg_app}" for its lower case XDG name.

    Returns:
        The relative path, with "/" separators.
    """
    if not segments:
        raise ValueError("an app_dirs.toml folder needs at least one segment")
    names = {"{app}": FOLDER_NAME, "{xdg_app}": XDG_FOLDER_NAME}
    return "/".join(names.get(segment, segment) for segment in segments)


# The default logs folder: launcher.log, the fallback boot log and, without a
# LogsDirPath override, the driver's own logs.
LOGS_RELATIVE = home_relative(DATA["logs"]["macos"]["segments"])
LAUNCHER_LOG_NAME = DATA["logs"]["macos"]["launcher_log"]
BOOT_JOURNAL_NAME = DATA["logs"]["macos"]["boot_journal"]
# The default configuration folder and the launcher-managed paths.toml.
CONFIG_RELATIVE = home_relative(DATA["config"]["macos"]["segments"])
PATHS_FILE_RELATIVE = home_relative(DATA["config"]["macos"]["paths_file"])
# The support root and the cache folder.
SUPPORT_RELATIVE = home_relative(DATA["support"]["macos"]["segments"])
CACHE_RELATIVE = home_relative(DATA["cache"]["macos"]["segments"])
