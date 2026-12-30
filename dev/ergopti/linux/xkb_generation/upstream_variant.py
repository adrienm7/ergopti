"""Writes the files that propose Ergopti to xkeyboard-config.

    python upstream_variant.py [--check]

xkeyboard-config is the keyboard database every Linux desktop ships. It takes a
layout as sections of `symbols/fr`, without a Compose file, a type of our own or
a version in the name. This derives those sections from the released layout
(Ergopti_v<version>.xkb, its .XCompose, and the same two for ANSI keyboards), so a new version is proposed by
running it again:

- the seven levels become the usual four (base, Shift, AltGr, Shift+AltGr); what
  Caps Lock does is what XKB's own types do, which is checked key by key, but for
  the letters under AltGr, which it capitalizes there; the Ctrl level is left out;
- a keysym our Compose file turns into a text (" ?" with its no-break space)
  becomes that text's own character;
- a keysym our Compose file uses as a dead key of its own becomes the character
  it shows, or the standard dead key that does the same.

--check fails when the committed files are not what the layout gives.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import generate_xkb_files

DATA_DIR = Path(__file__).resolve().parent / "data"
OUTPUT_DIR = Path(__file__).resolve().parents[3] / "docs" / "xkeyboard-config"

# A dead key of ours that the standard Compose table has too, by the character it shows.
STANDARD_DEAD_KEYS = {"µ": "dead_greek"}
COMPOSE_LINE = re.compile(r'^<(\w+)>\s*:\s*"([^"]+)"', re.MULTILINE)
KEY_LINE = re.compile(r"^\s*key <(\w+)>\s*\{[^\[]*\[group1\][^\[]*\[([^\]]+)\]\s*\}", re.MULTILINE)
LEVELS = 7
# The rows of the figure, from the top of the keyboard.
FIGURE_ROWS = (
    ("TLDE", *(f"AE{n:02}" for n in range(1, 13))),
    tuple(f"AD{n:02}" for n in range(1, 13)),
    (*(f"AC{n:02}" for n in range(1, 12)), "BKSL"),
    ("LSGT", *(f"AB{n:02}" for n in range(1, 11))),
)
DEAD_MARKS = {
    "dead_circumflex": "^",
    "dead_diaeresis": "¨",
    "dead_currency": "¤",
    "dead_greek": "µ",
}


class VariantError(ValueError):
    """The layout uses something the four standard levels cannot say."""


def keysyms() -> dict:
    """Character -> the name of its keysym."""
    return json.loads((DATA_DIR / "key_sym.json").read_text(encoding="utf-8"))["keysyms"]


def characters() -> dict:
    """Name of a keysym -> its character."""
    return {name: character for character, name in keysyms().items()}


def standard_keysyms(compose: str) -> dict:
    """What each keysym that a released .XCompose file rewrites stands for without it."""
    names = keysyms()
    result = {}
    for name, text in COMPOSE_LINE.findall(compose):
        if name.startswith("dead_"):
            continue
        character = text.strip()
        if len(character) != 1:
            raise VariantError(f"<{name}> types {text!r}, which no single key can")
        standard = STANDARD_DEAD_KEYS.get(character) or names.get(character)
        result[name] = standard or f"U{ord(character):04X}"
    return result


def read_levels(xkb: str, compose: str) -> dict:
    """The four levels of every key of one released layout."""
    standard, table = standard_keysyms(compose), characters()
    keys = {}
    for code, row in KEY_LINE.findall(xkb):
        levels = [name.strip() for name in row.split(",")]
        if len(levels) != LEVELS:
            raise VariantError(f"<{code}> has {len(levels)} levels, not {LEVELS}")
        base, caps, shift, caps_shift, _control, altgr, altgr_shift = levels
        # XKB takes a letter's own type: Caps Lock is Shift there, and nothing elsewhere
        letter = len(shown(base, table)) == 1 and shown(base, table).isalpha()
        if (caps, caps_shift) != ((shift, base) if letter else (base, shift)):
            raise VariantError(f"Caps Lock does something of its own on <{code}>")
        row = [standard.get(name, name) for name in (base, shift, altgr, altgr_shift)]
        keys[code] = row
    if not keys:
        raise VariantError("no key was read")
    return keys


def shown(name: str, table: dict) -> str:
    """One keysym as the figure and the comments show it."""
    if name == "space":
        return "␣"
    if name in DEAD_MARKS:
        return "*" + DEAD_MARKS[name]
    if re.fullmatch(r"U[0-9A-F]{4,6}", name):
        return chr(int(name[1:], 16))
    if name not in table:
        raise VariantError(f"unknown keysym {name}")
    return table[name]


def key_line(code: str, key: list, table: dict) -> str:
    levels = ", ".join(f"{name:<20}" for name in key)
    comment = " ".join(shown(name, table) for name in key)
    return f"    key <{code}> {{ [ {levels} ] }}; // {comment}"


def figure(keys: dict, table: dict) -> list:
    """The layout drawn as the other French layouts are: Shift above, AltGr on the right."""
    lines = []
    for index, codes in enumerate(FIGURE_ROWS):
        cells = []
        for code in codes:
            base, shift, altgr, altgr_shift = (shown(name, table) for name in keys[code])
            cells.append((f"{shift:<2} {altgr_shift:>2}", f"{base:<2} {altgr:>2}"))
        border = "┬".join("─" * 7 for _ in codes)
        lines.append(
            "// " + "  " * index + ("┌" + border + "┐" if index == 0 else "├" + border + "┤")
        )
        for half in (0, 1):
            lines.append(
                "// " + "  " * index + "│" + "│".join(f" {cell[half]} " for cell in cells) + "│"
            )
    lines.append("// " + "  " * 3 + "└" + "┴".join("─" * 7 for _ in FIGURE_ROWS[-1]) + "┘")
    return [line.rstrip() for line in lines]


def symbols(iso: dict, ansi: dict, version: str) -> str:
    """The two sections, as they go into symbols/fr."""
    table = characters()
    lines = [
        "// Ergopti",
        "//",
        "// Project page: https://ergopti.fr",
        "// Author: Adrien Moyaux",
        f"// Version: {version}",
        "//",
        "// Shift is above, AltGr on the right. A `*` before a character is a dead key.",
        "//",
        *figure(iso, table),
        "",
        "partial alphanumeric_keys",
        'xkb_symbols "ergopti" {',
        "",
        '    include "latin"',
        "",
        '    name[Group1]="French (Ergopti)";',
        "",
        *(key_line(code, iso[code], table) for code in sorted(iso)),
        "",
        '    include "level3(ralt_switch)"',
        "};",
        "",
        "// Ergopti for keyboards without the <LSGT> key, whose letter ê goes to <TLDE>.",
        "",
        "partial alphanumeric_keys",
        'xkb_symbols "ergopti_ansi" {',
        "",
        '    include "fr(ergopti)"',
        "",
        '    name[Group1]="French (Ergopti, ANSI variant)";',
        "",
        *(key_line(code, ansi[code], table) for code in sorted(ansi) if ansi[code] != iso[code]),
        "};",
    ]
    return "\n".join(lines) + "\n"


def released() -> tuple:
    """The newest released version and its folder."""
    folders = {}
    for folder in generate_xkb_files.LINUX_DIR.iterdir():
        match = re.fullmatch(r"v(\d+)_(\d+)_(\d+)", folder.name)
        if match:
            folders[tuple(int(part) for part in match.groups())] = folder
    if not folders:
        raise VariantError("no released version was found")
    version = max(folders)
    return ".".join(str(part) for part in version), folders[version]


def render() -> dict:
    """Every file of the proposal, by name."""
    version, folder = released()
    name = "Ergopti_" + folder.name
    iso, ansi = (
        read_levels(
            *(
                (folder / f"{name}{suffix}{extension}").read_text(encoding="utf-8")
                for extension in (".xkb", ".XCompose")
            )
        )
        for suffix in ("", "_ansi")
    )
    return {"symbols-fr.txt": symbols(iso, ansi, version)}


def main() -> int:
    parser = argparse.ArgumentParser(description="Write the xkeyboard-config proposal.")
    parser.add_argument("--check", action="store_true", help="fail when a file is not up to date")
    check = parser.parse_args().check
    stale = []
    for name, text in render().items():
        path = OUTPUT_DIR / name
        if check:
            if not path.exists() or path.read_text(encoding="utf-8") != text:
                stale.append(name)
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")
    if stale:
        print(f"stale: {', '.join(stale)}; run {Path(__file__).name}", file=sys.stderr)
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
