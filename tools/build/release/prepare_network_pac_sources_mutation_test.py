"""PAC source preparation on a literal repository and archive."""

import contextlib
import hashlib
import importlib.util
import io
import json
import runpy
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import BUILD, HERE, SHARED, rel

TOOL = HERE / "release/prepare_network_pac_sources.py"
SPEC = importlib.util.spec_from_file_location("pac_sources", TOOL)
PAC = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PAC)

DATA = f"{SHARED}/core/network/data/"
NATIVE = f"{SHARED}/core/network/native/"
WINDOWS = f"{rel('ergoptia.windows')}/platform/script_native/"
CATALOG = DATA + "linux_native_runtime.json"
POLICY = DATA + "proxy_policy.json"
HELPERS = DATA + "pac_helpers.js"
DEFAULTS = rel("updater", "data/defaults.json")
INPUTS = [
    CATALOG,
    POLICY,
    DEFAULTS,
    HELPERS,
    NATIVE + "pac_runtime.c",
    NATIVE + "pac_runtime.h",
    WINDOWS + "ergopti_network_pac_platform.c",
    WINDOWS + "ergopti_network_pac_platform.h",
    WINDOWS + "ergopti_network_pac.c",
    f"{BUILD}/windows/build_windows_nav_owner.ps1",
    f"{BUILD}/windows/build_windows_network_pac.ps1",
    f"{BUILD}/release/prepare_network_pac_sources.py",
]
MEMBERS = {
    "duktape-2.7.0/src/duktape.c": b"int duk;\n",
    "duktape-2.7.0/src/duktape.h": b"#define DUK 1\n",
    "duktape-2.7.0/src/duk_config.h": (
        b"/* a */\n#undef DUK_USE_EXEC_TIMEOUT_CHECK\n#undef DUK_USE_INTERRUPT_COUNTER\n"
    ),
    "duktape-2.7.0/LICENSE.txt": b"MIT\n",
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Preparation(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve()
        self.repo = self.root / "repo"
        self.archive = self.root / "duktape.tar.xz"
        self.output = self.root / "deep/output"
        self.msvc = self.root / "msvc.ps1"
        self.msvc.write_bytes(b"function\n")
        for name in INPUTS:
            self.write(name, f"// {name}\n".encode())
        self.helpers = bytes(range(32, 72))
        self.write(HELPERS, self.helpers)
        self.policy = {
            "max_proxy_bytes": 300,
            "native_pac": {
                "max_heap_bytes": 100,
                "max_script_bytes": 40,
                "max_native_queries": 4,
            },
        }
        self.write(POLICY, json.dumps(self.policy).encode())
        self.write(
            DEFAULTS, json.dumps({"release_sources": {"proxy_resolve_timeout_sec": 5}}).encode()
        )
        self.pack(MEMBERS)

    def write(self, name, data):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def pack(self, members, extra=(), links=()):
        with tarfile.open(self.archive, "w:xz") as stream:
            for name, data in [*members.items(), *extra]:
                info = tarfile.TarInfo(name)
                info.size = len(data)
                stream.addfile(info, io.BytesIO(data))
            for name in links:
                info = tarfile.TarInfo(name)
                info.type = tarfile.SYMTYPE
                info.linkname = "x"
                stream.addfile(info)
        self.pin = sha(self.archive.read_bytes())
        self.write(
            CATALOG,
            json.dumps(
                {
                    "network_runtime": {
                        "portable": {"flatpak_sources": {"duktape": {"sha256": self.pin}}}
                    }
                }
            ).encode(),
        )

    def generate(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            PAC.generate(self.repo, self.archive, self.output, self.msvc)
        return out.getvalue()

    def refused(self, reason):
        with self.assertRaises(ValueError) as caught:
            self.generate()
        self.assertEqual(str(caught.exception), reason)

    def test_complete_outputs(self):
        printed = self.generate()
        self.assertEqual(
            printed,
            "Prepared verified pinned PAC sources and generated absolute-clock configuration.\n",
        )
        config = (
            b'/* a */\n#include "pac_runtime.h"\n'
            b"#define DUK_USE_EXEC_TIMEOUT_CHECK(udata) "
            b"ergopti_pac_should_interrupt((void *)(udata))\n"
            b"#define DUK_USE_INTERRUPT_COUNTER\n"
        )
        files = {
            "duktape.c": b"int duk;\n",
            "duktape.h": b"#define DUK 1\n",
            "duk_config.h": config,
            "LICENSE.txt": b"MIT\n",
        }
        for name, data in files.items():
            self.assertEqual((self.output / name).read_bytes(), data, name)
        identity = "ergopti-network-pac-source-recipe-v1\n"
        for index, name in enumerate(sorted(INPUTS)):
            identity += f"input[{index}].path={name}\n"
            identity += f"input[{index}].sha256={sha((self.repo / name).read_bytes())}\n"
        identity += f"duktape.archive.sha256={self.pin}\n"
        identity += f"msvc.function.sha256={sha(b'function' + bytes([10]))}\n"
        fingerprint = sha(identity.encode())
        limits = {
            "HEAP_BYTES": 100,
            "SCRIPT_BYTES": 40,
            "INPUT_BYTES": 300,
            "OUTPUT_BYTES": 300,
            "NATIVE_QUERIES": 4,
            "LOOKUP_MS": 5000,
        }
        header = (
            "/* Generated by prepare_network_pac_sources.py; never edit. */\n"
            "#ifndef ERGOPTI_PAC_GENERATED_H\n#define ERGOPTI_PAC_GENERATED_H\n"
            + "".join(f"#define ERGOPTI_PAC_{k} {v}u\n" for k, v in limits.items())
            + f'#define ERGOPTI_PAC_SOURCE_FINGERPRINT "{fingerprint}"\n'
            + "static const unsigned char ergopti_pac_helpers[] = {\n"
            + "\t"
            + ",".join(map(str, range(32, 64)))
            + ",\n"
            + "\t"
            + ",".join(map(str, range(64, 72)))
            + ",\n"
            + "};\n#endif\n"
        )
        self.assertEqual((self.output / "pac_generated.h").read_bytes(), header.encode())
        receipt = {
            "schema_version": 1,
            "source_fingerprint": fingerprint,
            "duktape_archive_sha256": self.pin,
            "inputs": INPUTS,
            "generated_files": {name: sha(data) for name, data in files.items()},
            "helper_bytes": 40,
            "limits": limits,
        }
        self.assertEqual(
            (self.output / "source_receipt.json").read_bytes(),
            (json.dumps(receipt, indent=2) + "\n").encode(),
        )
        # A second run over the same folder is allowed.
        self.generate()

    def test_positive_integer_bounds(self):
        self.assertEqual(PAC.integer(1, "n"), 1)
        self.assertEqual(PAC.integer(2147483647, "n"), 2147483647)
        for value in (0, -1, 2147483648, True, 1.0, "1", None):
            with self.assertRaisesRegex(ValueError, "^Invalid canonical positive integer: n$"):
                PAC.integer(value, "n")

    def test_each_limit_is_checked_under_its_name(self):
        for owner, key in (
            ("native_pac", "max_heap_bytes"),
            ("native_pac", "max_script_bytes"),
            (None, "max_proxy_bytes"),
            ("native_pac", "max_native_queries"),
        ):
            policy = json.loads(json.dumps(self.policy))
            (policy[owner] if owner else policy)[key] = 0
            self.write(POLICY, json.dumps(policy).encode())
            self.refused(f"Invalid canonical positive integer: {key}")
        self.write(POLICY, json.dumps(self.policy).encode())
        self.write(
            DEFAULTS, json.dumps({"release_sources": {"proxy_resolve_timeout_sec": 0}}).encode()
        )
        self.refused("Invalid canonical positive integer: proxy_resolve_timeout_ms")

    def test_archive_identity(self):
        self.archive.write_bytes(self.archive.read_bytes() + b"x")
        self.refused("Duktape archive identity refused")
        self.assertFalse(self.output.exists())

    def test_helper_source_refusals(self):
        for data in (b"", b"a" * 41, b"a\r", b"a\0"):
            self.write(HELPERS, data)
            self.refused("Canonical helper source refused")
        self.write(HELPERS, b"a" * 40)
        self.generate()
        self.write(HELPERS, b"\xff")
        with self.assertRaises(UnicodeDecodeError):
            self.generate()

    def test_member_inventory(self):
        name = "duktape-2.7.0/src/duktape.h"
        missing = {k: v for k, v in MEMBERS.items() if k != name}
        for arguments in (
            {"members": missing},
            {"members": MEMBERS, "extra": [(name, b"again")]},
            {"members": missing, "links": [name]},
        ):
            self.pack(**arguments)
            self.refused("Pinned Duktape member inventory refused")
        self.pack({**MEMBERS, name: b""})
        self.refused("Pinned Duktape member receipt refused")

    def test_a_truncated_member_is_refused(self):
        with mock.patch.object(tarfile.TarFile, "extractfile", lambda *a: io.BytesIO(b"x")):
            self.refused("Pinned Duktape member receipt refused")

    def test_configuration_preimage(self):
        name = "duktape-2.7.0/src/duk_config.h"
        for config in (b"nothing\n", MEMBERS[name] + b"#undef DUK_USE_INTERRUPT_COUNTER\n"):
            self.pack({**MEMBERS, name: config})
            self.refused("Pinned Duktape configuration preimage refused")

    def test_source_line_endings(self):
        self.write(INPUTS[-1], b"a\r\n")
        self.refused("Canonical source line endings refused")
        self.write(INPUTS[-1], b"\xff")
        with self.assertRaises(UnicodeDecodeError):
            self.generate()

    def test_command_arguments(self):
        arguments = {
            "--repo": self.repo,
            "--archive": self.archive,
            "--output": self.output,
            "--msvc-function": self.msvc,
        }
        flat = [str(value) for pair in arguments.items() for value in pair]
        with mock.patch.object(sys, "argv", [str(TOOL), *flat]):
            with contextlib.redirect_stdout(io.StringIO()):
                runpy.run_path(str(TOOL), run_name="__main__")
        self.assertTrue((self.output / "source_receipt.json").is_file())
        for index in range(0, 8, 2):
            short = flat[:index] + flat[index + 2 :]
            with mock.patch.object(sys, "argv", [str(TOOL), *short]):
                with (
                    contextlib.redirect_stderr(io.StringIO()),
                    self.assertRaises(SystemExit) as stop,
                ):
                    runpy.run_path(str(TOOL), run_name="__main__")
            self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
