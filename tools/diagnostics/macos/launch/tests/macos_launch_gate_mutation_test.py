# tools/diagnostics/macos/launch/tests/macos_launch_gate_mutation_test.py
"""Pin the edges of each launch gate verdict helper."""

from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_dirs as app_dirs
import macos_launch_gate as gate
import macos_launch_gate_test as fixtures


class VerdictEdgeTests(unittest.TestCase):
    """Boundaries of each verdict helper."""

    def test_consent_receipt_refuses_every_foreign_value_with_its_reason(self):
        for changes, pid, reason in (
            ({"schema_version": 2}, 42, "name the launched"),
            ({"contract": "other"}, 42, "name the launched"),
            ({"pid": True}, 1, "name the launched"),
            ({"pid": 1}, True, "name the launched"),
            ({"pid": "42"}, 42, "name the launched"),
            (
                {"exit_status": 1},
                42,
                r"status -1744 expected\): exit 1, native_appleevent_status=-1744$",
            ),
            ({"stdout": "a\nb\n"}, 42, r"exit 0, a$"),
            ({"stdout": "  \n"}, 42, r"exit 0, no status$"),
            ({"stderr": "x"}, 42, "consent step"),
        ):
            with self.subTest(changes=changes, pid=pid):
                with self.assertRaisesRegex(ValueError, reason):
                    gate.validate_consent_boundary(fixtures.consent_boundary(**changes), pid)
        receipt = fixtures.consent_boundary()
        self.assertIs(gate.validate_consent_boundary(receipt, 42), receipt)
        for bad in (None, [], {k: v for k, v in receipt.items() if k != "stderr"}):
            with self.assertRaisesRegex(ValueError, "incomplete"):
                gate.validate_consent_boundary(bad, 42)

    def test_scripting_state_reports_the_three_journaled_values(self):
        line = fixtures.scripting_line(getter="number", allowed="maybe", bridge="none")
        self.assertEqual(
            gate.scripting_state_failures(line, 42),
            [
                "the native scripting state does not reflect HSAppleScriptEnabledKey=true: "
                "getter=number; allowed=maybe; bridge=none"
            ],
        )
        missing = ["the boot journal has no single native scripting state for the launched runtime"]
        self.assertEqual(gate.scripting_state_failures("", 42), missing)
        self.assertEqual(gate.scripting_state_failures(fixtures.scripting_line(), "42"), missing)
        self.assertEqual(
            gate.scripting_state_failures(fixtures.scripting_line(pid=1), True), missing
        )
        self.assertEqual(
            gate.scripting_state_failures("noise\n" + fixtures.scripting_line(), 42), []
        )

    def test_native_failures_name_each_missing_owner(self):
        base = fixtures.observe()
        for changes, expected in (
            ({"installed_product": None}, "the installed native product was never verified"),
            (
                {"installed_product_error": "boom"},
                "the installed native product was not verified: boom",
            ),
            (
                {"native_scripting_preference_error": "bad"},
                "the native scripting preference owner failed: bad",
            ),
            (
                {"appleevent_consent_boundary": None},
                "the consent-free AppleEvent boundary proof is incomplete: "
                "the consent boundary receipt is incomplete",
            ),
            (
                {"appleevent_consent_boundary_error": "e"},
                "the consent-free AppleEvent boundary probe failed: e",
            ),
            (
                {"native_startup_bootstrap_error": "s"},
                "the native startup-file bootstrap failed: s",
            ),
            (
                {"native_startup_bootstrap": "text"},
                "the native startup-file bootstrap is not bound to the verified product",
            ),
        ):
            with self.subTest(changes=changes):
                self.assertIn(expected, gate.native_failures("clean", dict(base, **changes)))

    def test_karabiner_features_name_their_refusals(self):
        def failures(**changes):
            return gate.native_failures(
                "karabiner_config", fixtures.karabiner_observation(**changes)
            )

        self.assertEqual(failures(), [])
        missing = failures(native_karabiner_config=None)
        self.assertTrue(
            missing[0].startswith("the native Karabiner build/merge proof is incomplete: ")
        )
        other = dict(
            fixtures.script_summary(),
            installed_product=dict(fixtures.PRODUCT, module_tree_sha256="f" * 64),
        )
        self.assertEqual(
            failures(native_script_scope=other),
            [
                "Required native Script SDK/participant qualification refused: "
                "the Script owner observed another installed product"
            ],
        )
        self.assertEqual(
            failures(native_script_scope_error="why"),
            ["Required native Script SDK/participant qualification refused: why"],
        )

    def test_native_checks_apply_only_to_native_scenarios(self):
        observation = fixtures.observe(
            installed_product=None, native_delayed_timer=None, boot_log=""
        )
        self.assertEqual(gate.evaluate("plain_open", observation), [])
        self.assertTrue(gate.evaluate("clean", observation))
        # A configured boot completes without the Accessibility permission.
        self.assertEqual(gate.ready_marker("configured_symlink"), "Hammerspoon boot SUCCESSFUL.")
        self.assertEqual(gate.ready_marker("plain_open"), "Onboarding wizard opened.")

    def test_every_lifecycle_failure_is_stated_in_full(self):
        observation = {
            "launcher_log": "a FATAL one\nb FATAL two\n",
            "driver_log": "x [ERROR] first\ny [ERROR] second\n",
            "state_problems": ["p1", "p2"],
        }
        self.assertEqual(
            gate.evaluate("plain_open", observation),
            [
                "the launcher never acknowledged the Lua logger configuration",
                "launcher.log carries a FATAL line: b FATAL two",
                "the driver log has no completed startup marker",
                "the driver logged an ERROR: x [ERROR] first",
                "the driver log holds 0 launcher helper resolutions, not one",
                "the launcher and embedded Hammerspoon did not both survive the observation window",
                "Quit did not end both processes within 10 s",
                "p1",
                "p2",
            ],
        )

    def test_fatal_is_matched_as_a_whole_word(self):
        base = fixtures.observe()
        for text, fatal in (
            ("FATALITY", False),
            ("aFATAL", False),
            ("9FATAL", False),
            ("(FATAL)", True),
            ("FATAL_X", False),
        ):
            with self.subTest(text=text):
                log = base["launcher_log"] + text + "\n"
                failures = gate.evaluate("plain_open", dict(base, launcher_log=log))
                self.assertEqual(bool(failures), fatal)

    def test_refused_state_reports_each_missing_proof(self):
        self.assertEqual(
            gate.evaluate("dangling_logs", {"alive_after_window": True}),
            [
                "the refused state produced no FATAL launcher diagnostic",
                "the fatal abort never reached the fallback boot log",
                "the application kept running over a refused state",
            ],
        )
        name = app_dirs.FOLDER_NAME
        for line in (f"FATAL: gitcfg/{name} is gone", "FATAL: symbolic link"):
            failures = gate.evaluate(
                "dangling_logs",
                {"launcher_log": line, "boot_log": fixtures.REFUSED_BOOT_LOG},
            )
            self.assertEqual(len(failures), 1, line)
            self.assertIn("does not name", failures[0])
            self.assertTrue(failures[0].endswith(line))
        # The last launcher FATAL line decides.
        good = f"FATAL: gitcfg/{name} symbolic link"
        for log, count in ((good + "\nFATAL: later", 1), ("FATAL: early\n" + good, 0)):
            failures = gate.evaluate(
                "dangling_logs", {"launcher_log": log, "boot_log": fixtures.REFUSED_BOOT_LOG}
            )
            self.assertEqual(len(failures), count, log)

    def test_quit_evidence_is_described_exactly(self):
        self.assertEqual(gate.quit_evidence_detail(None), "")
        self.assertEqual(gate.quit_evidence_detail({"exits": {}}), "")
        self.assertEqual(
            gate.quit_evidence_detail({"survivors": [], "exits": {}}),
            " (still running: none by the final check)",
        )
        self.assertEqual(
            gate.quit_evidence_detail(
                {"survivors": ["A", "B"], "exits": {"C": 1.0, "D": 2.5}, "unanswered": True}
            ),
            " (still running: A, B; C left after 1.0 s, D left after 2.5 s; "
            "the Quit AppleEvent was never answered)",
        )
        failures = gate.evaluate(
            "plain_open",
            fixtures.observe(quit_seconds=None, quit_evidence={"survivors": ["A"], "exits": {}}),
        )
        self.assertEqual(
            failures, ["Quit did not end both processes within 10 s (still running: A)"]
        )
        self.assertEqual(gate.evaluate("plain_open", fixtures.observe(quit_seconds=0)), [])

    def test_helper_resolution_must_be_unique_and_absolute(self):
        line = fixtures.helper_line()
        base = {"launcher_helpers": [fixtures.INSTALLED_HELPER]}
        self.assertEqual(gate.helper_failures(dict(base, driver_log=line)), [])
        self.assertEqual(
            gate.helper_failures(dict(base, driver_log=line * 2)),
            ["the driver log holds 2 launcher helper resolutions, not one"],
        )
        self.assertIn(
            "0 launcher",
            gate.helper_failures(dict(base, driver_log="Launcher helper resolved: relative."))[0],
        )
        self.assertEqual(
            gate.helper_failures({"driver_log": line}),
            [f"the launcher helper resolved to {fixtures.INSTALLED_HELPER}, not one of []"],
        )
        refused = "a Launcher helper refused: one\nb Launcher helper refused: two\n"
        self.assertEqual(
            gate.helper_failures({"driver_log": refused}),
            ["the exact-path launcher helper was refused: a Launcher helper refused: one"],
        )

    def test_helper_spellings_redact_only_paths_under_home(self):
        self.assertEqual(
            gate.helper_spellings(
                [Path("/h/me/a"), Path("/h/meadow/a"), Path("/h/me")], Path("/h/me")
            ),
            ["/h/me/a", "~/a", "/h/meadow/a", "/h/me"],
        )

    def test_state_check_names_the_damage(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            picked = home / "picked"
            picked.mkdir()
            picked.chmod(0o700)
            state = {"symlinks": [str(home / "gone")], "foreign_folder": (picked, 0o755)}
            self.assertEqual(
                gate.check_state("upgraded", state, home),
                [
                    f"the user's symbolic link {home / 'gone'} was replaced",
                    f"the folder {picked} the user picked lost its permissions",
                ],
            )
            paths = gate.write_paths_toml(home, f"{home}/gitcfg/previous")
            self.assertEqual(
                gate.check_state("tilde_paths", {"symlinks": [], "paths_toml": paths}, home),
                ["the legacy tilde ConfigDirPath was not persisted as an absolute path"],
            )


if __name__ == "__main__":
    unittest.main()
