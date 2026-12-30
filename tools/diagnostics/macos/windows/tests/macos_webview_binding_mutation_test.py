#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_webview_binding_mutation_test.py
"""Pin the product and raw-control receipts of the WebView binding receiver.

Both receipts are written out literally, the runtime logs are temporary files
and the owned observation is a fake that only runs the real supervision.
"""

import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
import macos_action_picker_pool_mutation_test as pool

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))


binding = pool.load("macos_webview_binding")

NONCE, REVISION = "n" * 32, "a" * 40
STDERR_LINES = (
    "hs.webview:error invoking _gc for deleteOnClose:C stack overflow",
    "logForLuaSkin: error, state ERRRUN: C stack overflow",
)


def breadcrumb(body, pid=711):
    return f"2026-01-01 10:00:00 Hammerspoon[{pid}:55] BREADCRUMB: {body}"


def facts(names, **measured):
    """Boolean facts named in one line each, plus the measured ones."""
    return {**dict.fromkeys(names.split(), True), **measured}


def product(nonce=NONCE):
    identity = {"explicit": 11, "user": 12, "host_pid": 711}
    closing = "visible_before native_auto_delete_disabled userdata_consumed"
    features = {
        "explicit_product_close": facts(
            closing + " runloop_continued sibling_survived", exact_close_count=1
        ),
        "user_product_close": facts(
            closing + " native_close_button_requested", exact_close_count=1
        ),
        "callback_release": facts("held_before_detach collected_after_detach detach_acknowledged"),
        "message_identity": facts(
            "rebound_b_callback b_after_a_gc_source_exact b_after_a_gc_accepted "
            "b_after_a_gc_evaluated initial_a_exact current_b_exact stale_a_rejected "
            "current_b_accepted a_close_preserved_b",
            a_closes=1,
            b_closes=1,
        ),
    }
    return {
        "status": "ok",
        "schema_version": 3,
        "contract": "native.webview-binding",
        "nonce": nonce,
        "pid": 711,
        "version": "1.1.1",
        "source_revision": REVISION,
        "runtime": "native Hammerspoon",
        "scope": "production ui.ui_builder.show_webview; native WebView/UCC bindings",
        "window_identity": identity,
        "ucc_userdata_gc": "unmeasured; controllers deliberately retained",
        "features": features,
        "cleanup": facts("windows_consumed callbacks_detached timers_stopped console_checked"),
    }


def raw(nonce=NONCE):
    features = facts(
        "visible_before native_opt_in userdata_consumed runloop_continued", close_callback_count=1
    )
    return {
        "schema_version": 1,
        "contract": "native.webview-raw-delete",
        "status": "observed",
        "nonce": nonce,
        "source_revision": REVISION,
        "pid": 711,
        "version": "1.1.1",
        "runtime": "native Hammerspoon",
        "features": features,
        "cleanup": facts("windows_consumed timers_stopped"),
        "ucc_userdata_gc": "unmeasured; no controller constructed",
    }


def retirement():
    return {
        "status": "ok",
        "native_execution": "executed",
        "native_process_observed": True,
        "operation_error": None,
        "cleanup_errors": [],
        "native_owner": {
            "closed": True,
            "reservation_lost": False,
            "live_group_members": [],
            "worker_pid": 711,
            "group_id": 711,
        },
    }


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def logs(self, folder=None, stderr=""):
        folder = folder or self.root
        (folder / "launch.stdout").write_text("errors_total=0\n", encoding="utf-8")
        (folder / "launch.stderr").write_text(stderr, encoding="utf-8")

    def refused(self, message, action):
        with self.assertRaises(ValueError) as caught:
            action()
        self.assertEqual(str(caught.exception), message)


