#!/usr/bin/env python3
"""
==============================================================================
MODULE: Static Bundle Builder
DESCRIPTION:
Assembles the runtime assets the compiled Windows executable reads into a single
zip archive. The compiled AHK script embeds this archive via FileInstall and
extracts it on first launch (core/lifecycle/engine/bundle.ahk), so the EXE is self-contained.
What ships is declared in tools/build/windows/windows_bundle_manifest.json; this script
only resolves and writes it.

FEATURES & RATIONALE:
1. One declaration: the manifest is the single source of the file set, so the
        build and tools/test/test-windows-bundle-manifest.cjs (which proves every
        path the Windows sources read is shipped) see the same selection.
2. Mirror the dev layout: each include keeps its repository-relative shape, so
        every _StaticDir, _SharedDir and _VendorDir read site resolves the same
        file from source and from the extracted bundle.
3. Ship only what the driver reads: first launch extracts every entry with
        the system tar.exe, whose cost grows with the file count, so test corpora, Lua
        modules, documentation and other-driver data stay out.
4. Fail fast: a missing include source or required asset, an unknown manifest
        key or a shipped path under a not_shipped entry aborts the build instead of
        producing an exe that breaks on a user's machine.
5. --list prints the resolved selection as JSON without writing the zip.
6. Comments stay home: the sources the manifest's compact globs name lose
        their comments on the way (compact-bundle-sources.cjs), each line keeping its
        number.
7. Build outputs: a required asset may name the Windows builder that writes
        it (built_by), such as the precompiled screen vision assembly. Writing
        the zip refuses it missing; --list, which Linux gates read, reports it
        with its builder instead, since only a Windows job can produce it.
8. Keys once: the files the manifest's key_template globs name ship without the
        keys they share with its template (bundle_key_template.py); the inventory
        holds their real bytes, which the installation puts back.
==============================================================================
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import zipfile
from dataclasses import dataclass
from pathlib import Path

from bundle_key_template import TemplateError, without_keys

# The executable name is declared once in common/core/text/data/identifiers.json.
_IDENTIFIERS = (
    Path(__file__).resolve().parent.parent.parent.parent
    / "apps/ergoptia/src/common/core/text/data/identifiers.py"
)
sys.path.insert(0, str(_IDENTIFIERS.parent))
_bytecode_default = sys.dont_write_bytecode
sys.dont_write_bytecode = True  # a cache beside the shared data would ship in the bundles
from identifiers import APP  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent.parent.parent / "lib" / "_generated"))
from repo_paths import IDS  # noqa: E402  (the generated projection of manifest/paths.json)

sys.dont_write_bytecode = _bytecode_default

# Repository root: tools/build/ is two levels below it.
DEFAULT_REPO_ROOT = Path(__file__).resolve().parent.parent.parent.parent

MANIFEST_REL = "tools/build/windows/windows_bundle_manifest.json"

DEFAULT_OUTPUT_REL = "apps/ergoptia/src/windows/build/static_bundle.zip"

MANIFEST_SCHEMA_VERSION = 1

# Takes comments out of the sources the manifest's compact rule names.
COMPACTOR = Path(__file__).resolve().parent / "compact-bundle-sources.cjs"

# Maximum deflate effort: the zip is built once per release and embedded in the
# exe, so a smaller archive is worth the extra build time.
ZIP_COMPRESS_LEVEL = 9


# =================================
# =================================
# ======= 1/ Manifest Model =======
# =================================
# =================================


class BundleError(Exception):
    """A manifest or source-tree state that must stop the build."""


def _matches_any(repo_path: str, patterns: tuple[re.Pattern[str], ...]) -> bool:
    """True when one of the compiled globs covers the whole path."""
    return any(p.fullmatch(repo_path) for p in patterns)


@dataclass(frozen=True)
class Include:
    """A file or directory copied to ``dest`` inside the zip."""

    source: str
    dest: str
    built_by: str | None = None


@dataclass(frozen=True)
class CompactRule:
    """The shipped sources that lose their comments on the way into the zip."""

    patterns: tuple[re.Pattern[str], ...]
    exceptions: tuple[re.Pattern[str], ...]

    def matches(self, repo_path: str) -> bool:
        """Returns True when ``repo_path`` ships without its comments."""
        return _matches_any(repo_path, self.patterns) and not _matches_any(
            repo_path, self.exceptions
        )


@dataclass(frozen=True)
class KeyTemplateRule:
    """The files that ship without the keys they share with the one ``template`` matches."""

    template: re.Pattern[str]
    patterns: tuple[re.Pattern[str], ...]

    def matches(self, repo_path: str) -> bool:
        """Returns True when ``repo_path`` ships without its keys."""
        return not self.template.fullmatch(repo_path) and _matches_any(repo_path, self.patterns)


@dataclass(frozen=True)
class ExcludeGroup:
    """Files under an include that stay out of the zip."""

    name: str
    patterns: tuple[re.Pattern[str], ...]
    exceptions: tuple[re.Pattern[str], ...]
    may_be_empty: bool

    def matches(self, repo_path: str) -> bool:
        """Returns True when ``repo_path`` is excluded by this group."""
        return _matches_any(repo_path, self.patterns) and not _matches_any(
            repo_path, self.exceptions
        )


@dataclass(frozen=True)
class Manifest:
    """The validated content of windows_bundle_manifest.json."""

    includes: tuple[Include, ...]
    excludes: tuple[ExcludeGroup, ...]
    not_shipped: tuple[str, ...]
    required: tuple[Include, ...]
    compact: CompactRule | None
    key_template: KeyTemplateRule | None = None


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    """Compiles a manifest glob matched against a whole repository-relative path.

    ``**/`` spans zero or more directories, a trailing ``**`` spans the rest of
    the path, and ``*`` and ``?`` never cross a ``/``.
    """
    if not pattern or pattern.startswith("/") or "\\" in pattern:
        raise BundleError(f"invalid glob {pattern!r}: use a relative path with '/' separators")
    parts: list[str] = []
    i = 0
    while i < len(pattern):
        if pattern.startswith("**/", i):
            parts.append("(?:[^/]+/)*")
            i += 3
        elif pattern.startswith("**", i):
            parts.append(".*")
            i += 2
        elif pattern[i] == "*":
            parts.append("[^/]*")
            i += 1
        elif pattern[i] == "?":
            parts.append("[^/]")
            i += 1
        else:
            parts.append(re.escape(pattern[i]))
            i += 1
    return re.compile("".join(parts))


def _require_keys(entry: object, where: str, required: set[str], optional: set[str]) -> dict:
    """Rejects a manifest object with a missing or unknown key."""
    if not isinstance(entry, dict):
        raise BundleError(f"{where} must be an object")
    missing = required - entry.keys()
    unknown = entry.keys() - required - optional
    if missing:
        raise BundleError(f"{where} lacks {sorted(missing)}")
    if unknown:
        raise BundleError(f"{where} has unknown key(s) {sorted(unknown)}")
    return entry


def _require_text(value: object, where: str) -> str:
    """Returns a non-empty string or raises."""
    if not isinstance(value, str) or not value.strip():
        raise BundleError(f"{where} must be a non-empty string")
    return value


def _require_source(value: object, where: str) -> str:
    """Returns a repository path; a ``{id}`` it holds is a root of manifest/paths.json."""

    def root(match: re.Match[str]) -> str:
        if match[1] not in IDS:
            raise BundleError(f"{where} names no path of manifest/paths.json: {match[0]}")
        return IDS[match[1]]

    return re.sub(r"\{([^{}]*)\}", root, _require_text(value, where)).rstrip("/")


def _require_patterns(value: object, where: str) -> tuple[re.Pattern[str], ...]:
    """Compiles a non-empty list of globs."""
    if not isinstance(value, list) or not value:
        raise BundleError(f"{where} must be a non-empty list of globs")
    return tuple(glob_to_regex(_require_text(g, where)) for g in value)


def _parse_include(entry: object, where: str, *, may_be_built: bool = False) -> Include:
    """Validates one include or required entry; only a required one may be built."""
    fields = _require_keys(
        entry, where, {"source", "dest"}, {"why", "built_by"} if may_be_built else {"why"}
    )
    if "why" in fields:
        _require_text(fields["why"], f"{where}.why")
    return Include(
        source=_require_source(fields["source"], f"{where}.source"),
        dest=_require_text(fields["dest"], f"{where}.dest").rstrip("/"),
        built_by=_require_text(fields["built_by"], f"{where}.built_by")
        if "built_by" in fields
        else None,
    )


def load_manifest(path: Path) -> Manifest:
    """Reads and validates the bundle manifest."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise BundleError(f"cannot read the bundle manifest {path}: {exc}") from exc
    _require_keys(
        data,
        "manifest",
        {"schema_version", "include", "exclude", "not_shipped", "required"},
        {"$comment", "compact", "key_template"},
    )
    if data["schema_version"] != MANIFEST_SCHEMA_VERSION:
        raise BundleError(
            f"manifest schema_version {data['schema_version']!r} is not {MANIFEST_SCHEMA_VERSION}"
        )

    includes = tuple(
        _parse_include(entry, f"include[{i}]") for i, entry in enumerate(data["include"])
    )
    if not includes:
        raise BundleError("manifest declares no include")

    excludes: list[ExcludeGroup] = []
    for i, entry in enumerate(data["exclude"]):
        where = f"exclude[{i}]"
        fields = _require_keys(entry, where, {"name", "globs", "why"}, {"except", "may_be_empty"})
        _require_text(fields["why"], f"{where}.why")
        may_be_empty = fields.get("may_be_empty", False)
        if not isinstance(may_be_empty, bool):
            raise BundleError(f"{where}.may_be_empty must be a boolean")
        excludes.append(
            ExcludeGroup(
                name=_require_text(fields["name"], f"{where}.name"),
                patterns=_require_patterns(fields["globs"], f"{where}.globs"),
                exceptions=(
                    _require_patterns(fields["except"], f"{where}.except")
                    if "except" in fields
                    else ()
                ),
                may_be_empty=may_be_empty,
            )
        )
    names = [group.name for group in excludes]
    if len(names) != len(set(names)):
        raise BundleError(f"duplicate exclude group name in {names}")

    not_shipped: list[str] = []
    for i, entry in enumerate(data["not_shipped"]):
        fields = _require_keys(entry, f"not_shipped[{i}]", {"path", "why"}, set())
        _require_text(fields["why"], f"not_shipped[{i}].why")
        not_shipped.append(_require_text(fields["path"], f"not_shipped[{i}].path").rstrip("/"))

    required = tuple(
        _parse_include(entry, f"required[{i}]", may_be_built=True)
        for i, entry in enumerate(data["required"])
    )
    compact = None
    if "compact" in data:
        fields = _require_keys(data["compact"], "compact", {"globs", "why"}, {"except"})
        _require_text(fields["why"], "compact.why")
        compact = CompactRule(
            patterns=_require_patterns(fields["globs"], "compact.globs"),
            exceptions=(
                _require_patterns(fields["except"], "compact.except") if "except" in fields else ()
            ),
        )
    key_template = None
    if "key_template" in data:
        fields = _require_keys(
            data["key_template"], "key_template", {"template", "globs", "why"}, set()
        )
        _require_text(fields["why"], "key_template.why")
        key_template = KeyTemplateRule(
            template=glob_to_regex(_require_text(fields["template"], "key_template.template")),
            patterns=_require_patterns(fields["globs"], "key_template.globs"),
        )
    return Manifest(includes, tuple(excludes), tuple(not_shipped), required, compact, key_template)


