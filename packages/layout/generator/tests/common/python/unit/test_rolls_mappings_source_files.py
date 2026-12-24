"""The Ergopti++ dead-key mappings come from the real Ergopti rule files.

Root cause encoded: the module still read a hotstrings folder that had moved to
the layouts package, logged the missing file and published an empty mapping.
"""

from pathlib import Path
import sys
import types
import unittest

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common"


def load():
    """Import the module against the checked-in rule files."""
    saved_path, saved_modules = list(sys.path), dict(sys.modules)
    sys.path.insert(0, str(SOURCE))
    try:
        import importlib.util

        if importlib.util.find_spec("colorama") is None:
            empty = types.SimpleNamespace(__getattr__=lambda name: "")

            class Blank:
                def __getattr__(self, name):
                    return ""

            sys.modules["colorama"] = types.SimpleNamespace(
                Fore=Blank(), Style=Blank(), Back=empty, init=lambda **kwargs: None
            )
        for name in [name for name in sys.modules if name.split(".")[0] == "utilities"]:
            del sys.modules[name]
        import utilities.rolls_mappings as module

        return module
    finally:
        sys.path[:] = saved_path
        for name in set(sys.modules) - set(saved_modules):
            del sys.modules[name]


class SourceFileTests(unittest.TestCase):
    def test_every_named_rule_file_exists(self):
        files = load()._get_config_files()
        self.assertEqual(
            [path.name for path in files],
            ["rolls.toml", "distancesreduction.toml", "sfbsreduction.toml"],
        )
        for path in files:
            self.assertTrue(path.is_file(), path)

    def test_the_published_mapping_holds_dead_keys(self):
        self.assertGreater(len(load().plus_mappings), 0)


if __name__ == "__main__":
    unittest.main()
