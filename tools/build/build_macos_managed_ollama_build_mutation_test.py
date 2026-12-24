"""The native Ollama producer on any host: Go, Xcode and signing are faked. Part: build."""

import contextlib
import io
import json
import os
import shlex
import tarfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    CONTRACT_PATH,
    PRODUCER,
    RELEASE_PATH,
    Base,
    sha,
)


class Environment(Base):
    def setUp(self):
        super().setUp()
        self.sdk = self.tmp / "sdk dir"
        self.sdk.mkdir()
        self.clang = self.put("bin/clang", "")
        self.clangxx = self.put("bin/clang++", "")
        self.answers = {
            "--show-sdk-path": str(self.sdk),
            "clang": str(self.clang),
            "clang++": str(self.clangxx),
            "--show-sdk-version": "15.5",
        }

    def env(self):
        calls = []

        def run(argv):
            calls.append(argv)
            return self.answers[argv[-1]]

        contract = {"cgo_cflags": "-c", "cgo_cxxflags": "-x"}
        asset = {"os": "darwin", "cgo_ldflags": "-l"}
        with (
            mock.patch.object(PRODUCER, "run", run),
            mock.patch.dict(os.environ, {"KEEP": "1", "GOOS": "other"}),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            env = PRODUCER.native_build_env(contract, asset, "arm64", self.tmp / "w")
        return env, out.getvalue(), calls

    def test_every_compiler_uses_the_selected_sdk(self):
        env, printed, calls = self.env()
        sysroot = shlex.join(["-isysroot", str(self.sdk)])
        expected = {
            "KEEP": "1",
            "GOTOOLCHAIN": "local",
            "GOOS": "darwin",
            "GOARCH": "arm64",
            "CGO_ENABLED": "1",
            "CGO_CFLAGS": "-c",
            "CGO_CXXFLAGS": "-x",
            "CGO_LDFLAGS": "-l",
            "CGO_CPPFLAGS": "",
            "SDKROOT": str(self.sdk),
            "CC": f"{self.clang} {sysroot}",
            "CXX": f"{self.clangxx} {sysroot}",
            "GOCACHE": str(self.tmp / "w/go-cache"),
            "GOMODCACHE": str(self.tmp / "w/go-mod-cache"),
            "GOTMPDIR": str(self.tmp / "w/go-tmp"),
        }
        self.assertEqual({k: env[k] for k in expected}, expected)
        self.assertEqual(
            printed,
            json.dumps(
                {
                    "native_sdk": str(self.sdk),
                    "sdk_version": "15.5",
                    "cc": str(self.clang),
                    "cxx": str(self.clangxx),
                },
                sort_keys=True,
            )
            + "\n",
        )
        prefix = ["xcrun", "--sdk", "macosx"]
        self.assertEqual(
            calls,
            [
                prefix + ["--show-sdk-path"],
                prefix + ["--find", "clang"],
                prefix + ["--find", "clang++"],
                prefix + ["--show-sdk-version"],
            ],
        )

    def test_refusals(self):
        for key, value, reason in (
            ("--show-sdk-path", "sdk", "The selected native macOS SDK path is not absolute"),
            (
                "--show-sdk-path",
                str(self.clang),
                "The selected native macOS SDK is not a directory",
            ),
            ("clang", "clang", "The selected native macOS compilers are unavailable"),
            ("clang++", str(self.sdk), "The selected native macOS compilers are unavailable"),
        ):
            saved = self.answers[key]
            self.answers[key] = value
            self.refused(reason, self.env)
            self.answers[key] = saved
        relative = os.path.relpath(self.clang)
        self.answers["clang"] = relative
        self.refused("The selected native macOS compilers are unavailable", self.env)


class Build(Base):
    """build() with a stand-in for every native tool."""

    def setUp(self):
        super().setUp()
        self.repo = self.tmp / "repo"
        self.source = self.tmp / "source"
        self.source.mkdir()
        self.output = self.tmp / "deep/out"
        self.official = self.tmp / "official.tgz"
        self.write_official({"ollama": b"official", "lib/a.dylib": b"A", "lib/m.metal": b"M"})
        self.contract = {
            "schema_version": 1,
            "version": "1.2.3",
            "source_commit": "c" * 40,
            "go_version": "go1.2.3",
            "capability": "CAP",
            "deployment_target": "14.0",
            "official_asset_key": "mac",
            "binary_path": "ollama",
            "license_path": "LICENSE.ollama",
            "upstream_preimages": {"x": "y"},
            "source_fingerprint_paths": ["b/bridge.go", "b/policy.json", "b/tool.py"],
            "assets": {
                "macos-arm64": {"os": "darwin", "filename": "arm.tgz"},
                "macos-amd64": {"os": "darwin", "filename": "amd.tgz"},
            },
        }
        for name in self.contract["source_fingerprint_paths"]:
            self.put("repo/" + name, name)
        self.release = {"schema_version": 1, "version": "1.2.3", "assets": {}}
        self.system, self.machine = "Darwin", "arm64"
        self.go_env = "go1.2.3\ndarwin\narm64"
        self.head, self.status = "c" * 40, ""
        self.capability, self.architectures = "CAP", "arm64"
        self.signing = "-"
        self.calls, self.tested = [], []
        self.hook = lambda argv: None
        self.during_tests = lambda candidate: None

    def write_official(self, files):
        self.official.unlink(missing_ok=True)
        with tarfile.open(self.official, "w:gz") as stream:
            for name, data in files.items():
                info = tarfile.TarInfo(name)
                info.size, info.mode, info.mtime, info.uid = len(data), 0o755, 5, 7
                info.uname = "someone"
                stream.addfile(info, io.BytesIO(data))

    def run_tool(self, argv, cwd=None, env=None):
        self.calls.append(argv)
        self.hook(argv)
        if argv[:3] == ["/go", "env", "GOVERSION"]:
            self.assertEqual(argv[3:], ["GOHOSTOS", "GOHOSTARCH"])
            return self.go_env
        if argv[:2] == ["git", "rev-parse"]:
            return self.head if cwd == self.source else "r" * 40
        if argv[:2] == ["git", "status"]:
            self.assertEqual(argv[2:], ["--porcelain", "--untracked-files=all"])
            return self.status
        if argv[-1] == "--ergopti-native-http-capability":
            return self.capability
        if argv[0] == "lipo":
            return self.architectures
        if argv[0] == "otool":
            return "deps"
        if argv[0] == "xcrun":
            return "15.5"
        if argv[-1] == "--version":
            return "clang version"
        return ""

    def archive_source(self, argv, cwd, stdout, check):
        self.assertEqual((argv, cwd, check), (["git", "archive", "c" * 40], self.source, True))
        with tarfile.open(fileobj=stdout, mode="w") as stream:
            info = tarfile.TarInfo("LICENSE")
            info.size = 3
            stream.addfile(info, io.BytesIO(b"MIT"))

    def hooks(self, candidate, repository):
        (candidate / "hooked.go").write_text("h")
        (candidate / "ergopti_native_http_capability.go").write_text("cap")
        package = candidate / "internal/ergoptinativehttp"
        package.mkdir(parents=True)
        (package / "bridge.go").write_text("b/bridge.go")
        (package / "policy.json").write_text("b/policy.json")
        return {"hooked.go": "stale"}

    def build(self):
        self.put("repo/" + CONTRACT_PATH, json.dumps(self.contract))
        identity = {
            "sha256": sha(self.official.read_bytes()),
            "bytes": self.official.stat().st_size,
        }
        self.release["assets"].setdefault("mac", identity)
        self.put("repo/" + RELEASE_PATH, json.dumps(self.release))
        options = SimpleNamespace(
            source=self.source,
            repository=self.repo,
            official_archive=self.official,
            output=self.output,
            go="/go",
            signing_identity=self.signing,
        )

        def tests(options, candidate, env, contract, fingerprint, architecture):
            self.temporary_made = Path(env["GOTMPDIR"]).is_dir()
            self.tested.append((dict(env), dict(fingerprint), architecture))
            self.during_tests(candidate)

        def compile_cli(options, candidate, work, cli, env, contract, architecture):
            self.assertEqual(cli.read_bytes(), b"official")
            cli.write_bytes(b"compiled")

        def environment(contract, asset, architecture, work):
            return {
                "GOTMPDIR": str(work / "tmp"),
                "GOFLAGS": "-x",
                "GOEXPERIMENT": "x",
                "CGO_LDFLAGS": "-l",
                "CC": "clang -isysroot '/s d'",
            }

        with (
            mock.patch.object(PRODUCER.platform, "system", lambda: self.system),
            mock.patch.object(PRODUCER.platform, "machine", lambda: self.machine),
            mock.patch.object(PRODUCER, "run", self.run_tool),
            mock.patch.object(PRODUCER.subprocess, "run", self.archive_source),
            mock.patch.object(PRODUCER, "apply_hooks", self.hooks),
            mock.patch.object(PRODUCER, "run_native_go_tests", tests),
            mock.patch.object(PRODUCER, "compile_native_cli", compile_cli),
            mock.patch.object(PRODUCER, "native_build_env", environment),
        ):
            return PRODUCER.build(options)

    def test_deterministic_asset_and_provenance(self):
        asset = self.build()
        self.assertEqual(asset, self.output / "arm.tgz")
        self.assertEqual(
            sorted(p.name for p in self.output.iterdir()), ["arm.tgz", "arm.tgz.provenance.json"]
        )
        data = asset.read_bytes()
        # gzip header: no name, zero time.
        self.assertEqual((data[3], data[4:8]), (0, bytes(4)))
        with tarfile.open(asset) as stream:
            members = stream.getmembers()
            self.assertEqual(
                [m.name for m in members],
                ["LICENSE.ollama", "lib", "lib/a.dylib", "lib/m.metal", "ollama"],
            )
            for member in members:
                self.assertEqual(
                    (member.uid, member.gid, member.uname, member.gname, member.mtime),
                    (0, 0, "", "", 0),
                )
            self.assertEqual(stream.extractfile("ollama").read(), b"compiled")
            self.assertEqual(stream.extractfile("LICENSE.ollama").read(), b"MIT")
        contract_bytes = (self.repo / CONTRACT_PATH).read_bytes()
        text = (self.output / "arm.tgz.provenance.json").read_text()
        receipt = json.loads(text)
        self.assertEqual(text, json.dumps(receipt, indent=2, sort_keys=True) + "\n")
        fingerprint = {n: sha(n.encode()) for n in self.contract["source_fingerprint_paths"]}
        self.assertEqual(
            receipt,
            {
                "schema_version": 1,
                "capability": "CAP",
                "version": "1.2.3",
                "runtime_contract_sha256": sha(contract_bytes),
                "repository_source_sha256": fingerprint,
                "repository_commit": "r" * 40,
                "platform": "darwin",
                "capability_source_sha256": sha(b"cap"),
                "source_commit": "c" * 40,
                "upstream_preimages": {"x": "y"},
                "request_hook_sha256": {"hooked.go": sha(b"h")},
                "bridge_sha256": {"bridge.go": sha(b"b/bridge.go")},
                "go_version": "go1.2.3",
                "architecture": "arm64",
                "cgo_enabled": True,
                "deployment_target": "14.0",
                "cgo_ldflags": "-l",
                "sdk_version": "15.5",
                "clang_version": "clang version",
                "official_archive_sha256": sha(self.official.read_bytes()),
                "official_archive_bytes": self.official.stat().st_size,
                "runtime_libraries_sha256": {"lib/a.dylib": sha(b"A"), "lib/m.metal": sha(b"M")},
                "binary_sha256": sha(b"compiled"),
                "native_dependencies": "deps",
                "signing_mode": "ad-hoc",
                "filename": "arm.tgz",
                "sha256": sha(data),
                "bytes": len(data),
            },
        )
        env, sources, architecture = self.tested[0]
        self.assertTrue(self.temporary_made)
        self.assertNotIn("GOFLAGS", env)
        self.assertNotIn("GOEXPERIMENT", env)
        self.assertEqual((sources, architecture), (fingerprint, "arm64"))
        cli = next(c for c in self.calls if c[0] == "codesign")[-1]
        self.assertTrue(cli.endswith("/runtime/ollama"))
        self.assertIn(
            ["codesign", "--force", "--sign", "-", "--options", "runtime", "--timestamp=none", cli],
            self.calls,
        )
        self.assertIn(["codesign", "--verify", "--strict", cli], self.calls)
        self.assertIn(["otool", "-L", cli], self.calls)
        self.assertIn(["xcrun", "--sdk", "macosx", "--show-sdk-version"], self.calls)
        self.assertIn(["clang", "-isysroot", "/s d", "--version"], self.calls)
        gofmt = next(c for c in self.calls if c[0].endswith("gofmt"))
        self.assertEqual(gofmt[:2], [str(Path("/go").resolve().with_name("gofmt")), "-w"])
        self.assertEqual(
            [Path(p).name for p in gofmt[2:]], ["hooked.go", "ergopti_native_http_capability.go"]
        )

    def test_release_certificate_is_timestamped(self):
        self.signing = "Developer"
        self.build()
        sign = next(c for c in self.calls if c[0] == "codesign")
        self.assertEqual(sign[3:7], ["Developer", "--options", "runtime", "--timestamp"])
        receipt = json.loads((self.output / "arm.tgz.provenance.json").read_text())
        self.assertEqual(receipt["signing_mode"], "configured-certificate")

    def test_intel_host(self):
        self.machine, self.go_env, self.architectures = "x86_64", "go1.2.3\ndarwin\namd64", "x86_64"
        self.assertEqual(self.build().name, "amd.tgz")

    def refuses(self, reason, **changes):
        for name, value in changes.items():
            setattr(self, name, value)
        self.refused(reason, self.build)
        self.setUp()

    def test_host_and_source_admission(self):
        self.refuses("A genuine macOS SDK and CGO compiler are required", system="Linux")
        self.refuses("Unsupported native macOS architecture", machine="ppc")
        self.refuses("The pinned native Go toolchain is required", go_env="go1\ndarwin\narm64")
        self.refuses("The source checkout is not the reviewed upstream commit", head="d" * 40)
        self.refuses("The source checkout has unreviewed modifications", status="?? x")

    def test_release_identity(self):
        reason = "The canonical release no longer matches the reviewed source"
        self.release["schema_version"] = 2
        self.refused(reason, self.build)
        self.release.update(schema_version=1, version="9")
        self.refused(reason, self.build)
        identity = {"sha256": sha(self.official.read_bytes()), "bytes": 1}
        self.release.update(version="1.2.3", assets={"mac": identity})
        changed = "The official runtime archive identity changed"
        self.refused(changed, self.build)
        identity.update(bytes=self.official.stat().st_size, sha256="0")
        self.refused(changed, self.build)

    def test_owned_outputs_are_kept(self):
        for name in ("arm.tgz", "arm.tgz.provenance.json"):
            path = self.put(self.output / name, "x")
            self.refused("The output asset or provenance is already owned", self.build)
            path.unlink()

    def test_official_layout(self):
        for files, reason in (
            ({"ollama": b"official"}, "The official runtime library closure is missing"),
            (
                {"ollama": b"official", "a.so": b"s"},
                "The official runtime library closure is missing",
            ),
            (
                {"ollama": b"official", "a.dylib": b"A", "LICENSE.ollama": b"L"},
                "The native asset license path is already owned",
            ),
            ({"a.dylib": b"A"}, "The official CLI layout changed"),
        ):
            self.write_official(files)
            self.release["assets"].clear()
            self.refused(reason, self.build)

    def test_changes_during_the_build(self):
        def tamper(candidate):
            (candidate / "internal/ergoptinativehttp/policy.json").write_text("other")

        self.during_tests = tamper
        self.refused("The received native Go source changed before compilation", self.build)
        self.during_tests = lambda candidate: None
        self.capability = "other"
        self.refused("The source-built native transport probe failed", self.build)
        self.capability = "CAP"
        self.architectures = "x86_64"
        self.refused("The actual native binary architecture changed", self.build)
        self.architectures = "arm64"

        def library(argv):
            if argv[0] == "otool":
                (Path(argv[-1]).parent / "lib/a.dylib").write_bytes(b"changed")

        self.hook = library
        self.refused("The verified upstream native library changed", self.build)

        def repository(argv):
            if argv[0] == "otool":
                (self.repo / "b/tool.py").write_text("changed")

        self.hook = repository
        reason = "The admitted repository source changed during the native build"
        self.refused(reason, self.build)
        self.put("repo/b/tool.py", "b/tool.py")
        for path in self.output.iterdir():
            path.unlink()

        def contract(argv):
            if argv[0] == "otool":
                (self.repo / CONTRACT_PATH).write_text("{}")

        self.hook = contract
        self.refused(reason, self.build)


if __name__ == "__main__":
    unittest.main()
