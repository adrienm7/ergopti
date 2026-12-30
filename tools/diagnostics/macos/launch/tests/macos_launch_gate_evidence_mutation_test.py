#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_gate_evidence_mutation_test.py
"""What a launch scenario seeds, collects, prints and judges.

ls, screencapture and log are fakes and every home is a temporary folder.
"""

import json
import contextlib
import io
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_dirs as app_dirs  # noqa: E402
import macos_engine  # noqa: E402
import macos_launch_gate as gate  # noqa: E402
from macos_launch_gate_mutation_support import done  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, repo_root  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]
# The names older releases shipped, from the manifest of names.
FORMER = json.loads(
    (repo_root(Path(__file__).parent) / "manifest" / "products.json").read_text(encoding="utf-8")
)["products"]["app"]["former"][0]


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.home = self.root / "home"
        self.home.mkdir()

    def patch(self, target, name, value):
        patcher = mock.patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def write(self, path, text="x"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path


class Seeding(Base):
    def seed(self, scenario):
        with mock.patch.object(gate.subprocess, "run") as run:
            state = gate.seed(scenario, self.home, "", "2026-03-04")
        run.assert_not_called()
        return state

    def assert_personal(self, folder):
        self.assertTrue((folder / "wrap_symbols.toml").is_file(), folder)
        self.assertTrue((folder / "hammerspoon").is_dir(), folder)

    def test_every_seeded_scenario_holds_the_personal_files(self):
        default = app_dirs.CONFIG_RELATIVE
        for scenario, folder in (
            ("symlink_hammerspoon", default),
            ("symlink_logs", default),
            ("tilde_paths", f"gitcfg/{FORMER['folder']}"),
            ("dangling_logs", default),
            ("symlink_logs_dir", default),
        ):
            with self.subTest(scenario=scenario):
                home = self.home = self.root / scenario
                home.mkdir()
                self.seed(scenario)
                self.assert_personal(home / folder)

    def test_folders_the_user_already_has_are_reused(self):
        for scenario in ("symlink_hammerspoon", "symlink_logs_dir", "symlink_config"):
            with self.subTest(scenario=scenario):
                home = self.home = self.root / scenario
                (home / "gitcfg/synced-logs").mkdir(parents=True)
                (home / ".config").mkdir()
                self.seed(scenario)

    def test_the_linked_driver_folder_keeps_its_files(self):
        self.seed("symlink_hammerspoon")
        driver = self.home / app_dirs.CONFIG_RELATIVE / "hammerspoon"
        self.assertTrue(driver.is_symlink())
        self.assertEqual(driver.resolve(), self.home / "gitcfg/hammerspoon")
        self.assertTrue((self.home / "gitcfg/hammerspoon").is_dir())


class Collection(Base):
    def setUp(self):
        super().setUp()
        self.output = self.root / "output"
        self.output.mkdir()
        self.logs = self.home / app_dirs.LOGS_RELATIVE
        self.calls = []
        self.patch(gate.subprocess, "run", self.run_tool)
        self.patch(gate, "collect_owned_windows", lambda *a: {"of": a})
        self.patch(gate, "collect_unified_logs", lambda output, spec: list(spec))
        # The machine's own crash reports are never read.
        real = Path.is_dir
        machine = Path("/Library/Logs/DiagnosticReports")
        self.asked = []

        def is_dir(path):
            self.asked.append(path)
            return False if path == machine else real(path)

        self.patch(Path, "is_dir", is_dir)

    def run_tool(self, command, **options):
        self.calls.append((command, options))
        captured = options.get("capture_output") and options.get("text")
        return done(command, 0, "tree\n" if captured else b"", "errors\n" if captured else b"")

    def collect(self, logs_dir):
        return gate.collect(self.output, {"logs_dir": logs_dir}, self.home, ("e",))

    def names(self):
        return sorted(
            str(p.relative_to(self.output)) for p in self.output.rglob("*") if p.is_file()
        )

    def test_every_early_log_crash_report_and_tree_is_retained(self):
        self.write(self.logs / gate.LAUNCHER_LOG_NAME, "launcher")
        self.write(self.home / app_dirs.PATHS_FILE_RELATIVE, "paths")
        self.write(self.logs / f"{APP}_2026-01-01.log", "early")
        self.write(self.logs / f"{APP}_dir.log/inside")
        chosen = self.root / "chosen"
        self.write(chosen / f"{APP}_2026-01-01.log", "driver")
        reports = self.home / "Library/Logs/DiagnosticReports"
        self.write(reports / f"{macos_engine.EXECUTABLE_NAME}-1.ips")
        self.write(reports / f"{APP}-2.ips")
        self.write(reports / "Finder-3.ips")
        self.write(reports / f"{APP}-folder/inside")
        result = self.collect(chosen)
        self.assertEqual(
            self.names(),
            sorted(
                [
                    gate.LAUNCHER_LOG_NAME,
                    Path(app_dirs.PATHS_FILE_RELATIVE).name,
                    f"{APP}_2026-01-01.log",
                    f"driver-logs/{APP}_2026-01-01.log",
                    f"crash-reports/{macos_engine.EXECUTABLE_NAME}-1.ips",
                    f"crash-reports/{APP}-2.ips",
                    "state-tree.txt",
                ]
            ),
        )
        self.assertEqual((self.output / "state-tree.txt").read_text(), "tree\nerrors\n")
        self.assertEqual((self.output / f"{APP}_2026-01-01.log").read_text(), "early")
        self.assertEqual(result["windows"], {"of": (self.output, ("e",))})
        self.assertEqual(result["errors"], [])
        self.assertIn(Path("/Library/Logs/DiagnosticReports"), self.asked)

    def test_a_file_already_retained_is_not_replaced_by_an_early_log(self):
        self.write(self.logs / f"{APP}_1.log", "early")
        self.write(self.output / f"{APP}_1.log", "kept")
        self.collect(self.root / "none")
        self.assertEqual((self.output / f"{APP}_1.log").read_text(), "kept")

    def test_the_tree_the_screenshot_and_the_system_logs_are_requested(self):
        result = self.collect(self.root / "none")
        folders = (app_dirs.SUPPORT_RELATIVE, ".config", "gitcfg", "Documents/GitHub")
        self.assertEqual(
            self.calls,
            [
                (
                    ["ls", "-laR"] + [str(self.home / folder) for folder in folders],
                    {"capture_output": True, "text": True},
                ),
                (
                    ["screencapture", "-x", str(self.output / "desktop.png")],
                    {"capture_output": True, "timeout": 30},
                ),
            ],
        )
        (first, one), (second, two) = result["unified_logs"]
        self.assertEqual((first, second), ("unified.log", "appleevents-system.log"))
        self.assertIn(f'process == "{APP}" OR process == ', one)
        self.assertIn(f'"{macos_engine.EXECUTABLE_NAME}"', one)
        self.assertIn('process == "tccd"', two)


class Tails(Base):
    def printed(self, function, *arguments):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            function(*arguments)
        return out.getvalue().splitlines()

    def test_the_last_25_lines_of_each_log_are_printed(self):
        lines = [f"line {n}" for n in range(30)]
        self.write(self.root / gate.LAUNCHER_LOG_NAME, "\n".join(lines))
        self.write(self.root / "driver-logs/b.log", "\n".join(lines))
        self.write(self.root / "driver-logs/a.log", "only")
        self.write(self.root / "driver-logs/c.txt", "no")
        self.assertEqual(
            self.printed(gate.print_tails, self.root),
            [f"----- tail {gate.LAUNCHER_LOG_NAME}"]
            + lines[-25:]
            + ["----- tail driver-logs/a.log", "only", "----- tail driver-logs/b.log"]
            + lines[-25:],
        )

    def test_no_evidence_prints_nothing(self):
        self.assertEqual(self.printed(gate.print_tails, self.root), [])

    def test_a_failed_launch_prints_its_annotations_consent_output_and_tails(self):
        report = {"failures": ["why"], "appleevent_consent_boundary": {"exit_status": 3}}

        def run(app, output, scenario, seed_tag):
            (output / gate.FALLBACK_BOOT_LOG_NAME).write_text("boot tail", encoding="utf-8")
            return report

        self.patch(gate, "run", run)
        self.patch(gate.sys, "platform", "darwin")
        out = io.StringIO()
        with (
            mock.patch.dict(os.environ, {"GITHUB_ACTIONS": "true"}),
            contextlib.redirect_stdout(out),
        ):
            code = gate.main([str(self.home), str(self.root / "evidence"), "clean"])
        self.assertEqual(code, 1)
        self.assertEqual(
            out.getvalue().splitlines(),
            [
                "::error::macOS launch gate [clean] failed",
                "::error::why",
                f"native AppleEvent consent boundary: exit=3; expected status "
                f"{gate.CONSENT_REQUIRED_STATUS}",
                f"----- tail {gate.FALLBACK_BOOT_LOG_NAME}",
                "boot tail",
            ],
        )

    def test_the_help_and_the_usage_refusal_explain_the_arguments(self):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit):
            gate.parse_arguments(["--help"])
        text = " ".join(out.getvalue().split())
        self.assertIn(gate.__doc__.splitlines()[0], text)
        for part in (
            "print the scenarios=[...] output line of one profile and exit",
            "installed application to launch (launch mode)",
            "new evidence folder (launch mode)",
            "user state to seed (launch mode): " + ", ".join(gate.SCENARIOS),
            "[scenario]",
            "older release whose files seed personal state",
        ):
            self.assertIn(part, text)
        with contextlib.redirect_stderr(err), self.assertRaises(SystemExit):
            gate.parse_arguments(["--print-matrix", "ci", "app"])
        self.assertIn("--print-matrix takes no launch argument", err.getvalue())


