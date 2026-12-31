# tools/build/release/check_layout_extension_payload.py
"""Prove a packaged layout registry carries every hotstring file its extensions bind.

A layout extension's manifest binds hotstring files to the historical
categories they replaced (`[extension.hotstring_bindings.<stem>]`): the
Ergopti pack ships its suffixes and its magic-key replacement this way. The
driver refuses a pack whose bound file is missing, so a package that dropped
one would boot with those sections gone. This check reads the source
registry's manifests, then requires each bound file in the packaged registry
as a regular file with the source bytes, and each bound section among the
file's declared sections. It prints one receipt line per bound file.

The packaged registry is a folder (the macOS and Linux packages) or a folder
inside a ZIP archive written `<archive.zip>::<folder in it>` (the Windows
static bundle, {tools.build}/release/build_static_bundle.py, which the Windows executable
embeds and extracts on first launch).

It also refuses a package holding a layout the apps only download: the registry
index marks it `"distribution": "download"`, because its licence refuses
commercial use and what we ship stays free for everyone. What stays out is the
layout's folder: the author's file, its licence and its notice. The Lab's
analysis data (analysis_data.js) stays in, on purpose: it holds the arrangement
re-encoded for comparison and credited, not that file (maintainer decisions of
2026-11-19 and 2026-12-23). The builders that copy
the registry read those layouts here: `--download-only <registry>` prints one
folder name per line.
"""

import hashlib
import json
from pathlib import Path, PurePosixPath
import stat
import sys
import zipfile

try:
    import tomllib
except ModuleNotFoundError:
    # tomllib is Python 3.11; the macOS developer build already requires 3.11.4.
    print(
        "[layout-extension-payload] REFUSED: needs Python 3.11 or newer (tomllib)", file=sys.stderr
    )
    sys.exit(1)


MANIFEST_NAME = "manifest.toml"
INDEX_NAME = "index.json"
DOWNLOAD_ONLY = "download"
LIST_OPTION = "--download-only"
HOTSTRINGS_SUBDIR = "hotstrings"
# Separates an archive from the registry folder inside it.
ARCHIVE_SEPARATOR = "::"
# The file-type bits a ZIP member keeps in the high half of its external attributes.
ZIP_MODE_SHIFT = 16


class FolderRegistry:
    """A packaged registry that is a folder on disk."""

    def __init__(self, root):
        self.root = Path(root)

    def read(self, relative):
        """The bytes of a regular file, or raise ValueError naming the gap."""
        shipped = self.root / relative
        try:
            mode = shipped.lstat().st_mode
        except FileNotFoundError:
            raise ValueError(f"packaged registry lacks the bound file {relative}") from None
        if not stat.S_ISREG(mode):
            raise ValueError(f"packaged bound file {relative} is not a regular file")
        return shipped.read_bytes()

    def folders(self):
        """The names of the registry's first-level folders."""
        return {entry.name for entry in self.root.iterdir() if entry.is_dir()}


class ArchiveRegistry:
    """A packaged registry that is a folder inside a ZIP archive."""

    def __init__(self, archive, folder):
        self.archive = zipfile.ZipFile(archive)
        self.folder = PurePosixPath(folder)
        self.members = {}
        for info in self.archive.infolist():
            if info.filename in self.members:
                raise ValueError(f"the archive holds {info.filename} twice")
            self.members[info.filename] = info

    def read(self, relative):
        """The bytes of a regular member, or raise ValueError naming the gap."""
        name = (self.folder / PurePosixPath(relative.as_posix())).as_posix()
        info = self.members.get(name)
        if info is None:
            raise ValueError(f"packaged registry lacks the bound file {relative}")
        mode = info.external_attr >> ZIP_MODE_SHIFT
        # A member written without Unix attributes (mode 0) is a plain file.
        if info.is_dir() or (mode and not stat.S_ISREG(mode)):
            raise ValueError(f"packaged bound file {relative} is not a regular file")
        return self.archive.read(info)

    def folders(self):
        """The names of the registry's first-level folders."""
        depth = len(self.folder.parts)
        members = [PurePosixPath(name) for name in self.members]
        return {
            member.parts[depth]
            for member in members
            if len(member.parts) > depth + 1 and member.parts[:depth] == self.folder.parts
        }


