# tools/build/train_next_word_reading_mutation_test.py
"""What the trainer of the next word learns from, read without torch.

Covers: Vocabulary, Sentences, WordsHash. The training itself needs the pinned torch, which no
host of the suite has: an empty stand-in lets the file load, and nothing here calls it.
"""

import importlib.util
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

TOOL = Path(__file__).resolve().with_name("train-next-word.py")


def load():
    """The trainer, its torch replaced by the one name a class body needs."""
    torch, layers = types.ModuleType("torch"), types.ModuleType("torch.nn")
    layers.Module, torch.nn = object, layers
    spec = importlib.util.spec_from_file_location("train_next_word", TOOL)
    module = importlib.util.module_from_spec(spec)
    with mock.patch.dict(sys.modules, {"torch": torch, "torch.nn": layers}):
        spec.loader.exec_module(module)
    return module


TRAINER = load()


class Vocabulary(unittest.TestCase):
    def test_the_words_are_numbered_in_their_order_after_the_marks(self):
        context = "# a comment\n@about\n9:ignored\n@words\n1:le la\n\n2:été\n@pairs\n3:after\n@words\n4:x\n"
        words = TRAINER.vocabulary(context.encode("utf8"))
        self.assertEqual(words, ["", "^", "#", "le", "la", "été"])

    def test_a_context_without_words_has_the_marks_alone(self):
        self.assertEqual(TRAINER.vocabulary(b"@pairs\n1:a b"), TRAINER.MARKS)

    def test_every_language_of_the_catalog_has_its_folder(self):
        for folder in TRAINER.FOLDERS.values():
            self.assertTrue((TRAINER.LANGUAGES / folder / "context.txt").is_file(), folder)


class Sentences(unittest.TestCase):
    PLACES = {"^": 1, "#": 2, "le": 3, "Paris": 4}

    def test_a_word_is_known_in_small_letters_first_then_as_written(self):
        lines = ["^ Le Paris inconnu #", "le"]
        self.assertEqual(
            TRAINER.numbered(lines, self.PLACES, False), [[1, 3, 4, 0, 2], [3]], "in their order"
        )

    def test_a_learned_sentence_counts_as_often_as_its_weight(self):
        ids = TRAINER.numbered(["2\tle", "1.0\tParis", "0\t#"], self.PLACES, True)
        self.assertEqual(sorted(ids), [[3], [3], [4]])

    def test_the_rest_of_a_weight_is_drawn_the_same_way_each_time(self):
        lines = ["1.25\tle"] * 400
        first = TRAINER.numbered(lines, self.PLACES, True)
        self.assertEqual(first, TRAINER.numbered(lines, self.PLACES, True))
        self.assertTrue(460 < len(first) < 540, len(first))


class WordsHash(unittest.TestCase):
    def test_the_words_after_the_marks_are_hashed_one_a_line(self):
        # 257 * "a" + "\n", then 257 times that + "b": what every reader computes, Lua and Java alike.
        expected = ((97 * 257 + 10) * 257 + 98) % TRAINER.HASH_PRIME
        self.assertEqual(TRAINER.words_hash(TRAINER.MARKS + ["a", "b"]), expected)

    def test_the_hash_stays_under_the_prime_and_tells_an_order(self):
        words = TRAINER.MARKS + ["été"] * 400 + ["le"]
        value = TRAINER.words_hash(words)
        self.assertTrue(0 <= value < TRAINER.HASH_PRIME)
        self.assertNotEqual(value, TRAINER.words_hash(TRAINER.MARKS + ["le"] + ["été"] * 400))


if __name__ == "__main__":
    unittest.main()