class Verdict(Base):
    PRODUCT = {"id": 1}

    def setUp(self):
        super().setUp()
        for name in ("validate_consent_boundary", "require_summary"):
            self.patch(gate, name, lambda *a: None)
        self.patch(gate, "scripting_state_failures", lambda *a: [])

    def refuse(self, *names):
        for name in names:
            self.patch(gate, name, mock.Mock(side_effect=ValueError("bad")))

    def healthy(self, **changes):
        observation = {
            "installed_product": self.PRODUCT,
            "native_startup_bootstrap": {"installed_product": self.PRODUCT},
            "native_script_scope": {"installed_product": self.PRODUCT},
        }
        observation.update(changes)
        return observation

    def test_each_missing_native_owner_is_named(self):
        self.refuse("validate_summary")
        self.assertEqual(
            gate.native_failures(
                "clean",
                {
                    "installed_product_error": "p",
                    "native_scripting_preference_error": "s",
                    "appleevent_consent_boundary_error": "c",
                    "native_startup_bootstrap_error": "b",
                },
            ),
            [
                "the installed native product was not verified: p",
                "the native scripting preference owner failed: s",
                "the consent-free AppleEvent boundary probe failed: c",
                "the native startup-file bootstrap failed: b",
                "the native delayed-timer proof is incomplete: bad",
            ],
        )

    def test_an_unverified_product_and_an_unbound_bootstrap_are_refused(self):
        self.patch(gate, "validate_summary", lambda *a: None)
        self.assertEqual(
            gate.native_failures("clean", {}),
            [
                "the installed native product was never verified",
                "the native startup-file bootstrap is not bound to the verified product",
            ],
        )
        self.assertEqual(gate.native_failures("clean", self.healthy()), [])

    def test_the_karabiner_and_script_proofs_are_both_required(self):
        self.patch(gate, "validate_karabiner_summary", lambda *a: None)
        self.assertEqual(gate.native_failures("karabiner_config", self.healthy()), [])
        self.refuse("validate_karabiner_summary")
        refused = "Required native Script SDK/participant qualification refused: "
        self.assertEqual(
            gate.native_failures(
                "karabiner_config", self.healthy(native_script_scope={"installed_product": 2})
            ),
            [
                "the native Karabiner build/merge proof is incomplete: bad",
                refused + "the Script owner observed another installed product",
            ],
        )
        self.assertEqual(
            gate.native_failures(
                "karabiner_config", self.healthy(native_script_scope_error="refused")
            )[-1],
            refused + "refused",
        )

    def test_a_reported_script_refusal_is_not_replaced_by_a_second_judgement(self):
        self.patch(gate, "validate_karabiner_summary", lambda *a: None)
        self.refuse("require_summary")
        self.assertEqual(
            gate.native_failures(
                "karabiner_config", self.healthy(native_script_scope_error="first")
            ),
            ["Required native Script SDK/participant qualification refused: first"],
        )

    def test_an_empty_observation_fails_without_crashing(self):
        failures = gate.evaluate("plain_open", {})
        self.assertIn("no driver log appeared under the configured logs folder", failures)
        self.assertNotIn("launcher.log carries a FATAL line", " ".join(failures))
        self.assertEqual(
            gate.helper_failures({}),
            ["the driver log holds 0 launcher helper resolutions, not one"],
        )

    def test_only_the_launcher_verdict_counts_as_the_refusal_diagnostic(self):
        name = f"gitcfg/{app_dirs.FOLDER_NAME}"
        observation = {
            "launcher_log": f"FATAL: {name} is a symbolic link\nERGOPTI FATAL at boot stage\n",
            "boot_log": "FATAL at boot stage",
        }
        self.assertEqual(gate.evaluate("dangling_logs", observation), [])
        self.assertEqual(
            gate.evaluate("dangling_logs", {"boot_log": "FATAL at boot stage"}),
            ["the refused state produced no FATAL launcher diagnostic"],
        )


if __name__ == "__main__":
    unittest.main()
