"""What the catalogue owner answers when its inputs move or go wrong."""

import shutil
import unittest
from pathlib import Path
from unittest import mock

from stage_macos_managed_ollama_catalogue_mutation_support import (
    CATALOGUE,
    PRODUCER,
    WorldCase,
)


class Directory(WorldCase):
    def test_a_missing_directory_is_named_by_its_full_path(self):
        with self.assertRaises(FileNotFoundError) as caught:
            CATALOGUE.physical_directory(Path("no-such-ollama-input"))
        self.assertTrue(Path(caught.exception.filename).is_absolute(), caught.exception.filename)

    def test_a_directory_removed_after_its_check_is_refused(self):
        directory = self.tmp / "leaving"
        directory.mkdir()
        real = Path.lstat

        def lstat(path):
            fact = real(path)
            if path == directory and directory.exists():
                shutil.rmtree(directory)
            return fact

        with mock.patch.object(Path, "lstat", lstat):
            with self.assertRaises(FileNotFoundError):
                CATALOGUE.physical_directory(directory)


class Contract(WorldCase):
    def test_every_upstream_source_may_be_a_request_hook(self):
        self.world.contract["request_hook_paths"] = sorted(
            self.world.contract["upstream_preimages"]
        )
        self.world.save()
        contract, _ = CATALOGUE.read_contract(self.world.repository, CATALOGUE.Inputs())
        self.assertEqual(contract, self.world.contract)


class ShortList(list):
    """A request list that ends before the count it announced."""

    def __iter__(self):
        return iter(list(self[:-1]))


class Request(WorldCase):
    def test_a_receipt_list_shorter_than_announced_publishes_nothing(self):
        options = self.world.options()
        options.producer_receipt = ShortList(options.producer_receipt)
        with self.assertRaises(ValueError):
            CATALOGUE.stage(options)
        self.assertFalse(self.world.output.exists())


class Producer(WorldCase):
    def test_a_failure_of_the_producer_hooks_names_its_module(self):
        (self.world.repository / PRODUCER).write_text(
            "class Refused(Exception):\n    pass\n\n\n"
            "def apply_hooks(candidate, repository):\n    raise Refused('hook')\n",
            encoding="utf-8",
        )
        self.world.save()
        with self.assertRaises(Exception) as caught:
            CATALOGUE.stage(self.world.options())
        self.assertEqual(type(caught.exception).__name__, "Refused")
        self.assertTrue(type(caught.exception).__module__.isidentifier())


if __name__ == "__main__":
    unittest.main()