# ==================================
# ==================================
# ======= 2/ Selection Logic =======
# ==================================
# ==================================


@dataclass(frozen=True)
class Selection:
    """The resolved bundle: (source, arcname) pairs and per-group exclusion counts."""

    files: tuple[tuple[Path, str], ...]
    excluded: dict[str, int]
    unbuilt: tuple[Include, ...] = ()


def _is_under(repo_path: str, prefix: str) -> bool:
    """True when ``repo_path`` is ``prefix`` itself or lies below it."""
    return repo_path == prefix or repo_path.startswith(prefix + "/")


def resolve(repo_root: Path, manifest: Manifest, *, require_built: bool = True) -> Selection:
    """Resolves the manifest against the working tree.

    With ``require_built`` false, a required asset that names its builder and
    is absent is returned in ``unbuilt`` instead of refused; its builder must
    still exist, and an include must still ship it once it is built.
    """
    files: list[tuple[Path, str]] = []
    excluded = {group.name: 0 for group in manifest.excludes}
    arcnames: dict[str, str] = {}
    # A build output a single-file include ships (an assembly loaded beside its
    # worker) is absent until the Windows builder runs: the listing reports it
    # through its required entry instead of refusing the include.
    built_outputs = {
        (required.source, required.dest)
        for required in manifest.required
        if required.built_by is not None
    }
    for include in manifest.includes:
        source = repo_root / include.source
        if (
            not require_built
            and not source.exists()
            and (include.source, include.dest) in built_outputs
        ):
            continue
        if source.is_file():
            candidates = [(source, include.dest)]
        elif source.is_dir():
            candidates = [
                (path, f"{include.dest}/{path.relative_to(source).as_posix()}")
                for path in sorted(source.rglob("*"))
                if path.is_file()
            ]
        else:
            # Every include is a runtime dependency: a stale path once shipped an
            # exe without extension packs while CI stayed green.
            raise BundleError(f"include source '{include.source}' does not exist")
        for path, arcname in candidates:
            repo_path = path.relative_to(repo_root).as_posix()
            group = next((g for g in manifest.excludes if g.matches(repo_path)), None)
            if group is not None:
                excluded[group.name] += 1
                continue
            for blocked in manifest.not_shipped:
                if _is_under(repo_path, blocked):
                    raise BundleError(
                        f"'{repo_path}' is declared not_shipped but an include ships it"
                    )
            if arcname in arcnames:
                raise BundleError(
                    f"'{arcname}' is shipped from both '{arcnames[arcname]}' and '{repo_path}'"
                )
            arcnames[arcname] = repo_path
            files.append((path, arcname))

    unbuilt: list[Include] = []
    for required in manifest.required:
        if required.built_by is not None and not (repo_root / required.built_by).is_file():
            raise BundleError(
                f"required asset '{required.source}' names the missing builder '{required.built_by}'"
            )
        if not (repo_root / required.source).is_file() and required.built_by and not require_built:
            shipped = any(
                _is_under(required.source, include.source)
                and required.dest == include.dest + required.source[len(include.source) :]
                for include in manifest.includes
            )
            if not shipped or any(g.matches(required.source) for g in manifest.excludes):
                raise BundleError(
                    f"required asset '{required.source}' would not be shipped at '{required.dest}'"
                )
            unbuilt.append(required)
            continue
        if not (repo_root / required.source).is_file():
            raise BundleError(
                f"required asset '{required.source}' does not exist; build or restore it"
            )
        if arcnames.get(required.dest) != required.source:
            raise BundleError(
                f"required asset '{required.source}' is not shipped at '{required.dest}'"
            )
    return Selection(tuple(files), excluded, tuple(unbuilt))


