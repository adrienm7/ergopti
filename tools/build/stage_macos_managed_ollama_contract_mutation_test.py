"""The source contract and official identity the catalogue owner will trust."""

import copy
import unittest

from stage_macos_managed_ollama_catalogue_mutation_support import (
    CATALOGUE,
    PRODUCER,
    WorldCase,
    write,
    OFFICIAL_PATH,
    CONTRACT_PATH,
)

SOURCE = "The native Ollama source contract was refused"
TOOLCHAIN = "A native source/toolchain policy field was refused"
LAYOUT = "The native runtime root layout was refused"
HASHES = "A source/runtime hash map was refused"
HASH_VALUE = "A source/runtime hash value was refused"
FINGERPRINT = "The source fingerprint policy was refused"
PRODUCER_POLICY = "The native producer policy was refused"
BOUND = "A native Go receiving bound was refused"
IDENTITIES = "The frozen native Go receiving identities were refused"
HOST = "A native macOS host binding was refused"
UNKNOWN = "A missing or unknown metadata field was refused"
PATH = "An archive/source path was refused"
VERSIONS = "The managed and official Ollama versions differ"
ARCHIVE = "The canonical official archive identity was refused"


class Contract(WorldCase):
    def read(self):
        return CATALOGUE.read_contract(self.world.repository, CATALOGUE.Inputs())

    def with_value(self, keys, value):
        contract = copy.deepcopy(self.world.contract)
        owner = contract
        for key in keys[:-1]:
            owner = owner[key]
        owner[keys[-1]] = value
        write(self.world.repository / CONTRACT_PATH, contract)

    def check(self, reason, keys, *values):
        for value in values:
            with self.subTest(keys=keys, value=value):
                self.with_value(keys, value)
                self.refused(reason, self.read)

    def accept(self, keys, *values):
        for value in values:
            with self.subTest(keys=keys, value=value):
                self.with_value(keys, value)
                self.read()

    def test_the_contract_and_official_identity_are_returned(self):
        inputs = CATALOGUE.Inputs()
        contract, identity = CATALOGUE.read_contract(self.world.repository, inputs)
        self.assertEqual(contract, self.world.contract)
        self.assertEqual(identity, self.world.release["assets"]["universal"])
        self.assertEqual(
            sorted(inputs.files),
            sorted([self.world.repository / CONTRACT_PATH, self.world.repository / OFFICIAL_PATH]),
        )

    def test_the_two_version_counters_are_the_integer_one(self):
        for key in ("schema_version", "native_http_capability"):
            self.check(SOURCE, [key], 0, 2, True, 1.0, "1")

    def test_commit_version_go_and_capability_are_exact(self):
        commit = self.world.contract["source_commit"]
        self.check(SOURCE, ["source_commit"], commit[:-1], commit + "a", "G" * 40, None, 5)
        self.check(SOURCE, ["version"], "9.8", "9.8.7.6", "v9.8.7", "9.8.7\n", 987, None)
        self.check(SOURCE, ["go_version"], "1.2.3", "go1.2", "go1.2.3x", 123, None)
        self.check(SOURCE, ["capability"], "ERGOPTI_OLLAMA_NATIVE_HTTP_V2", "", None)

    def test_toolchain_fields_are_non_blank_strings(self):
        for key in ("deployment_target", "cgo_cflags", "cgo_cxxflags", "official_asset_key"):
            self.check(TOOLCHAIN, [key], "", "  \t", 14, None, [])

    def test_the_runtime_layout_is_flat(self):
        for key in ("binary_path", "license_path"):
            self.check(LAYOUT, [key], "bin/ollama", "a/b/c")
            self.check(PATH, [key], "../ollama", "/ollama", "", 1)

    def test_preimages_are_a_hash_map(self):
        key = ["upstream_preimages"]
        self.check(HASHES, key, {}, [], None, "x")
        self.check(PATH, key, {"../a": "0" * 64})
        for value in ("0" * 63, "0" * 65, "A" * 64, "g" * 64, "0" * 64 + "\n", 1, None):
            self.check(HASH_VALUE, ["upstream_preimages", "go.mod"], value)

    def test_fingerprint_lists_are_unique_non_empty_paths(self):
        for key in ("request_hook_paths", "source_fingerprint_paths"):
            self.check(FINGERPRINT, [key], [], "server/images.go", {"a": 1}, None, [1], [[]])
        self.check(FINGERPRINT, ["request_hook_paths"], ["go.mod", "go.mod"])
        self.check(PATH, ["request_hook_paths"], ["../go.mod"])

    def test_the_producer_and_hooks_and_signing_modes_are_fixed(self):
        self.check(PRODUCER_POLICY, ["source_fingerprint_paths"], ["bridge/transport.go"])
        self.accept(["source_fingerprint_paths"], [PRODUCER])
        self.accept(["request_hook_paths"], ["server/images.go", "go.mod"])
        self.check(PRODUCER_POLICY, ["request_hook_paths"], ["other.go"])
        self.check(
            PRODUCER_POLICY,
            ["allowed_signing_modes"],
            ["ad-hoc"],
            ["ad-hoc", "configured-certificate", "unsigned"],
            "ad-hoc",
        )

    def test_receiving_bounds_are_positive_integers(self):
        for key in ("timeout_seconds", "maximum_log_bytes"):
            self.check(BOUND, ["native_http_go_test_policy", key], 0, -1, True, 1.5, "1", None)
        self.check(UNKNOWN, ["native_http_go_test_policy"], {}, [], None)

    def test_receiving_identities_are_unique_go_test_names(self):
        key = ["native_http_go_test_policy", "required_passes"]
        self.check(
            IDENTITIES,
            key,
            [],
            "TestOne",
            None,
            [1],
            ["Benchmark"],
            ["TestA\x1f"],
            ["TestA\n"],
            ["TestA", "TestA"],
            ["TestA", "oops"],
        )
        self.accept(key, ["Test"], ["TestA B"])

    def test_both_hosts_bind_their_own_architecture(self):
        arm = self.world.contract["assets"]["macos-arm64"]
        self.check(UNKNOWN, ["assets"], {"macos-arm64": arm}, {}, [])
        self.check(UNKNOWN, ["assets", "macos-arm64"], {**arm, "url": ""}, {})
        self.check(HOST, ["assets", "macos-arm64", "os"], "linux", "", None)
        self.check(HOST, ["assets", "macos-arm64", "architecture"], "amd64", "x86", [], None)
        self.check(
            HOST,
            ["assets", "macos-arm64", "filename"],
            "a.tar.gz",
            "a/b.tgz",
            "a b.tgz",
            ".tgz",
            "a.tgz\n",
            "xtgz",
            7,
        )
        self.accept(["assets", "macos-arm64", "filename"], "A0._-.tgz")
        self.check(HOST, ["assets", "macos-arm64", "cgo_ldflags"], "", 0, None, ["-l"])

    def test_a_host_named_other_than_its_key_is_refused(self):
        self.check(HOST, ["assets", "macos-amd64", "architecture"], "arm64")

    def test_fields_outside_the_list_are_refused(self):
        self.check(UNKNOWN, ["extra"], 1)

    def official(self, **changes):
        release = copy.deepcopy(self.world.release)
        identity = changes.pop("identity", None)
        release.update(changes)
        if identity:
            release["assets"]["universal"].update(identity)
        write(self.world.repository / OFFICIAL_PATH, release)

    def test_the_official_release_matches_the_managed_version(self):
        for change in (
            {"schema_version": 0},
            {"schema_version": 2},
            {"schema_version": True},
            {"schema_version": 1.0},
            {"version": "9.8.8"},
        ):
            with self.subTest(change=change):
                self.official(**change)
                self.refused(VERSIONS, self.read)

    def test_the_official_archive_identity_is_exact(self):
        for identity in (
            {"sha256": "0" * 63},
            {"sha256": None},
            {"sha256": "Z" * 64},
            {"bytes": 0},
            {"bytes": -5},
            {"bytes": True},
            {"bytes": "10"},
            {"bytes": 2.0},
        ):
            with self.subTest(identity=identity):
                self.official(identity=identity)
                self.refused(ARCHIVE, self.read)
        self.official(identity={"bytes": 1})
        self.assertEqual(self.read()[1]["bytes"], 1)


if __name__ == "__main__":
    unittest.main()
