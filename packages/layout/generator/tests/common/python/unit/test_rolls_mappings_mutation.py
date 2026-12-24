"""Behavioural tests for utilities/rolls_mappings.py (Ergopti++ dead key mappings)."""

import builtins
import contextlib
import importlib
import importlib.util
import io
import json
import os
import runpy
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_GENERATOR_SRC") or Path(__file__).resolve().parents[4] / "src"
)
_ROOTS = ("utilities", "data", "colorama")


def _colorama_stub():
    """Stand in for the console colouring package on hosts that do not ship it."""
    stub = types.ModuleType("colorama")
    stub.Fore = types.SimpleNamespace(RED="", GREEN="", BLUE="")
    stub.Style = types.SimpleNamespace(RESET_ALL="")
    stub.init = lambda **_kwargs: None
    return stub


def _load(name):
    """Import one generator module, then restore sys.path and sys.modules."""
    saved_path = list(sys.path)
    saved = {k: v for k, v in sys.modules.items() if k.split(".")[0] in _ROOTS}
    for key in saved:
        if key != "colorama" and not key.startswith("colorama."):
            del sys.modules[key]
    try:
        if "colorama" not in sys.modules and importlib.util.find_spec("colorama") is None:
            sys.modules["colorama"] = _colorama_stub()
        sys.path.insert(0, str(SOURCE_ROOT / "common"))
        sys.path.insert(0, str(SOURCE_ROOT / "macos" / "keylayout_generation"))
        return importlib.import_module(name)
    finally:
        sys.path[:] = saved_path
        for key in [k for k in sys.modules if k.split(".")[0] in _ROOTS]:
            del sys.modules[key]
        sys.modules.update(saved)


NAMES = ("rolls.toml", "distancesreduction.toml", "sfbsreduction.toml")

_REAL_OPEN = builtins.open
_REAL_EXISTS = Path.exists


@contextlib.contextmanager
def hotstring_files(contents):
    """Serve the hotstrings files from memory, whatever folder they are looked up in."""

    def exists(path, *args, **kwargs):
        if path.name in NAMES:
            return path.name in contents
        return _REAL_EXISTS(path, *args, **kwargs)

    def fake_open(file, *args, **kwargs):
        name = Path(file).name
        if name not in NAMES:
            return _REAL_OPEN(file, *args, **kwargs)
        value = contents[name]
        if isinstance(value, Exception):
            raise value
        return io.BytesIO(value.encode("utf-8"))

    with mock.patch.object(Path, "exists", exists), mock.patch("builtins.open", fake_open):
        yield


def load_with(contents):
    with hotstring_files(contents):
        return _load("utilities.rolls_mappings")


FIXTURE = {
    "rolls.toml": """
[_meta]
delay = 0.5
[[zed]]
"z<" = { output = "<o>", is_word = false }
""",
    "distancesreduction.toml": """
[[comma]]
",a" = "ja"
""",
    "sfbsreduction.toml": """
[[e]]
"eé" = "ez"
""",
}

M = load_with(FIXTURE)


# ==================================
# ===== Mappings built at load =====
# ==================================


