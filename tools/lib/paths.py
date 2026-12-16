# tools/lib/paths.py

"""
==============================================================================
MODULE: Tooling Shared-Tree Paths (Python)
DESCRIPTION:
The single source of truth for the cross-platform _shared/ tree location used by
Python dev tools (data compaction, TOML formatting, locale checks). Tools used
to each hardcode the shared tree's repository path; this module derives it from
the "ergoptia.shared" anchor of manifest/paths.json, through the generated
tools/lib/_generated/repo_paths.py, so a move of the tree is a manifest edit.

FEATURES & RATIONALE:
1. No literal: SHARED_REL comes from the paths manifest. Everything else
   derives from it.
2. Both forms: SHARED_DIR (absolute Path) for filesystem access, SHARED_REL
   (repo-relative, forward-slash str) for messages or repo-relative joins.
3. Import-anywhere: scripts add the repo root to sys.path then do
   ``from tools.lib.paths import shared`` (tools/ resolves as a namespace
   package — no __init__.py needed on Python 3.3+).
==============================================================================
"""

from __future__ import annotations

import importlib.util
from pathlib import Path

# Loaded by file location so both "tools.lib.paths" and a bare "paths" import work.
_SPEC = importlib.util.spec_from_file_location(
    "_ergopti_repo_paths", Path(__file__).with_name("_generated") / "repo_paths.py"
)
assert _SPEC is not None and _SPEC.loader is not None
_REPO_PATHS = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_REPO_PATHS)

# The repository root holding manifest/paths.json (a marker walk, not a hop count).
REPO_ROOT: Path = _REPO_PATHS.repo_root(Path(__file__).parent)

# The shared-tree location, forward-slash and repo-relative, from the manifest.
SHARED_REL: str = _REPO_PATHS.rel("ergoptia.shared")

# Absolute path to the _shared/ tree.
SHARED_DIR: Path = REPO_ROOT / SHARED_REL


def repo(path_id: str, *parts: str) -> Path:
    """Resolves an absolute path below a root or anchor of the paths manifest.

    Args:
            path_id: Root or anchor id, e.g. "site_img".
            *parts: Path segments below it.

    Returns:
            Absolute filesystem path.
    """
    return REPO_ROOT / _REPO_PATHS.rel(path_id, *parts)


def shared(*parts: str) -> Path:
    """Resolves an absolute path inside the _shared/ tree.

    Args:
            *parts: Path segments under _shared/, e.g. "data", "db", "schema.sql".

    Returns:
            Absolute filesystem path.
    """
    return SHARED_DIR.joinpath(*parts)


def shared_rel(*parts: str) -> str:
    """Resolves a repo-relative (forward-slash) path inside the _shared/ tree.

    Args:
            *parts: Path segments under _shared/.

    Returns:
            Repo-relative path string, e.g. "<shared>/core/i18n/data/locales".
    """
    return "/".join((SHARED_REL, *parts))
