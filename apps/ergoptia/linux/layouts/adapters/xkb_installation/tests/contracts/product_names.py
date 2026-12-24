"""The names the installed files carry, read from the products manifest.

The installers keep the application's former name in the files they own: a
machine installed under that name must still be recognised.
"""

import json
from pathlib import Path

_MANIFEST = next(
    folder / "manifest" / "products.json"
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest" / "products.json").is_file()
)
_PRODUCTS = json.loads(_MANIFEST.read_text(encoding="utf-8"))
_FORMER = _PRODUCTS["products"]["app"]["former"][0]

# The former application name, as written in the managed files' markers.
OWNER = _FORMER["file_stem"]
# Its folder form: the state files' prefix, and the plus variant of the layout.
PLUS = _FORMER["folder"]
PLUS_LABEL = _PRODUCTS["products"]["layout"]["current"]["display_plus"]
BUS_ROOT = _PRODUCTS["reverse_dns"]["current"]
