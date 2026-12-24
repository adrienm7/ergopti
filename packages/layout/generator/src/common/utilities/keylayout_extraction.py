"""
Utility for extracting information from keylayout files.
"""

import html
import re

try:
    from lxml import etree as LET
except ImportError:
    LET = None

from .logger import logger

LOGS_INDENTATION = "\t"


def extract_name(content: str) -> str:
    """
    Extracts the name string (e.g. My Key Layout)
    from the name attribute in the given file.
    Returns 'Unknown' if not found.
    """
    name_match = re.search(r'name="([^"]+)"', content)
    name = name_match.group(1) if name_match else "Unknown"

    return name


def extract_version(content: str) -> str:
    """Extract the version string from a keylayout file content.

    Args:
        content: The content of the keylayout file as a string.

    Returns:
        The extracted version string, or an empty string if not found.
    """
    name_match = re.search(r'name="([^"]+)"', content)
    if name_match:
        name_value = name_match.group(1)
        # Search for ' v' and extract everything after it until the end of the name tag
        v_match = re.search(r"( v.+)$", name_value)
        if v_match:
            return v_match.group(1).strip()
    return ""


def extract_keymap_body(body: str, index: int) -> str:
    """Extract only the inner body of a keyMap by index."""
    logger.info("%s🔹 Extracting body of keymap %d…", LOGS_INDENTATION + "\t", index)
    match = re.search(
        rf'<keyMap index="{index}">(.*?)</keyMap>',
        body,
        flags=re.DOTALL,
    )
    if not match:
        raise ValueError(f'<keyMap index="{index}"> block not found.')
    return match.group(1)


def extract_actions_body(body: str) -> str:
    """Extract the <actions>...</actions> block from a keylayout file body.

    Returns the inner content of the actions element (not including the
    surrounding tags) or an empty string if not present.
    """
    match = re.search(r"<actions>(.*?)</actions>", body, flags=re.DOTALL)
    if not match:
        return ""
    return match.group(1)


def get_symbol(keymap_body: str, macos_code: int, actions_body: str) -> str:
    """Extract the symbol (output or action) for a given macOS key code
    in a keyMap body.

    Simplified behavior:
    - If the <key ... output="..."> attribute exists for the macOS code,
      return the unescaped output.
    - If the key uses action="NAME":
        - if an <action name="NAME"> block exists in `actions_body` and
          it contains a `<when state="none" output="..."/>`, return that
          unescaped output;
        - otherwise return the action name ( NAME ).
    """
    match = re.search(
        rf'<key[^>]*code="{macos_code}"[^>]*\b(output|action)="([^"]+)"',
        keymap_body,
    )
    if not match:
        return ""

    kind = match.group(1)
    value = html.unescape(match.group(2))

    if kind == "output":
        return value

    # kind == 'action'
    action_name = value
    if not actions_body:
        return action_name

    # Find the action block and look for when state="none"
    action_block_re = rf'<action[^>]*id="{re.escape(action_name)}"[^>]*>(.*?)</action>'
    action_block = re.search(action_block_re, actions_body, flags=re.DOTALL)
    if not action_block:
        return action_name

    action_inner = action_block.group(1)
    when_none = re.search(
        r'<when[^>]*state="none"[^>]*output="([^"]+)"',
        action_inner,
    )
    if when_none:
        return html.unescape(when_none.group(1))

    return action_name