class ModuleMappingsTests(unittest.TestCase):
    def test_config_is_the_raw_grouping(self):
        self.assertEqual(
            M.PLUS_MAPPINGS_CONFIG,
            {
                "z": {"trigger": "z", "map": [("<", "<o>")]},
                ",": {"trigger": ",", "map": [("a", "ja")]},
                "e": {"trigger": "e", "map": [("é", "ez")]},
            },
        )

    def test_published_mappings_are_case_expanded_escaped_and_sorted(self):
        self.assertEqual(list(M.plus_mappings), sorted(M.plus_mappings))
        self.assertEqual(
            sorted(M.plus_mappings),
            sorted(
                [
                    ",",
                    ",_uppercase",
                    ",_uppercase_2",
                    ",_uppercase_3",
                    "e",
                    "e_uppercase",
                    "z",
                    "z_uppercase",
                ]
            ),
        )
        self.assertEqual(
            M.plus_mappings["z"],
            {"trigger": "z", "map": [("&#x003C;", "&#x003C;o&#x003E;")]},
        )
        self.assertEqual(M.plus_mappings["e"]["map"], [("é", "ez"), ("É", "Ez")])

    def test_a_missing_file_is_logged_and_yields_no_mappings(self):
        with self.assertLogs("ergopti", "ERROR") as logs:
            module = load_with({})
        self.assertIn("hotstrings file not found", logs.output[0])
        self.assertEqual(module.PLUS_MAPPINGS_CONFIG, {})
        self.assertEqual(dict(module.plus_mappings), {})

    def test_an_unreadable_file_is_logged_and_yields_no_mappings(self):
        with self.assertLogs("ergopti", "ERROR") as logs:
            module = load_with({**FIXTURE, "rolls.toml": PermissionError("denied")})
        self.assertIn("denied", logs.output[0])
        self.assertEqual(dict(module.plus_mappings), {})


# =====================================
# ===== Loading and merging files =====
# =====================================


