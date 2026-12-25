"""Where the tested installers live, and the names the files they install carry.

Importing it puts the installers' folder first on the module path. The
installers keep the application's former name in the files they own: a machine
installed under that name must still be recognised.
"""

import json
import sys
from pathlib import Path

ROOT = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest" / "paths.json").is_file()
)
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tools.lib.paths import repo  # noqa: E402

INSTALLER_DIR = repo("ergopti.linux.xkb_installation")
sys.path.insert(0, str(INSTALLER_DIR))

_PRODUCTS = json.loads((ROOT / "manifest" / "products.json").read_text(encoding="utf-8"))
_FORMER = _PRODUCTS["products"]["app"]["former"][0]

# The former application name, as written in the managed files' markers.
OWNER = _FORMER["file_stem"]
# Its folder form: the state files' prefix, and the plus variant of the layout.
PLUS = _FORMER["folder"]
PLUS_LABEL = _PRODUCTS["products"]["layout"]["current"]["display_plus"]
BUS_ROOT = _PRODUCTS["reverse_dns"]["current"]