def compactable(selection: Selection, rule: CompactRule | None, repo_root: Path) -> list[Path]:
    """Returns the selected sources the rule covers, refusing a rule that covers none."""
    if rule is None:
        return []
    paths = [
        path for path, _ in selection.files if rule.matches(path.relative_to(repo_root).as_posix())
    ]
    if not paths:
        raise BundleError("the compact rule matches no shipped file")
    return paths


def compact_sources(paths: list[Path]) -> dict[Path, bytes]:
    """Returns the comment-free bytes of every path.

    Raises:
        BundleError: When the compactor refuses a source.
    """
    if not paths:
        return {}
    run = subprocess.run(
        ["node", str(COMPACTOR), "windows"],
        input=json.dumps([str(path) for path in paths]).encode("utf-8"),
        capture_output=True,
        check=False,
    )
    if run.returncode != 0:
        raise BundleError(f"the compactor failed: {run.stderr.decode('utf-8', 'replace')}")
    texts = json.loads(run.stdout)
    return {path: texts[str(path)].encode("utf-8") for path in paths}


@dataclass(frozen=True)
class Keyless:
    """The shipped name of a template, and what ships of each file that lacks its keys."""

    template: str
    files: dict[str, bytes]


def _shipped_bytes(path: Path, compacted: dict[Path, bytes]) -> bytes:
    """The bytes an installation has of a source: the compacted ones where there are."""
    return compacted[path] if path in compacted else path.read_bytes()


