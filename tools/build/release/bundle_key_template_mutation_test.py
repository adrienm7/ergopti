"""The files the Windows bundle ships without the keys they share with a template."""

import unittest
import zipfile

from build_static_bundle_mutation_support import BUNDLE, RepoCase, entry, manifest, run_main
from bundle_key_template import TemplateError, with_keys, without_keys
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mutation_support import ROOT, SHARED

INVENTORY = "bundle_inventory.ahk"
I18N = f"{SHARED}/core/i18n/data"
# The Windows test test_bundle_template.ahk restores the same texts.
TEMPLATE = '{\n\t"a": "un",\n\t"b.c": "deux: \\"x\\": y",\n\t"d": "trois"\n}\n'
OTHER = '{\n\t"a": "é 😀",\n\t"b.c": "",\n\t"e": "three"\n}\n'
KEYLESS = '{\n"é 😀",\n"",\n\t"e": "three"\n}\n'


def named(path):
    """The name of a file in the repository."""
    return path.relative_to(ROOT).as_posix()


class Codec(unittest.TestCase):
    def test_a_line_loses_the_key_it_shares_and_keeps_another(self):
        self.assertEqual(without_keys(TEMPLATE, OTHER), KEYLESS)
        self.assertEqual(with_keys(TEMPLATE, KEYLESS), OTHER)

    def test_a_longer_or_shorter_text_comes_back(self):
        for text in ("", "{\n", OTHER + OTHER, '\t"a": 5\n', '{\n\t"a": 5'):
            self.assertEqual(with_keys(TEMPLATE, without_keys(TEMPLATE, text)), text)

    def test_a_line_that_starts_as_a_value_is_refused(self):
        with self.assertRaises(TemplateError):
            without_keys(TEMPLATE, '{\n"a": "x"\n}\n')


class Bundle(RepoCase):
    def declared(self, files, **rule):
        for name, text in files.items():
            self.file(f"app/{name}", text.encode("utf-8"))
        rule = {"template": "app/a.json", "globs": ["app/*.json"], "why": "w", **rule}
        self.declare(manifest(include=[entry("app", "shipped")], key_template=rule))

    def test_the_archive_lacks_the_keys_and_the_inventory_holds_the_real_bytes(self):
        self.declared({"a.json": TEMPLATE, "b.json": OTHER, "c.txt": OTHER})
        output = self.tmp / "o.zip"
        status, _, err = run_main("--repo-root", self.tmp, "--output", output)
        self.assertEqual((status, err), (0, ""))
        with zipfile.ZipFile(output) as archive:
            self.assertEqual(archive.read("shipped/a.json").decode(), TEMPLATE)
            self.assertEqual(archive.read("shipped/b.json").decode(), KEYLESS)
            self.assertEqual(archive.read("shipped/c.txt").decode(), OTHER)
        inventory = output.with_name(INVENTORY).read_text(encoding="utf-8-sig")
        self.assertIn(f'["shipped/b.json", {len(OTHER.encode())}, "', inventory)
        self.assertTrue(
            inventory.endswith(
                "_Bundle_CompiledKeyless() {\n"
                '    return { Template: "shipped/a.json", Files: [\n'
                '        "shipped/b.json"\n    ] }\n}\n'
            ),
            inventory,
        )

    def test_a_rule_that_cannot_hold_stops_the_build(self):
        texts = {"a.json": TEMPLATE, "b.json": OTHER}
        for files, rule, word in (
            (texts, {"template": "app/z.json"}, "the key template must be one shipped file, not 0"),
            (texts, {"template": "app/*.json"}, "the key template must be one shipped file, not 2"),
            (texts, {"globs": ["app/z*"]}, "matches no shipped file"),
            (
                {**texts, "b.json": '{\n"x"\n}'},
                {},
                "'app/b.json' cannot ship without its keys: a line starts",
            ),
        ):
            with self.subTest(word=word):
                self.declared(files, **rule)
                output = self.tmp / "o.zip"
                status, _, err = run_main("--repo-root", self.tmp, "--output", output)
                self.assertEqual(status, 1)
                self.assertIn(word, err)
                self.assertFalse(output.exists())

    def test_the_interface_texts_lose_nearly_all_their_keys(self):
        loaded = BUNDLE.load_manifest(ROOT / BUNDLE.MANIFEST_REL)
        rule = loaded.key_template
        texts = sorted((ROOT / I18N / "locales").iterdir())
        (template,) = [path for path in texts if rule.template.fullmatch(named(path))]
        others = [path for path in texts if rule.matches(named(path))]
        self.assertGreater(len(others), 1)
        keys = template.read_bytes().decode("utf-8")
        whole = shipped = 0
        for path in others:
            text = path.read_bytes().decode("utf-8")
            keyless = without_keys(keys, text)
            self.assertEqual(with_keys(keys, keyless), text, path.name)
            whole += text.count("\n\t")
            shipped += keyless.count("\n\t")
        # A template in another order than most would keep the keys without a word.
        self.assertLess(shipped / whole, 0.05)


if __name__ == "__main__":
    unittest.main()
