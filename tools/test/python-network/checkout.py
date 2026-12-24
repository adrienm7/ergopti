# tools/test/python-network/checkout.py
"""The checkout these tests belong to: its root and its path resolver."""

import sys
from pathlib import Path

ROOT = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest" / "paths.json").is_file()
)
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tools.lib.paths import repo, shared  # noqa: E402, F401
