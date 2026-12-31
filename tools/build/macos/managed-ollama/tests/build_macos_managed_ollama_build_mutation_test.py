# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_build_mutation_test.py
"""A whole production run on a disposable checkout, with every external tool scripted."""

import contextlib
import gzip
import io
import json
import os
import tarfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    BRIDGE,
    BUILDER,
    RELEASE_DATA,
    SOURCES,
    ProducerCase,
    put,
    sha,
    tar_of,
)
from build_macos_managed_ollama_seams_mutation_support import CAPABILITY_SOURCE, PATCHED
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import ROOT

OFFICIAL = {
    "ollama": b"official cli",
    "libggml.dylib": b"ggml",
    "mlx.metallib": b"metal",
    "backends/cpu.so": b"cpu",
}
NESTED = str(Path("backends/cpu.so"))


class Toolchain:
    """Answers each command as a healthy Mac would; a test overrides one of them."""

    def __init__(self, case):
        self.case = case
        self.machine = "arm64"
        self.answers, self.effects, self.calls = {}, {}, []
        self.cli = None

    def name(self, argv):
        if argv[0] == str(self.case.go):
            return "go " + argv[1]
        if argv[0] == "git":
            return "git " + argv[1]
        if argv[0] == "xcrun":
            return "xcrun " + argv[-1]
        if argv[-1] == "--ergopti-native-http-capability":
            return "probe"
        if argv[-1] == "--version":
            return "clang-version"
        if argv[0] == "lipo":
            return "lipo compiled" if argv[-1].endswith("compiled-ollama") else "lipo"
        if argv[0] == "codesign":
            return "codesign " + ("verify" if argv[1] == "--verify" else "sign")
        return Path(argv[0]).name

    def run(self, argv, cwd=None, env=None):
        name = self.name(argv)
        self.calls.append((name, argv, cwd))
        answer = self.default(name, argv, cwd)
        if name in self.effects:
            self.effects[name](argv, cwd)
        return self.answers.get(name, answer)

    def default(self, name, argv, cwd):
        architecture = "arm64" if self.machine == "arm64" else "amd64"
        if name == "go env":
            return f"{self.case.contract['go_version']}\ndarwin\n{architecture}"
        if name == "go build":
            Path(argv[-2]).write_bytes(b"compiled")
        if name == "gofmt":
            for path in argv[2:]:
                with open(path, "a", encoding="utf-8") as stream:
                    stream.write("// formatted\n")
        if name == "codesign sign":
            self.cli = Path(argv[-1])
            self.cli.write_bytes(self.cli.read_bytes() + b" signed")
        return {
            "git rev-parse": self.case.head if cwd == self.case.upstream else "repository-head",
            "git status": "",
            "xcrun --show-sdk-path": str(self.case.sdk),
            "xcrun clang": str(self.case.clang),
            "xcrun clang++": str(self.case.clang),
            "xcrun --show-sdk-version": "14.5",
            "clang-version": "clang 16",
            "lipo": self.machine,
            "lipo compiled": self.machine,
            "probe": self.case.contract["capability"],
            "otool": "libSystem",
        }.get(name, "")

    def subprocess_run(self, argv, **options):
        self.calls.append(("git archive", argv, options["cwd"]))
        self.case.assertTrue(options["check"])
        with tarfile.open(fileobj=options["stdout"], mode="w|") as archive:
            for path in sorted(self.case.upstream.rglob("*")):
                archive.add(path, path.relative_to(self.case.upstream).as_posix(), recursive=False)


