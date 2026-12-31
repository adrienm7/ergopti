#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_metrics_apps_page_supervision_mutation_test.py
"""Hold the metrics page receiver to the rules of the private-observer receivers.

The receipt is the modeled packet of the metrics page parser test; Hammerspoon is
never run and only the generated startup script runs, in a plain Lua interpreter.
"""

import sys
from pathlib import Path
import hashlib
import json
import unittest

import macos_action_picker_pool_mutation_test as pool
import macos_action_picker_pool_supervision_mutation_test as first
import macos_metrics_apps_page_test as model

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (generated projection)

PAGE_ASSETS = ("state.js", "style.css")


class MetricsPage(pool.PoolContract, unittest.TestCase):
    probe = pool.load("macos_metrics_apps_page")
    folder = "metrics-apps-page"
    config_name = "metrics-page-config.json"
    startup_name = "metrics-page-start.lua"
    module_name = "macos_metrics_apps_page.lua"
    payload_copies = ("macos_metrics_apps_page.lua",)
    deadline = 50
    result_bound = 65536
    dependencies = probe.DEPENDENCIES

    def receipt(self, nonce="n" * 32, source_digest="b" * 64):
        value = model.wire_example(model.schema_example())
        value.update(nonce=nonce, source_revision="a" * 40, source_manifest_digest=source_digest)
        return value

    def message(self, kind):
        return {
            "missing": "native page log unavailable or oversized: ",
            "oversized": "native page log unavailable or oversized: ",
            "failure": "native page runtime failure in ",
            "exited": "native page owner exited before receipt",
            "exited_after": "native page owner exited during final observation",
            "redirected": "native page result redirected or oversized",
            "changed": "native page receipt changed",
            "deadline": "native page receipt deadline exceeded",
            "owner": "native page process retirement incomplete",
            "incomplete": "native page observation or cleanup failed",
            "architecture": "native page architecture unavailable",
            "source_changed": "native page production source changed",
            "payload_changed": "native page diagnostic payload changed",
            "final": "native page final logs refused",
        }[kind]

    def oversized_suffix(self, name):
        return name

    def page_files(self):
        """The page, its declared assets and the caller, beside the fixed owners."""
        files = {name: "source of " + name for name in self.dependencies}
        files[self.probe.PAGE] = (
            '<script src="state.js"></script><script>inline()</script>'
            '<link rel="icon" href="absent.png"><a rel="stylesheet" href="absent.css"></a>'
            '<link rel="stylesheet" href="style.css">'
        )
        folder = self.probe.PAGE.rsplit("/", 1)[0]
        for name in PAGE_ASSETS:
            files[f"{folder}/{name}"] = "source of " + name
        files[self.probe.CALLER] += (
            "\nreturn submit_javascript(generation, webview, "
            '"typeof window.publishMetricsAppsData", callback)'
        )
        return files

    def repository(self):
        repo = self.root / "repo"
        for relative, text in self.page_files().items():
            path = repo / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        return repo

    def test_source_identity_hashes_the_declared_owners(self):
        repo = self.repository()
        sources, digest = self.probe.source_identity(repo)
        expected = {
            name: hashlib.sha256(text.encode()).hexdigest()
            for name, text in self.page_files().items()
        }
        self.assertEqual(sources, expected)
        canonical = json.dumps(
            {"scripts": ["state.js"], "sources": expected}, sort_keys=True, separators=(",", ":")
        )
        self.assertEqual(digest, hashlib.sha256(canonical.encode()).hexdigest())

    def test_the_digest_does_not_depend_on_how_asset_paths_nest(self):
        repo = self.repository()
        folder = (repo / self.probe.PAGE).parent
        (folder / "a").mkdir()
        for name in ("a/x.js", "a-b.js"):
            (folder / name).write_text("x", encoding="utf-8")
        (repo / self.probe.PAGE).write_text(
            '<script src="a/x.js"></script><script src="a-b.js"></script>', encoding="utf-8"
        )
        sources, digest = self.probe.source_identity(repo)
        canonical = json.dumps(
            {"scripts": ["a/x.js", "a-b.js"], "sources": sources},
            sort_keys=True,
            separators=(",", ":"),
        )
        self.assertEqual(digest, hashlib.sha256(canonical.encode()).hexdigest())

    def test_a_bad_first_observation_is_refused_before_the_live_interval(self):
        wrong = self.receipt()
        wrong["phase"] = "partial"
        for value, dirty, message in (
            (wrong, False, "native page identity or observation differs: phase"),
            (self.receipt(), True, "native page runtime failure in console.txt"),
        ):
            with self.subTest(message=message):
                self.assertEqual(first.FirstObservation.observe(self, self, value, dirty), message)

    def test_the_stylesheet_and_script_declarations_are_read(self):
        parser = self.probe.PageAssets()
        parser.feed(self.page_files()[self.probe.PAGE])
        self.assertEqual((parser.scripts, parser.paths), (["state.js"], ["state.js", "style.css"]))

    def source_refused(self, message, change):
        repo = self.repository()
        page = repo / self.probe.PAGE
        change(repo, page)
        with self.assertRaises(ValueError) as caught:
            self.probe.source_identity(repo)
        self.assertEqual(str(caught.exception), message)

    def declare(self, name):
        def change(repo, page):
            page.write_text(f'<script src="{name}"></script>', encoding="utf-8")

        return change

    def test_each_refused_declaration_is_named(self):
        def twice(repo, page):
            page.write_text('<script src="state.js"></script>' * 2, encoding="utf-8")

        self.source_refused("page declares a script twice", twice)
        self.source_refused(
            "legacy dashboard cannot qualify the loaded page", self.declare("script.js")
        )
        for name in ("https://host/a.js", "/abs/a.js"):
            self.source_refused("page asset is not a local declaration", self.declare(name))
        self.source_refused("declared page asset redirected", self.declare("absent.js"))

    def test_an_asset_outside_the_repository_is_refused(self):
        (self.root / "outside.js").write_text("x", encoding="utf-8")
        depth = self.probe.PAGE.count("/")
        self.source_refused(
            "page asset escaped source root", self.declare("../" * (depth + 1) + "outside.js")
        )

    def test_a_missing_or_linked_owner_is_named(self):
        relative = self.dependencies[0]

        def missing(repo, page):
            (repo / relative).unlink()

        def linked(repo, page):
            missing(repo, page)
            (repo / relative).symlink_to(repo / self.dependencies[1])

        for change in (missing, linked):
            repo = self.root / "repo"
            self.source_refused("source missing or redirected: " + str(repo / relative), change)
            (repo / relative).unlink(missing_ok=True)

    def test_the_caller_query_is_refused_under_its_name(self):
        repo = self.repository()
        (repo / self.probe.CALLER).write_text("", encoding="utf-8")
        self.refused("native readiness query differs", lambda: self.probe.page_contract(repo))

    def expected_configuration(self, repo, digest):
        return {
            "production_root": str(repo / rel("ergoptia.macos").removesuffix("/macos")),
            "expected_version": "1.1.1",
            "source_revision": "a" * 40,
            "source_manifest_digest": digest,
            "readiness_query": "typeof window.publishMetricsAppsData",
            "output_dir": str(self.destination),
        }

    def expected_annotations(self, sources, digest):
        names = (self.module_name, self.config_name, self.startup_name)
        return {
            "source_revision": "a" * 40,
            "architecture": "arm64",
            "source_manifest": sources,
            "source_manifest_digest": digest,
            "diagnostic_payload": {
                name: hashlib.sha256((self.work / name).read_bytes()).hexdigest() for name in names
            },
        }

    FAKE_MODULE = (
        "return {run=function(config,done)\n"
        ' done("RESULT:"..config.output_dir,"EVALUATIONS","MESSAGE")\n'
        "end}\n"
    )

    def startup_outputs(self, produced):
        return {
            "console.txt": "CONSOLE",
            "evaluations.json": "EVALUATIONS|true|true",
            "native-message.txt": "MESSAGE",
            "result.json": "RESULT:" + produced + "|true|true",
        }


if __name__ == "__main__":
    unittest.main()
