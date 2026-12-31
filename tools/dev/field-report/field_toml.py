#!/usr/bin/env python3
# tools/dev/field-report/field_toml.py
"""Read TOML files on every Python a field report collector may meet.

tomllib is in the standard library from Python 3.11 on, and the collectors run
the first python3 of the machine: the one Apple's command line tools install is
3.9, where a report stopped before its first step. The pip of those older
Pythons (21.2 and later) carries the same parser under its original name, tomli.
"""

try:
    import tomllib as _parser
except ModuleNotFoundError:
    try:
        from pip._vendor import tomli as _parser
    except ImportError:
        raise SystemExit(
            "TOML cannot be read: install Python 3.11 or newer, or pip 21.2 or newer for this Python."
        ) from None

TOMLDecodeError = _parser.TOMLDecodeError


def load(path):
    """Returns one parsed TOML file.

    Args:
        path: The TOML file.

    Returns:
        The parsed document.
    """
    # The older parsers differ on the handle they read, never on a text.
    return _parser.loads(path.read_bytes().decode("utf-8"))
