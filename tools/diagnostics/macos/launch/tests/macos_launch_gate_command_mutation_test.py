# tools/diagnostics/macos/launch/tests/macos_launch_gate_command_mutation_test.py
"""Pin the exact commands, parsing and exit statuses of the launch gate.

node, xcrun and the sender are recording fakes.
"""

import unittest
import contextlib
import io
import json
import os
from pathlib import Path
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_launch_gate as gate
from macos_launch_gate_mutation_support import Temporary, Runner


class CommandTests(Temporary):
    """Exact commands handed to node, xcrun and the owned sender."""

    def test_qualification_is_read_from_the_owning_helper(self):
        runner = Runner(lambda a: (0, '{"status": "deferred"}', ""))
        with (
            mock.patch.object(gate.subprocess, "run", runner),
            mock.patch.dict(os.environ, {"MATRIX_RUNNER": "r1"}),
        ):
            self.assertEqual(
                gate.read_launch_qualification(Path("/r.json"), "clean"), {"status": "deferred"}
            )
        helper = (
            Path(gate.__file__).resolve().parents[3] / "ci/release/dev-release-qualification.cjs"
        )
        self.assertTrue(helper.is_file())
        self.assertEqual(
            runner.calls,
            [
                (
                    [
                        "node",
                        str(helper),
                        "--scope",
                        "macos-launch-appleevents",
                        "--scenario",
                        "clean",
                        "--runner",
                        "r1",
                        "--validate-launch-receipt",
                        "/r.json",
                    ],
                    {"capture_output": True, "text": True, "check": True},
                )
            ],
        )

    def test_sender_is_built_in_a_private_folder(self):
        def answer(arguments):
            Path(arguments[-1]).write_text("bin")
            return 0, "", ""

        runner = Runner(answer)
        with mock.patch.object(gate.subprocess, "run", runner):
            sender = gate.build_consent_sender(self.root)
        self.assertEqual(sender, self.root / "appleevent-consent/owned-appleevent-sender")
        self.assertEqual(sender.parent.stat().st_mode & 0o777, 0o700)
        arguments, options = runner.calls[0]
        self.assertEqual(
            arguments,
            [
                "/usr/bin/xcrun",
                "--sdk",
                "macosx",
                "clang",
                "-std=c11",
                "-O2",
                "-x",
                "objective-c",
                "-fobjc-arc",
                "-framework",
                "ApplicationServices",
                "-framework",
                "Carbon",
                "-framework",
                "AppKit",
                "-framework",
                "Security",
                str(
                    Path(gate.__file__).parents[1] / "apple-events/native_appleevent_probe_sender.c"
                ),
                "-o",
                str(sender),
            ],
        )
        self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 180})

    def test_failed_or_empty_compilation_is_refused_with_bounded_stderr(self):
        for index, (code, create) in enumerate(((1, True), (0, False))):

            def answer(arguments):
                if create:
                    Path(arguments[-1]).write_text("bin")
                return code, "", "s" + "z" * 4000

            folder = self.root / str(index)
            folder.mkdir()
            with mock.patch.object(gate.subprocess, "run", Runner(answer)):
                with self.assertRaises(RuntimeError) as caught:
                    gate.build_consent_sender(folder)
            self.assertEqual(
                str(caught.exception), "The owned AppleEvent sender did not compile: " + "z" * 4000
            )

    def test_boundary_send_binds_the_exact_child_before_and_after(self):
        sender = self.root / "sender"
        runner = Runner(lambda a: (3, "o" * 4001, "e" * 4001))
        with (
            mock.patch.object(gate, "processes", return_value=[9]),
            mock.patch.object(gate.subprocess, "run", runner),
        ):
            receipt = gate.observe_consent_boundary(sender, 9, Path("/c"))
        self.assertEqual(
            receipt,
            {
                "schema_version": 1,
                "contract": "hs.appleevent.consent-boundary",
                "mode": "consent-required",
                "pid": 9,
                "executable": gate.INSTALLED_EXECUTABLE,
                "exit_status": 3,
                "stdout": "o" * 4000,
                "stderr": "e" * 4000,
            },
        )
        arguments, options = runner.calls[0]
        self.assertEqual(arguments[:2], [str(sender), "9"])
        self.assertEqual(arguments[3], "consent-required")
        self.assertEqual(
            options, {"cwd": str(self.root), "capture_output": True, "text": True, "timeout": 30}
        )

    def test_boundary_send_refuses_a_foreign_or_changed_target(self):
        for answers, sends, reason in (
            ([[8]], 0, "exact live runtime"),
            ([[9, 10]], 0, "exact live runtime"),
            ([[9], []], 1, "changed during the send"),
        ):
            runner = Runner()
            with (
                mock.patch.object(gate, "processes", side_effect=answers),
                mock.patch.object(gate.subprocess, "run", runner),
                self.assertRaisesRegex(RuntimeError, reason),
            ):
                gate.observe_consent_boundary(self.root / "s", 9, Path("/c"))
            self.assertEqual(len(runner.calls), sends)

    def test_feature_proof_needs_retirement_and_restoration(self):
        self.assertIsNone(gate.feature_proof(None))
        self.assertIsNone(gate.feature_proof({"measurement": 1}))
        for retired, restored, expected in (
            (True, True, True),
            (True, False, False),
            (False, True, False),
            (1, True, False),
            (True, 1, False),
        ):
            summary = {
                "measurement": {"k": 1},
                "process_retired": retired,
                "preference_restored": restored,
            }
            self.assertEqual(gate.feature_proof(summary), {"k": 1, "preference_restored": expected})
            self.assertEqual(summary["measurement"], {"k": 1})

    def test_features_refuse_an_unsettled_preference_or_a_live_owner(self):
        refusal = "Managed launch owner debt refuses the native startup bootstrap"
        for settled, alive in ((False, []), (True, [3])):
            with (
                mock.patch.object(gate, "processes", return_value=alive),
                mock.patch.object(gate, "NativeStartupBootstrap") as owner,
                mock.patch.object(gate, "bounded_refusal", str),
            ):
                results = gate.qualify_native_features(
                    "a", "o", "karabiner_config", ("x",), settled
                )
            owner.assert_not_called()
            self.assertEqual(
                results,
                {"native_startup_bootstrap_error": refusal, "native_script_scope_error": refusal},
            )

    def test_matrix_line_is_compact(self):
        with mock.patch.dict(gate.PROFILES, {"ci": ("a", "b")}):
            self.assertEqual(gate.matrix_line("ci"), 'scenarios=["a","b"]')

    def test_annotations_escape_workflow_command_characters(self):
        self.assertEqual(
            gate.failure_annotations("s%\n", ["a%\r\n"]),
            ["::error::macOS launch gate [s%25%0A] failed", "::error::a%25%0D%0A"],
        )

    def test_matrix_mode_refuses_every_launch_argument(self):
        for extra in (["a"], ["--seed-tag", "t"], ["--qualification-receipt", "r"]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                gate.parse_arguments(["--print-matrix", "ci", *extra])
        self.assertEqual(gate.parse_arguments(["a", "o", "clean"]).seed_tag, "")

    def test_main_prints_the_matrix_without_launching(self):
        stream = io.StringIO()
        with contextlib.redirect_stdout(stream), mock.patch.object(gate, "run") as run:
            self.assertEqual(gate.main(["--print-matrix", "release"]), 0)
        run.assert_not_called()
        self.assertEqual(stream.getvalue(), gate.matrix_line("release") + "\n")

    def test_main_refuses_a_non_disposable_host(self):
        for platform, ci in (("linux", "true"), ("darwin", "1")):
            with (
                mock.patch.object(gate.sys, "platform", platform),
                mock.patch.dict(os.environ, {"GITHUB_ACTIONS": ci}),
                mock.patch.object(gate, "run") as run,
                self.assertRaisesRegex(RuntimeError, "disposable macOS runner"),
            ):
                gate.main(["a", str(self.root / "o"), "clean"])
            run.assert_not_called()
            self.assertFalse((self.root / "o").exists())

    def main(self, report, output):
        stream = io.StringIO()
        with (
            mock.patch.object(gate.sys, "platform", "darwin"),
            mock.patch.dict(os.environ, {"GITHUB_ACTIONS": "true"}),
            mock.patch.object(gate, "run", return_value=report) as run,
            mock.patch.object(gate, "print_tails") as tails,
            contextlib.redirect_stdout(stream),
        ):
            status = gate.main(
                ["app", str(output), "clean", "--seed-tag", "t", "--qualification-receipt", "q"]
            )
        return status, run, tails, stream.getvalue()

    def test_main_passes_arguments_and_reports_a_pass(self):
        report = {"failures": [], "machine": "arm64", "quit_seconds": 2.5}
        status, run, tails, text = self.main(report, self.root / "a/b")
        self.assertEqual(status, 0)
        run.assert_called_once_with(Path("app").resolve(), (self.root / "a/b"), "clean", "t", "q")
        tails.assert_not_called()
        self.assertEqual(text, "macOS launch gate [clean] passed on arm64; quit in 2.5 s\n")
        self.assertEqual(
            (self.root / "a/b/result.json").read_text(), json.dumps(report, indent=2) + "\n"
        )
        with self.assertRaises(FileExistsError):
            self.main(report, self.root / "a/b")


if __name__ == "__main__":
    unittest.main()
