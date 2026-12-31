"""One native archive and its receipt, bound to the sources before admission."""

import tarfile
import unittest

from stage_macos_managed_ollama_catalogue_mutation_support import (
    BRIDGE,
    CAPABILITY,
    CATALOGUE,
    DYLIB,
    LIBRARIES,
    LICENSE,
    VERSION,
    WorldCase,
    binary_for,
    directory,
    entry,
    native_entries,
    sha,
    write,
    write_archive,
)

RECEIPT = "A native producer receipt was refused"
POLICY = "A native receipt/source policy field differs"
STALE = "The native producer provenance is stale or mismatched"
BRIDGE_REASON = "The native request bridge source differs"
OBSERVATION = "The actual native toolchain observation is missing"
IDENTITY = "The actual native asset/official archive identity differs"
ROSTER = "The native asset contains missing or additional payload/source files"
EXECUTABLE = "The native CLI is not an executable regular archive file"
CLOSURE = "The verified official native runtime closure changed"
NO_LIBRARIES = "The actual official native library closure is missing"
FINGERPRINT = "The producer runtime-library fingerprint differs"
LICENSE_REASON = "The source license binding differs"
BINARY_REASON = "The actual native CLI bytes differ"


class AssetCase(WorldCase):
    def admit(
        self,
        edit=None,
        host="arm64",
        entries=None,
        official=None,
        binary=None,
        archive_name=None,
        reused=None,
        raw=None,
    ):
        world = self.world
        if official is not None:
            write_archive(world.official, official)
            world.release["assets"]["universal"] = world.identity(world.official)
        archive = world.archive(host, entries)
        if raw is not None:
            archive.write_bytes(raw)
        if archive_name:
            archive = archive.rename(archive.with_name(archive_name))
        receipt = world.receipt(host, archive, binary)
        receipt["filename"] = world.contract["assets"]["macos-" + host]["filename"]
        receipt.update(edit or {})
        self.path = write(self.tmp / "receipt.json", receipt)
        self.inputs = CATALOGUE.Inputs()
        records = CATALOGUE.archive_snapshot(world.official)[0]
        return CATALOGUE.admit_asset(
            world.repository,
            world.contract,
            world.release["assets"]["universal"],
            records,
            self.path,
            archive,
            self.inputs,
            world.fingerprint(),
            world.hooks(),
            world.capability_hash(),
            world.commit,
            sha(LICENSE),
            *([] if reused is None else [reused]),
        )

    def rejected(self, reason, **keywords):
        self.refused(reason, self.admit, **keywords)


class Admitted(AssetCase):
    def test_the_admitted_asset_is_described_completely(self):
        for host in ("arm64", "amd64"):
            with self.subTest(host=host):
                name, asset = self.admit(host=host)
                archive = self.world.root / "native" / host / f"ollama-{host}.tgz"
                binary = binary_for(host)
                files = [binary, DYLIB, b"synthetic shader library\n", LICENSE]
                self.assertEqual(name, "macos-" + host)
                self.assertEqual(
                    asset,
                    {
                        "os": "darwin",
                        "architecture": host,
                        "filename": f"ollama-{host}.tgz",
                        "url": "",
                        "sha256": sha(archive.read_bytes()),
                        "bytes": archive.stat().st_size,
                        "unpacked_bytes": sum(map(len, files)),
                        "version": VERSION,
                        "source_commit": self.world.source_commit,
                        "capability": CAPABILITY,
                        "native_http_capability": 1,
                        "binary_sha256": sha(binary),
                        "runtime_libraries_sha256": LIBRARIES,
                        "provenance_sha256": sha(self.path.read_bytes()),
                    },
                )
                self.assertIn(archive, self.inputs.files)
                self.assertIn(self.path, self.inputs.files)

    def test_a_configured_certificate_signature_is_admitted(self):
        self.admit({"signing_mode": "configured-certificate"})

    def test_only_an_arm64_archive_may_come_from_the_named_commit(self):
        earlier = {"repository_commit": "a" * 40}
        self.admit(earlier, reused="a" * 40)
        self.rejected(STALE, edit=earlier)
        self.rejected(STALE, edit=earlier, reused="b" * 40)
        self.rejected(STALE, edit=earlier, reused="a" * 40, host="amd64")
        self.rejected(STALE, reused="a" * 40)
        self.admit(host="amd64", reused="a" * 40)


