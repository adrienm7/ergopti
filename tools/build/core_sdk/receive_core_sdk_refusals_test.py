"""The hosted receiving refusing: host, source, tools, compiler steps and controls."""

import functools
import os
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from receive_core_sdk_mutation_support import (
    CONTROLS,
    RECEIVE,
    SHA,
    ReceivingCase,
    World,
)

from mutation_support import CORE_SDK


class HostRefusals(ReceivingCase):
    def test_only_a_darwin_host_of_a_known_architecture(self):
        for options in (
            {"system": "Linux"},
            {"system": "Windows"},
            {"machine": "aarch64"},
        ):
            with self.subTest(options=options):
                self.reasons.clear()
                with self.assertRaisesRegex(RuntimeError, "^Actual Darwin ARM/Intel required$"):
                    self.receive(**options)
                self.assertEqual(self.world.commands, [])

    def test_only_a_manual_nonrelease_run_of_an_exact_source(self):
        manual = "Manual nonrelease receiving only"
        sha = "Exact hosted source SHA missing"
        identity = "Hosted run/attempt identity missing"
        for environment, reason in (
            ({"GITHUB_EVENT_NAME": "push"}, manual),
            ({"ERGOPTI_RELEASE_MODE": "true"}, manual),
            ({"GITHUB_SHA": ""}, sha),
            ({"GITHUB_SHA": "a" * 39}, sha),
            ({"GITHUB_SHA": "A" * 40}, sha),
            ({"ERGOPTI_CORE_SDK_ARCH": "x86_64"}, "Wrong actual matrix architecture"),
            ({"GITHUB_RUN_ID": "0"}, identity),
            ({"GITHUB_RUN_ID": "1" * 21}, identity),
            ({"GITHUB_RUN_ATTEMPT": ""}, identity),
            ({"GITHUB_RUN_ATTEMPT": "1" * 7}, identity),
        ):
            with self.subTest(environment=environment):
                self.reasons.clear()
                with self.assertRaisesRegex(RuntimeError, f"^{reason}$"):
                    self.receive(environment=environment)
                self.assertEqual((self.world.commands, self.world.events), ([], []))


