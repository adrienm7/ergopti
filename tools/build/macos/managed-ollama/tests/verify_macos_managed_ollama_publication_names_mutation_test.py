# tools/build/macos/managed-ollama/tests/verify_macos_managed_ollama_publication_names_mutation_test.py
"""Where the publication verifier loads its owners from and how their failures are named."""

import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE, ROOT, load, rel

TOOL = HERE / "macos/managed-ollama/verify-macos-managed-ollama-publication.py"
VERIFY = load(TOOL, "publication_verifier_names")


class Stop(Exception):
    """Ends verify() once the policy module has been requested."""


class Owners(unittest.TestCase):
    def test_the_checkout_projection_wins_over_a_namesake(self):
        # A module of the same name earlier on the path must not supply the
        # runtime policy's location.
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "repo_paths.py").write_text(
                "def rel(*parts):\n    return 'shadowed'\n", encoding="utf-8"
            )
            modules = {name: value for name, value in sys.modules.items() if name != "repo_paths"}
            with (
                mock.patch.dict(sys.modules, modules, clear=True),
                mock.patch.object(sys, "path", [folder, *sys.path]),
            ):
                loaded = runpy.run_path(str(TOOL))
        self.assertEqual(loaded["rel"]("ai", "policy.py"), rel("ai", "policy.py"))

    def test_a_traceback_names_the_catalogue_owner(self):
        self.assertEqual(VERIFY.OWNER.__name__, "ergopti_managed_catalogue_owner")

    def test_a_refusal_of_the_runtime_policy_names_it(self):
        inputs = SimpleNamespace(
            read_json=lambda path: {
                "publication": {},
                "repository_commit": "head",
                "assets": {"macos-arm64": {}, "macos-amd64": {}},
                "repository_source_sha256": {},
            }
        )
        owner = SimpleNamespace(
            physical_directory=lambda path: path,
            Inputs=lambda: inputs,
            read_contract=lambda repository, inputs: ({"source_fingerprint_paths": []}, None),
            source_file=lambda root, name: root / name,
            publication=lambda repository, inputs, **options: {},
            run=lambda argv: "head",
        )
        names = []

        def module(name, path):
            names.append((name, Path(path).name))
            raise Stop

        options = SimpleNamespace(
            repository=ROOT, assets=ROOT, tag="t", version="v", channel="c", node="n"
        )
        with (
            mock.patch.object(VERIFY, "OWNER", owner),
            mock.patch.object(VERIFY, "module", module),
            self.assertRaises(Stop),
        ):
            VERIFY.verify(options)
        self.assertEqual(names, [("ergopti_managed_runtime_policy", "managed_ollama_runtime.py")])


if __name__ == "__main__":
    unittest.main()