class Receipt(AssetCase):
    def each(self, reason, key, *values):
        for value in values:
            with self.subTest(key=key, value=value):
                self.rejected(reason, edit={key: value})

    def test_counters_and_host(self):
        self.each(RECEIPT, "schema_version", 0, 2, True, 1.0)
        self.each(RECEIPT, "cgo_enabled", False, 1, "yes", None)
        self.each(
            "The receipt has an unsupported native host", "architecture", "ppc", "", None, ["arm64"]
        )
        self.each("A missing or unknown metadata field was refused", "extra", 1)

    def test_source_policy_fields_match_the_contract(self):
        for key in ("version", "source_commit", "capability", "go_version", "deployment_target"):
            self.each(POLICY, key, "0", None)

    def test_every_provenance_binding_is_compared(self):
        for key in (
            "platform",
            "filename",
            "cgo_ldflags",
            "signing_mode",
            "repository_commit",
            "runtime_contract_sha256",
            "repository_source_sha256",
            "upstream_preimages",
            "request_hook_sha256",
            "capability_source_sha256",
        ):
            self.each(STALE, key, "0" * 64)

    def test_the_archive_keeps_its_declared_name(self):
        self.rejected(STALE, archive_name="renamed.tgz")

    def test_the_bridge_holds_only_the_go_sources(self):
        digest = self.world.fingerprint()[BRIDGE]
        self.each(
            BRIDGE_REASON,
            "bridge_sha256",
            {},
            {"transport.go": "0" * 64},
            {BRIDGE: digest},
        )

    def test_the_toolchain_observations_are_non_blank(self):
        for key in ("sdk_version", "clang_version", "native_dependencies"):
            self.each(OBSERVATION, key, "", " \n", 15, None)

    def test_sizes_and_hashes_identify_both_archives(self):
        official = self.world.release["assets"]["universal"]
        size = official["bytes"]
        self.each(IDENTITY, "official_archive_sha256", "0" * 64)
        self.each(IDENTITY, "official_archive_bytes", size + 1, size - 1, float(size))
        self.each(IDENTITY, "sha256", "0" * 64)
        archive = self.world.archive("arm64")
        size = archive.stat().st_size
        self.each(IDENTITY, "bytes", size + 1, size - 1, float(size), 0, -1)

    def test_an_empty_archive_is_refused_by_its_size(self):
        self.rejected(IDENTITY, raw=b"", edit={"bytes": 0, "sha256": sha(b"")})

    def test_a_one_byte_archive_is_read_and_found_broken(self):
        with self.assertRaises(tarfile.ReadError):
            self.admit(raw=b"x")


class Payload(AssetCase):
    def changed(self, name, replacement=None, binary=None):
        entries = []
        for member, data in native_entries(binary or binary_for("arm64")):
            if member.name != name:
                entries.append((member, data))
            elif replacement:
                entries.append(replacement)
        return entries

    def test_the_roster_is_the_official_one_and_the_license(self):
        for entries in (
            native_entries(binary_for("arm64")) + [entry("source.go", b"x")],
            self.changed("LICENSE.ollama"),
            self.changed("lib/shaders.metallib"),
        ):
            self.rejected(ROSTER, entries=entries)

    def test_the_cli_is_an_executable_regular_file(self):
        binary = binary_for("arm64")
        for replacement in (
            entry("ollama", binary, 0o644),
            entry("ollama", kind=tarfile.SYMTYPE, mode=0o777, link="lib/backend.dylib"),
        ):
            self.rejected(EXECUTABLE, entries=self.changed("ollama", replacement))
        for mode in (0o100, 0o010, 0o001):
            with self.subTest(mode=mode):
                self.admit(entries=self.changed("ollama", entry("ollama", binary, mode)))

    def test_no_official_member_may_change(self):
        for name, replacement in (
            ("lib/backend.dylib", entry("lib/backend.dylib", DYLIB + b"x")),
            ("lib/backend.dylib", entry("lib/backend.dylib", DYLIB, 0o755)),
            ("lib", directory("lib", 0o700)),
            (
                "lib/alias.dylib",
                entry("lib/alias.dylib", kind=tarfile.SYMTYPE, mode=0o777, link="shaders.metallib"),
            ),
        ):
            with self.subTest(name=name, mode=replacement[0].mode):
                self.rejected(CLOSURE, entries=self.changed(name, replacement))

    def with_official(self, members, reason):
        binary = binary_for("arm64")
        official = [entry("ollama", b"official", 0o755), *members]
        native = [entry("ollama", binary, 0o755), *members, entry("LICENSE.ollama", LICENSE)]
        self.rejected(reason, official=official, entries=native)

    def test_the_official_archive_holds_dynamic_libraries(self):
        self.with_official([], NO_LIBRARIES)
        self.with_official([directory("lib")], NO_LIBRARIES)
        self.with_official([entry("lib.so", b"x")], NO_LIBRARIES)
        self.with_official([entry("a.dylib", b"x")], FINGERPRINT)

    def test_the_library_fingerprint_is_complete(self):
        partial = dict(list(LIBRARIES.items())[:2])
        for value in (partial, {**LIBRARIES, "ollama": "0" * 64}, {}):
            self.rejected(FINGERPRINT, edit={"runtime_libraries_sha256": value})

    def test_the_license_is_the_source_one_and_inert(self):
        for replacement in (
            entry("LICENSE.ollama", LICENSE + b"x"),
            entry("LICENSE.ollama", LICENSE, 0o755),
            entry("LICENSE.ollama", LICENSE, 0o645),
            entry("LICENSE.ollama", kind=tarfile.SYMTYPE, mode=0o644, link="ollama"),
        ):
            self.rejected(LICENSE_REASON, entries=self.changed("LICENSE.ollama", replacement))

    def test_the_binary_is_the_declared_mach_o(self):
        wrong = binary_for("amd64")
        self.rejected(
            "The actual CLI platform/architecture differs",
            entries=self.changed("ollama", entry("ollama", wrong, 0o755)),
            binary=wrong,
        )
        self.rejected(BINARY_REASON, edit={"binary_sha256": "0" * 64})


if __name__ == "__main__":
    unittest.main()