class Refusals(ReceivingCase):
    def answered(self, step, answer, reason):
        with self.subTest(step=step, answer=answer):
            self.world = World(self)
            self.world.answers[step] = answer
            self.refused(reason)

    def test_a_failed_step_is_never_reported_as_received(self):
        acquisition = "Genuine pinned pristine acquisition refused"
        compiler = "Actual native compiler/tool phase failed"
        for step, reason in (
            ("source-tree", "Committed SDK source tree unavailable"),
            ("acquisition", acquisition),
            ("checkout", acquisition),
            ("submodules", acquisition),
            ("identity-cpm", "Actual original submodule identity unavailable"),
            ("source-clean", "Pristine original source changed"),
            ("xcode-version", compiler),
            ("duktape-build", compiler),
            ("core-positive", compiler),
        ):
            _, out, err = (0, "", "") if step == "source-tree" else World(self).answer(step)
            self.answered(step, (1, out, err), reason)
            self.assertEqual(self.names()[-1], step)
        head = "Actual repository HEAD differs from hosted source"
        self.answered("source-head", (1, SHA + "\n", ""), head)
        self.answered("source-head", (0, "b" * 40 + "\n", ""), head)

    def test_a_used_owner_or_a_missing_tool(self):
        self.refused("Actual source Git unavailable", which={"git": None})
        xcode = "Actual Xcode toolchain unavailable"
        for name in ("xcodebuild", "xcrun"):
            self.world = World(self)
            self.refused(xcode, which={name: None})
        self.world = World(self)
        (self.world.owner / "left").write_text("")
        self.refused("SDK requires a fresh empty private owner")
        self.assertEqual(self.world.commands, [])

    def test_a_pristine_folder_that_appeared_is_never_cloned_into(self):
        for make in (
            lambda path: path.mkdir(),
            lambda path: path.symlink_to(path.parent / "absent"),
        ):
            self.world = World(self)
            pristine = self.world.owner / "pristine"
            self.world.hooks["source-tree"] = functools.partial(make, pristine)
            self.refused("Pristine acquisition collision")
            self.assertEqual(self.names(), ["source-head", "source-tree"])

    def test_the_committed_sources_must_be_ordinary_and_the_exact_roster(self):
        ordinary = "Nonordinary or duplicate committed SDK source"
        roster = "Committed fixed SDK source roster differs"
        first = self.world.tree.split("\0")[0] + "\0"
        name = "run_core_sdk.py"
        for tree, reason in (
            (self.world.tree.replace("100644", "100755", 1), ordinary),
            (self.world.tree.replace(" blob ", " commit ", 1), ordinary),
            (self.world.tree + first, ordinary),
            (self.world.tree[len(first) :], roster),
            (self.world.tree + f"100644 blob {'0' * 40}\t{CORE_SDK}/{name}\textra\0", roster),
        ):
            with self.subTest(tree=tree[-60:]):
                self.world.answers["source-tree"] = (0, tree, "")
                self.refused(reason)

    def test_each_executed_source_is_the_committed_blob(self):
        relative = self.world.repository / CORE_SDK / "run_core_sdk.py"
        body = relative.read_bytes()
        relative.write_bytes(body + b" ")
        self.refused("Executed SDK source differs from genuine committed blob")
        relative.unlink()
        other = self.world.repository / "other.py"
        other.write_bytes(body)
        relative.symlink_to(other)
        self.refused("Committed SDK source redirects")
        relative.unlink()
        relative.mkdir()
        self.refused("Committed SDK source redirects")

    def test_an_input_changed_during_a_step_refuses(self):
        tool = "Actual native tool image changed"

        def touch(path):
            return lambda: os.utime(path, ns=(1, 1))

        for name in ("git", "xcodebuild", "xcrun", "xcodegen"):
            self.world = World(self)
            self.world.hooks["sdk-path"] = touch(self.world.tools[name])
            self.refused(tool)
            self.assertEqual(self.names()[-1], "sdk-path")
        self.world = World(self)
        self.world.hooks["sdk-path"] = touch(self.world.repository / "guardian.py")
        self.refused("Original guardian input changed")

    def test_the_operational_source_owner_is_rechecked(self):
        info = RECEIVE._source_info
        fields = ("dev", "ino", "uid", "mode", "nlink", "size", "mtime_ns", "ctime_ns")
        moved = SimpleNamespace(**{"st_" + f: getattr(info, "st_" + f) for f in fields})
        moved.st_mtime_ns += 1
        for name, value in (("_source_bytes", b"other"), ("_source_info", moved)):
            self.world = World(self)
            with mock.patch.object(RECEIVE, name, value):
                self.refused("Fixed operational source code changed")
            self.assertEqual(self.names()[-1], "source-clean")

    def test_universal_products_hold_exactly_two_slices(self):
        for step, reason in (
            (
                "installed-cli-architectures",
                "Actual installed CLI universal architecture slices absent or duplicated",
            ),
            (
                "console-architectures",
                "Actual console universal architecture slices absent or duplicated",
            ),
            (
                "core-positive-architectures",
                "Actual universal architecture slices absent or duplicated",
            ),
        ):
            for slices in ("arm64\n", "arm64 arm64 x86_64\n", "arm64 i386\n"):
                self.answered(step, (0, slices, ""), reason)

    def test_one_console_supplier_role(self):
        for count in (0, 2):
            self.world = World(self)
            build = self.world.build
            targets = build().TARGETS

            def changed(build=build, rows=targets[:1] + targets[1:] * count):
                owner = build()
                owner.TARGETS = rows
                return owner

            self.world.build = changed
            self.refused("Actual console supplier role is missing or duplicated")

    def test_the_negative_control_must_fail_only_on_private_access(self):
        link = "Dependency or link failure is not a macro-negative proof"
        absent = "Exact private observer access refusal absent"
        other = "Unrelated compiler failure cannot qualify production-negative"
        private = "a.cpp: error: 'issuer_exit' is a private member\n"
        for answer, reason in (
            ((0, private, ""), link),
            ((65, private + "fatal error: x\n", ""), link),
            ((65, private, "x.h file not found\n"), link),
            ((65, private, "Undefined symbols\n"), link),
            ((65, "a: error: no matching constructor for 'issuer_exit'\n", ""), absent),
            ((65, private + "a.cpp: error: unrelated\n", ""), other),
        ):
            self.answered("production-negative", answer, reason)

    def test_the_six_controls_pass_exactly_once_each_in_order(self):
        lines = [f"CONTROL {name} PASS\n" for name in CONTROLS]
        good = "".join(lines)
        reason = "Native six controls failed, skipped, duplicated or reordered"
        for answer in (
            (1, good, ""),
            (0, good, "noise"),
            (0, "".join(lines[:-1]), ""),
            (0, good + lines[0], ""),
            (0, "".join(reversed(lines)), ""),
        ):
            self.answered("native-controls", answer, reason)
            self.assertEqual(self.events("receipt"), [])

    def test_a_tool_or_source_that_is_not_there_stops_before_using_it(self):
        attempt = self.receive(which={"git": str(self.world.repository / "no-git")})
        self.assertEqual(attempt.failure, "FileNotFoundError")
        self.assertEqual(self.world.commands, [])
        self.world = World(self)
        (self.world.repository / CORE_SDK / "run_core_sdk.py").unlink()
        attempt = self.receive()
        self.assertEqual(attempt.failure, "FileNotFoundError")
        self.assertIsNone(attempt.receipt)

    def test_an_image_its_issuer_refuses_is_never_compiled(self):
        def refuse():
            raise RuntimeError("No original factory-issued SDK image")

        self.world.hooks["build-owner"] = refuse
        attempt = self.receive()
        self.assertEqual(attempt.failure, "RuntimeError")
        self.assertIsNone(attempt.receipt)
        self.assertNotIn("xcode-version", self.names())

    def test_unsettled_custody_withholds_the_receipt(self):
        attempt = self.receive(refuse_settle=True)
        self.assertIsNone(attempt.receipt)


if __name__ == "__main__":
    unittest.main()