class LoadTests(unittest.TestCase):
    def write(self, folder, name, text):
        path = Path(folder) / name
        path.write_text(text, encoding="utf-8")
        return path

    def test_the_three_dead_key_files_are_read_in_order(self):
        self.assertEqual([p.name for p in M._get_config_files()], list(NAMES))

    def test_sections_shared_by_files_are_merged_with_a_warning(self):
        with tempfile.TemporaryDirectory() as folder:
            first = self.write(folder, "a.toml", '[s]\nab = "1"\n[t]\ncd = "2"\n')
            second = self.write(folder, "b.toml", '[s]\nef = "3"\n')
            with self.assertLogs("ergopti", "INFO") as logs:
                merged = M._load_toml_files([first, second])
        self.assertEqual(merged, {"s": {"ab": "1", "ef": "3"}, "t": {"cd": "2"}})
        warnings = [r.getMessage() for r in logs.records if r.levelname == "WARNING"]
        self.assertEqual(len(warnings), 1)
        self.assertIn("Section 's' found in multiple files", warnings[0])
        loaded = [r.getMessage() for r in logs.records if r.levelname == "INFO"]
        self.assertEqual(len(loaded), 2)
        self.assertIn("a.toml", loaded[0])
        self.assertIn("b.toml", loaded[1])

    def test_missing_file_names_the_path(self):
        missing = Path("/nonexistent/ergopti/none.toml")
        with self.assertRaisesRegex(FileNotFoundError, "hotstrings file not found: .*none.toml"):
            M._load_toml_files([missing])

    def test_read_error_is_wrapped_with_its_cause(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            self.assertRaisesRegex(OSError, "Error reading hotstrings file ") as caught,
        ):
            M._load_toml_files([Path(folder)])
        self.assertIsInstance(caught.exception.__cause__, OSError)

    def test_merge_by_type(self):
        cases = [
            ([1], [2], [1, 2]),
            ({"a": 1, "b": 1}, {"b": 2}, {"a": 1, "b": 2}),
            ([1], {"b": 2}, [1, {"b": 2}]),
            ({"a": 1}, [2, 3], [{"a": 1}, 2, 3]),
            ("x", [1], [1]),
            ([1], "y", "y"),
            ({"a": 1}, "y", "y"),
        ]
        for existing, new, expected in cases:
            with self.subTest(existing=existing, new=new):
                self.assertEqual(M._merge_section_data(existing, new), expected)

    def test_load_config_goes_from_files_to_trigger_groups(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self.write(folder, "a.toml", '[[s]]\nab = "1"\n[[s]]\nac = "2"\n')
            with mock.patch.object(M, "_get_config_files", return_value=[path]):
                result = M.load_plus_mappings_config()
        self.assertEqual(result, {"a": {"trigger": "a", "map": [("b", "1"), ("c", "2")]}})


class ProcessingTests(unittest.TestCase):
    def test_output_value(self):
        self.assertEqual(M._extract_output_value({"output": "o", "x": 1}), "o")
        self.assertEqual(M._extract_output_value("s"), "s")
        self.assertEqual(M._extract_output_value({"x": 1}), "{'x': 1}")
        self.assertEqual(M._extract_output_value(5), "5")

    def test_section_lists_are_flattened_and_non_tables_ignored(self):
        self.assertEqual(M._process_section_data([{"a": 1}, "no", {"b": 2}]), {"a": 1, "b": 2})
        section = {"a": 1}
        self.assertIs(M._process_section_data(section), section)

    def test_only_short_keys_become_dead_key_entries(self):
        data = {
            "one": {"a": "1", "ab": {"output": "2"}, "abc": "3", "à★": "4", "càd": "5"},
            "two": [{"ac": "6", "shàd": "7", "b★": "8"}],
        }
        self.assertEqual(
            M._process_mappings(data),
            {
                "a": {"trigger": "a", "map": [("", "1"), ("b", "2"), ("c", "6")]},
                "b": {"trigger": "b", "map": [("★", "8")]},
            },
        )


# =============================
# ===== Report and export =====
# =============================


class ReportTests(unittest.TestCase):
    def report(self, names):
        with self.assertLogs("ergopti", "INFO") as logs:
            M.check_duplicate_triggers(dict.fromkeys(names))
        warnings = [r.getMessage() for r in logs.records if r.levelname == "WARNING"]
        return warnings, logs.records[-1]

    def test_later_uppercase_twin_is_warned_about(self):
        for names, lower in ((["ab", "AB"], "ab"), (["Ab", "AB"], "ab")):
            warnings, _ = self.report(names)
            self.assertEqual(len(warnings), 1, names)
            self.assertIn(f"'{lower}' has both uppercase and lowercase", warnings[0])

    def test_distinct_triggers_are_not_warned_about(self):
        for names in (["a", "b"], ["A", "B"], []):
            self.assertEqual(self.report(names)[0], [], names)

    def test_success_counts_the_mappings(self):
        _, last = self.report(["a", "b", "c"])
        self.assertEqual(last.levelname, "SUCCESS")
        self.assertIn("Processed 3 unique triggers", last.getMessage())


class ExportTests(unittest.TestCase):
    def test_running_the_script_writes_the_mappings_next_to_it(self):
        with tempfile.TemporaryDirectory() as folder:
            # A private copy of the package, so the export never lands in the source tree and the
            # script has to find its siblings by itself.
            package = Path(folder).resolve() / "utilities"
            package.mkdir()
            for name in ("__init__.py", "logger.py", "mappings_functions.py", "rolls_mappings.py"):
                source = SOURCE_ROOT / "common/utilities" / name
                (package / name).write_bytes(source.read_bytes())
            script = package / "rolls_mappings.py"
            saved_path, saved_modules = list(sys.path), dict(sys.modules)
            try:
                if importlib.util.find_spec("colorama") is None:
                    sys.modules["colorama"] = _colorama_stub()
                for key in [k for k in sys.modules if k.split(".")[0] == "utilities"]:
                    del sys.modules[key]
                with hotstring_files(FIXTURE):
                    runpy.run_path(str(script), run_name="__main__")
            finally:
                sys.path[:] = saved_path
                for key in set(sys.modules) - set(saved_modules):
                    del sys.modules[key]
                sys.modules.update(saved_modules)
            text = script.with_suffix(".json").read_text(encoding="utf-8")
        self.assertIn('\n  "e": {\n    "trigger": "e"', text)
        self.assertIn("é", text)
        self.assertEqual(
            json.loads(text), json.loads(json.dumps(M.plus_mappings, ensure_ascii=False))
        )


if __name__ == "__main__":
    unittest.main()
