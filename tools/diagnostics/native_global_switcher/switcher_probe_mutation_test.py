# tools/diagnostics/native_global_switcher/switcher_probe_mutation_test.py
"""What the native switcher probe builds, launches, watches and reports."""

import json
import plistlib
import signal
import unittest
from pathlib import Path
from unittest import mock

from switcher_scope_support import HERE, SOURCES, Group, Owner, Scope, subject


class Qualified(Scope):
    def test_a_qualified_observation(self):
        self.assertEqual(self.main(), 0)
        self.assertEqual(
            self.printed,
            {
                "status": "isolated_native_switcher_observed",
                "native_switcher_qualified": True,
                "physical_keyboard_qualified": False,
                "product_owner_qualified": False,
            },
        )
        report = self.report
        self.assertEqual(report["coverage"], "isolated_fixture_only")
        self.assertIs(report["scratch_preserved"], True)
        self.assertIs(report["controller_alive"], True)
        self.assertIs(report["source_pins_after_match"], True)
        self.assertEqual(report["native_receipt"], {"status": "observed"})
        self.assertEqual(
            report["native_child_capabilities"],
            [{"role": "fixture_b"}, {"role": "fixture_a"}, {"role": "hammerspoon"}],
        )
        self.assertNotIn("error_category", report)
        self.qualify.assert_called_once_with({"status": "observed"}, 22, 21, 23)
        self.assertEqual(
            report["official_runtime_asset"],
            {"version": "1.1.1", "sha256": "c" * 64, "bytes": 5},
        )
        self.assertEqual(self.pauses, [])
        self.assertTrue(all(log.closed for log in self.logs))

    def test_every_source_is_pinned_before_and_after(self):
        self.main()
        names = [Path(pin["path"]).name for pin in self.report["source_pins_before"]]
        self.assertEqual(names, [*SOURCES, "owner.py", "inventory.py"])
        payload = self.report["source_pins_before_payload"]
        extra = [Path(pin["path"]).relative_to(self.scratch) for pin in payload[9:]]
        self.assertEqual(
            [str(path) for path in extra],
            [
                "global-switcher-hardware",
                "global-switcher-fixture",
                "Hammerspoon.app/hs",
                "Fixture-b.app/Contents/MacOS/Fixture",
                "Fixture-b.app/Contents/Info.plist",
                "Fixture-a.app/Contents/MacOS/Fixture",
                "Fixture-a.app/Contents/Info.plist",
                "global-switcher.lua",
            ],
        )

    def test_the_runtime_configuration_names_only_owned_payload(self):
        self.main()
        config = json.loads((self.scratch / "probe-config.json").read_text(encoding="utf-8"))
        hardware = str(self.scratch / "global-switcher-hardware")
        self.assertEqual(config["hardware"], hardware)
        self.assertEqual(config["result"], str(self.scratch / "native-result.json"))
        self.assertEqual((config["fixture_b"], config["fixture_a"]), (21, 22))
        for label in ("a", "b"):
            self.assertEqual(
                config["bundle_" + label], "org.ergopti.native-switcher-fixture.%s.n1" % label
            )
        live = [str(Path(pin["path"]).relative_to(self.scratch)) for pin in config["pins"]]
        self.assertEqual(
            sorted(live),
            sorted(
                ["global-switcher-hardware", "global-switcher.lua"]
                + ["Fixture-%s.app/Contents/MacOS/Fixture" % x for x in "ab"]
                + ["Fixture-%s.app/Contents/Info.plist" % x for x in "ab"]
            ),
        )
        self.assertEqual(
            (self.scratch / "global-switcher.lua").read_bytes(),
            (HERE / "global-switcher.lua").read_bytes(),
        )

    def test_the_fixture_applications_are_declared_to_the_system(self):
        self.main()
        for label in ("a", "b"):
            content = self.scratch / ("Fixture-%s.app" % label) / "Contents"
            self.assertEqual(
                plistlib.loads((content / "Info.plist").read_bytes()),
                {
                    "CFBundleIdentifier": "org.ergopti.native-switcher-fixture.%s.n1" % label,
                    "CFBundleExecutable": "Fixture",
                    "CFBundleName": "Switcher Fixture " + label,
                    "CFBundlePackageType": "APPL",
                    "NSPrincipalClass": "NSApplication",
                },
            )

    def test_the_exact_tools_run_and_are_awaited(self):
        self.main()
        scratch = self.scratch
        copied = str(scratch / "Hammerspoon.app")
        fixture = str(scratch / "global-switcher-fixture")
        hardware = str(scratch / "global-switcher-hardware")
        tools = [(a, g) for role, a, g in self.owner.commands if role == "build_tool"]
        compile_command = ["/usr/bin/xcrun", "swiftc", "-swift-version", "5"]
        sign = ["/usr/bin/codesign", "--force", "--sign", "-"]
        expected = [
            ["/usr/bin/ditto", str(self.app), copied],
            compile_command + [str(HERE / "GlobalSwitcherHardware.swift"), "-o", hardware],
            compile_command + [str(HERE / "GlobalSwitcherFixture.swift"), "-o", fixture],
            sign + [hardware],
        ]
        for label in ("b", "a"):
            target = scratch / ("Fixture-%s.app" % label)
            expected.append(["/bin/cp", fixture, str(target / "Contents/MacOS/Fixture")])
            expected.append(sign + [str(target)])
        self.assertEqual([a for a, _ in tools], expected)
        self.assertEqual({tuple(g.waits) for _, g in tools}, {(90,)})
        launch = {role: a for role, a, _ in self.owner.commands if role != "build_tool"}
        self.assertEqual(
            launch["fixture_a"], [str(scratch / "Fixture-a.app/Contents/MacOS/Fixture")]
        )
        self.assertEqual(
            launch["hammerspoon"],
            [
                str(scratch / "Hammerspoon.app/hs"),
                "-MJConfigFile",
                str(scratch / "global-switcher.lua"),
                "-SUEnableAutomaticChecks",
                "NO",
                "-SUHasLaunchedBefore",
                "YES",
            ],
        )

    def test_the_owner_and_inventory_receive_verified_inputs(self):
        self.main()
        self.assertEqual(
            self.loaded,
            [(str(self.libraries[0]), "ownership"), (str(self.libraries[1]), "inventory")],
        )
        self.assertEqual(self.owner.constructed[0], "native")
        self.assertEqual(self.events[0], ("trusted", self.scratch, "tok"))
        self.assertEqual([e[1] for e in self.events if e[0] == "zip"], [self.archive] * 2)
        bundles = [e for e in self.events if e[0] == "bundle"]
        copied = self.scratch / "Hammerspoon.app"
        self.assertEqual([e[1] for e in bundles], [self.app, copied, copied, self.app])
        for event in bundles:
            self.assertEqual(event[2:4], (self.archive, "native"))
            self.assertIs(event[4].acquire_owned(), self.owner.external)

    def test_download_extracts_the_exact_archive(self):
        self.assertEqual(self.main(download=True), 0)
        archive = self.scratch / "Asset.zip"
        self.assertEqual(archive.read_bytes(), b"yyyyy")
        self.assertIn(("download", "archive_download", "https://x.invalid/a", 30), self.events)
        extracted = self.scratch / "official"
        self.assertEqual(
            self.owner.commands[0][1],
            ["/usr/bin/ditto", "-x", "-k", str(archive), str(extracted)],
        )
        self.assertEqual(self.owner.commands[1][1][1], str(extracted / "Hammerspoon.app"))

    def test_retirement_sees_the_receipt_and_the_pins(self):
        self.main()
        self.assertEqual(self.owner.retirement["receipt"], {"status": "observed"})
        self.assertIs(self.owner.retirement["current"], True)
        pending = self.owner.retirement["pending"]
        self.assertEqual(pending["status"], "retained_native_cleanup_debt")
        self.assertEqual(pending["native_receipt"], {"pending": True})
        self.assertEqual(len(pending["native_child_capabilities"]), 3)
        self.assertIs(pending["controller_alive"], True)

    def test_handlers_cancel_through_the_owner_and_are_restored(self):
        def handler(_number, _frame):
            return None

        for number in (signal.SIGTERM, signal.SIGINT):
            signal.signal(number, handler)

        def interrupt(owner, group):
            for number in (signal.SIGTERM, signal.SIGINT):
                signal.getsignal(number)(number, None)

        self.on_launch = interrupt
        self.assertEqual(self.main(), 77)
        self.assertEqual(self.owner.cancels, ["controller_signal"] * 2)
        self.assertIs(self.report["native_switcher_qualified"], False)
        for number in (signal.SIGTERM, signal.SIGINT):
            self.assertIs(signal.getsignal(number), handler)


