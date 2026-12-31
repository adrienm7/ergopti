# tools/build/release/recompress_zip.py

"""Rewrites a zip archive with 7-Zip's deflate, the same format made smaller.

The Windows exe embeds static_bundle.zip, which System32\\tar.exe unpacks at the
first launch: the format cannot change, the encoder can. 7-Zip searches longer
for the best deflate stream than zlib's level 9 does, for 5 % less and the same
extraction. The members, their bytes and their CRC are compared before the
archive is replaced, so a refused or partial run leaves the original in place.

Usage:
    python recompress_zip.py [<archive.zip>]

The default is the bundle build_static_bundle.py writes.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from build_static_bundle import DEFAULT_OUTPUT_REL, DEFAULT_REPO_ROOT

# Deflate with the longest matches and five passes: fifteen cost five times the
# build time for 0.3 % more.
SEVEN_ZIP_OPTIONS = ("-tzip", "-mm=Deflate", "-mx=9", "-mfb=258", "-mpass=5")


class RecompressError(Exception):
    """A tool or archive state that must stop the build."""


def members(archive: Path) -> dict[str, tuple[int, int]]:
    """Returns each file member's size and CRC, after checking its bytes."""
    with zipfile.ZipFile(archive) as opened:
        damaged = opened.testzip()
        if damaged is not None:
            raise RecompressError(f"{archive}: damaged member {damaged}")
        listed = [info for info in opened.infolist() if not info.is_dir()]
        found = {info.filename: (info.file_size, info.CRC) for info in listed}
        if not found or len(found) != len(listed):
            raise RecompressError(f"{archive}: empty, or a member is listed twice")
        unknown = {info.compress_type for info in listed} - {
            zipfile.ZIP_DEFLATED,
            zipfile.ZIP_STORED,
        }
        if unknown:
            raise RecompressError(f"{archive}: compression methods {sorted(unknown)}")
        return found


def recompress(archive: Path, seven_zip: str) -> tuple[int, int]:
    """Replaces the archive by a smaller one of the same members.

    Returns the size before and after.
    """
    before = members(archive)
    size_before = archive.stat().st_size
    with tempfile.TemporaryDirectory(dir=archive.parent) as scratch:
        tree = Path(scratch) / "tree"
        with zipfile.ZipFile(archive) as opened:
            opened.extractall(tree)
        listing = Path(scratch) / "members.txt"
        listing.write_text("\n".join(before) + "\n", encoding="utf-8")
        output = Path(scratch) / "smaller.zip"
        subprocess.run(
            [seven_zip, "a", "-bd", "-scsUTF-8", *SEVEN_ZIP_OPTIONS, str(output), f"@{listing}"],
            cwd=tree,
            check=True,
            stdout=subprocess.DEVNULL,
        )
        if members(output) != before:
            raise RecompressError(f"{archive}: 7-Zip changed the members")
        size_after = output.stat().st_size
        if size_after >= size_before:
            raise RecompressError(f"{archive}: {size_after} bytes is not smaller")
        os.replace(output, archive)
    return size_before, size_after


def main(argv: list[str]) -> int:
    """Command line entry point."""
    if len(argv) > 2:
        print("Usage: recompress_zip.py [<archive.zip>]", file=sys.stderr)
        return 2
    seven_zip = shutil.which("7z")
    if seven_zip is None:
        print("[recompress-zip] 7z is required (preinstalled on hosted runners)", file=sys.stderr)
        return 69
    archive = Path(argv[1]).resolve() if len(argv) == 2 else DEFAULT_REPO_ROOT / DEFAULT_OUTPUT_REL
    try:
        before, after = recompress(archive, seven_zip)
    except (RecompressError, subprocess.CalledProcessError) as error:
        print(f"[recompress-zip] {error}", file=sys.stderr)
        return 1
    print(f"[recompress-zip] {archive}: {before} -> {after} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
