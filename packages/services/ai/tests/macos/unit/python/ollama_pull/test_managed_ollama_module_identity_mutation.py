# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_module_identity_mutation.py

"""Each engine script loads its sibling sources under a name an import accepts."""

import sys
import types
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from mounted_source import load_source
finally:
    sys.path.pop(0)


SCRIPTS = (
    "managed_ollama_cleanup",
    "managed_ollama_hint",
    "managed_ollama_proxy_relay",
    "managed_ollama_pull",
    "managed_ollama_runtime",
    "managed_ollama_serve",
    "../managed_bootstrap_http",
    "../bootstrap/managed_network_check",
)


class SiblingNameTests(unittest.TestCase):
    def test_every_loaded_module_carries_an_importable_name(self):
        for script in SCRIPTS:
            with self.subTest(script=script):
                module = load_source(script, "identity_probe")
                names = [
                    value.__name__
                    for value in vars(module).values()
                    if isinstance(value, types.ModuleType)
                ]
                self.assertGreater(len(names), 0)
                for name in names:
                    self.assertTrue(name.replace(".", "_").isidentifier(), repr(name))


if __name__ == "__main__":
    unittest.main()
