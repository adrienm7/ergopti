# tools/diagnostics/native_global_switcher/switcher_report_mutation_test.py
"""What is kept on disk, and which processes and archives the probe trusts."""

import json
import unittest
from unittest import mock

from switcher_scope_support import Owner, Scope


class Kept(Scope):
    def test_each_tool_and_the_runtime_keep_their_own_log(self):
        self.main()
        tools = sum(role == "build_tool" for role, _, _ in self.owner.commands)
        self.assertEqual(len(list(self.scratch.glob("tool-*.log"))), tools)
        for name in ("tool-0.log", "a-launch.log", "b-launch.log", "hammerspoon-launch.log"):
            self.assertTrue((self.scratch / name).is_file(), name)

    def test_a_pending_retirement_is_published_unqualified_and_readable(self):
        texts = []

        def retire(owner, receipt, current, publish, pause):
            publish(None)
            texts.append((owner.scratch / "report.json").read_text())

        with mock.patch.object(Owner, "retire_until_settled", retire):
            self.main()
        pending = json.loads(texts[0])
        self.assertIs(pending["native_switcher_qualified"], False)
        self.assertEqual(texts[0], json.dumps(pending, indent=2) + "\n")

    def test_a_retirement_without_debt_still_records_custody(self):
        with mock.patch.object(Owner, "retire_until_settled", lambda *arguments: None):
            self.main()
        self.assertEqual(
            self.report["native_child_capabilities"],
            [{"role": "fixture_b"}, {"role": "fixture_a"}, {"role": "hammerspoon"}],
        )
        self.assertIs(self.report["controller_alive"], True)


class Trusted(Scope):
    def test_only_fixture_exits_end_the_readiness_wait(self):
        real = Owner.acquire
        self.ready = {"fixture_a": ""}

        def acquire(owner, role, arguments, stdout, stderr):
            group = real(owner, role, arguments, stdout, stderr)
            if role == "build_tool":
                group.exit = 0
                owner.capabilities.append((role, group))
            return group

        with mock.patch.object(Owner, "acquire", acquire):
            self.assertEqual(self.main(), 1)
        self.assertEqual(self.pauses, [0.05, 0.05])

    def test_a_longer_process_number_is_not_the_fixture(self):
        self.ready = {"fixture_a": "READY 220\n"}
        self.assertEqual(self.main(), 1)
        self.assertNotIn("hammerspoon", [role for role, _, _ in self.owner.commands])

    def test_an_unverified_download_is_never_extracted(self):
        real = self.inventory

        def inventory():
            value = real()

            def refuse(archive, asset):
                raise ValueError("archive_digest_refused")

            value.verify_archive = refuse
            return value

        self.inventory = inventory
        self.assertEqual(self.main(download=True), 1)
        self.assertEqual(self.owner.commands, [])

    def test_a_missing_archive_or_application_is_named_before_verification(self):
        for missing in ("archive", "app"):
            self.setUp()
            setattr(self, missing, self.base / "absent")
            self.assertEqual(self.main(), 1)
            self.assertEqual(self.report["error_category"], "FileNotFoundError")
            self.assertNotIn("zip", [event[0] for event in self.events])
            self.assertEqual(self.owner.commands, [])


if __name__ == "__main__":
    unittest.main()
