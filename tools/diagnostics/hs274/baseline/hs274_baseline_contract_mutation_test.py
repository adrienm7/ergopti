#!/usr/bin/env python3
# tools/diagnostics/hs274/baseline/hs274_baseline_contract_mutation_test.py
"""Drive the HS-274 baseline contract check over small temporary source trees."""

import contextlib
import importlib.util
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(DIAGNOSTICS.parent / "lib" / "_generated"))
from repo_paths import MANIFEST_REL, rel  # noqa: E402  (the generated projection)

SPEC = importlib.util.spec_from_file_location(
    "hs274_baseline_contract", DIAGNOSTICS / "hs274/baseline/hs274_baseline_contract.py"
)
contract = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(contract)


def tree(root, consumer, producer):
    """Write the four declarations the check reads."""
    files = {
        contract.CONSUMER: f"M.VERSION = {consumer}\n",
        contract.PRODUCER: f'opened["baseline"] = {{{{"version", {producer}u}}}};\n',
        contract.CLI: f'if (descriptor.at("version") != {producer}u) throw bad;\n',
        contract.READER: (
            f'integer(descriptor["version"], "baseline version", {producer}, {producer})\n'
        ),
    }
    files[MANIFEST_REL] = "{}"
    for name, text in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")


class DefaultTree(unittest.TestCase):
    def run_in_own_tree(self, consumer, producer):
        """Without --root, the tree holding the script is the one checked."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            tree(root, consumer, producer)
            script = root / rel("tools", "diagnostics/hs274/baseline/hs274_baseline_contract.py")
            output = io.StringIO()
            with (
                mock.patch.object(contract, "__file__", str(script)),
                contextlib.redirect_stdout(output),
            ):
                status = contract.main([])
            return status, output.getvalue()

    def test_an_aligned_tree_passes_and_names_its_version(self):
        status, output = self.run_in_own_tree(7, 7)
        self.assertEqual(status, 0)
        self.assertIsInstance(status, int)
        self.assertEqual(output, "HS274_BASELINE_CONTRACT ok: baseline version 7\n")

    def test_a_mismatched_tree_is_refused(self):
        status, output = self.run_in_own_tree(7, 6)
        self.assertEqual(status, 3)
        self.assertIn("consumer_baseline_version_mismatch", output)


if __name__ == "__main__":
    unittest.main()
