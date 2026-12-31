"""A temporary repository around one AI catalogue validator.

The validators find their repository from their own path, so each case copies
the validator into a private tree, beside the data and the driver sources it
writes itself. The repository's own data and drivers are never edited.
"""

import contextlib
import io
import json
import shutil
import subprocess
import sys
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mutation_support import ROOT, TempCase, load, rel

CATALOG = f"{rel('packages')}/services/ai/catalog/common"
PATHS = "manifest/paths.json"
RESOLVER = f"{rel('tools.lib')}/_generated/repo_paths.py"
# A default text encoding is an error: it differs from one machine to the next.
FLAGS = ["-B", "-X", "utf8", "-X", "warn_default_encoding", "-W", "error::EncodingWarning"]


class ValidatorCase(TempCase):
    """A case that owns a tree holding one validator."""

    script = ""
    data = ""

    def setUp(self):
        super().setUp()
        for name in (PATHS, RESOLVER, f"{CATALOG}/{self.script}"):
            (self.tmp / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, self.tmp / name)

    def put(self, name, text):
        """Writes one file of the tree."""
        path = self.tmp / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def put_data(self, value):
        """Writes the JSON the validator judges, with its own letters unescaped."""
        self.put(f"{CATALOG}/{self.data}", json.dumps(value, ensure_ascii=False))

    def run_validator(self):
        """Returns (status, stdout, stderr lines) of the validator of the tree."""
        done = subprocess.run(
            [sys.executable, *FLAGS, str(self.tmp / CATALOG / self.script)],
            capture_output=True,
            encoding="utf-8",
            timeout=60,
            check=False,
        )
        return done.returncode, done.stdout, done.stderr.splitlines()

    def import_validator(self):
        """Returns (status, stdout) of main() after an import, which must run nothing."""
        out = io.StringIO()
        with (
            mock.patch.object(sys, "path", list(sys.path)),
            mock.patch.dict(sys.modules),
            contextlib.redirect_stdout(out),
        ):
            module = load(self.tmp / CATALOG / self.script, "ai_catalog_validator")
            self.assertEqual(out.getvalue(), "")
            status = module.main()
        return status, out.getvalue()

    def plant_stray_resolver(self):
        """Puts a namesake of the path resolver beside the validator."""
        self.put(f"{CATALOG}/repo_paths.py", "raise RuntimeError('stray resolver')\n")
