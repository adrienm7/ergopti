# tools/build/release/bundle_key_template.py

"""Ships the keys of files that all have the same ones only once.

The interface texts are one JSON file for each language, and each repeats the same
8,500 keys. Deflate looks 32 KB back, never into another member of the zip, so those
keys cost 1.2 MB of the Windows executable. One file, the template, ships whole; the
others ship without each « key: » their line shares with the same line of the template.
core/lifecycle/engine/bundle_template.ahk puts the keys back right after the
extraction, before every file is compared with the inventory of its real bytes: the
two follow the same rule, and a difference between them stops the installation.
"""

from __future__ import annotations

# A line of JSON is its indentation and key up to this mark, then the value.
KEY_END = '": '
# What a value starts with. No line of a file may start with it: a line that does is
# one that lost its key.
VALUE_START = '"'


class TemplateError(Exception):
    """A file whose exact text would not come back."""


def _key_of(line: str) -> str:
    """What a line has before its value, empty for a line without a key."""
    end = line.find(KEY_END)
    return "" if end < 0 else line[: end + len(KEY_END)]


def without_keys(template: str, text: str) -> str:
    """Takes out of ``text`` the keys its lines share with those of ``template``."""
    keys = [_key_of(line) for line in template.split("\n")]
    kept = []
    for at, line in enumerate(text.split("\n")):
        key = keys[at] if at < len(keys) else ""
        shared = key and line.startswith(key + VALUE_START)
        kept.append(line[len(key) :] if shared else line)
    shipped = "\n".join(kept)
    if with_keys(template, shipped) != text:
        raise TemplateError("a line starts as a value does, so its key could not be put back")
    return shipped


def with_keys(template: str, shipped: str) -> str:
    """The text ``without_keys`` was given."""
    keys = [_key_of(line) for line in template.split("\n")]
    lines = shipped.split("\n")
    return "\n".join(
        (keys[at] if at < len(keys) else "") + line if line.startswith(VALUE_START) else line
        for at, line in enumerate(lines)
    )
