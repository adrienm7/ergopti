"""Load the macOS generator modules for tests without leaking import state.

The sources import `utilities`, `data` and `tests` as top-level packages, so the
loader makes them importable, then restores `sys.path` and `sys.modules`.
colorama only colours the log lines and is not installed on every test host, so
a stand-in replaces it while the modules load.
"""

import importlib
import json
import re
import sys
import types
from pathlib import Path
from unittest import mock

GENERATOR_ROOT = Path(__file__).resolve().parents[4]
MACOS_ROOT = GENERATOR_ROOT / "src" / "macos"
SOURCE_PATHS = (
    MACOS_ROOT / "keylayout_generation",
    MACOS_ROOT,
    GENERATOR_ROOT / "src" / "common",
)
PRODUCTS_MANIFEST = next(
    path
    for folder in Path(__file__).resolve().parents
    if (path := folder / "manifest" / "products.json").is_file()
)
# The layout's names, which a product rename changes in the manifest alone.
_LAYOUT_NAMES = json.loads(PRODUCTS_MANIFEST.read_text(encoding="utf-8"))["products"]["layout"][
    "current"
]
LAYOUT_SLUG = _LAYOUT_NAMES["slug"]
LAYOUT_NAME = _LAYOUT_NAMES["display"]
LAYOUT_PLUS_NAME = _LAYOUT_NAMES["display_plus"]
LAYOUT_PLUS_PLUS_NAME = f"{LAYOUT_PLUS_NAME}+"
ISOLATED_PACKAGES = (
    "tests",
    "data",
    "utilities",
    "colorama",
    "bundle_creation",
    "keylayout_ansi_creation",
    "keylayout_correction",
    "keylayout_plus_creation",
)


def _colorama_stand_in() -> types.ModuleType:
    module = types.ModuleType("colorama")
    module.Fore = types.SimpleNamespace(RED="", GREEN="", BLUE="")
    module.Style = types.SimpleNamespace(RESET_ALL="")
    module.init = lambda **_kwargs: None
    return module


def ascii_default_encoding():
    """Fake a host whose default text encoding is ASCII, as a bare C locale is."""
    return mock.patch("io.text_encoding", lambda encoding, stacklevel=2: encoding or "ascii")


def load_modules(*names: str) -> list[types.ModuleType]:
    """Import the named modules afresh from the macOS generator sources."""

    def isolated(module_name: str) -> bool:
        return module_name.split(".")[0] in ISOLATED_PACKAGES + names

    saved_path = list(sys.path)
    saved_modules = {key: sys.modules.pop(key) for key in list(sys.modules) if isolated(key)}
    sys.path[:0] = [str(path) for path in SOURCE_PATHS]
    sys.modules["colorama"] = _colorama_stand_in()
    try:
        return [importlib.import_module(name) for name in names]
    finally:
        sys.path[:] = saved_path
        for key in list(sys.modules):
            if isolated(key):
                del sys.modules[key]
        sys.modules.update(saved_modules)


# Modifier combinations of the source layout, one per keyMapSelect index.
SOURCE_MODIFIERS = {
    0: "",
    1: "anyShift",
    2: "caps",
    3: "anyShift caps",
    4: "anyControl",
    5: "anyOption",
    6: "anyOption anyShift",
    7: "old7",
    8: "old8",
}


def key(code: int, attribute: str, value: str) -> str:
    """Build one self-closing <key> element."""
    return f'<key code="{code}" {attribute}="{value}"/>'


def build_keylayout(
    keymaps: dict[int, list[str]],
    actions: dict[str, str] | None = None,
    terminators: tuple[tuple[str, str], ...] = (("s1", "^"),),
    name: str = "Ergopti v2.2.0",
) -> str:
    """Build a small keylayout with the structure KbdEdit exports."""
    selects = "".join(
        f'\n\t\t<keyMapSelect mapIndex="{index}">\n\t\t\t<modifier keys="{keys}"/>'
        "\n\t\t</keyMapSelect>"
        for index, keys in SOURCE_MODIFIERS.items()
    )
    maps = "".join(
        f'\n\t\t<keyMap index="{index}">'
        + "".join(f"\n\t\t\t{element}" for element in keymaps.get(index, []))
        + "\n\t\t</keyMap>"
        for index in sorted(set(keymaps) | set(range(9)))
    )
    blocks = "".join(
        f'\n\t\t<action id="{action_id}">\n\t\t\t<when state="none" output="{output}"/>'
        "\n\t\t</action>"
        for action_id, output in (actions or {}).items()
    )
    states = "".join(
        f'\n\t\t<when state="{state}" output="{output}"/>' for state, output in terminators
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        f'<keyboard group="126" id="-1" name="{name}" maxout="3">\n'
        "\t<layouts>\n"
        '\t\t<layout first="0" last="0" modifiers="f4" mapSet="16c"/>\n'
        "\t</layouts>\n"
        f'\t<modifierMap id="f4" defaultIndex="0">{selects}\n\t</modifierMap>\n'
        f'\t<keyMapSet id="16c">{maps}\n\t</keyMapSet>\n'
        f"\t<actions>{blocks}\n\t</actions>\n"
        f"\t<terminators>{states}\n\t</terminators>\n"
        "</keyboard>"
    )


def keymap(content: str, index: int) -> dict[int, tuple[str, str]]:
    """Map each key code of one keyMap to its (attribute, raw value)."""
    block = re.search(rf'<keyMap index="{index}">(.*?)</keyMap>', content, re.DOTALL)
    found = re.findall(r'<key code="(\d+)" (output|action)="([^"]*)"\s*/>', block.group(1))
    return {int(code): (attribute, value) for code, attribute, value in found}


def action_states(content: str, action_id: str) -> list[dict[str, str]]:
    """Return the attributes of each <when> of one action, in document order."""
    block = re.search(
        rf'<action id="{re.escape(action_id)}">(.*?)</action>', content, re.DOTALL
    ).group(1)
    return [
        dict(re.findall(r'(\w+)="([^"]*)"', when)) for when in re.findall(r"<when [^>]*>", block)
    ]
