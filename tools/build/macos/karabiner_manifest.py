# tools/build/macos/karabiner_manifest.py
"""Validate the pinned Karabiner package identity that onboarding downloads and installs.

keyboard/engine/runtime/onboarding.lua fetches the DMG named by this manifest on first
use; the application bundle no longer vendors it.
"""

import json
from pathlib import Path
import re
from urllib.parse import urlsplit
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)


MANIFEST = repo_root() / rel("ergoptia.macos", "vendor/karabiner-elements/manifest.json")
FIELDS = ("version", "file_name", "sha256", "source_url")
# The DMG's size in bytes: onboarding shows the download's progress against it
# and refuses a transfer of any other size before its checksum runs.
SIZE_FIELD = "bytes"


def read_manifest(path=MANIFEST):
    """Reject an incomplete or unsafe package identity before onboarding can download it."""
    manifest = json.loads(Path(path).read_text(encoding="utf-8"))
    if (
        not isinstance(manifest, dict)
        or set(manifest) != set(FIELDS) | {SIZE_FIELD}
        or not isinstance(manifest[SIZE_FIELD], int)
        or isinstance(manifest[SIZE_FIELD], bool)
        or manifest[SIZE_FIELD] <= 0
        or any(
            not isinstance(manifest[key], str)
            or not manifest[key]
            or any(character.isspace() for character in manifest[key])
            for key in FIELDS
        )
    ):
        raise ValueError("Invalid Karabiner package manifest fields")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?", manifest["version"]):
        raise ValueError("Invalid Karabiner package version")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*\.dmg", manifest["file_name"]):
        raise ValueError("Invalid Karabiner package filename")
    if not re.fullmatch(r"[0-9a-f]{64}", manifest["sha256"]):
        raise ValueError("Invalid Karabiner package checksum")
    url = urlsplit(manifest["source_url"])
    if (
        url.scheme != "https"
        or not url.hostname
        or url.username
        or url.password
        or url.fragment
        or url.path.rsplit("/", 1)[-1] != manifest["file_name"]
    ):
        raise ValueError("Invalid Karabiner package URL")
    return manifest
