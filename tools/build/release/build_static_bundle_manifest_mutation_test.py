"""The bundle manifest refuses every malformed entry, and its globs cover exactly."""

import dataclasses
import inspect
import os
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

from build_static_bundle_mutation_support import BUNDLE, TOOL, RepoCase, entry, manifest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mutation_support import ROOT, TempCase, load, rel

GROUP = {"name": "tests", "globs": ["**/*.test"], "why": "fixtures"}


class Globs(unittest.TestCase):
    def covers(self, glob, path):
        return BUNDLE.glob_to_regex(glob).fullmatch(path) is not None

    def test_a_double_star_folder_spans_zero_or_more_folders(self):
        for path in ("a/b", "a/x/b", "a/x/y/b"):
            self.assertTrue(self.covers("a/**/b", path), path)
        self.assertFalse(self.covers("a/**/b", "a/xb"))

    def test_a_trailing_double_star_spans_the_rest_and_keeps_what_follows(self):
        self.assertTrue(self.covers("a/**", "a/x/y.txt"))
        self.assertTrue(self.covers("a/**.toml", "a/x/y.toml"))
        self.assertFalse(self.covers("a/**.toml", "a/x/ytoml"))

    def test_a_star_stays_in_its_folder_and_keeps_what_follows(self):
        self.assertTrue(self.covers("a/*.toml", "a/x.toml"))
        self.assertFalse(self.covers("a/*.toml", "a/x/y.toml"))
        self.assertFalse(self.covers("a/*.toml", "a/xtoml"))

    def test_a_question_mark_is_one_character_that_is_not_a_slash(self):
        self.assertTrue(self.covers("a?c", "abc"))
        for path in ("a/c", "ac", "abbc", "a?"):
            self.assertFalse(self.covers("a?c", path), path)

    def test_other_characters_are_literal(self):
        self.assertTrue(self.covers("a.+(b)", "a.+(b)"))
        self.assertFalse(self.covers("a.b", "axb"))

    def test_an_empty_absolute_or_backslashed_glob_is_refused_by_name(self):
        for glob in ("", "/a", "a\\b"):
            with self.assertRaises(BUNDLE.BundleError) as raised:
                BUNDLE.glob_to_regex(glob)
            self.assertIn(f"invalid glob {glob!r}", str(raised.exception))
            self.assertIn("relative path", str(raised.exception))


