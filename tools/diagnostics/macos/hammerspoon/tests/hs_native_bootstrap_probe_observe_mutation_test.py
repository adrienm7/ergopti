# tools/diagnostics/macos/hammerspoon/tests/hs_native_bootstrap_probe_observe_mutation_test.py
"""Publish one native feature under its own files and judge the owner to the end."""

import sys
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_native_bootstrap_probe as probe
import hs_native_bootstrap_probe_test as model

APP = PRODUCTS["app.file_stem"]
SCRIPT_ROOT = "native-startup-bootstrap-script_scope"


class Case(unittest.TestCase):
    def fixture(self, kind=model.NativeFixture):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        return kind(Path(temporary.name))

    def refused(self, fixture, message, feature="delayed_timer", kind=ValueError):
        with self.assertRaises(kind) as caught:
            fixture.observe(self, feature)
        self.assertEqual(str(caught.exception), message)

    def context(self, fixture, root="native-startup-bootstrap"):
        return probe.read_receipt(fixture.output / root / "context.json")


class Publication(Case):
    def test_the_owner_starts_unlaunched_on_the_packaged_launcher(self):
        fixture = self.fixture()
        self.assertEqual(fixture.owner.launcher, fixture.app / f"Contents/MacOS/{APP}")
        fixture.owners = [42]
        with self.assertRaisesRegex(RuntimeError, "^Foreign native process debt"):
            fixture.owner.retire()

    def test_an_unknown_feature_is_refused_before_any_command(self):
        fixture = self.fixture()
        self.refused(fixture, "Unknown native startup feature", "other")
        self.assertEqual(fixture.calls, [])

    def test_the_timer_feature_writes_only_its_own_private_files(self):
        fixture = self.fixture()
        summary = fixture.observe(self)
        self.assertEqual(
            summary["qualification"],
            "installed native feature through an owned startup file; no managed boot or AppleEvent",
        )
        root = fixture.output / "native-startup-bootstrap"
        self.assertEqual(root.stat().st_mode & 0o777, 0o700)
        self.assertFalse((root / "karabiner-private.json").exists())
        context = self.context(fixture)
        self.assertEqual(context["schema_version"], 1)
        self.assertEqual(context["destination"], str(root / "karabiner-private.json"))
        opened = [call for call in fixture.calls if call[0][0] == "/usr/bin/open"]
        self.assertEqual(opened[0][1], {"capture_output": True, "timeout": 10})

    def test_the_karabiner_source_is_an_indented_private_document(self):
        fixture = self.fixture()
        fixture.observe(self, "karabiner_config")
        text = (fixture.output / "native-startup-bootstrap/karabiner-private.json").read_text()
        self.assertEqual(json.loads(text), probe.INITIAL_CONFIG)
        self.assertTrue(text.startswith('{\n  "global"'), text[:20])
        self.assertTrue(text.endswith("}\n"), text[-5:])

    def test_the_script_feature_has_its_own_folder_and_probe(self):
        fixture = self.fixture(model.NativeScriptFixture)
        fixture.observe(self, "script_scope")
        root = fixture.output / SCRIPT_ROOT
        context = self.context(fixture, SCRIPT_ROOT)
        self.assertEqual(context["destination"], str(root / "script-private.toml"))
        self.assertEqual(Path(context["probe_source"]).name, "hs_script_scope_native.lua")

    def test_a_unicode_bootstrap_path_stays_readable_lua(self):
        fixture = self.fixture()
        folder = fixture.output.parent / "é"
        with mock.patch.object(probe, "__file__", str(folder / "probe.py")):
            fixture.observe(self)
        source = (fixture.output / "native-startup-bootstrap/init.lua").read_text()
        self.assertIn(str(folder / "hs_native_bootstrap.lua"), source)


class Admission(Case):
    def test_a_timer_timeout_is_reported_without_karabiner_progress(self):
        fixture = self.fixture()
        original = fixture.settle

        def stalled(path, timeout):
            if path.name == "ready.json":
                return original(path, timeout)
            raise RuntimeError("stalled")

        fixture.settle = stalled
        self.refused(fixture, "stalled", kind=RuntimeError)

    def test_an_unsettled_owner_is_judged_before_its_measurement(self):
        fixture = self.fixture()
        fixture.settled_mutation = lambda receipt: receipt.update(complete=False)
        fixture.feature_mutation = lambda receipt: receipt.update(complete=False)
        self.refused(fixture, "The native startup feature did not settle its exact owners")

    def test_a_launcher_appearing_during_the_judgement_is_refused(self):
        fixture = self.fixture()
        launched = []
        fixture.owner.processes = lambda executable: (
            list(fixture.owners) if executable == fixture.executable else list(launched)
        )
        real = probe.validate_timer

        def judge(*arguments):
            launched.append(9)
            return real(*arguments)

        with mock.patch.object(probe, "validate_timer", judge):
            self.refused(fixture, "A managed launcher appeared during standalone feature admission")


class PrivateSettings(Case):
    def test_a_script_run_that_claimed_nothing_needs_no_settings_cleanup(self):
        fixture = self.fixture(model.NativeScriptFixture)
        original = fixture.settle

        def unclaimed(path, timeout):
            result = original(path, timeout)
            if path.name == "settled.json":
                for claim in path.parent.glob("*.settings-claim.json"):
                    claim.unlink()
            return result

        fixture.settle = unclaimed
        self.assertTrue(fixture.observe(self, "script_scope")["process_retired"])

    def test_a_successor_process_refuses_the_settings_cleanup(self):
        for successor in ("runtime", "launcher"):
            fixture = self.fixture(model.NativeScriptFixture)
            launched = []
            fixture.owner.processes = lambda executable: (
                list(fixture.owners) if executable == fixture.executable else list(launched)
            )
            retire = fixture.owner.retire

            def reborn(retire=retire, fixture=fixture, launched=launched, kind=successor):
                retire()
                (fixture.owners if kind == "runtime" else launched).append(77)

            fixture.owner.retire = reborn
            with self.subTest(successor=successor):
                self.refused(
                    fixture,
                    "Native startup bootstrap failed: None; cleanup refused: "
                    "A native successor refuses private settings cleanup",
                    "script_scope",
                    RuntimeError,
                )


if __name__ == "__main__":
    unittest.main()
