#!/usr/bin/env python3
# tools/diagnostics/updates/published_releases.py
"""Choose the published releases an update proof starts from, on every system."""

import json
import os
import subprocess

# The oldest published release the proofs start from: the first one whose macOS
# launcher asks through its own update windows (UpdatePromptPanel).
OLDEST_TAG = "v1.1.5"


def choose_releases(releases, archives, excluded=None):
    """Name the published releases users can still update from.

    Args:
        releases: The GitHub releases, newest first.
        archives: The names a release publishes the application under, the current one first.
        excluded: A tag being published by this run.

    Returns:
        The oldest supported tag, the last stable one and the last prerelease,
        each once, with the archive to install.
    """
    usable = []
    for release in releases:
        names = {asset["name"] for asset in release["assets"]}
        archive = next((name for name in archives if name in names), None)
        if release["draft"] or release["tag_name"] == excluded or archive is None:
            continue
        usable.append(
            {
                "tag": release["tag_name"],
                "archive": archive,
                "prerelease": release["prerelease"],
            }
        )
    oldest = [entry for entry in usable if entry["tag"] == OLDEST_TAG]
    stable = [entry for entry in usable if not entry["prerelease"]][:1]
    prerelease = [entry for entry in usable if entry["prerelease"]][:1]
    if not oldest or not stable:
        raise RuntimeError(f"{OLDEST_TAG} or the last stable release is not published.")
    chosen = []
    for entry in oldest + stable + prerelease:
        if entry["tag"] not in [known["tag"] for known in chosen]:
            chosen.append({"tag": entry["tag"], "archive": entry["archive"]})
    return chosen


def published_releases():
    """Read the repository's releases, newest first."""
    pages = []
    for page in range(1, 4):
        address = f"repos/{os.environ['GITHUB_REPOSITORY']}/releases?per_page=30&page={page}"
        result = subprocess.run(
            ["gh", "api", address], capture_output=True, encoding="utf-8", check=False
        )
        if result.returncode != 0:
            raise RuntimeError(f"gh failed ({result.returncode}): {result.stderr.strip()}")
        pages += json.loads(result.stdout)
    return pages
