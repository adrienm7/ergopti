# packages/services/ai/tests/macos/unit/python/generate_models/test_generate_models_catalogue_mutation.py

"""
==============================================================================
MODULE: Model Catalogue Generator — Writing and Command Line Tests
DESCRIPTION:
Which entries models.json keeps or rebuilds, the bytes written, and the
command line, all on temporary files.
==============================================================================
"""

import contextlib
import io
import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import requests

HERE = str(Path(__file__).resolve().parent)
sys.path.insert(0, HERE)
try:
    from generate_models_support import FakeWeb, GeneratorCase, stage
finally:
    sys.path.remove(HERE)


# =====================================
# =====================================
# ======= 1/ Catalogue writing ========
# =====================================
# =====================================


def catalogue(*names, provider="Éditeur", family="Famille"):
    models = [{"name": name, "urls": {}} for name in names]
    return [{"provider": provider, "families": [{"family": family, "models": models}]}]


def published(*models):
    return [{"label": "Éditeur", "families": [{"label": "Famille", "models": list(models)}]}]


class CatalogueTests(GeneratorCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.v0 = Path(temp.name) / "models_v0.json"
        self.out = Path(temp.name) / "models.json"
        self.stdout = self.quiet()
        self.built = []

        def build(item):
            self.built.append(item.get("name"))
            return {"name": item.get("name"), "fresh": "é"}

        # An ASCII default stands for a machine whose locale is not UTF-8.
        def ascii_by_default(*args, **kwargs):
            kwargs.setdefault("encoding", "ascii")
            return open(*args, **kwargs)

        for patcher in (
            mock.patch.object(self.gm, "build_model_entry", build),
            mock.patch.object(self.gm, "open", ascii_by_default, create=True),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def write(self, path, data):
        path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def run_build(self, *only):
        self.gm.build_final_json(str(self.v0), str(self.out), *only)

    def read_out(self):
        return json.loads(self.out.read_text(encoding="utf-8"))

    def test_full_rebuild_writes_readable_indented_utf8(self):
        self.write(self.v0, catalogue("modèle", "b"))
        self.run_build()
        expected = published({"name": "modèle", "fresh": "é"}, {"name": "b", "fresh": "é"})
        self.assertEqual(
            self.out.read_bytes(),
            json.dumps(expected, indent=4, ensure_ascii=False).encode("utf-8"),
        )
        self.assertEqual(self.stdout.getvalue(), f"\nSuccès ! Sauvegardé dans {self.out}\n")

    def test_missing_labels_and_lists(self):
        self.write(self.v0, [{}, {"families": [{}]}])
        self.run_build()
        self.assertEqual(
            self.read_out(),
            [
                {"label": "Unknown Provider", "families": []},
                {
                    "label": "Unknown Provider",
                    "families": [{"label": "Unknown Family", "models": []}],
                },
            ],
        )

    def test_only_rebuilds_the_named_models_and_keeps_the_others(self):
        kept = {"name": "à", "hand": ["é", 1]}
        self.write(self.v0, catalogue("à", "b"))
        self.write(self.out, [{}, {"families": [{}]}] + published(kept, {"name": "b"}))
        self.run_build({"b"})
        self.assertEqual(self.read_out(), published(kept, {"name": "b", "fresh": "é"}))
        self.assertEqual(self.built, ["b"])

    def test_empty_selection_keeps_everything(self):
        self.write(self.v0, catalogue("a"))
        self.write(self.out, published({"name": "a", "old": 1}))
        self.run_build(set())
        self.assertEqual(self.read_out(), published({"name": "a", "old": 1}))
        self.assertEqual(self.built, [])

    def test_unknown_names_stop_before_anything_is_written(self):
        source = [{}, {"families": [{}]}] + catalogue("a")
        source[2]["families"][0]["models"].append({})
        self.write(self.v0, source)
        self.write(self.out, published({"name": "a"}))
        before = self.out.read_bytes()
        with self.assertRaises(SystemExit) as caught:
            self.run_build({"z", "a", "c"})
        self.assertEqual(
            str(caught.exception), "--only names models absent from models_v0.json: c, z"
        )
        self.assertEqual(self.out.read_bytes(), before)
        self.assertEqual(self.built, [])

    def test_unselected_model_without_an_entry_stops(self):
        self.write(self.v0, catalogue("a", "b"))
        self.write(self.out, published({"name": "b"}))
        before = self.out.read_bytes()
        with self.assertRaises(SystemExit) as caught:
            self.run_build({"b"})
        self.assertEqual(str(caught.exception), f"a has no entry in {self.out}: list it in --only")
        self.assertEqual(self.out.read_bytes(), before)

    def test_nameless_model_keeps_the_entry_of_the_default_name(self):
        source = catalogue("a")
        source[0]["families"][0]["models"].append({})
        self.write(self.v0, source)
        old = {"name": "Unknown Model", "old": 1}
        self.write(self.out, published(old))
        self.run_build({"a"})
        self.assertEqual(self.read_out(), published({"name": "a", "fresh": "é"}, old))


# ================================
# ================================
# ======= 2/ Command line ========
# ================================
# ================================


class CommandLineTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.script, data = stage(temp.name)
        self.v0, self.out = data / "models_v0.json", data / "models.json"
        self.v0.write_text(json.dumps(catalogue("a", "b")), encoding="utf-8")
        self.old = published({"name": "a", "old": 1}, {"name": "b", "old": 2})
        self.out.write_text(json.dumps(self.old), encoding="utf-8")

    def run_script(self, *arguments):
        saved_path = list(sys.path)
        saved_identifiers = sys.modules.pop("identifiers", None)
        try:
            with (
                mock.patch.object(sys, "argv", [str(self.script), *arguments]),
                mock.patch.object(requests, "get", FakeWeb().get),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                runpy.run_path(str(self.script), run_name="__main__")
        finally:
            sys.path[:] = saved_path
            sys.modules.pop("identifiers", None)
            if saved_identifiers is not None:
                sys.modules["identifiers"] = saved_identifiers

    def models(self):
        return json.loads(self.out.read_text(encoding="utf-8"))[0]["families"][0]["models"]

    def test_no_argument_rebuilds_every_model(self):
        self.run_script()
        self.assertEqual([m["name"] for m in self.models()], ["a", "b"])
        self.assertFalse([m for m in self.models() if "old" in m])

    def test_only_rebuilds_the_listed_models(self):
        self.run_script("--only", "b")
        first, second = self.models()
        self.assertEqual(first, {"name": "a", "old": 1})
        self.assertEqual(second["type"], "chat")
        self.run_script("--only", "a", "b")
        self.assertFalse([m for m in self.models() if "old" in m])

    def test_bad_arguments_print_the_usage_and_write_nothing(self):
        before = self.out.read_bytes()
        for arguments in (("--only",), ("--all",), ("--all", "a"), ("a", "b")):
            with self.subTest(arguments=arguments):
                with self.assertRaises(SystemExit) as caught:
                    self.run_script(*arguments)
                self.assertEqual(
                    str(caught.exception), "Usage: generate_models.py [--only MODEL_NAME...]"
                )
                self.assertEqual(self.out.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
