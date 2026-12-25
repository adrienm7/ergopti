"""Layouts of a few keys and their conversion, for the XKB converter tests.

The helpers write a .keylayout from keyMaps, state tables and terminators, and
convert it with one table key per key, so a test states only the rule it checks.
"""

from __future__ import annotations

import importlib
import io
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

GENERATION_DIR = Path(__file__).resolve().parents[4] / "src" / "linux" / "xkb_generation"


def load_generation_module(name: str) -> Any:
    """Import a module of the XKB generation folder, leaving sys.path as it was."""
    saved = list(sys.path)
    sys.path.insert(0, str(GENERATION_DIR))
    try:
        return importlib.import_module(name)
    finally:
        sys.path[:] = saved


converter = load_generation_module("keylayout_to_xkb")

# Keys of the symbols template the layouts below use, by macOS code.
KEY_NAMES = ["AC%02d" % row for row in range(1, 12)] + ["AD%02d" % row for row in range(1, 13)]
SINGLE_MAP = '<modifierMap id="m" defaultIndex="0"/>'
# Shift selects the second keyMap; every other level reads the first one.
SHIFT_MAP = (
    '<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="1">'
    '<modifier keys="shift caps?"/></keyMapSelect></modifierMap>'
)

DEFAULT_LAYOUTS = '<layouts><layout first="0" last="17" mapSet="s" modifiers="m"/></layouts>'
DEFAULT_MODIFIERS = '<modifierMap id="m" defaultIndex="0"></modifierMap>'


def output(text: str) -> str:
    return 'output="%s"' % text


def action(name: str) -> str:
    return 'action="%s"' % name


def keylayout(
    maps: Sequence[Sequence[str]],
    actions: Optional[Dict[str, Dict[str, Tuple[Optional[str], Optional[str]]]]] = None,
    terminators: Optional[Dict[str, str]] = None,
    modifiers: str = SINGLE_MAP,
) -> str:
    """A .keylayout: keyMaps as lists of key attributes, actions as state tables."""
    parts = ['<keyboard name="Sample"><layout first="0" mapSet="s" modifiers="m"/>', modifiers]
    parts.append('<keyMapSet id="s">')
    for index, keys in enumerate(maps):
        parts.append('<keyMap index="%d">' % index)
        parts.extend('<key code="%d" %s/>' % (code, value) for code, value in enumerate(keys))
        parts.append("</keyMap>")
    parts.append("</keyMapSet><actions>")
    for name, whens in (actions or {}).items():
        parts.append('<action id="%s">' % name)
        for state, (typed, entered) in whens.items():
            parts.append('<when state="%s"' % state)
            parts.append("" if typed is None else ' output="%s"' % typed)
            parts.append("" if entered is None else ' next="%s"' % entered)
            parts.append("/>")
        parts.append("</action>")
    parts.append("</actions><terminators>")
    for state, typed in (terminators or {}).items():
        parts.append('<when state="%s" output="%s"/>' % (state, typed))
    parts.append("</terminators></keyboard>")
    return "".join(parts)


def convert(
    maps: Sequence[Sequence[str]],
    actions: Optional[dict] = None,
    terminators: Optional[dict] = None,
    modifiers: str = SINGLE_MAP,
    hints: Any = None,
) -> Any:
    """Convert a sample layout with one table key per key of its first keyMap."""
    keycodes = [(KEY_NAMES[code], code, False) for code in range(len(maps[0]))]
    text = keylayout(maps, actions, terminators, modifiers)
    return converter.convert(text, keycodes, "sample", "Sample", hints)


def document(body: str, layouts: str = DEFAULT_LAYOUTS, modifiers: str = DEFAULT_MODIFIERS) -> str:
    """A .keylayout holding ``body`` after its layouts and modifier map."""
    return '<keyboard group="0" id="1" name="Sample">%s%s%s</keyboard>' % (
        layouts,
        modifiers,
        body,
    )


def parse_selects(selects: str, default_index: str = 'defaultIndex="7"') -> Any:
    """Parse a layout whose modifier map holds ``selects``."""
    return converter.parse_keylayout(
        document(
            '<keyMapSet id="s"/>',
            modifiers='<modifierMap id="m" %s>%s</modifierMap>' % (default_index, selects),
        )
    )


def dead(state: str) -> Dict[str, Tuple[Optional[str], Optional[str]]]:
    """The whens of a key that only enters ``state``."""
    return {"none": (None, state)}


def compose_file(*lines: str) -> str:
    return 'include "%L"\n\n' + "\n".join(lines) + "\n"


def compose_lines(result: Any) -> List[str]:
    """The written sequences, blank separators and header dropped."""
    lines = result.compose_text.split("\n")
    return [line for line in lines[2:] if line]


def base_symbols(result: Any) -> List[str]:
    return [names[0] for names in result.key_symbols.values()]


def run_captured(function: Callable[..., int], *arguments) -> Tuple[int, str, str]:
    """Exit code (returned or raised), standard output and standard error of a call."""
    stdout, stderr = io.StringIO(), io.StringIO()
    with redirect_stdout(stdout), redirect_stderr(stderr):
        try:
            code = function(*arguments)
        except SystemExit as stopped:
            code = stopped.code
    return code, stdout.getvalue(), stderr.getvalue()


class RefusalCase(unittest.TestCase):
    """Assertions on the text of a refusal, not only on its class."""

    def assert_refused(self, message: str, function, *args) -> None:
        with self.assertRaises(converter.KeylayoutError) as caught:
            function(*args)
        self.assertEqual(str(caught.exception), message)
