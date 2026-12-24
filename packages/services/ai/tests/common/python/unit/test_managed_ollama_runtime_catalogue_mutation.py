# packages/services/ai/tests/common/unit/python/test_managed_ollama_runtime_catalogue_mutation.py
"""Metadata, catalogue admission and installed files of the managed Ollama.

Every catalogue is valid but for one field, and every runtime folder is a real
one but for one entry, so each refusal has a single possible cause.
"""

import copy
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

SOURCE = (
    Path(__file__).resolve().parents[4] / "src/common/adapters/python/managed_ollama_runtime.py"
)
SPEC = importlib.util.spec_from_file_location("ollama_runtime_catalogue_under_test", SOURCE)
RUNTIME = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUNTIME)
Refusal = RUNTIME.RuntimeRefusal

HOST = "darwin-arm64"
FILENAME = "ollama-darwin-arm64.tar.zst"
RECEIPT = ".ergopti-managed-runtime.json"
METADATA_LIMIT = 1048576
IDENTITY = {
    "version": "0.40.4",
    "source_commit": "a1" * 20,
    "capability": "ERGOPTI",
    "native_http_capability": 1,
}
CONTRACT = {
    "schema_version": 1,
    **IDENTITY,
    "source_fingerprint_paths": ["one.go", "two.go"],
    "binary_path": "ollama",
    "license_path": "LICENSE",
    "assets": {HOST: {"os": "darwin", "architecture": "arm64", "filename": FILENAME}},
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def asset(**changes):
    value = {
        "os": "darwin",
        "architecture": "arm64",
        "filename": FILENAME,
        "url": "https://example.test/releases/" + FILENAME,
        "sha256": "b2" * 32,
        "bytes": 1,
        "unpacked_bytes": 1,
        **IDENTITY,
        "binary_sha256": "c3" * 32,
        "runtime_libraries_sha256": {"lib/libggml.dylib": "d4" * 32},
        "provenance_sha256": "e5" * 32,
    }
    value.update(changes)
    return value


class RefusalCase(unittest.TestCase):
    def refuse(self, reason, function, *arguments, **options):
        with self.assertRaises(Refusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class MetadataTests(RefusalCase):
    """One bounded JSON object, without duplicates or special floats."""

    def test_an_object_is_read_up_to_the_size_limit(self):
        self.assertEqual(RUNTIME.metadata_bytes(b'{"a":{"b":[1]}}'), {"a": {"b": [1]}})
        self.assertEqual(RUNTIME.metadata_bytes(b"{}" + b" " * (METADATA_LIMIT - 2)), {})

    def test_everything_else_is_refused(self):
        for data in (
            b"{}" + b" " * (METADATA_LIMIT - 1),
            "{}",
            bytearray(b"{}"),
            b"",
            b"{",
            b"[]",
            b"null",
            b'"\xff"',
            b'{"a":1,"a":1}',
            b'{"n":{"a":1,"a":2}}',
            b'{"a":NaN}',
            b'{"a":-Infinity}',
        ):
            with self.subTest(data=data[:20]):
                self.refuse("metadata", RUNTIME.metadata_bytes, data)

    def test_sha256_is_the_lowercase_digest(self):
        self.assertEqual(
            RUNTIME.sha256(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        )

    def test_a_relative_name_is_canonical_and_stays_inside(self):
        for name in ("ollama", "lib/ollama/libggml.dylib", "..hidden", "a..b"):
            self.assertEqual(RUNTIME.relative_name(name), name)
        for name in (
            "",
            None,
            Path("ollama"),
            "/ollama",
            "lib\\ollama",
            "ollama\0",
            "lib/",
            "lib//ollama",
            "./ollama",
            "..",
            "../ollama",
            "lib/../ollama",
        ):
            with self.subTest(name=name):
                self.refuse("metadata", RUNTIME.relative_name, name)


class SelectAssetTests(RefusalCase):
    """The catalogue must describe exactly the sealed contract, for this host."""

    def select(self, changes=None, contract=None, asset_changes=None, host=HOST):
        contract_document = copy.deepcopy(CONTRACT)
        contract_document.update(contract or {})
        self.contract_bytes = json.dumps(contract_document).encode()
        self.catalogue = {
            "schema_version": 1,
            **IDENTITY,
            "runtime_contract_sha256": digest(self.contract_bytes),
            "repository_commit": "f6" * 20,
            "repository_source_sha256": {"one.go": "17" * 32, "two.go": "28" * 32},
            "publication": {"mode": "planned-release"},
            "assets": {HOST: asset(**(asset_changes or {}))},
        }
        self.catalogue.update(changes or {})
        return RUNTIME.select_asset(self.contract_bytes, json.dumps(self.catalogue).encode(), host)

    def refuse_each(self, reason, cases, argument):
        for changes in cases:
            with self.subTest(changes=changes):
                self.refuse(reason, self.select, **{argument: changes})

    def test_a_matching_catalogue_returns_the_contract_and_the_asset(self):
        for mode in ("planned-release", "unpublished-ci"):
            contract, selected = self.select({"publication": {"mode": mode}})
            self.assertEqual(contract, CONTRACT)
            self.assertEqual(selected, asset())

    def test_an_unqualified_catalogue_is_unavailable(self):
        self.refuse_each(
            "unavailable",
            (
                {"extra": 1},
                {"schema_version": 2},
                {"schema_version": True},
                {"schema_version": 1.0},
                {"runtime_contract_sha256": "0" * 64},
                {"assets": [HOST]},
                {"assets": {}},
            ),
            "changes",
        )
        self.refuse_each(
            "unavailable",
            (
                {"schema_version": 2},
                {"schema_version": True},
                {"schema_version": 1.0},
                {"schema_version": None},
                {"assets": {}},
            ),
            "contract",
        )
        self.refuse("unavailable", self.select, host="darwin-x86_64")

    def test_a_contract_without_assets_is_unavailable(self):
        contract = {name: value for name, value in CONTRACT.items() if name != "assets"}
        contract_bytes = json.dumps(contract).encode()
        self.select()
        catalogue = {**self.catalogue, "runtime_contract_sha256": digest(contract_bytes)}
        self.refuse(
            "unavailable",
            RUNTIME.select_asset,
            contract_bytes,
            json.dumps(catalogue).encode(),
            HOST,
        )

    def test_each_provenance_field_is_checked(self):
        sources = {"one.go": "17" * 32, "two.go": "28" * 32}
        self.refuse_each(
            "metadata",
            (
                {"publication": "planned-release"},
                {"publication": {}},
                {"publication": {"mode": "released"}},
                {"repository_commit": 1},
                {"repository_commit": "f6" * 20 + "a"},
                {"repository_commit": "f6" * 20 + "\n"},
                {"repository_commit": "F6" * 20},
                {"repository_source_sha256": ["one.go", "two.go"]},
                {"repository_source_sha256": {"one.go": "17" * 32}},
                {"repository_source_sha256": {**sources, "three.go": "17" * 32}},
                {"repository_source_sha256": {**sources, "two.go": 1}},
                {"repository_source_sha256": {**sources, "two.go": "28" * 31}},
                {"repository_source_sha256": {**sources, "two.go": "28" * 32 + "\n"}},
            ),
            "changes",
        )

    def test_a_contract_without_fingerprints_accepts_an_empty_source_map(self):
        contract = {
            name: value for name, value in CONTRACT.items() if name != "source_fingerprint_paths"
        }
        contract_bytes = json.dumps(contract).encode()
        self.select()
        catalogue = {
            **self.catalogue,
            "runtime_contract_sha256": digest(contract_bytes),
            "repository_source_sha256": {},
        }
        selected = RUNTIME.select_asset(contract_bytes, json.dumps(catalogue).encode(), HOST)
        self.assertEqual(selected, (contract, asset()))

    def test_the_catalogue_and_the_asset_repeat_the_contract_identity(self):
        cases = (
            {"version": "0.40.5"},
            {"source_commit": "a2" * 20},
            {"capability": "OTHER"},
            {"native_http_capability": 2},
            # Equal in Python, of another JSON type.
            {"native_http_capability": 1.0},
            {"native_http_capability": True},
        )
        self.refuse_each("metadata", cases, "changes")
        self.refuse_each("metadata", cases, "asset_changes")

    def test_a_contract_that_does_not_name_the_host_asset_is_refused(self):
        whole = CONTRACT["assets"][HOST]
        bindings = [{key: value for key, value in whole.items() if key != name} for name in whole]
        self.refuse_each(
            "metadata",
            [{"assets": {HOST: binding}} for binding in [*bindings, "os architecture filename"]],
            "contract",
        )

    def test_an_asset_of_another_shape_is_refused(self):
        incomplete = asset()
        del incomplete["bytes"]
        self.refuse_each(
            "metadata",
            [{"assets": {HOST: value}} for value in (incomplete, list(asset()), None)],
            "changes",
        )
        self.refuse("metadata", self.select, asset_changes={"extra": 1})

    def test_each_asset_field_is_checked(self):
        cases = [
            {"os": "linux"},
            {"architecture": "x86_64"},
            {"filename": "other.tar.zst", "url": "https://example.test/other.tar.zst"},
        ]
        for name in ("sha256", "binary_sha256", "provenance_sha256"):
            cases += [{name: 1}, {name: "b2" * 31}, {name: "B2" * 32}, {name: "b2" * 32 + "\n"}]
        for name in ("bytes", "unpacked_bytes"):
            cases += [{name: 0}, {name: -1}, {name: True}, {name: 1.0}]
        self.refuse_each("metadata", cases, "asset_changes")

    def test_a_usable_download_address_is_kept(self):
        prefix = "https://example.test/"
        longest = prefix + "a" * (65536 - len(prefix) - len(FILENAME) - 1) + "/" + FILENAME
        self.assertEqual(len(longest), 65536)
        for url in (
            "",
            longest,
            prefix + "!~\u00e9/" + FILENAME,
            prefix + FILENAME + "?token=1",
            "https://example.test:8443/" + FILENAME,
        ):
            with self.subTest(url=url[:40]):
                self.assertEqual(self.select(asset_changes={"url": url})[1]["url"], url)

    def test_an_unusable_download_address_is_refused(self):
        prefix = "https://example.test/"
        longest = prefix + "a" * (65536 - len(prefix) - len(FILENAME) - 1) + "/" + FILENAME
        self.refuse_each(
            "metadata",
            [
                {"url": url}
                for url in (
                    None,
                    longest.replace("a/", "aa/"),
                    # As many characters as allowed, one byte too many.
                    longest.replace("a/", "\u00e9/"),
                    prefix + " /" + FILENAME,
                    prefix + "\x7f/" + FILENAME,
                    "http://example.test/" + FILENAME,
                    "https:///" + FILENAME,
                    "https://user@example.test/" + FILENAME,
                    "https://:password@example.test/" + FILENAME,
                    prefix + FILENAME + "#part",
                    prefix + "other.tar.zst",
                    prefix + FILENAME + "/",
                    prefix + "x" + FILENAME,
                    "https://[example.test/" + FILENAME,
                )
            ],
            "asset_changes",
        )

    def test_the_runtime_libraries_are_checked_one_by_one(self):
        good = {"lib/one.dylib": "d4" * 32}
        self.refuse_each(
            "metadata",
            [
                {"runtime_libraries_sha256": value}
                for value in (
                    {},
                    ["lib/one.dylib"],
                    {**good, "../two.dylib": "d4" * 32},
                    {**good, "ollama": "d4" * 32},
                    {**good, "LICENSE": "d4" * 32},
                    {**good, RECEIPT: "d4" * 32},
                    {**good, "lib/two.dylib": 1},
                    {**good, "lib/two.dylib": "d4" * 31},
                )
            ],
            "asset_changes",
        )


class ReceiptTests(unittest.TestCase):
    def test_the_install_receipt_binds_the_exact_documents_and_asset(self):
        self.assertEqual(
            RUNTIME.receipt(b"contract", b"catalogue", HOST, asset()),
            {
                "schema_version": 1,
                "host": HOST,
                "runtime_contract_sha256": digest(b"contract"),
                "catalogue_sha256": digest(b"catalogue"),
                "asset_sha256": "b2" * 32,
                "binary_sha256": "c3" * 32,
                **{name: IDENTITY[name] for name in IDENTITY if name != "version"},
            },
        )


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