class Production(ProducerCase):
    def setUp(self):
        super().setUp()
        self.output = self.tmp / "out/put"
        self.sdk = self.tmp / "sdk"
        self.sdk.mkdir()
        self.clang = put(self.tmp, "clang", "")
        self.go = self.tmp / "go/bin/go"
        self.head = self.contract["source_commit"]
        self.tools = Toolchain(self)
        self.system = "Darwin"
        self.identity = "-"
        self.go_tests = []
        self.during_go_tests = lambda candidate: None
        self.official_files = dict(OFFICIAL)
        self.publish_release()

    def publish_release(self, **changes):
        archive = tar_of(self.tmp / "official.tgz", self.official_files)
        data = archive.read_bytes()
        release = {
            "schema_version": 1,
            "version": self.contract["version"],
            "assets": {"macos-universal": {"bytes": len(data), "sha256": sha(data)}},
        }
        release.update(changes)
        put(self.repository, RELEASE_DATA, json.dumps(release))
        self.release = release

    def go_test(self, options, candidate, env, contract, fingerprint, architecture):
        self.go_tests.append((env, contract, fingerprint, architecture))
        self.assertTrue(Path(env["GOTMPDIR"]).is_dir())
        self.assertEqual(self.tools.calls[-1][0], "bash", "the modules are there before the tests")
        self.during_go_tests(candidate)

    def build(self, upstream=None, repository=None, official=None):
        options = SimpleNamespace(
            source=upstream or self.upstream,
            repository=repository or self.repository,
            official_archive=official or self.tmp / "official.tgz",
            output=self.output,
            go=str(self.go),
            signing_identity=self.identity,
        )
        ambient = {"GOFLAGS": "-mod=vendor", "GOEXPERIMENT": "x"}
        with (
            mock.patch.object(BUILDER.platform, "system", lambda: self.system),
            mock.patch.object(BUILDER.platform, "machine", lambda: self.tools.machine),
            mock.patch.object(BUILDER, "run", self.tools.run),
            mock.patch.object(BUILDER.subprocess, "run", self.tools.subprocess_run),
            mock.patch.object(BUILDER, "run_native_go_tests", self.go_test),
            mock.patch.dict(os.environ, ambient),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            return BUILDER.build(options)

    def published(self):
        return sorted(path.name for path in self.output.iterdir()) if self.output.exists() else []

    def refused(self, reason, kind=ValueError):
        before = self.published()
        with self.assertRaisesRegex(kind, "^" + reason):
            self.build()
        self.assertEqual(self.published(), before)

    def snapshot(self):
        return {p: p.read_bytes() for p in self.upstream.rglob("*") if p.is_file()}

    def expected_hooks(self):
        return {name: sha((text + "// formatted\n").encode()) for name, text in PATCHED.items()}

    def test_the_output_holds_the_runtime_and_its_receipt(self):
        before = self.snapshot()
        asset = self.build()
        name = self.contract["assets"]["macos-arm64"]["filename"]
        self.assertEqual(asset, self.output / name)
        self.assertEqual(self.published(), [name, name + ".provenance.json"])
        self.assertEqual(self.snapshot(), before)
        self.check_asset(asset)
        self.check_receipt(asset)
        self.check_commands()

    def check_asset(self, asset):
        data = asset.read_bytes()
        self.assertEqual(data[3:8], b"\0\0\0\0\0")  # no stored file name, no time
        with tarfile.open(fileobj=io.BytesIO(gzip.decompress(data))) as bundle:
            members = bundle.getmembers()
            self.assertEqual(bundle.format, tarfile.PAX_FORMAT)
            self.assertEqual(
                [m.name for m in members],
                [
                    "LICENSE.ollama",
                    "backends",
                    "backends/cpu.so",
                    "libggml.dylib",
                    "mlx.metallib",
                    "ollama",
                ],
            )
            for member in members:
                self.assertEqual(
                    (member.uid, member.gid, member.uname, member.gname, member.mtime),
                    (0, 0, "", "", 0),
                )
            content = {m.name: bundle.extractfile(m).read() for m in members if m.isfile()}
            self.assertTrue(bundle.getmember("backends").isdir())
        self.assertEqual(content["ollama"], b"compiled signed")
        self.assertEqual(content["libggml.dylib"], b"ggml")
        self.assertEqual(content["LICENSE.ollama"], b"upstream licence\n")

    def check_receipt(self, asset):
        text = (self.output / (asset.name + ".provenance.json")).read_text(encoding="utf-8")
        receipt = json.loads(text)
        self.assertEqual(text, json.dumps(receipt, indent=2, sort_keys=True) + "\n")
        contract = self.contract
        bridge = {
            name: sha(f"content of {BRIDGE}/{name}".encode())
            for name in ("transport.go", "admission_test.go")
        }
        official = self.release["assets"]["macos-universal"]
        self.assertEqual(
            receipt,
            {
                "schema_version": 1,
                "capability": contract["capability"],
                "version": contract["version"],
                "runtime_contract_sha256": sha(
                    (self.repository / BUILDER.RUNTIME_CONTRACT).read_bytes()
                ),
                "repository_source_sha256": {
                    path: sha((self.repository / path).read_bytes()) for path in SOURCES
                },
                "repository_commit": "repository-head",
                "platform": "darwin",
                "capability_source_sha256": sha((CAPABILITY_SOURCE + "// formatted\n").encode()),
                "source_commit": contract["source_commit"],
                "upstream_preimages": contract["upstream_preimages"],
                "request_hook_sha256": self.expected_hooks(),
                "bridge_sha256": bridge,
                "go_version": contract["go_version"],
                "architecture": "arm64",
                "cgo_enabled": True,
                "deployment_target": contract["deployment_target"],
                "cgo_ldflags": contract["assets"]["macos-arm64"]["cgo_ldflags"],
                "sdk_version": "14.5",
                "clang_version": "clang 16",
                "official_archive_sha256": official["sha256"],
                "official_archive_bytes": official["bytes"],
                "runtime_libraries_sha256": {
                    "libggml.dylib": sha(b"ggml"),
                    "mlx.metallib": sha(b"metal"),
                    NESTED: sha(b"cpu"),
                },
                "binary_sha256": sha(b"compiled signed"),
                "native_dependencies": "libSystem",
                "signing_mode": "ad-hoc",
                "filename": asset.name,
                "sha256": sha(asset.read_bytes()),
                "bytes": asset.stat().st_size,
            },
        )

    def check_commands(self):
        calls = {name: (argv, cwd) for name, argv, cwd in self.tools.calls}
        cli = str(self.tools.cli)
        self.assertTrue(self.tools.cli.parent.parent.name.startswith("managed-ollama-"))
        self.assertEqual(calls["go env"][0][1:], ["env", "GOVERSION", "GOHOSTOS", "GOHOSTARCH"])
        revisions = [(argv, cwd) for name, argv, cwd in self.tools.calls if name == "git rev-parse"]
        head = ["git", "rev-parse", "HEAD"]
        self.assertEqual(revisions, [(head, self.upstream), (head, self.repository)])
        for name, argv, _ in self.tools.calls:
            if name.startswith("xcrun "):
                self.assertEqual(argv[:3], ["xcrun", "--sdk", "macosx"])
        self.assertEqual(
            calls["git status"][0], ["git", "status", "--porcelain", "--untracked-files=all"]
        )
        retry, go, *listing = calls["bash"][0][1:]
        self.assertEqual(retry, str(self.repository / BUILDER.NETWORK_RETRY))
        self.assertTrue((ROOT / BUILDER.NETWORK_RETRY).is_file())
        self.assertEqual(go, str(self.go))
        self.assertEqual(listing[:5], ["list", "-deps", "-test", "-mod=readonly", "-modcacherw"])
        self.assertEqual(listing[5:], ["./internal/ergoptinativehttp", "."])
        self.assertEqual(calls["bash"][1].name, "source")
        self.assertEqual(calls["git archive"], (["git", "archive", self.head], self.upstream))
        gofmt = calls["gofmt"][0]
        self.assertEqual(gofmt[:2], [str(self.go.resolve().with_name("gofmt")), "-w"])
        self.assertEqual(
            sorted(Path(path).name for path in gofmt[2:]),
            sorted([Path(n).name for n in PATCHED] + ["ergopti_native_http_capability.go"]),
        )
        sign = ["codesign", "--force", "--sign", "-", "--options", "runtime", "--timestamp=none"]
        self.assertEqual(calls["codesign sign"][0], sign + [cli])
        self.assertEqual(calls["codesign verify"][0], ["codesign", "--verify", "--strict", cli])
        self.assertEqual(calls["probe"][0], [cli, "--ergopti-native-http-capability"])
        self.assertEqual(calls["otool"][0], ["otool", "-L", cli])
        self.assertEqual(calls["lipo"][0], ["lipo", "-archs", cli])
        clang = calls["clang-version"][0]
        self.assertEqual(clang, [str(self.clang), "-isysroot", str(self.sdk), "--version"])
        env, contract, fingerprint, architecture = self.go_tests[0]
        self.assertEqual((contract, architecture), (self.contract, "arm64"))
        self.assertEqual(list(fingerprint), SOURCES)
        self.assertNotIn("GOFLAGS", env)
        self.assertNotIn("GOEXPERIMENT", env)

    def test_an_intel_mac_builds_with_a_configured_certificate(self):
        self.tools.machine, self.identity = "x86_64", "Developer ID"
        asset = self.build()
        self.assertEqual(asset.name, self.contract["assets"]["macos-amd64"]["filename"])
        receipt = json.loads((self.output / (asset.name + ".provenance.json")).read_text("utf-8"))
        self.assertEqual(
            (receipt["architecture"], receipt["signing_mode"]), ("amd64", "configured-certificate")
        )
        sign = next(argv for name, argv, _ in self.tools.calls if name == "codesign sign")
        self.assertEqual((sign[3], sign[-2]), ("Developer ID", "--timestamp"))

    def test_only_a_mac_builds(self):
        self.system = "Linux"
        self.refused("A genuine macOS SDK and CGO compiler are required")
        self.assertEqual(self.tools.calls, [])

    def test_an_unknown_mac_architecture_is_refused(self):
        self.tools.machine = "ppc"
        self.refused("Unsupported native macOS architecture")

    def test_another_release_is_refused(self):
        for changes in ({"schema_version": 2}, {"version": "0.0.0"}):
            self.publish_release(**changes)
            self.refused("The canonical release no longer matches the reviewed source")

    def test_each_source_pin_is_checked_before_anything_is_published(self):
        for name, answer, reason in (
            ("go env", "go0\ndarwin\narm64", "The pinned native Go toolchain is required"),
            ("git rev-parse", "0" * 40, "The source checkout is not the reviewed upstream commit"),
            ("git status", " M x", "The source checkout has unreviewed modifications"),
        ):
            with self.subTest(name=name):
                self.tools.answers = {name: answer}
                self.refused(reason)
                self.assertEqual(self.go_tests, [])

    def test_another_official_archive_is_refused(self):
        identity = dict(self.release["assets"]["macos-universal"])
        for key, value in (("bytes", identity["bytes"] + 1), ("sha256", "0" * 64)):
            self.publish_release(assets={"macos-universal": {**identity, key: value}})
            self.refused("The official runtime archive identity changed")

    def test_a_published_asset_or_receipt_is_never_replaced(self):
        name = self.contract["assets"]["macos-arm64"]["filename"]
        for owned in (name, name + ".provenance.json"):
            path = put(self.output, owned, "kept")
            self.refused("The output asset or provenance is already owned")
            self.assertEqual(path.read_text(), "kept")
            path.unlink()

    def test_an_existing_output_folder_is_reused(self):
        put(self.output, "other", "kept")
        self.build()
        self.assertIn("other", self.published())

    def test_the_official_layout_is_required(self):
        closure = "The official runtime library closure is missing"
        for files, reason in (
            ({"ollama": b"cli"}, closure),
            ({"ollama": b"cli", "mlx.metallib": b"m"}, closure),
            (
                {**OFFICIAL, "LICENSE.ollama": b"l"},
                "The native asset license path is already owned",
            ),
            ({"x.dylib": b"d"}, "The official CLI layout changed"),
        ):
            with self.subTest(files=sorted(files)):
                self.official_files = files
                self.publish_release()
                self.refused(reason)

    @unittest.skipIf(os.name == "nt", "creating a symbolic link needs a privilege on Windows")
    def test_a_linked_cli_or_license_is_refused(self):
        for name, target, reason in (
            ("ollama", "libggml.dylib", "The official CLI layout changed"),
            ("LICENSE.ollama", "absent", "The native asset license path is already owned"),
        ):
            with self.subTest(name=name):
                self.official_files = {k: v for k, v in OFFICIAL.items() if k != name}
                self.publish_release()
                archive = self.tmp / "official.tgz"
                with tarfile.open(archive, "w:gz") as bundle:
                    for member, data in self.official_files.items():
                        info = tarfile.TarInfo(member)
                        info.size = len(data)
                        bundle.addfile(info, io.BytesIO(data))
                    link = tarfile.TarInfo(name)
                    link.type, link.linkname = tarfile.SYMTYPE, target
                    bundle.addfile(link)
                data = archive.read_bytes()
                self.publish_archive_identity(data)
                self.refused(reason)

    def publish_archive_identity(self, data):
        identity = {"bytes": len(data), "sha256": sha(data)}
        self.release["assets"]["macos-universal"] = identity
        put(self.repository, RELEASE_DATA, json.dumps(self.release))

    def test_a_native_source_changed_by_its_tests_is_not_compiled(self):
        for name in ("transport.go", "proxy_policy.json"):
            with self.subTest(name=name):
                self.during_go_tests = lambda candidate, name=name: put(
                    candidate, "internal/ergoptinativehttp/" + name, "changed"
                )
                self.refused("The received native Go source changed before compilation")
                self.assertNotIn("go build", [name for name, _, _ in self.tools.calls])

    def test_a_built_binary_that_cannot_be_admitted_is_not_published(self):
        lib = lambda argv, cwd: (self.tools.cli.parent / "libggml.dylib").write_bytes(b"other")
        for attribute, name, value, reason in (
            ("answers", "probe", "OTHER", "The source-built native transport probe failed"),
            ("answers", "lipo", "x86_64", "The actual native binary architecture changed"),
            ("effects", "otool", lib, "The verified upstream native library changed"),
        ):
            with self.subTest(reason=reason):
                self.tools.answers, self.tools.effects = {}, {}
                getattr(self.tools, attribute)[name] = value
                self.refused(reason)

    def test_a_repository_changed_during_the_build_is_not_published(self):
        for relative in (BUILDER.RUNTIME_CONTRACT, SOURCES[-1]):
            with self.subTest(relative=relative):
                path = self.repository / relative
                original = path.read_bytes()
                self.tools.effects = {
                    "otool": lambda argv, cwd, p=path, o=original: p.write_bytes(o + b"\n")
                }
                before = self.published()
                with self.assertRaisesRegex(
                    ValueError, "^The admitted repository source changed during the native build$"
                ):
                    self.build()
                self.assertEqual(
                    [n for n in self.published() if n.endswith(".json")],
                    [n for n in before if n.endswith(".json")],
                )
                path.write_bytes(original)
                for leftover in self.output.iterdir():
                    leftover.unlink()

    def test_unretired_native_tests_keep_the_sources(self):
        def owed(candidate):
            raise BUILDER.NativeGoRetirementDebt("owed")

        self.during_go_tests = owed
        with self.assertRaises(BUILDER.NativeGoRetirementDebt):
            self.build()
        (kept,) = self.output.iterdir()
        self.assertTrue((kept / "source/cmd/cmd.go").is_file())
        self.assertFalse((kept / "source.tar").exists())

    def test_a_missing_input_is_named_before_any_work(self):
        for attribute in ("upstream", "repository", "official"):
            with self.subTest(attribute=attribute):
                missing = self.tmp / ("absent-" + attribute)
                with self.assertRaises(FileNotFoundError) as caught:
                    self.build(**{attribute: missing})
                self.assertEqual(Path(caught.exception.filename), missing)
                self.assertEqual(self.tools.calls, [])
                self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
