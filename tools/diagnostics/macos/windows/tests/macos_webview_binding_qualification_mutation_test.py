#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_webview_binding_qualification_mutation_test.py
"""Qualify both WebView receipts against a fake owned observation."""

import json
import shutil
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

import macos_action_picker_pool_mutation_test as pool
from macos_webview_binding_mutation_test import (
    DIAGNOSTICS,
    REVISION,
    STDERR_LINES,
    Base,
    binding,
    breadcrumb,
    product,
    raw,
    retirement,
)


class Qualification(Base):
    """Both qualifications against a fake owned observation."""

    def setUp(self):
        super().setUp()
        self.repo = self.root / "repo"
        self.destinations = []

    def prepare(self):
        for name in ("scratch", "output"):
            shutil.rmtree(self.root / name, ignore_errors=True)
            (self.root / name).mkdir()

    def observed(self, executable, config, destination, operation, native, during=None, after=None):
        work = config.parent
        settings = json.loads((work / "webview-config.json").read_bytes())
        is_raw = destination.name == "webview-raw-delete"
        stderr = "\n".join(breadcrumb(body) for body in STDERR_LINES) if is_raw else ""
        self.logs(destination, stderr)
        self.calls = (executable, config, destination, native, settings)
        if during:
            during(work, destination)
        value = (raw if is_raw else product)(settings["nonce"])
        (destination / "result.json").write_text(json.dumps(value))
        group = SimpleNamespace(process=SimpleNamespace(pid=711), observe_exit=lambda: None)
        with mock.patch.object(binding, "time", pool.Clock()):
            outcome = operation(group)
        receipt = {**retirement(), **outcome}
        if after:
            after(receipt, work, destination)
        return receipt

    def qualify(self, function, observe=None, unchanged=None, revision=None):
        self.prepare()
        with mock.patch.object(binding, "revision", revision or (lambda _: REVISION)):
            return function(
                self.repo,
                "engine",
                self.root / "scratch",
                self.root / "output",
                "1.1.1",
                unchanged or (lambda: None),
                observe or self.observed,
                "native",
            )

    def supervisor(self, folder):
        return json.loads((self.root / "output" / folder / "supervisor.json").read_bytes())

    def both(self):
        return (
            (
                binding.qualify_product,
                "webview-binding",
                "macos_webview_binding.lua",
                "Native binding",
            ),
            (
                binding.qualify_raw,
                "webview-raw-delete",
                "macos_webview_raw_delete.lua",
                "Raw native",
            ),
        )

    def test_published_payload_config_and_receipt(self):
        for function, folder, script, _ in self.both():
            receipt = self.qualify(function)
            work, destination = self.root / "scratch" / folder, self.root / "output" / folder
            executable, config, seen, native, settings = self.calls
            self.assertEqual(
                (executable, config, seen, native),
                ("engine", work / script, destination, "native"),
            )
            self.assertEqual(
                config.read_bytes(), (DIAGNOSTICS / "macos/windows" / script).read_bytes()
            )
            for directory in (work, destination):
                self.assertEqual(directory.stat().st_mode & 0o777, 0o700)
            nonce = settings.pop("nonce")
            self.assertRegex(nonce, "^[0-9a-f]{32}$")
            expected = {
                "expected_version": "1.1.1",
                "source_revision": REVISION,
                "output_dir": str(destination),
            }
            if folder == "webview-binding":
                expected["production_root"] = str(
                    self.repo / rel("ergoptia.macos").removesuffix("/macos")
                )
                expected["webview_result_path"] = str(
                    self.repo / rel("ergoptia.macos", "core/ui/adapters/webview_result.lua")
                )
            self.assertEqual(settings, expected)
            self.assertEqual(receipt, self.supervisor(folder))
            self.assertEqual(receipt["source_revision"], REVISION)
            self.assertNotIn("qualification_error", receipt)
            self.assertNotIn("log_admission_error", receipt)
            if folder == "webview-binding":
                self.assertEqual(receipt["status"], "ok")
                self.assertEqual(receipt["native_log_errors"], [])
                self.assertEqual(
                    receipt["ucc_userdata_gc"], "unmeasured; controllers deliberately retained"
                )
            else:
                self.assertEqual(receipt["status"], "expected_native_failure")
                self.assertEqual(
                    receipt["expected_failure"], "pinned deleteOnClose C stack overflow"
                )
                self.assertEqual(len(receipt["native_log_errors"]), 2)
                self.assertEqual(
                    receipt["ucc_userdata_gc"], "unmeasured; no controller constructed"
                )

    def failed(self, function, folder, message, **options):
        with self.assertRaises(BaseException) as caught:
            self.qualify(function, **options)
        if message is not None:
            self.assertRegex(str(caught.exception), message)
        receipt = self.supervisor(folder)
        self.assertEqual(receipt["status"], "error")
        self.assertEqual(
            receipt["qualification_error"],
            str(caught.exception) or type(caught.exception).__name__,
        )
        return receipt

    def hooked(self, **hooks):
        return lambda *arguments: self.observed(*arguments, **hooks)

    def test_retirement_facts_are_each_required(self):
        owner = (
            {"closed": 1},
            {"reservation_lost": None},
            {"live_group_members": [9]},
            {"worker_pid": True, "group_id": True},
            {"worker_pid": 0, "group_id": 0},
            {"group_id": 712},
            {"group_id": 711.0},
            {"worker_pid": 711.0},
        )
        for function, folder, _, label in self.both():
            suffix = (
                "owner retirement is incomplete"
                if folder == "webview-binding"
                else "retirement is incomplete"
            )
            incomplete = f"^{label} {suffix}$"
            for change in owner:
                after = lambda receipt, *_, change=change: receipt["native_owner"].update(change)
                with self.subTest(label=label, change=change):
                    self.failed(function, folder, incomplete, observe=self.hooked(after=after))
            gone = lambda receipt, *_: receipt.update(native_owner=None)
            self.failed(function, folder, incomplete, observe=self.hooked(after=gone))
            # PID 1 is a complete retirement; the receipt of child 711 then differs.
            first = lambda receipt, *_: receipt["native_owner"].update(worker_pid=1, group_id=1)
            self.failed(function, folder, "differ", observe=self.hooked(after=first))

    def test_observation_facts_are_each_required(self):
        cases = (
            (0, {"status": "error"}, "observation or owner retirement failed"),
            (0, {"native_execution": "no"}, "observation is incomplete"),
            (0, {"native_process_observed": 1}, "observation is incomplete"),
            (0, {"operation_error": ""}, "observation is incomplete"),
            (0, {"cleanup_errors": ["x"]}, "observation is incomplete"),
            (1, {"status": "error"}, "observation or retirement failed"),
            (1, {"operation_error": ""}, "observation or retirement failed"),
            (1, {"cleanup_errors": ["x"]}, "observation or retirement failed"),
            (1, {"native_execution": "no"}, "observation is incomplete"),
            (1, {"native_process_observed": 1}, "observation is incomplete"),
        )
        for index, change, message in cases:
            function, folder, _, label = self.both()[index]
            after = lambda receipt, *_: receipt.update(change)
            with self.subTest(label=label, change=change):
                self.failed(
                    function, folder, f"^{label} {message}$", observe=self.hooked(after=after)
                )

    def test_result_of_another_child_is_refused(self):
        for function, folder, _, _ in self.both():

            def after(receipt, *_):
                receipt["native_owner"].update(worker_pid=712, group_id=712)

            self.failed(function, folder, "differ", observe=self.hooked(after=after))

    def test_drift_is_refused(self):
        for function, folder, script, label in self.both():
            revisions = iter([REVISION] + ["c" * 40] * 9)
            self.failed(
                function,
                folder,
                f"^{label} source revision changed$",
                revision=lambda _: next(revisions),
            )

            def rewrite(work, _):
                (work / script).write_text("changed")

            def redirect(work, _):
                (work / script).rename(work / "moved")
                (work / script).symlink_to(work / "moved")

            def settings(work, _):
                (work / "webview-config.json").write_text("{}")

            for during in (rewrite, redirect, settings):
                self.failed(
                    function,
                    folder,
                    f"^{label} payload changed$",
                    observe=self.hooked(during=during),
                )
            late = lambda _r, work, _d: rewrite(work, None)
            self.failed(
                function, folder, f"^{label} payload changed$", observe=self.hooked(after=late)
            )

    def test_late_log_errors_are_refused(self):
        for function, folder, _, _ in self.both():

            def after(_receipt, _work, destination):
                (destination / "launch.stdout").write_text("exception")

            receipt = self.failed(function, folder, None, observe=self.hooked(after=after))
            self.assertIn("log_admission_error", receipt)

    def test_an_interruption_without_text_is_named_by_type(self):
        def interrupted(*_):
            raise KeyboardInterrupt

        for function, folder, _, _ in self.both():
            receipt = self.failed(function, folder, None, observe=interrupted)
            self.assertEqual(receipt["qualification_error"], "KeyboardInterrupt")
            # The retained receipt names its source even when nothing was observed.
            self.assertEqual(receipt["source_revision"], REVISION)
            self.assertIn("unmeasured; ", receipt["ucc_userdata_gc"])
            self.assertEqual(
                receipt["log_admission_error"], "Native runtime log unavailable: launch.stdout"
            )

    def test_errors_appearing_at_the_very_end_refuse(self):
        for (function, folder, _, _), final, extra in zip(
            self.both(),
            ("Native binding final log admission failed", "Raw native final classification failed"),
            ("Native runtime error during final collection: [", "Raw native control "),
        ):
            calls = []

            def unchanged():
                calls.append(1)
                # Four calls: before launch, twice in supervision, once after it.
                if len(calls) == 4:
                    (self.root / "output" / folder / "launch.stdout").write_text("error")

            with self.assertRaisesRegex(ValueError, "^" + final + "$"):
                self.qualify(function, unchanged=unchanged)
            receipt = self.supervisor(folder)
            self.assertEqual(receipt["status"], "error")
            self.assertTrue(receipt["log_admission_error"].startswith(extra))

    def test_raw_source_copy_must_match(self):
        with mock.patch.object(
            binding.shutil, "copyfile", lambda _s, target: target.write_bytes(b"")
        ):
            with self.assertRaisesRegex(ValueError, "^Raw native source copy differs$"):
                self.qualify(binding.qualify_raw)

    def test_qualify_attaches_the_control_to_the_product_receipt(self):
        receipt = self.qualify(binding.qualify)
        self.assertEqual(receipt["status"], "ok")
        self.assertEqual(receipt["result"]["contract"], "native.webview-binding")
        self.assertEqual(receipt["raw_negative_control"]["status"], "expected_native_failure")
        self.assertEqual(receipt["raw_negative_control"], self.supervisor("webview-raw-delete"))


if __name__ == "__main__":
    unittest.main()