def take_keys_out(
    selection: Selection,
    rule: KeyTemplateRule | None,
    repo_root: Path,
    compacted: dict[Path, bytes],
) -> Keyless | None:
    """Returns what ships of the files the rule covers, refusing a rule that covers none.

    The installation puts the keys back from the template it received, so both sides are
    read as they ship: a compacted template no longer has the lines of its source.
    """
    if rule is None:
        return None
    named = {path.relative_to(repo_root).as_posix(): (path, name) for path, name in selection.files}
    templates = [
        shipped for repo_path, shipped in named.items() if rule.template.fullmatch(repo_path)
    ]
    if len(templates) != 1:
        raise BundleError(f"the key template must be one shipped file, not {len(templates)}")
    path, template = templates[0]
    keys = _shipped_bytes(path, compacted).decode("utf-8")
    files = {}
    for repo_path, (path, name) in named.items():
        if not rule.matches(repo_path):
            continue
        try:
            text = _shipped_bytes(path, compacted).decode("utf-8")
            files[name] = without_keys(keys, text).encode("utf-8")
        except TemplateError as exc:
            raise BundleError(f"'{repo_path}' cannot ship without its keys: {exc}") from exc
    if not files:
        raise BundleError("the key_template rule matches no shipped file")
    return Keyless(template, files)


