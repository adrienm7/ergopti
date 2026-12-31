#!/usr/bin/env python3
# tools/build/remap-runtime/artifact/remap_runtime_engine_folders.py
"""Read in a built remap runtime whether it would refuse the app's engine folder.

The runtime is a separately signed file that users install once, while the app
updates by itself. A runtime that checked the folder of the app's embedded
engine would refuse an app whose engine was renamed, and every tap-hold would
stop. Its sources cannot answer: core_sdk declares such a check, but the
published build compiles another source profile, without it. This was believed
the other way round for the revisions .9 and .11, from the source alone.

A program that proves the folder must ask macOS for the path of a running
process (proc_pidpath), so the import tells the two profiles apart whatever the
compiler does with the folder names. A program that has it must hold the name of
the folder this app ships.

Usage:
    remap_runtime_engine_folders.py <artifact.tar.gz>
    remap_runtime_engine_folders.py --pinned    (downloads the pinned artifact)
"""

import argparse
import hashlib
import io
import json
import sys
import tarfile
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel, repo_root  # noqa: E402  (the generated path projection)

ENGINE_FOLDER = json.loads(
    (repo_root() / rel("ergoptia.shared", "core/text/data/identifiers.json")).read_text(
        encoding="utf-8"
    )
)["app"]["engine_bundle"]
MANIFEST = repo_root() / rel("ergoptia.macos", "vendor/remap-runtime/manifest.json")
# The programs that run after the install; the installer helper only copies them.
PROGRAMS = (
    PRODUCTS["app.file_stem"] + "-Remap-Core",
    PRODUCTS["app.file_stem"] + "-Remap-Console",
    PRODUCTS["app.slug"] + "_remap_cli",
)
PATH_PROOF = b"_proc_pidpath"
DOWNLOAD_SECONDS = 120


def pinned_archive():
    """Download the artifact the app's manifest pins and hold it to its hash."""
    runtime = json.loads(MANIFEST.read_text(encoding="utf-8"))["runtime"]
    with urllib.request.urlopen(runtime["source_url"], timeout=DOWNLOAD_SECONDS) as answer:
        data = answer.read()
    if len(data) != runtime["size"] or hashlib.sha256(data).hexdigest() != runtime["sha256"]:
        raise ValueError(f"the published {runtime['file_name']} is not the pinned one")
    return data


def programs(archive):
    """Return the bytes of each runtime program of an artifact, by name.

    Raises:
        ValueError: When a program is missing or present twice.
    """
    found = {}
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tree:
        for member in tree:
            name = member.name.rsplit("/", 1)[-1]
            if not member.isfile() or name not in PROGRAMS:
                continue
            if name in found:
                raise ValueError(f"the artifact holds {name} twice")
            found[name] = tree.extractfile(member).read()
    missing = [name for name in PROGRAMS if name not in found]
    if missing:
        raise ValueError(f"the artifact holds no {', '.join(missing)}")
    return found


def refusing(found, folder):
    """Name the programs that prove an engine folder other than this one."""
    return [
        name for name, data in found.items() if PATH_PROOF in data and folder.encode() not in data
    ]


def main(argv=None):
    """Judge one artifact."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("archive", nargs="?", type=Path)
    source.add_argument("--pinned", action="store_true")
    arguments = parser.parse_args(argv)
    archive = pinned_archive() if arguments.pinned else arguments.archive.read_bytes()
    found = programs(archive)
    refused = refusing(found, ENGINE_FOLDER)
    for name in refused:
        print(f"::error::{name} checks the engine folder and does not know {ENGINE_FOLDER}")
    if refused:
        return 1
    checking = sum(PATH_PROOF in data for data in found.values())
    print(f"The runtime accepts {ENGINE_FOLDER} ({checking} of {len(found)} programs check it).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
