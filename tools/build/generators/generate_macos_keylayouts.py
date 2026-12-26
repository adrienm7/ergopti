# tools/build/generators/generate_macos_keylayouts.py

"""
==============================================================================
MODULE: macOS Keylayout Generation (repository binding)
DESCRIPTION:
Runs the macOS generator of @ergopti/generator on this repository: it reads
the KbdEdit exports kept by @ergopti/layouts (catalog/platforms/macos) and
writes the corrected .keylayout files and the bundle where the site and the
registry link them (catalog/platforms/macos/bundles of @ergopti/layouts). The generator itself
takes both folders as input and knows no repository path.

USAGE:
    python3 generate_macos_keylayouts.py [<file_v0.keylayout>]  (from the build tools folder)
==============================================================================
"""

from __future__ import annotations

import sys
from pathlib import Path

# The repository path resolver, in the lib folder beside this tool's folder.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent.parent / "lib"))
from paths import repo  # noqa: E402

sys.path.insert(0, str(repo("generator", "src", "macos")))
from generate_keylayouts import main  # noqa: E402

# The KbdEdit export the maintainer regenerates by default.
DEFAULT_EXPORT = "Ergopti_v2.2.2_v0.keylayout"

if __name__ == "__main__":
    main(
        sys.argv[1] if len(sys.argv) > 1 else DEFAULT_EXPORT,
        input_directory=repo("layouts.kbdedit"),
        output_directory=repo("layouts.macos_bundles"),
        overwrite=True,
    )
