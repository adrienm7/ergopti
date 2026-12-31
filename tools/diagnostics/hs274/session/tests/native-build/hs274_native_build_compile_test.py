# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_compile_test.py
"""The whole unsigned compilation, with every native command answered by a fake runner."""

import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "native"))
if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

REQUIRED = ("hs274_raw_patch.py", "hs274_stream_patch.py", "hs274-stream-source.hpp")
TOOLS = {name: "/tools/" + name for name in ("git", "xcodebuild", "xcrun")}
# Karabiner's own source tree, spelled apart from this repository's former folders.
SRC = "src"
PRODUCTS = {
    "duktape": ("vendor/duktape-src", "build/Release/libduktape.a"),
    "core": (
        f"{SRC}/apps/CoreService",
        "build/Release/Karabiner-Core-Service.app/Contents/MacOS/Karabiner-Core-Service",
    ),
    "cli": (f"{SRC}/bin/cli", "build/Release/karabiner_cli"),
}


class Compilation(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        self.source = root / "source"
        self.source.mkdir()
        for name in REQUIRED:
            (self.source / name).write_bytes(b"x\n")
        self.owner = root / "owner"
        self.owner.mkdir(mode=0o700)
        self.commands, self.deadlines, self.acquired = [], set(), []
        self.pins = {"upstream": build.UPSTREAM, "cpm": build.CPM, "vhd": build.VIRTUAL_HID}
        self.headers = 46
        self.product = b"binary"

    def run_phase(self, name, args, cwd, owner, deadline):
        self.commands.append((name, args, cwd))
        self.deadlines.add(deadline)
        if name.startswith("identity_"):
            pin = self.pins[name.removeprefix("identity_")]
            (owner / (name + ".stdout")).write_text(pin + "\n")
        if name == "source_clean":
            include = owner / "upstream/vendor/vendor/include/nlohmann/detail"
            include.mkdir(parents=True)
            for index in range(self.headers):
                (include / f"h{index:02d}.hpp").write_bytes(b"%d" % index)
        for label, (relative, product) in PRODUCTS.items():
            if name == label + "_build":
                path = cwd / product
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(self.product)
        return {"phase": name, "status": "passed", "elapsed_seconds": 1.25}

    def acquire(self, owner, deadline, **options):
        self.acquired.append((owner, deadline, options))
        return owner / "xcodegen", {"phase": "xcodegen_acquisition", "elapsed_seconds": 2.0}

    def compile(self, platform="darwin", tools=TOOLS, seconds=200, **options):
        output = io.StringIO()
        with (
            patch.object(build.sys, "platform", platform),
            patch.object(build.shutil, "which", tools.get),
            patch.object(build, "run_phase", self.run_phase),
            patch.object(build, "acquire_xcodegen", self.acquire),
            patch.object(build.time, "monotonic", return_value=1000.0),
            redirect_stdout(output),
        ):
            record = build.compile_native(self.source, self.owner, seconds, **options)
        return record, output.getvalue().splitlines()

    def refused(self, code, message, **options):
        with self.assertRaises(build.NativeBuildError) as caught:
            self.compile(**options)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        self.assertFalse((self.owner / "native-build-result.json").exists())

    def stored(self, name):
        return json.loads((self.owner / name).read_text(encoding="utf-8"))

    def expected_builds(self, checkout, xcodegen):
        """Each product is generated then compiled unsigned in its own project."""
        tools = TOOLS
        builds = []
        for label, (relative, _) in PRODUCTS.items():
            project = checkout / relative
            builds.append((label + "_generate", [xcodegen, "generate"], project))
            builds.append(
                (
                    label + "_build",
                    [
                        tools["xcodebuild"],
                        "-configuration",
                        "Release",
                        "-alltargets",
                        "SYMROOT=" + str(project / "build"),
                        "CODE_SIGNING_ALLOWED=NO",
                        "CODE_SIGNING_REQUIRED=NO",
                        "GCC_GENERATE_DEBUGGING_SYMBOLS=NO",
                        "SWIFT_ENABLE_EXPLICIT_MODULES=NO",
                    ],
                    project,
                )
            )
        return builds

    def test_phases_acquire_pin_instrument_and_build_without_signing(self):
        record, _ = self.compile()
        owner, checkout, tools = self.owner, self.owner / "upstream", TOOLS
        git, xcodegen = tools["git"], str(owner / "xcodegen")
        identity = [
            ("identity_" + key, [git, "-C", str(checkout / path), "rev-parse", "HEAD"], owner)
            for key, path in (
                ("upstream", ""),
                ("cpm", "vendor/cpm-cmake-package-lock"),
                ("vhd", "vendor/Karabiner-DriverKit-VirtualHIDDevice"),
            )
        ]
        builds = self.expected_builds(checkout, xcodegen)
        clone = [
            git,
            "-c",
            "http.sslVerify=true",
            "-c",
            "transfer.fsckObjects=true",
            "clone",
            "--no-checkout",
            "https://github.com/pqrs-org/Karabiner-Elements.git",
            str(checkout),
        ]
        self.assertEqual(
            self.commands,
            [
                ("xcode_version", [tools["xcodebuild"], "-version"], owner),
                ("xcodegen_version", [xcodegen, "--version"], owner),
                ("sdk_path", [tools["xcrun"], "--show-sdk-path"], owner),
                ("acquisition", clone, owner),
                (
                    "checkout",
                    [git, "-C", str(checkout), "checkout", "--detach", build.UPSTREAM],
                    owner,
                ),
                (
                    "submodules",
                    [git, "-C", str(checkout), "submodule", "update", "--init", "--recursive"],
                    owner,
                ),
                *identity,
                ("source_clean", [git, "-C", str(checkout), "diff", "--exit-code"], owner),
                (
                    "version",
                    [sys.executable, str(checkout / "scripts/update_version.py")],
                    checkout,
                ),
                (
                    "instrumentation",
                    [
                        sys.executable,
                        str(owner / "diagnostics/hs274_raw_patch.py"),
                        str(checkout),
                        "--stream",
                    ],
                    checkout,
                ),
                *builds,
            ],
        )
        self.assertEqual(self.deadlines, {1200.0})
        self.assertEqual(self.acquired, [(owner, 1200.0, {})])
        self.assertEqual(
            [row["phase"] for row in record["phases"]][:3],
            ["xcode_version", "xcodegen_acquisition", "xcodegen_version"],
        )

    def test_result_records_products_pins_and_inputs(self):
        record, lines = self.compile()
        self.assertEqual(self.stored("native-build-result.json"), record)
        self.assertEqual(
            {key: value for key, value in record.items() if key not in ("phases", "products")},
            {
                "schema": 1,
                "qualification": "unsigned-pinned-source-compilation-only",
                "status": "passed",
                "budget_seconds": 200,
                "candidate": None,
                "pins": self.pins,
                "native_capture_executed": False,
                "installation_executed": False,
            },
        )
        self.assertEqual(
            record["products"],
            [
                {
                    "target": label,
                    "path": "upstream/" + "/".join(parts),
                    "sha256": build.digest(b"binary"),
                    "bytes": 6,
                }
                for label, parts in PRODUCTS.items()
            ],
        )
        self.assertEqual(
            self.stored("inputs.json"),
            {
                "schema": 1,
                "inputs": {
                    "files": [
                        {"path": name, "sha256": build.digest(b"x\n")} for name in sorted(REQUIRED)
                    ]
                },
                "candidate": None,
                "architecture": os.uname().machine,
                "tools": TOOLS,
            },
        )
        identity = self.stored("source-identity.json")
        self.assertEqual((identity["schema"], identity["pins"]), (1, self.pins))
        self.assertEqual(len(identity["json_headers"]), 46)
        self.assertEqual(
            identity["json_headers"][0],
            {
                "path": "vendor/vendor/include/nlohmann/detail/h00.hpp",
                "sha256": build.digest(b"0"),
            },
        )
        self.assertEqual(
            lines[0],
            "PASS unsigned pinned Core-Service and CLI compilation; native capture and "
            "installation unexecuted",
        )
        self.assertEqual(lines[1], "PHASE xcode_version seconds=1.250")
        self.assertEqual(lines[2], "PHASE xcodegen_acquisition seconds=2.000")
        self.assertEqual(lines[-1], "CANDIDATE none; actual diagnostic inputs compiled")

    def test_sealed_candidate_is_applied_and_named(self):
        candidate = {"patch_sha256": "f" * 64}
        with patch.object(build, "apply_candidate_patch", return_value=candidate) as apply:
            record, lines = self.compile(seal_path="/seal.json")
        apply.assert_called_once_with(self.owner / "diagnostics", Path("/seal.json"))
        self.assertEqual(record["candidate"], candidate)
        self.assertEqual(lines[-1], "CANDIDATE " + "f" * 64)

    def test_token_reaches_the_tool_acquisition_only(self):
        self.compile(metadata_token="token")
        self.assertEqual(self.acquired[0][2], {"metadata_token": "token"})

    def test_other_platforms_and_missing_tools_are_refused_before_staging(self):
        self.refused(
            "tool_unavailable",
            "Actual Darwin SDK qualification requires macOS",
            platform="linux",
        )
        for name in TOOLS:
            tools = {key: value for key, value in TOOLS.items() if key != name}
            self.refused(
                "tool_unavailable",
                "Native build tools are unavailable; qualification cannot skip",
                tools=tools,
            )
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_foreign_submodule_identity_stops_before_instrumentation(self):
        self.pins["vhd"] = "0" * 40
        self.refused("invalid_seal", "Acquired source/submodule tuple differs from exact pins")
        self.assertNotIn("instrumentation", [name for name, _, _ in self.commands])

    def test_incomplete_header_inventory_stops_the_build(self):
        self.headers = 45
        self.refused("source_identity", "Pinned actual JSON header inventory is incomplete")
        self.assertNotIn("version", [name for name, _, _ in self.commands])

    def test_empty_product_is_not_a_compilation(self):
        self.product = b""
        self.refused("phase_failed", "Native compiler product is empty: duktape")


class Main(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.owner = Path(directory.name).resolve()
        self.owner.chmod(0o700)

    def main(self, *arguments, outcome=None, token=None):
        errors = io.StringIO()
        environment = {} if token is None else {build.XCODEGEN_METADATA_TOKEN_ENV: token}
        with (
            patch.object(sys, "argv", ["build", "/src", str(self.owner), *arguments]),
            patch.dict(os.environ, environment),
            patch.object(build, "compile_native", side_effect=outcome) as compile_native,
            redirect_stderr(errors),
        ):
            status = build.main()
        return status, compile_native.call_args, errors.getvalue()

    def test_arguments_reach_the_compilation(self):
        status, call, errors = self.main()
        self.assertEqual((status, errors), (0, ""))
        self.assertEqual(call.args, (Path("/src"), self.owner, 300, None))
        self.assertEqual(call.kwargs, {})
        status, call, _ = self.main("--budget", "7", "--candidate-seal", "/s", token="tok")
        self.assertEqual(call.args, (Path("/src"), self.owner, 7, Path("/s")))
        self.assertEqual(call.kwargs, {"metadata_token": "tok"})

    def test_refusal_is_recorded_and_reported(self):
        status, _, errors = self.main(outcome=build.NativeBuildError("code_x", "why"))
        self.assertEqual(status, 1)
        self.assertEqual(errors, "Native compilation qualification refused: code_x; why\n")
        self.assertEqual(
            json.loads((self.owner / "native-build-refusal.json").read_text()),
            {"schema": 1, "status": "refused", "code": "code_x", "reason": "why"},
        )

    def test_an_existing_refusal_or_unowned_directory_is_never_replaced(self):
        record = self.owner / "native-build-refusal.json"
        record.write_text("old")
        failure = build.NativeBuildError("code_x", "why")
        self.assertEqual(self.main(outcome=failure)[0], 1)
        self.assertEqual(record.read_text(), "old")
        record.unlink()
        self.owner.chmod(0o755)
        status, _, errors = self.main(outcome=failure)
        self.assertEqual((status, record.exists()), (1, False))
        self.assertIn("code_x", errors)


if __name__ == "__main__":
    unittest.main()
