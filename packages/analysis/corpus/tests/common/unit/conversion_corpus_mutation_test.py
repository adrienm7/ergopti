# packages/analysis/corpus/tests/common/unit/conversion_corpus_mutation_test.py

"""
==============================================================================
MODULE: Corpus Conversion Mutation Tests
DESCRIPTION:
Behavioral controls of the corpus conversion script: what each conversion
makes of every sequence it handles, the order the script applies them in, and
what a run reads and writes. Every run works in a temporary folder.
==============================================================================
"""

from __future__ import annotations

import json
import contextlib
import os
from pathlib import Path
import subprocess
import sys
import unittest

HERE = Path(__file__).resolve().parent
ROOT = next(p for p in HERE.parents if (p / "manifest" / "paths.json").is_file())
_PATHS = json.loads((ROOT / "manifest" / "paths.json").read_text(encoding="utf-8"))
sys.path.insert(0, str(ROOT / _PATHS["roots"]["tools"] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402

sys.path.insert(0, str(ROOT / rel("tools.build")))
sys.path.insert(0, str(Path(__file__).resolve().parents[6] / "tools/build/tests"))
from mutation_support import TempCase, load  # noqa: E402

SCRIPT = ROOT / rel("corpus", "src", "common", "conversion_corpus.py")


def pairs(table):
    """Reads « typed>converted » items separated by « | »."""
    return [item.split(">", 1) for item in table.split("|")]


@contextlib.contextmanager
def working_folder(folder):
    """Runs the block with `folder` as the current directory."""
    before = os.getcwd()
    os.chdir(folder)
    try:
        yield
    finally:
        os.chdir(before)


class Script(TempCase):
    """A case whose folder holds the `original` directory the script reads."""

    def setUp(self):
        super().setUp()
        (self.tmp / "original").mkdir()

    def put(self, name, text):
        path = self.tmp / "original" / name
        path.write_bytes(text.encode("utf-8"))
        return path

    def converted(self, name):
        return (self.tmp / "modifie" / f"{name} (converti).txt").read_text(encoding="utf-8")

    def run_script(self):
        """Runs the script in the case's folder and returns its namespace."""
        with working_folder(self.tmp):
            return load(SCRIPT, "conversion_corpus_under_test")


class Rules(Script):
    def check(self, function, table):
        convert = getattr(self.run_script(), function)
        for typed, expected in pairs(table):
            with self.subTest(typed=typed):
                self.assertEqual(convert(typed), expected)

    def test_the_typographic_apostrophe_becomes_the_straight_one(self):
        self.check("conversion_apostrophe_typo", "l’été, aujourd’hui>l'été, aujourd'hui")

    def test_whole_words_become_their_star_shortcuts(self):
        self.check(
            "raccourcis_magique",
            "ainsi>a★|c'est>c★|c'était>ct★|déjà>dé★|donc>d★|d'être>dê★|l'être>lê★|être>ê★"
            "|faire>f★|heure>h★|j'étais>gt★|j'ai>g★|mais>m★|nouveau>n★|prendre>p★"
            "|question>q★|rien>r★|sous>s★|très>t★|exemple>x★|Bonjour>Bonjour",
        )

    def test_a_j_is_typed_on_the_comma_keys(self):
        self.check(
            "virgule_devient_j",
            "ja>,a|Ja>;a|JA>;A|je>,e|Je>;e|JE>;E|ji>,i|Ji>;i|JI>;I|jo>,o|Jo>;o|JO>;O"
            "|ju>,ê|Ju>;ê|JU>;Ê|jé>,é|Jé>;é|JÉ>;É|j'>,'|J'>;'|j>,à|J>;à",
        )

    def test_same_finger_pairs_go_through_the_comma(self):
        self.check(
            "diminution_SFBs_virgule",
            "cd>,c|ds>,d|fs>,f|gl>,g|ph>,h|Ph>;h|PH>;H|cl>,l|Cl>;l|CL>;L|dv>,m|nl>,n|xp>,p"
            "|q'>,q|Q'>;q|rq>,r|sc>,s|Sc>;s|SC>;S|pt>,t|Pt>;t|PT>;T|'re>,x|bj>,z",
        )

    def test_qu_is_shortened_to_q(self):
        self.check("conversion_qu", "qui>qi|Quand>Qand|QUE>QE")

    def test_circumflex_letters_become_their_key_sequences(self):
        self.check(
            "touche_morte_circonflexe",
            "^a>éê|â>éê|a^i>êé|aî>êé|^i>êi|î>êi|^e>ê|^o>êo|ô>êo|^u>êu|û>êu",
        )

    def test_the_left_hand_pairs_of_e_circumflex(self):
        self.check("diminution_SFBs_e_circ", "eo>êe|oe>eê")

    def test_the_pairs_of_e_grave(self):
        self.check(
            "diminution_SFBs_e_grave",
            "éi>èy|ié>yè|bu>èu|Bu>Èu|ub>uè|Ub>Uè|u,>è,|u.>è.",
        )

    def test_word_endings_become_a_grave_suffixes(self):
        self.check(
            "suffixes_a_grave",
            "aire>àa|ence>àc|ould>àd|ying>àé|able>àê|iste>àf|ight>àg|techn>àh|ique>àk|elle>àl"
            "|isme>àm|ation>àn|ought>àp|erre>àr|ement>às|ction>àt|ieux>àx",
        )

    def test_right_hand_rolls_replace_their_pairs(self):
        self.check(
            "roulements_main_droite",
            "ght>ghc|GHT>GHC|q'>p'|Q'>P'|wh>hc|Wh>Hc|WH>HC|gt>gx|Gt>Gx|GT>GX",
        )

    def test_every_doubled_letter_and_digit_uses_the_repeat_key(self):
        convert = self.run_script().touche_repetition
        for character in "àÀabcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZéÉèÈêÊ0123456789":
            with self.subTest(character=character):
                self.assertEqual(convert(character * 2), character + "★")
                self.assertEqual(convert(character), character)

    def test_doubled_punctuation_uses_the_repeat_key(self):
        convert = self.run_script().touche_repetition
        for character in ",.><{}()":
            with self.subTest(character=character):
                self.assertEqual(convert(character * 2), character + "★")
                self.assertEqual(convert(character), character)

    def test_a_single_square_bracket_already_gets_the_repeat_key(self):
        self.check("touche_repetition", "[>[★|]>]★")

    def test_a_u_after_the_repeat_key_becomes_e_circumflex(self):
        self.check("touche_repetition", "★u>★ê|connu>con★ê|u★>u★")


class Order(Script):
    """What the whole script makes of French text, one step after another."""

    def test_each_step_works_on_what_the_previous_ones_left(self):
        cases = pairs(
            # The typographic apostrophe is straightened before the shortcuts.
            "c’est>c★"
            # A whole word is shortened before « qu » loses its u.
            "|question>q★"
            # « qu » loses its u before the comma takes the apostrophe.
            "|qu’il>,qil"
            "|pâte>péête"
            # The comma pairs are read before the j leaves its key.
            "|bjr>,zr"
            "|jamais>,am★"
            "|gtk>gxk"
            "|coeur>ceêur"
            "|pitié>pityè"
            "|faisable>faisàê"
            "|belle>bàl"
            # « ight » is already « ighc » when the suffixes are read.
            "|light>lighc"
            # A doubled letter is repeated last, on the converted text.
            "|accent>ac★ent"
        )
        for index, (typed, _) in enumerate(cases):
            self.put(f"{index}.txt", typed)
        self.run_script()
        for index, (typed, expected) in enumerate(cases):
            with self.subTest(typed=typed):
                self.assertEqual(self.converted(f"{index}.txt"), expected)


class Run(Script):
    def test_every_file_gets_a_converted_copy_and_the_originals_stay(self):
        sources = [
            self.put("premier.txt", "Il a déjà une idée.\n"),
            self.put("second", "On doit être là."),
        ]
        (self.tmp / "original" / "dossier").mkdir()
        before = [source.read_bytes() for source in sources]
        namespace = self.run_script()
        self.assertEqual(self.converted("premier.txt"), "Il a dé★ une idée.\n")
        self.assertEqual(self.converted("second"), "On doit ê★ là.")
        self.assertEqual(
            sorted(path.name for path in (self.tmp / "modifie").iterdir()),
            ["premier.txt (converti).txt", "second (converti).txt"],
        )
        self.assertEqual([source.read_bytes() for source in sources], before)
        # No file is left open, which would keep it locked on Windows.
        self.assertTrue(namespace.input.closed)
        self.assertTrue(namespace.output.closed)

    def test_a_second_run_overwrites_the_copy_of_the_first(self):
        self.put("texte.txt", "très")
        self.run_script()
        self.put("texte.txt", "rien")
        self.run_script()
        self.assertEqual(self.converted("texte.txt"), "r★")

    def test_run_from_its_folder_it_reads_and_writes_utf8(self):
        self.put("texte.txt", "Ça, c’était très sûr.")
        done = subprocess.run(
            [
                sys.executable,
                "-B",
                "-X",
                "warn_default_encoding",
                "-W",
                "error::EncodingWarning",
                str(SCRIPT),
            ],
            cwd=self.tmp,
            capture_output=True,
            timeout=60,
        )
        self.assertEqual(done.returncode, 0, done.stderr.decode("utf-8", "replace"))
        self.assertEqual(self.converted("texte.txt"), "Ça, ct★ t★ sêur.")


if __name__ == "__main__":
    unittest.main()