class Refused(Scope):
    def failed(self, category, **options):
        self.assertEqual(self.main(**options), 1)
        self.assertEqual(self.report["error_category"], category)
        self.assertEqual(self.report["status"], "native_observation_not_qualified")
        self.assertIs(self.report["native_switcher_qualified"], False)
        self.assertEqual(self.owner.cancels[-1], "native_probe_failed")

    def test_a_tool_that_does_not_retire_or_succeed_stops_the_probe(self):
        for settled, code in ((False, 0), (True, 1)):
            self.setUp()
            original = self.build

            def build(arguments, group, settled=settled, code=code):
                group.settled, group.process.returncode = settled, code
                original(arguments, group)

            self.build = build
            self.failed("RuntimeError")
            self.assertEqual(len(self.owner.commands), 1)
            del self.build

    def test_a_truncated_download_is_refused(self):
        self.payload = 4
        self.failed("RuntimeError", download=True)
        self.assertNotIn("zip", [event[0] for event in self.events])

    def test_fixtures_must_announce_their_own_process(self):
        self.ready = {"fixture_a": "READY 99\n"}
        self.failed("RuntimeError")
        self.assertEqual(self.pauses, [0.05, 0.05])
        self.assertNotIn("hammerspoon", [role for role, _, _ in self.owner.commands])

    def test_an_exited_fixture_or_a_cancel_ends_the_wait_at_once(self):
        for fault in ("exit", "cancel"):
            self.setUp()
            self.ready = {"fixture_a": ""}
            real = self.build

            def build(arguments, group, fault=fault, real=real):
                real(arguments, group)
                if fault == "cancel" and arguments[0] == "/usr/bin/codesign":
                    self.owner.cancel_requested = True

            self.build = build
            exit_code = 0 if fault == "exit" else None
            with mock.patch.object(Group, "observe_exit", lambda group: exit_code):
                self.failed("RuntimeError")
            self.assertEqual(self.pauses, [], fault)
            del self.build

    def test_a_source_changed_before_launch_is_refused(self):
        original = subject.pins_current
        answers = [False]
        with mock.patch.object(
            subject, "pins_current", lambda pins: answers.pop() if answers else original(pins)
        ):
            self.failed("RuntimeError")
        self.assertNotIn("hammerspoon", [role for role, _, _ in self.owner.commands])

    def test_the_observation_deadline_is_twenty_seconds(self):
        for result in (None, {"status": "pending"}):
            self.setUp()
            self.result = result
            self.failed("RuntimeError")
            self.assertEqual(self.pauses, [0.05] * 5)

    def test_a_late_receipt_is_still_accepted(self):
        self.result = {"status": "pending"}

        def later(seconds):
            self.pauses.append(seconds)
            self.clock += 4.0
            if len(self.pauses) == 4:
                (self.scratch / "native-result.json").write_text('{"status": "done"}')

        self.sleep = later
        self.assertEqual(self.main(), 0)

    def test_runtime_loss_or_revoked_source_ends_the_observation(self):
        self.result = None
        for fault in ("exit", "cancel", "source"):
            self.setUp()
            self.result = None

            def launched(owner, group, fault=fault):
                if fault == "exit":
                    group.exit = 0
                elif fault == "cancel":
                    owner.cancel_requested = True
                else:
                    (self.scratch / "global-switcher-hardware").write_bytes(b"replaced")

            self.on_launch = launched
            self.assertEqual(self.main(), 1)
            self.assertEqual(self.pauses, [], fault)
            if fault == "source":
                self.assertIs(self.report["source_pins_after_match"], False)
                self.assertIs(self.owner.retirement["current"], False)

    def test_each_verdict_clause_refuses_alone(self):
        for clause in ("qualified", "cancel", "refused", "source", "predicate"):
            self.setUp()

            def launched(owner, group, clause=clause):
                if clause == "refused":
                    owner.qualification_refused = True

            self.on_launch = launched
            if clause == "predicate":
                self.qualified = False
            retire = None
            if clause in ("cancel", "source"):
                real = Owner.retire_until_settled

                def retire(owner, *arguments, clause=clause, real=real):
                    real(owner, *arguments)
                    if clause == "cancel":
                        owner.cancel_requested = True
                    else:
                        (self.scratch / "global-switcher-hardware").write_bytes(b"x")

            patch = mock.patch("switcher_scope_support.Owner.retire_until_settled", retire)
            if retire:
                with patch:
                    status = self.main()
            else:
                status = self.main()
            expected = clause == "qualified"
            self.assertIs(self.report["native_switcher_qualified"], expected, clause)
            self.assertEqual(status, 0 if expected else 77, clause)

    def test_an_accessibility_block_is_named(self):
        self.result = {"status": "blocked_accessibility"}
        self.qualified = False
        self.assertEqual(self.main(), 77)
        self.assertEqual(self.report["status"], "externally_blocked_accessibility")

    def test_a_failure_before_any_pin_still_reports(self):
        self.libraries[0].unlink()
        self.assertEqual(self.main(), 1)
        self.assertEqual(self.report["error_category"], "FileNotFoundError")
        self.assertIs(self.owner.retirement["current"], True)
        self.assertIsNone(self.owner.retirement["receipt"])
        self.assertIsNone(self.report["native_receipt"])
        self.assertEqual(self.report["status"], "native_observation_not_qualified")


if __name__ == "__main__":
    unittest.main()
