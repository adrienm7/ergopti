# packages/services/ai/tests/common/integration/python/test_managed_ollama_runtime_directory_mutation.py

"""Pin the verification of an installed runtime directory."""

import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

from runtime_catalogue_support import CONTRACT, HOST, RECEIPT, RUNTIME, Refusal, RefusalCase, digest


class Alias:
    """An alias owner that refuses at the validation number it is given."""

    def __init__(self, root, additional, refuse_at=None):
        self.root, self.additional_files = root, additional
        self.refuse_at, self.validations = refuse_at, 0

    def validate(self):
        self.validations += 1
        if self.validations == self.refuse_at:
            raise Refusal("alias")


class VerifyDirectoryTests(RefusalCase):
    """The installed folder holds every expected byte and nothing else."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.outside = Path(temporary.name).resolve()
        self.root = self.outside / "runtime"
        (self.root / "lib/nested").mkdir(parents=True)
        self.files = {
            "ollama": b"binary",
            "LICENSE": b"license",
            "lib/nested/libggml.dylib": b"library",
        }
        for name, data in self.files.items():
            (self.root / name).write_bytes(data)
        self.asset = {
            "binary_sha256": digest(b"binary"),
            "runtime_libraries_sha256": {"lib/nested/libggml.dylib": digest(b"library")},
        }

    def verify(self, *arguments, **options):
        return RUNTIME.verify_directory(self.root, CONTRACT, self.asset, *arguments, **options)

    def refuse_verify(self, *arguments, **options):
        self.refuse("runtime", self.verify, *arguments, **options)

    def test_the_complete_folder_returns_its_binary(self):
        self.assertEqual(self.verify(), self.root / "ollama")
        self.assertEqual(
            RUNTIME.verify_directory(str(self.root), CONTRACT, self.asset), self.root / "ollama"
        )
        # The licence is required, its text is not pinned.
        (self.root / "LICENSE").write_bytes(b"other text")
        self.assertEqual(self.verify(), self.root / "ollama")

    def test_a_missing_or_changed_file_is_refused(self):
        for name in self.files:
            with self.subTest(missing=name):
                (self.root / name).unlink()
                self.refuse_verify()
                (self.root / name).write_bytes(self.files[name])
        for name in ("ollama", "lib/nested/libggml.dylib"):
            with self.subTest(changed=name):
                (self.root / name).write_bytes(b"changed")
                self.refuse_verify()
                (self.root / name).write_bytes(self.files[name])

    def test_an_entry_the_catalogue_does_not_list_is_refused(self):
        extra = self.root / "lib/extra"
        extra.write_bytes(b"")
        self.refuse_verify()
        extra.unlink()
        os.mkfifo(extra)
        self.refuse_verify()

    def test_a_special_file_never_takes_the_place_of_the_licence(self):
        (self.root / "LICENSE").unlink()
        os.mkfifo(self.root / "LICENSE")
        self.refuse_verify()

    def test_the_root_must_be_a_real_folder(self):
        link = self.outside / "link"
        link.symlink_to(self.root)
        for root in (link, self.root / "ollama", self.outside / "missing"):
            with self.subTest(root=root.name):
                self.refuse("runtime", RUNTIME.verify_directory, root, CONTRACT, self.asset)

    def test_a_link_must_stay_inside_and_reach_the_expected_bytes(self):
        link = self.root / "lib/alias.dylib"
        self.asset["runtime_libraries_sha256"]["lib/alias.dylib"] = digest(b"library")
        link.symlink_to("nested/libggml.dylib")
        self.assertEqual(self.verify(), self.root / "ollama")
        copy_outside = self.outside / "libggml.dylib"
        copy_outside.write_bytes(b"library")
        for target in (copy_outside, self.root / "missing"):
            with self.subTest(target=target.name):
                link.unlink()
                link.symlink_to(target)
                self.refuse_verify()

    def test_the_binary_is_never_a_link(self):
        real = self.root / "lib/real"
        (self.root / "ollama").rename(real)
        (self.root / "ollama").symlink_to(real)
        self.asset["runtime_libraries_sha256"]["lib/real"] = digest(b"binary")
        self.refuse_verify()

    def test_contract_paths_must_be_relative_names(self):
        for name in ("binary_path", "license_path"):
            with self.subTest(name=name):
                contract = {**CONTRACT, name: "../" + CONTRACT[name]}
                self.refuse("metadata", RUNTIME.verify_directory, self.root, contract, self.asset)

    def test_the_receipt_is_required_and_compared_only_when_expected(self):
        expected = {"host": HOST}
        self.refuse_verify(expected)
        path = self.root / RECEIPT
        path.write_text('{"host": "' + HOST + '"}')
        self.assertEqual(self.verify(expected), self.root / "ollama")
        self.refuse_verify({"host": "other"})
        self.refuse_verify({})
        self.refuse_verify()

    def test_an_alias_admits_exactly_its_additional_files(self):
        additional = self.root / "lib/ollama-alias"
        self.refuse_verify(alias_context=Alias(self.root, ["lib/ollama-alias"]))
        # The alias owner validates this link itself; its target is elsewhere.
        additional.symlink_to(self.outside / "missing")
        owner = Alias(self.root, ["lib/ollama-alias"])
        self.assertEqual(self.verify(alias_context=owner), self.root / "ollama")
        self.assertEqual(owner.validations, 2, "validated before and after the files are read")
        (self.root / "lib/zz-unlisted").write_bytes(b"")
        self.refuse_verify(alias_context=Alias(self.root, ["lib/ollama-alias"]))

    def test_an_alias_never_replaces_an_expected_file_or_another_root(self):
        self.refuse_verify(alias_context=Alias(self.root, ["ollama"]))
        self.refuse_verify(alias_context=Alias(self.outside, []))

    def test_a_refusal_of_either_alias_validation_is_kept(self):
        for position in (1, 2):
            with self.subTest(position=position):
                self.refuse(
                    "alias", self.verify, alias_context=Alias(self.root, [], refuse_at=position)
                )

    def test_an_alias_is_validated_before_its_files_are_trusted(self):
        calls = []

        def validate():
            calls.append("validate")
            context.additional_files = []

        context = SimpleNamespace(root=self.root, validate=validate, additional_files=["ollama"])
        self.assertEqual(self.verify(alias_context=context), self.root / "ollama")
        self.assertEqual(calls, ["validate", "validate"])


if __name__ == "__main__":
    unittest.main()