class Logs(Base):
    def test_revision_is_the_exact_head(self):
        with mock.patch.object(binding.subprocess, "run") as run:
            run.return_value = SimpleNamespace(stdout=REVISION + "\n")
            self.assertEqual(binding.revision(Path("/r")), REVISION)
            run.assert_called_once_with(
                ["git", "-C", "/r", "rev-parse", "HEAD"],
                capture_output=True,
                text=True,
                timeout=10,
                check=True,
            )
            for value in ("a" * 39, "a" * 41, "A" * 40, "g" * 40):
                run.return_value = SimpleNamespace(stdout=value)
                self.refused("Source revision is not exact", lambda: binding.revision("/r"))

    def test_errors_are_located_by_source_and_line(self):
        words = (
            "an ERROR",
            "exception",
            "ERRRUN",
            "assertion failure",
            "C stack overflow",
            "NOREF/REFNIL",
        )
        self.logs(stderr="fine\n" + "\n".join(words))
        self.assertEqual(
            binding.native_errors(self.root),
            [
                {"source": "launch.stderr", "line": n, "text": text}
                for n, text in enumerate(words, 2)
            ],
        )
        with self.assertRaisesRegex(ValueError, "^Native runtime error: \\[\\{'source'"):
            binding.require_clean_native_logs(self.root)

    def test_both_logs_must_be_bounded_regular_files(self):
        self.logs()
        binding.require_clean_native_logs(self.root)
        for name in ("launch.stdout", "launch.stderr"):
            path = self.root / name
            path.write_bytes(b"a" * (1024 * 1024))
            binding.native_errors(self.root)
            path.write_bytes(b"a" * (1024 * 1024 + 1))
            self.refused(
                "Native runtime log exceeds its bound: " + name,
                lambda: binding.native_errors(self.root),
            )
            path.unlink()
            missing = "Native runtime log unavailable: " + name
            self.refused(missing, lambda: binding.native_errors(self.root))
            (self.root / "other").write_text("")
            path.symlink_to(self.root / "other")
            self.refused(missing, lambda: binding.native_errors(self.root))
            path.unlink()
            path.write_text("")

    def test_exact_compares_types_and_keys(self):
        self.assertTrue(binding.exact({"a": {"b": 1}}, {"a": {"b": 1}}))
        for actual, wanted in (
            (True, 1),
            (1.0, 1),
            ({"a": 1, "b": 1}, {"a": 1}),
            ({}, {"a": 1}),
            (2, 1),
        ):
            self.assertIs(binding.exact(actual, wanted), False, (actual, wanted))


class Receipts(Base):
    def validate(self, value, pid=711):
        binding.validate(value, pid, "1.1.1", NONCE, REVISION)

    def test_product_receipt(self):
        self.validate(product())
        self.refused("Native binding receipt is not an object", lambda: self.validate([]))
        value = product()
        value.update(status="no", error="boom")
        self.refused("Native binding failed: boom", lambda: self.validate(value))
        identities = (
            None,
            {"explicit": 11, "user": 12},
            {"explicit": True, "user": 12, "host_pid": 711},
            {"explicit": 0, "user": 12, "host_pid": 711},
            {"explicit": 11, "user": True, "host_pid": 711},
            {"explicit": 11, "user": 0, "host_pid": 711},
            {"explicit": 11, "user": 11, "host_pid": 711},
            {"explicit": 11, "user": 12, "host_pid": 711.0},
            {"explicit": 11, "user": 12, "host_pid": 712},
        )
        for identity in identities:
            value = product()
            value["window_identity"] = identity
            self.refused("Native binding window identities differ", lambda: self.validate(value))
        small = product()
        small["window_identity"].update(explicit=1, user=2)
        self.validate(small)
        small["window_identity"].update(explicit=2, user=1)
        self.validate(small)
        differs = "Native binding receipt identities, measurements or schema differ"
        for key in product():
            if key in ("status", "window_identity"):
                continue
            value = product()
            value[key] = [value[key]]
            with self.subTest(key=key):
                self.refused(differs, lambda: self.validate(value))
        for group, facts in product()["features"].items():
            for name in facts:
                value = product()
                value["features"][group][name] = None
                self.refused(differs, lambda: self.validate(value))
        for name in product()["cleanup"]:
            value = product()
            value["cleanup"][name] = False
            self.refused(differs, lambda: self.validate(value))
        value = product()
        value["extra"] = 1
        self.refused(differs, lambda: self.validate(value))

    def test_raw_receipt(self):
        binding.validate_raw(raw(), 711, "1.1.1", NONCE, REVISION)
        message = "Raw native control identities, observation or schema differ"
        for key in raw():
            value = raw()
            value[key] = [value[key]]
            with self.subTest(key=key):
                self.refused(
                    message,
                    lambda: binding.validate_raw(value, 711, "1.1.1", NONCE, REVISION),
                )
        for group in ("features", "cleanup"):
            for name in raw()[group]:
                value = raw()
                value[group][name] = None
                self.refused(
                    message,
                    lambda: binding.validate_raw(value, 711, "1.1.1", NONCE, REVISION),
                )

    def test_only_the_two_pinned_lines_are_the_known_failure(self):
        def errors(*texts, source="launch.stderr"):
            return [{"source": source, "line": 1, "text": text} for text in texts]

        first, second = (breadcrumb(body) for body in STDERR_LINES)
        binding.known_raw_failure(errors(second, first), 711)
        foreign = "Raw native control reported a foreign or unknown failure: "
        other = "Raw native control did not reproduce only the pinned failure: "
        for case, prefix in (
            (errors(first, second, source="launch.stdout"), foreign),
            (errors(breadcrumb(STDERR_LINES[0], pid=712), second), foreign),
            (errors(STDERR_LINES[0], second), foreign),
            (errors(first), other),
            (errors(first, first), other),
            (errors(first, second, second), other),
            (errors(first, breadcrumb("something error")), other),
        ):
            self.refused(prefix + str(case), lambda: binding.known_raw_failure(case, 711))