def packaged_registry(spelling):
    """The packaged registry a command-line argument names."""
    archive, separator, folder = spelling.partition(ARCHIVE_SEPARATOR)
    if not separator:
        return FolderRegistry(spelling)
    if not archive or not folder:
        raise ValueError(f"{spelling}: write <archive.zip>{ARCHIVE_SEPARATOR}<folder in it>")
    return ArchiveRegistry(archive, folder)


def download_only(source):
    """The ids of the layouts the apps only download, sorted."""
    index = json.loads((Path(source) / INDEX_NAME).read_text(encoding="utf-8"))
    return sorted(
        entry["id"] for entry in index["layouts"] if entry.get("distribution") == DOWNLOAD_ONLY
    )


def bound_files(source):
    """Yield (extension id, stem, declared sections) for every source binding, sorted."""
    manifests = sorted(source.glob("*/" + MANIFEST_NAME))
    for manifest in manifests:
        document = tomllib.loads(manifest.read_text(encoding="utf-8"))
        bindings = document.get("extension", {}).get("hotstring_bindings", {})
        if not isinstance(bindings, dict):
            raise ValueError(f"{manifest}: hotstring_bindings is not a table")
        for stem in sorted(bindings):
            sections = bindings[stem].get("sections", [])
            if not isinstance(sections, list) or not all(isinstance(s, str) for s in sections):
                raise ValueError(f"{manifest}: binding {stem} declares invalid sections")
            yield manifest.parent.name, stem, sections


def check(source, packaged):
    """Return the receipt lines of a complete packaged registry; raise on the first gap.

    `packaged` is a FolderRegistry or an ArchiveRegistry (packaged_registry).
    """
    held = sorted(set(download_only(source)) & packaged.folders())
    if held:
        raise ValueError(f"the package holds the files of download-only layouts: {', '.join(held)}")
    receipts = []
    for extension, stem, sections in bound_files(source):
        relative = Path(extension, HOTSTRINGS_SUBDIR, stem + ".toml")
        payload = packaged.read(relative)
        if payload != (source / relative).read_bytes():
            raise ValueError(f"packaged bound file {relative} differs from its source")
        declared = tomllib.loads(payload.decode("utf-8")).get("_meta", {}).get("sections_order", [])
        missing = [section for section in sections if section not in declared]
        if missing:
            raise ValueError(f"packaged bound file {relative} lacks sections {missing}")
        receipts.append(
            f"{relative.as_posix()} sha256={hashlib.sha256(payload).hexdigest()}"
            f" sections={','.join(sections) or '*'}"
        )
    if not receipts:
        raise ValueError(f"source registry {source} binds no hotstring file")
    return receipts


def main(argv):
    if len(argv) == 2 and argv[0] == LIST_OPTION:
        print("\n".join(download_only(argv[1])))
        return 0
    if len(argv) != 2:
        print(
            "usage: check_layout_extension_payload.py <source registry>"
            " <packaged registry | archive.zip::folder>\n"
            f"       check_layout_extension_payload.py {LIST_OPTION} <source registry>",
            file=sys.stderr,
        )
        return 2
    try:
        receipts = check(Path(argv[0]), packaged_registry(argv[1]))
    except (OSError, ValueError, tomllib.TOMLDecodeError, zipfile.BadZipFile) as error:
        print(f"[layout-extension-payload] REFUSED: {error}", file=sys.stderr)
        return 1
    for line in receipts:
        print(f"[layout-extension-payload] {line}")
    print(f"[layout-extension-payload] PASS bound={len(receipts)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
