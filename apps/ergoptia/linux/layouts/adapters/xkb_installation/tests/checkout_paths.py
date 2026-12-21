"""The checkout folders the installer tests read, from the paths manifest.

The installer lives in the app's Linux code, apart from the layout's version
folders and the XKB generator's data; the repository path resolver names all
three, from the root that holds ``manifest/paths.json``.
"""

import sys
from pathlib import Path

REPO_ROOT = next(
    parent
    for parent in Path(__file__).resolve().parents
    if (parent / "manifest" / "paths.json").is_file()
)
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools.lib.paths import repo  # noqa: E402

LAYOUT_DIR = repo("ergopti.linux")
GENERATION_DIR = repo("ergopti.linux.xkb_generation")
LAYOUT_VERSION_DIR = LAYOUT_DIR / "v2_2_1"