class Shape(RepoCase):
    def refused(self, data, *words):
        with self.assertRaises(BUNDLE.BundleError) as raised:
            self.loaded(data)
        for word in words:
            self.assertIn(word, str(raised.exception))

    def test_an_unreadable_or_broken_file_is_named(self):
        for path in (self.tmp / "absent.json", self.file("broken.json", b"{")):
            with self.assertRaises(BUNDLE.BundleError) as raised:
                BUNDLE.load_manifest(path)
            self.assertIn("cannot read the bundle manifest", str(raised.exception))
            self.assertIn(path.name, str(raised.exception))

    def test_the_top_level_keys_are_exact(self):
        self.refused([], "manifest must be an object")
        self.refused(manifest(extra=1), "manifest has unknown key(s) ['extra']")
        for key in ("schema_version", "include", "exclude", "not_shipped", "required"):
            data = manifest()
            del data[key]
            self.refused(data, f"manifest lacks ['{key}']")
        self.assertEqual(len(self.loaded(manifest(**{"$comment": "c"})).includes), 1)

    def test_a_source_starts_with_a_declared_root_or_is_refused(self):
        rooted = entry("{ergoptia.windows}/vendor/tool.exe", "vendor/tool.exe")
        loaded = self.loaded(manifest(required=[rooted]))
        self.assertEqual(loaded.required[0].source, rel("ergoptia.windows", "vendor", "tool.exe"))
        self.refused(
            manifest(required=[entry("{nowhere}/a.json", "a.json")]),
            "required[0].source",
            "{nowhere}",
        )

    def test_only_the_current_schema_is_read(self):
        self.refused(manifest(schema_version=2), "schema_version 2 is not 1")

    def test_at_least_one_include_is_declared(self):
        self.refused(manifest(include=[]), "manifest declares no include")

    def test_include_entries(self):
        self.refused(manifest(include=["app"]), "include[0] must be an object")
        self.refused(manifest(include=[{"source": "a"}]), "include[0] lacks ['dest']")
        self.refused(manifest(include=[entry("a", extra=1)]), "include[0]", "'extra'")
        self.refused(manifest(include=[entry("a", built_by="b")]), "include[0]", "'built_by'")
        self.refused(manifest(include=[entry("a", why=" ")]), "include[0].why")
        self.refused(manifest(include=[{"source": 3, "dest": "a"}]), "include[0].source")
        self.refused(manifest(include=[{"source": "a", "dest": ""}]), "include[0].dest")

    def test_a_trailing_slash_is_dropped(self):
        include = self.loaded(manifest(include=[entry("a/", "b/")])).includes[0]
        self.assertEqual((include.source, include.dest), ("a", "b"))

    def test_required_entries_may_name_their_builder(self):
        data = manifest(required=[entry("a", built_by="tool.ps1", why="w")])
        self.assertEqual(self.loaded(data).required[0].built_by, "tool.ps1")
        self.assertIsNone(self.loaded(manifest(required=[entry("a")])).required[0].built_by)
        self.refused(manifest(required=[entry("a", built_by=" ")]), "required[0].built_by")
        self.refused(manifest(required=[{"dest": "a"}]), "required[0] lacks ['source']")

    def test_exclude_groups(self):
        group = self.loaded(manifest(exclude=[GROUP])).excludes[0]
        self.assertEqual((group.name, group.may_be_empty, group.exceptions), ("tests", False, ()))
        loose = dict(GROUP, may_be_empty=True, **{"except": ["keep.test"]})
        group = self.loaded(manifest(exclude=[loose])).excludes[0]
        self.assertIs(group.may_be_empty, True)
        self.assertFalse(group.matches("keep.test"))
        self.assertTrue(group.matches("a/b.test"))

    def test_a_malformed_exclude_group_is_refused(self):
        def bad(*words, drop=(), **change):
            group = {k: v for k, v in dict(GROUP, **change).items() if k not in drop}
            self.refused(manifest(exclude=[group]), *words)

        bad("exclude[0] lacks ['why']", drop=("why",))
        bad("exclude[0]", "'extra'", extra=1)
        bad("exclude[0].why", why=" ")
        bad("exclude[0].may_be_empty must be a boolean", may_be_empty="no")
        bad("exclude[0].name", name="")
        bad("exclude[0].globs", "list of globs", globs=[])
        bad("exclude[0].globs", "list of globs", globs="a")
        bad("exclude[0].globs", "non-empty string", globs=[""])
        bad("exclude[0].except", **{"except": []})
        self.refused(manifest(exclude=[GROUP, GROUP]), "duplicate exclude group name", "tests")

    def test_not_shipped_entries(self):
        data = manifest(not_shipped=[{"path": "a/b/", "why": "w"}])
        self.assertEqual(self.loaded(data).not_shipped, ("a/b",))
        for bad, word in (
            ({"path": "a"}, "not_shipped[0] lacks ['why']"),
            ({"path": "a", "why": "w", "x": 1}, "not_shipped[0] has unknown"),
            ({"path": "a", "why": ""}, "not_shipped[0].why"),
            ({"path": "", "why": "w"}, "not_shipped[0].path"),
        ):
            self.refused(manifest(not_shipped=[bad]), word)

    def test_the_compact_rule_is_optional_and_validated(self):
        self.assertIsNone(self.loaded(manifest()).compact)
        rule = {"globs": ["**.js"], "except": ["vendor/**"], "why": "w"}
        compact = self.loaded(manifest(compact=rule)).compact
        self.assertTrue(compact.matches("a.js"))
        self.assertFalse(compact.matches("vendor/a.js"))
        plain = self.loaded(manifest(compact={"globs": ["**.js"], "why": "w"})).compact
        self.assertTrue(plain.matches("vendor/a.js"))
        for bad, word in (
            ({"globs": ["a"]}, "compact lacks ['why']"),
            ({"globs": ["a"], "why": "w", "x": 1}, "compact has unknown"),
            ({"globs": ["a"], "why": " "}, "compact.why"),
            ({"globs": [], "why": "w"}, "compact.globs"),
            ({"globs": ["a"], "why": "w", "except": []}, "compact.except"),
        ):
            self.refused(manifest(compact=bad), word)

    def test_the_key_template_is_optional_and_validated(self):
        self.assertIsNone(self.loaded(manifest()).key_template)
        rule = {"template": "l/a.json", "globs": ["l/*.json"], "why": "w"}
        loaded = self.loaded(manifest(key_template=rule)).key_template
        self.assertTrue(loaded.matches("l/b.json"))
        self.assertFalse(loaded.matches("l/a.json"))
        self.assertFalse(loaded.matches("m/b.json"))
        for change, word in (
            ({"why": " "}, "key_template.why"),
            ({"template": ""}, "key_template.template"),
            ({"globs": []}, "key_template.globs"),
            ({"x": 1}, "key_template has unknown"),
        ):
            self.refused(manifest(key_template={**rule, **change}), word)
        del rule["template"]
        self.refused(manifest(key_template=rule), "key_template lacks ['template']")

    def test_a_loaded_manifest_cannot_be_altered(self):
        self.file("app/a")
        data = manifest(
            exclude=[GROUP], compact={"globs": ["**"], "why": "w"}, include=[entry("app")]
        )
        loaded = self.loaded(data)
        selection = BUNDLE.resolve(self.tmp, loaded)
        for value in (
            loaded,
            loaded.includes[0],
            loaded.excludes[0],
            loaded.compact,
            selection,
        ):
            field = dataclasses.fields(value)[0].name
            with self.assertRaises(dataclasses.FrozenInstanceError):
                setattr(value, field, None)


