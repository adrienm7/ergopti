# tools/build/macos/macos_background_bundles.py
"""Refuse a macOS build whose helper bundles could show a Dock tile.

Every .app bundle the macOS build produces or installs, except the main
application and the user's own tools listed in USER_APPS, must declare
LSUIElement or LSBackgroundOnly as true. A helper without either key shows a
Dock tile each time it starts as an AppKit process; started in a loop, it is
the blank tile that flashed twice a second on a managed Mac (field report
2026-12-20). The rule is checked on the real output of each build, nested
bundles included, so a new helper or an upstream plist change fails the build
instead of reaching a user.

Usage:
  python3 macos_background_bundles.py check <tree> [--main <app>]

<tree> is an .app bundle or a folder that holds bundles; --main names the one
bundle that keeps its Dock presence (the application itself).
"""

from pathlib import Path
import plistlib
import sys
from xml.parsers.expat import ExpatError

# The keys that keep a bundle out of the Dock.
BACKGROUND_KEYS = ("LSUIElement", "LSBackgroundOnly")

# The user's own tools shipped inside the application: the user opens each one
# from the menu, it has windows, and its Dock tile is how the user returns to it.
USER_APPS = ("App Cloner.app", "Encryptor.app")


def is_true(value):
    """True for each spelling Launch Services reads as a true flag.

    Sparkle's Updater.app writes LSUIElement as the string "1"; a boolean, the
    integer 1 and the strings YES and true are read the same way.
    """
    if value is True:
        return True
    if type(value) is int:
        return value == 1
    if isinstance(value, str):
        return value.strip().lower() in ("1", "yes", "true")
    return False


def is_background(info):
    """True when the parsed Info.plist declares one background key as true."""
    return any(is_true(info.get(key)) for key in BACKGROUND_KEYS)


def bundles(tree):
    """Every .app bundle at or below tree, outermost first, symlinks not followed."""
    tree = Path(tree)
    found = []
    if tree.suffix == ".app" and tree.is_dir() and not tree.is_symlink():
        found.append(tree)
    for path in sorted(tree.rglob("*.app")):
        if path.is_dir() and not path.is_symlink() and path != tree:
            found.append(path)
    return found


def violations(tree, main=None):
    """The bundles under tree that could show a Dock tile, each with its reason."""
    main_path = Path(main).resolve() if main is not None else None
    problems = []
    for bundle in bundles(tree):
        if main_path is not None and bundle.resolve() == main_path:
            continue
        if bundle.name in USER_APPS:
            continue
        plist = bundle / "Contents" / "Info.plist"
        try:
            with plist.open("rb") as handle:
                info = plistlib.load(handle)
        except (OSError, plistlib.InvalidFileException, ValueError, ExpatError) as error:
            problems.append(f"{bundle}: Info.plist cannot be read ({error})")
            continue
        if not isinstance(info, dict):
            problems.append(f"{bundle}: Info.plist is not a dictionary")
        elif not is_background(info):
            problems.append(f"{bundle}: declares neither LSUIElement nor LSBackgroundOnly as true")
    return problems


def main(argv):
    """Command line entry: exit 0 when every helper is kept out of the Dock."""
    if len(argv) not in (2, 4) or argv[0] != "check" or (len(argv) == 4 and argv[2] != "--main"):
        print(__doc__, file=sys.stderr)
        return 64
    tree = Path(argv[1])
    if not tree.is_dir():
        print(f"macos_background_bundles: no folder at {tree}", file=sys.stderr)
        return 66
    main_app = argv[3] if len(argv) == 4 else None
    found = bundles(tree)
    problems = violations(tree, main_app)
    for problem in problems:
        print(f"macos_background_bundles: {problem}", file=sys.stderr)
    if problems:
        return 1
    print(
        f"macos_background_bundles: {len(found)} bundle(s) checked under {tree}; every helper stays out of the Dock."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
