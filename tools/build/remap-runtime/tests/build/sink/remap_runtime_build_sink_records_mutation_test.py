# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_records_mutation_test.py
"""The signing records cannot be rewritten, and the sink names the right cause.

Covers: Records, Comparator, Deadline.
"""

import dataclasses
from pathlib import Path
import shutil
import time
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, REPOSITORY, SigningCase
from remap_runtime_build_sink_checks_mutation_test import Clock


class Records(unittest.TestCase):
    def test_no_signing_result_can_be_rewritten_after_the_fact(self):
        for record, field in (
            (BUILD.SigningFailure("code"), "status"),
            (BUILD.SignedPreparationOutcome(Path("root"), ()), "shipping_qualified"),
            (BUILD.CompilationSigning({}, None, None), "signing"),
        ):
            with self.subTest(record=type(record).__name__):
                with self.assertRaises(dataclasses.FrozenInstanceError):
                    setattr(record, field, True)
                self.assertFalse(hasattr(record, "__dict__"))


class Comparator(SigningCase):
    def test_a_comparator_changed_while_it_loads_is_reported_before_the_owner(self):
        repository = self.base / "repository"
        for relative in (BUILD.ARTIFACT_RELATIVE, BUILD.MACHO_RELATIVE):
            (repository / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPOSITORY / relative, repository / relative)
        load = BUILD._load

        def loading(name, *arguments):
            module = load(name, *arguments)
            if name == "four_target_fixed_macho_comparator":
                (repository / BUILD.MACHO_RELATIVE).write_bytes(b"changed\n")
                self.owner.chmod(0o755)
            return module

        info = self.owner.lstat()
        stamp = (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        with patch.object(BUILD, "_load", loading):
            with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
                BUILD._SigningSink(
                    repository, self.owner, time.monotonic() + 120, stamp, None, None, None
                )
        self.assertEqual(caught.exception.code, "source_identity")


class Deadline(SigningCase):
    def test_no_further_retained_product_is_reread_once_the_time_is_up(self):
        clock, reread = Clock(), []

        def product(previous, root):
            reread.append(previous)
            clock.expire()

        with patch.object(BUILD.time, "monotonic", clock):
            with patch.object(BUILD, "current_product", product):
                self.refused("deadline", retained_products=[("first", None), ("second", None)])
        self.assertEqual(reread, ["first"])
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()
