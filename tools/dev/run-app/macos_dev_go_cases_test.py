# tools/dev/run-app/macos_dev_go_cases_test.py

"""
==============================================================================
MODULE: Developer Go Toolchain Cases
DESCRIPTION:
What the private Go folder of a clone holds after its first download. The
download is a local archive; nothing reaches the network.
==============================================================================
"""

from __future__ import annotations

import contextlib
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import runpy
import sys
import tarfile
import tempfile
import unittest
from unittest import mock

SPEC = importlib.util.spec_from_file_location(
    "macos_dev_go_cases", Path(__file__).with_name("macos_dev_go.py")
)
owner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(owner)


class PrivateFolder(unittest.TestCase):
    def test_only_the_unpacked_toolchain_is_kept_never_the_download(self):
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as bundle:
            info = tarfile.TarInfo("go/bin/go")
            info.size, info.mode = 3, 0o755
            bundle.addfile(info, io.BytesIO(b"go\n"))
        data = buffer.getvalue()
        with tempfile.TemporaryDirectory(prefix="macos-dev-go-") as folder:
            root = Path(folder)
            pins = root / owner.GO_ARCHIVES
            pins.parent.mkdir(parents=True)
            archive = {
                "filename": "go.tgz",
                "size": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            }
            pins.write_text(
                json.dumps(
                    {"version": "go0", "url": "https://x/{filename}", "archives": {"m": archive}}
                )
            )
            with contextlib.redirect_stderr(io.StringIO()):
                owner.bootstrap(root, "go0", "m", lambda url, path: path.write_bytes(data))
            state = root / owner.GO_STATE
            self.assertEqual(
                sorted(p.relative_to(state).as_posix() for p in state.rglob("*")),
                ["go0", "go0/go", "go0/go/bin", "go0/go/bin/go"],
            )


if __name__ == "__main__":
    unittest.main()


class GeneratedPaths(unittest.TestCase):
    def test_the_checkout_projection_wins_over_a_namesake_on_the_search_path(self):
        with tempfile.TemporaryDirectory(prefix="macos-dev-go-") as decoy:
            Path(decoy, "repo_paths.py").write_text("def rel(*parts):\n    return 'decoy'\n")
            with (
                mock.patch.object(sys, "path", [decoy, *sys.path]),
                mock.patch.dict(sys.modules),
            ):
                sys.modules.pop("repo_paths", None)
                loaded = runpy.run_path(owner.__file__)
        self.assertEqual(loaded["CONTRACT"], owner.CONTRACT)
        self.assertNotEqual(loaded["CONTRACT"], "decoy")