def _ahk_text(text: str) -> str:
    """An AutoHotkey string literal."""
    return '"' + text.replace("`", "``").replace('"', '`"') + '"'


def write_bundle(
    selection: Selection,
    output: Path,
    compacted: dict[Path, bytes],
    keyless: Keyless | None = None,
) -> None:
    """Writes the archive and compiled inventory from the same immutable bytes."""
    output.parent.mkdir(parents=True, exist_ok=True)
    rows = []
    shipped = keyless.files if keyless else {}
    with zipfile.ZipFile(
        output, mode="w", compression=zipfile.ZIP_DEFLATED, compresslevel=ZIP_COMPRESS_LEVEL
    ) as archive:
        for path, arcname in selection.files:
            data = _shipped_bytes(path, compacted)
            archive.writestr(
                zipfile.ZipInfo.from_file(path, arcname),
                shipped.get(arcname, data),
                compress_type=zipfile.ZIP_DEFLATED,
                compresslevel=ZIP_COMPRESS_LEVEL,
            )
            rows.append(
                f'        [{_ahk_text(arcname)}, {len(data)}, "{hashlib.sha256(data).hexdigest()}"],'
            )
    if not rows:
        raise BundleError("cannot compile an empty runtime inventory")
    inventory = (
        "; build/bundle_inventory.ahk\n"
        "; AUTO-GENERATED by tools/build/release/build_static_bundle.py.\n"
        "; DO NOT EDIT BY HAND. Embedded assets must match these exact bytes.\n\n"
        "; ===========================================\n"
        "; ===========================================\n"
        "; ======= 1/ Compiled asset inventory =======\n"
        "; ===========================================\n"
        "; ===========================================\n\n"
        "_Bundle_CompiledAssetInventory() {\n    return [\n"
        + "\n".join(rows[:-1] + [rows[-1].rstrip(",")])
        + "\n    ]\n}\n"
    )
    if keyless:
        inventory += (
            "\n; The files the installation gives the keys of Template back to.\n"
            "_Bundle_CompiledKeyless() {\n"
            f"    return {{ Template: {_ahk_text(keyless.template)}, Files: [\n"
            + ",\n".join(f"        {_ahk_text(name)}" for name in keyless.files)
            + "\n    ] }\n}\n"
        )
    output.with_name("bundle_inventory.ahk").write_text(
        inventory, encoding="utf-8-sig", newline="\n"
    )