class Supervision(Base):
    def group(self, exits=()):
        answers = list(exits)
        return SimpleNamespace(
            process=SimpleNamespace(pid=711),
            observe_exit=lambda: answers.pop(0) if answers else None,
        )

    def publish(self, value, size=None, folder=None):
        text = json.dumps(value)
        if size:
            text = text.ljust(size)
        ((folder or self.root) / "result.json").write_text(text, encoding="utf-8")

    def run_supervision(self, function, group=None, unchanged=None, clock=None):
        with mock.patch.object(binding, "time", clock or pool.Clock()):
            return function(
                group or self.group(),
                self.root,
                "1.1.1",
                NONCE,
                REVISION,
                unchanged or (lambda: None),
            )

    def cases(self):
        yield (
            binding.supervise,
            product(),
            "",
            {
                "exited": "Native binding child exited before observation",
                "after": "Native binding child exited after its receipt",
                "redirected": "Redirected native binding result refused",
                "bound": "Native binding result exceeds its bound",
                "changed": "Native binding result changed after observation",
                "deadline": "Native binding observation exceeded its deadline",
                "dirty": "Native runtime error: ",
            },
        )
        stderr = "\n".join(breadcrumb(body) for body in STDERR_LINES)
        yield (
            binding.supervise_raw,
            raw(),
            stderr,
            {
                "exited": "Raw native child exited before observation",
                "after": "Raw native child exited after its receipt",
                "redirected": "Raw native result refused",
                "bound": "Raw native result refused",
                "changed": "Raw native receipt changed",
                "deadline": "Raw native observation exceeded its deadline",
                "dirty": "Raw native control ",
            },
        )

    def test_receipt_survives_a_second_interval(self):
        for function, value, stderr, _ in self.cases():
            self.logs(stderr=stderr)
            self.publish(value, size=32768)
            steps, clock = [], pool.Clock()
            outcome = self.run_supervision(
                function, unchanged=lambda: steps.append(len(clock.naps)), clock=clock
            )
            self.assertEqual(
                outcome,
                {
                    "native_execution": "executed",
                    "native_process_observed": True,
                    "result": value,
                },
            )
            self.assertEqual((clock.naps, steps), ([0.5], [0, 1]))
            (self.root / "result.json").unlink()
            clock = pool.Clock(lambda count: count == 2 and self.publish(value))
            self.run_supervision(function, clock=clock)
            self.assertEqual(clock.naps, [0.05, 0.05, 0.5])
            (self.root / "result.json").unlink()

    def test_refusals(self):
        path = self.root / "result.json"
        for function, value, stderr, messages in self.cases():
            run = self.run_supervision
            self.logs(stderr=stderr)
            clock = pool.Clock()
            readings = []
            clock.monotonic = lambda: (readings.append(clock.now), clock.now)[1]
            clock.sleep = lambda _: setattr(clock, "now", clock.now + 59.5)
            self.refused(messages["deadline"], lambda: run(function, clock=clock))
            # The default deadline is 60 s: 59.5 s still waits, 119 s does not.
            self.assertEqual(readings, [100.0, 100.0, 159.5, 219.0])
            self.publish(value)
            self.refused(messages["exited"], lambda: run(function, self.group([0])))
            self.refused(messages["after"], lambda: run(function, self.group([None, 0])))
            self.publish(value, size=32769)
            self.refused(messages["bound"], lambda: run(function))
            self.publish(value)
            path.rename(self.root / "moved")
            path.symlink_to(self.root / "moved")
            self.refused(messages["redirected"], lambda: run(function))
            path.unlink()

            def appended(_):
                path.write_bytes(path.read_bytes() + b"\n")

            def linked(_):
                path.rename(self.root / "moved")
                path.symlink_to(self.root / "moved")

            for change in (appended, linked):
                self.publish(value)
                self.refused(messages["changed"], lambda: run(function, clock=pool.Clock(change)))
                path.unlink()
            self.publish(value)
            late = pool.Clock(lambda _: (self.root / "launch.stdout").write_text("error"))
            with self.assertRaisesRegex(ValueError, "^" + messages["dirty"]):
                run(function, clock=late)
            self.logs(stderr=stderr)
            (self.root / "launch.stdout").write_text("error")
            with self.assertRaisesRegex(ValueError, "^" + messages["dirty"]):
                run(function)
            # A dirty log refuses on first sight, before the second interval.
            clock = pool.Clock()
            with self.assertRaisesRegex(ValueError, "^" + messages["dirty"]):
                run(function, clock=clock)
            self.assertEqual(clock.naps, [])
            path.unlink()


if __name__ == "__main__":
    unittest.main()
