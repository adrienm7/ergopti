"""Convert a macOS .keylayout keyboard layout into the files Linux reads.

``convert()`` gives the texts, ``write()`` puts them in a folder, and the ``ergopti-xkb``
command does both. The converter is the one the Ergopti installers use; this module gives it
the table of physical keys, so a caller names no file of its own.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import List, Optional, Sequence

from .keylayout_to_xkb import (
    Conversion,
    KeylayoutError,
    load_keycodes,
    parse_keylayout,
    write_package,
)
from .keylayout_to_xkb import convert_layout as _convert_layout

__all__ = ["Conversion", "KeylayoutError", "convert", "main", "write"]

KEYCODES = Path(__file__).resolve().parent / "data" / "mac_keycodes.json"


def convert(
    keylayout: str, layout_id: str, name: Optional[str] = None, convention: str = "iso"
) -> Conversion:
    """Convert the text of a .keylayout.

    Args:
        keylayout: The content of the file.
        layout_id: The name XKB gives the layout: letters, digits and underscores.
        name: What a desktop shows in its list of layouts; the id by default.
        convention: How the file numbers the two keys Apple swaps, "iso" or "ansi".

    Returns:
        The result: ``symbols_text`` and ``compose_text`` are the two files, and
        ``unheld_states`` names the dead keys Linux cannot hold.

    Raises:
        KeylayoutError: On a file that is no .keylayout, or an id XKB refuses.
    """
    layout = parse_keylayout(keylayout)
    return _convert_layout(
        layout, load_keycodes(KEYCODES, convention), layout_id, name or layout_id
    )


def write(result: Conversion, folder: Path, layout_id: str) -> List[Path]:
    """Write the XKB symbols, their key type and the XCompose file, and return their paths."""
    return write_package(result, Path(folder), layout_id)


def main(argv: Optional[Sequence[str]] = None) -> int:
    """Run the ``ergopti-xkb`` command."""
    parser = argparse.ArgumentParser(
        prog="ergopti-xkb", description="Convert a macOS .keylayout into XKB and XCompose files."
    )
    parser.add_argument("keylayout", type=Path)
    parser.add_argument("--id", help="letters, digits and _ (default: from the file's name)")
    parser.add_argument("--name", help="what a desktop shows (default: the id)")
    parser.add_argument("--convention", choices=("iso", "ansi"), default="iso")
    parser.add_argument("--out", type=Path, default=Path("."), help="folder (default: this one)")
    args = parser.parse_args(argv)
    layout_id = args.id or "".join(c if c.isalnum() else "_" for c in args.keylayout.stem.lower())
    try:
        text = args.keylayout.read_text(encoding="utf-8")
        result = convert(text, layout_id, args.name, args.convention)
        for path in write(result, args.out, layout_id):
            print(path)
    except (OSError, KeylayoutError) as error:
        print("ergopti-xkb: %s" % error, file=sys.stderr)
        return 1
    if result.unheld_states:
        states = ", ".join(result.unheld_states)
        print("ergopti-xkb: Linux types these dead keys once: %s" % states, file=sys.stderr)
    return 0