# =================================
# =================================
# ======= 3/ CLI Entrypoint =======
# =================================
# =================================


def main() -> int:
    parser = argparse.ArgumentParser(description=f"Assemble the {APP['exe']} static bundle.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=DEFAULT_REPO_ROOT,
        help="Repository root (default: two levels above tools/build/).",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help=f"Output zip path (default: <repo>/{DEFAULT_OUTPUT_REL}).",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="Print the resolved selection as JSON instead of writing the zip.",
    )
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    try:
        manifest = load_manifest(repo_root / MANIFEST_REL)
        selection = resolve(repo_root, manifest, require_built=not args.list)
        paths = compactable(selection, manifest.compact, repo_root)
    except BundleError as exc:
        print(f"[bundle] ERROR: {exc}", file=sys.stderr)
        return 1

    if args.list:
        # A built asset names its builder whether or not it is built yet, so a
        # checkout that ran the builder lists the same rows as one that did not.
        builders = {
            required.source: required.built_by
            for required in manifest.required
            if required.built_by is not None
        }
        listing = {
            "files": [
                {
                    "source": path.relative_to(repo_root).as_posix(),
                    "arcname": arcname,
                    **(
                        {"built_by": builders[path.relative_to(repo_root).as_posix()]}
                        if path.relative_to(repo_root).as_posix() in builders
                        else {}
                    ),
                }
                for path, arcname in selection.files
            ]
            + [
                {"source": asset.source, "arcname": asset.dest, "built_by": asset.built_by}
                for asset in selection.unbuilt
            ],
            "excluded": selection.excluded,
            "compacted": [path.relative_to(repo_root).as_posix() for path in paths],
        }
        json.dump(listing, sys.stdout, indent=1)
        sys.stdout.write("\n")
        return 0

    output = (args.output or repo_root / DEFAULT_OUTPUT_REL).resolve()
    print(f"[bundle] Repo root  : {repo_root}")
    print(f"[bundle] Output     : {output}")
    for name, count in selection.excluded.items():
        print(f"[bundle] Excluded   : {count:4d} file(s) by {name}")
    try:
        compacted = compact_sources(paths)
        keyless = take_keys_out(selection, manifest.key_template, repo_root, compacted)
        write_bundle(selection, output, compacted, keyless)
    except (OSError, BundleError) as exc:
        # A partial archive or a stale inventory must never be embedded.
        output.unlink(missing_ok=True)
        output.with_name("bundle_inventory.ahk").unlink(missing_ok=True)
        print(f"[bundle] ERROR: cannot write {output}: {exc}", file=sys.stderr)
        return 1
    print(f"[bundle] Files      : {len(selection.files)} ({len(compacted)} without comments)")
    print(f"[bundle] Size       : {output.stat().st_size / 1024:.1f} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
