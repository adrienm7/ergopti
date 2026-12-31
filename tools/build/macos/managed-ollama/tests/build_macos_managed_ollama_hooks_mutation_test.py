# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_hooks_mutation_test.py
"""Source hooks of the managed Ollama producer on a synthetic upstream tree."""

import hashlib
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    BRIDGE,
    BUILDER,
    TOOL,
    ProducerCase,
    put,
    sha,
)
from build_macos_managed_ollama_seams_mutation_support import CAPABILITY_SOURCE, PATCHED, UPSTREAM

PACKAGE = "internal/ergoptinativehttp"
SEAM_CHANGED = "The reviewed upstream request seam changed"


class Digest(ProducerCase):
    def test_digest_covers_every_block_of_a_large_file(self):
        data = bytes(range(256)) * 9000  # more than two read blocks
        path = put(self.tmp, "large", data)
        self.assertEqual(BUILDER.sha256(path), hashlib.sha256(data).hexdigest())


class Seam(unittest.TestCase):
    def test_a_seam_is_replaced_once_or_refused(self):
        self.assertEqual(BUILDER.replace_once("a-b", "-", "+"), "a+b")
        for source in ("ab", "a--b"):
            with self.assertRaisesRegex(ValueError, "^" + SEAM_CHANGED + "$"):
                BUILDER.replace_once(source, "-", "+")


class Contract(ProducerCase):
    def test_only_the_first_schema_is_read(self):
        self.assertEqual(BUILDER.runtime_contract(self.repository), self.contract)
        for version in (2, "1", True, 1.0, None):
            self.contract["schema_version"] = version
            self.write_contract()
            with self.assertRaisesRegex(
                ValueError, "^The canonical native runtime contract is invalid$"
            ):
                BUILDER.runtime_contract(self.repository)


class Hooks(ProducerCase):
    def tree(self):
        return {
            path.relative_to(self.upstream).as_posix(): path.read_bytes()
            for path in self.upstream.rglob("*")
            if path.is_file()
        }

    def refused(self, reason, kind=ValueError):
        before = self.tree()
        with self.assertRaisesRegex(kind, reason):
            BUILDER.apply_hooks(self.upstream, self.repository)
        self.assertEqual(self.tree(), before)

    def change(self, name, old, new):
        text = UPSTREAM[name].replace(old, new)
        self.assertNotEqual(text, UPSTREAM[name])
        put(self.upstream, name, text)
        self.contract["upstream_preimages"][name] = sha(text.encode())
        self.write_contract()

    def test_every_seam_is_patched_and_reported(self):
        hashes = BUILDER.apply_hooks(self.upstream, self.repository)
        for name, expected in PATCHED.items():
            self.assertEqual((self.upstream / name).read_text(encoding="utf-8"), expected, name)
        self.assertEqual(
            hashes, {name: sha((self.upstream / name).read_bytes()) for name in PATCHED}
        )
        self.assertEqual(
            (self.upstream / "ergopti_native_http_capability.go").read_text(encoding="utf-8"),
            CAPABILITY_SOURCE,
        )
        package = self.upstream / PACKAGE
        self.assertEqual(
            {path.name for path in package.iterdir()},
            {"transport.go", "admission_test.go", "proxy_policy.json"},
        )
        self.assertEqual(
            (package / "transport.go").read_text(), f"content of {BRIDGE}/transport.go"
        )

    def test_a_changed_preimage_edits_nothing(self):
        put(self.upstream, "server/images.go", UPSTREAM["server/images.go"] + "\n")
        self.refused("^The reviewed upstream source preimage changed: server/images.go$")

    def test_a_changed_hook_inventory_edits_nothing(self):
        self.contract["request_hook_paths"].pop()
        self.write_contract()
        self.refused("^The canonical native request hook inventory changed$")

    def test_a_missing_seam_edits_nothing(self):
        for name, old in (
            ("cmd/cmd.go", "import (\n"),
            ("server/images.go", "c.Do(req)"),
            ("server/routes.go", "srvr.Serve(ln)"),
            ("server/download.go", "client.Do(req)"),
        ):
            with self.subTest(name=name):
                self.change(name, old, "changed")
                self.refused("^" + SEAM_CHANGED + "$")
                put(self.upstream, name, UPSTREAM[name])
                self.contract["upstream_preimages"][name] = sha(UPSTREAM[name].encode())

    def test_the_download_requests_are_exactly_two(self):
        line = "\tb, _ := d.client.Do(req)\n"
        for replacement in ("", line + line):
            self.change("transfer/download.go", line, replacement)
            self.refused("^The reviewed upstream download request seams changed$")

    def test_a_go_source_outside_the_bridge_is_refused(self):
        stray = put(self.repository, "elsewhere/stray.go", "package x")
        self.contract["source_fingerprint_paths"].append("elsewhere/" + stray.name)
        self.write_contract()
        with self.assertRaisesRegex(
            ValueError, "^The canonical native Go source inventory escaped its owner$"
        ):
            BUILDER.apply_hooks(self.upstream, self.repository)

    def test_an_existing_bridge_package_is_not_reused(self):
        (self.upstream / PACKAGE).mkdir(parents=True)
        self.refused("", FileExistsError)


class ImportPath(unittest.TestCase):
    def test_the_checkout_projection_wins_over_a_namesake(self):
        # A module of the same name earlier on the path must not supply the
        # contract location.
        with tempfile.TemporaryDirectory() as folder:
            put(Path(folder), "repo_paths.py", "def rel(*parts):\n    return 'shadowed'\n")
            modules = {name: value for name, value in sys.modules.items() if name != "repo_paths"}
            with (
                mock.patch.dict(sys.modules, modules, clear=True),
                mock.patch.object(sys, "path", [folder, *sys.path]),
            ):
                loaded = runpy.run_path(str(TOOL))
        self.assertEqual(loaded["RUNTIME_CONTRACT"], BUILDER.RUNTIME_CONTRACT)

    def test_its_own_checkout_comes_before_a_package_of_the_same_name(self):
        with tempfile.TemporaryDirectory() as folder:
            package = TOOL.parents[1].name
            put(Path(folder) / package, "__init__.py", "")
            kept = {
                name: module
                for name, module in sys.modules.items()
                if name.split(".")[0] != package
            }
            with (
                mock.patch.dict(sys.modules, kept, clear=True),
                mock.patch.object(sys, "path", [folder, *sys.path]),
            ):
                self.assertIn("RUNTIME_CONTRACT", runpy.run_path(str(TOOL)))


if __name__ == "__main__":
    unittest.main()