class Imports(TempCase):
    """The builder reads the product identifiers without leaving a trace beside them."""

    def test_importing_leaves_no_bytecode_in_the_shared_data(self):
        identifiers = ROOT / rel("ergoptia.shared", "core", "text", "data")
        copy = self.tmp / TOOL.relative_to(ROOT)
        copy.parent.mkdir(parents=True)
        shutil.copy(TOOL, copy)
        shutil.copy(TOOL.with_name("bundle_key_template.py"), copy.parent)
        reader = rel("tools.lib", "_generated", "repo_paths.py")
        (self.tmp / reader).parent.mkdir(parents=True)
        shutil.copy(ROOT / reader, self.tmp / reader)
        shared = self.tmp / identifiers.relative_to(ROOT)
        shutil.copytree(identifiers, shared, ignore=shutil.ignore_patterns("__pycache__"))
        projection = Path(inspect.getfile(rel))
        beside = self.tmp / projection.relative_to(ROOT)
        beside.parent.mkdir(parents=True)
        shutil.copy(projection, beside)
        script = (
            "import importlib.util, sys\n"
            # A script finds the modules beside it.
            "sys.path.insert(0, sys.argv[2])\n"
            "spec = importlib.util.spec_from_file_location('tool', sys.argv[1])\n"
            "module = importlib.util.module_from_spec(spec)\n"
            "sys.modules['tool'] = module\n"
            "sys.dont_write_bytecode = True\n"
            "spec.loader.exec_module(module)\n"
            "print(sys.dont_write_bytecode)\n"
            "del sys.modules['tool'], sys.modules['identifiers']\n"
            "sys.dont_write_bytecode = False\n"
            "sys.modules['tool'] = module\n"
            "spec.loader.exec_module(module)\n"
            "print(sys.dont_write_bytecode)\n"
        )
        environment = {k: v for k, v in os.environ.items() if not k.startswith("PYTHON")}
        done = subprocess.run(
            [sys.executable, "-c", script, str(copy), str(copy.parent)],
            capture_output=True,
            text=True,
            env=environment,
            check=False,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        # The caller's own setting comes back, whichever it was.
        self.assertEqual(done.stdout.split(), ["True", "False"])
        self.assertEqual([p.name for p in shared.rglob("*.pyc")], [])

    def test_a_same_named_module_earlier_on_the_path_is_not_read(self):
        (self.tmp / "identifiers.py").write_text("APP = {'exe': 'Decoy'}\n", encoding="utf-8")
        saved_path, saved_module = list(sys.path), sys.modules.pop("identifiers", None)
        saved_bytecode, sys.dont_write_bytecode = sys.dont_write_bytecode, True
        try:
            sys.path.insert(0, str(self.tmp))
            module = load(TOOL, "build_static_bundle_beside_decoy")
        finally:
            sys.path[:] = saved_path
            sys.dont_write_bytecode = saved_bytecode
            sys.modules.pop("identifiers", None)
            if saved_module is not None:
                sys.modules["identifiers"] = saved_module
        self.assertNotEqual(module.APP["exe"], "Decoy")


if __name__ == "__main__":
    unittest.main()
