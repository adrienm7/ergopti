#!/usr/bin/env python3
# tools/diagnostics/macos/launch/macos_engine.py
"""Where the built application keeps its embedded engine.

The launch diagnostics open, watch and digest the engine inside the packaged
application. Its folder and executable are declared once, in identifiers.json
(app.engine_bundle, app.engine_executable), which the build names them from:
spelling the path here would leave every hosted launch gate looking for a file
the next rename moves. The official Hammerspoon a diagnostic downloads by itself
keeps its own names and never goes through this module.
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import repo_root, rel  # noqa: E402  (the generated path projection)

_APP = json.loads(
    (repo_root() / rel("ergoptia.shared", "core/text/data/identifiers.json")).read_text(
        encoding="utf-8"
    )
)["app"]
# The engine's executable, which is also the process name macOS logs.
EXECUTABLE_NAME = _APP["engine_executable"]
# The engine's bundle, relative to the application.
BUNDLE_RELATIVE = "Contents/Frameworks/" + _APP["engine_bundle"]


def engine_bundle(app):
    """The engine's bundle inside a built application.

    Args:
        app: Path of the application bundle.

    Returns:
        The path of the embedded bundle.
    """
    return app / BUNDLE_RELATIVE


def engine_executable(app):
    """The engine's executable inside a built application.

    Args:
        app: Path of the application bundle.

    Returns:
        The path of the embedded executable.
    """
    return engine_bundle(app) / "Contents/MacOS" / EXECUTABLE_NAME
