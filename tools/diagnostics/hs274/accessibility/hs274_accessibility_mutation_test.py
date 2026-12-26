"""Drive each approval branch with scripted native responses and pin its receipts."""

from contextlib import contextmanager
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_accessibility as accessibility

OPEN = [
    "/usr/bin/open",
    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
]


def answer(stdout, code=0, stderr="e"):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


def receipt(response):
    return {"exit": response.returncode, "stdout": response.stdout, "stderr": response.stderr}


def script(body):
    return ["/usr/bin/osascript", "-e", body]


class ApprovalMutationTests(unittest.TestCase):
    def approve(self, *responses):
        self.report, self.calls, self.events, self.stages = {}, [], [], []
        pending = list(responses)

        def run(command, **options):
            self.calls.append((command, options))
            response = pending.pop(0)
            if isinstance(response, BaseException):
                raise response
            return response

        @contextmanager
        def authenticate(report):
            self.events.append("authenticate")
            self.stages.append(report["hammerspoon_accessibility"]["stage"])
            yield
            self.events.append("retired")

        def select(app, report):
            self.stages.append(report["hammerspoon_accessibility"]["stage"])
            self.events.append(("select", app))

        def retain(report, app):
            self.events.append(("retain", app))

        with (
            patch.object(accessibility.subprocess, "run", run),
            patch.object(accessibility, "authenticate_accessibility", authenticate),
            patch.object(accessibility, "select_application", select),
            patch.object(accessibility, "retain_failure", retain),
            patch.object(accessibility.time, "sleep", self.events.append),
        ):
            accessibility.approve_accessibility(self.report, "app")
        return self.report["hammerspoon_accessibility"]

    def refused(self, *responses):
        with self.assertRaisesRegex(
            RuntimeError, "^Normal Hammerspoon accessibility approval was not confirmed$"
        ):
            self.approve(*responses)
        self.assertEqual(self.events[-1], ("retain", "app"))
        return self.report["hammerspoon_accessibility"]

    def test_already_enabled(self):
        preparation, final = answer("no_sheet\n"), answer("enabled\n")
        state = self.approve(preparation, answer(""), final)
        self.assertEqual(state, dict(receipt(final), stage="approval"))
        self.assertEqual(self.report["hammerspoon_settings_preparation"], receipt(preparation))
        self.assertEqual(
            [command for command, _ in self.calls],
            [script(accessibility.PREPARE_SCRIPT), OPEN, script(accessibility.SCRIPT)],
        )
        captured = {"capture_output": True, "text": True}
        self.assertEqual(
            [options for _, options in self.calls],
            [
                dict(captured, timeout=10),
                dict(captured, timeout=5, check=True),
                dict(captured, timeout=15),
            ],
        )
        self.assertEqual(self.events, [])
        self.assertEqual(
            set(self.report),
            {"hammerspoon_accessibility", "hammerspoon_settings_preparation"},
        )

    def test_dismissed_sheet_is_accepted(self):
        self.assertEqual(
            self.approve(answer("dismissed"), answer(""), answer("enabled"))["stage"], "approval"
        )

    def test_unconfirmed_preparation(self):
        for response in (answer("no_sheet", 1), answer("open")):
            with self.subTest(response):
                with self.assertRaisesRegex(
                    RuntimeError, "^Owned settings preparation was not confirmed$"
                ):
                    self.approve(response)
                self.assertEqual(len(self.calls), 1)
                self.assertEqual(
                    self.report["hammerspoon_accessibility"], {"stage": "prepare_settings"}
                )

    def test_requested_permission_is_authenticated_and_reread(self):
        request, final = answer("permission_requested"), answer("enabled")
        state = self.approve(answer("no_sheet"), answer(""), request, final)
        self.assertEqual(state, dict(receipt(final), stage="verify_permission"))
        self.assertEqual(self.report["hammerspoon_accessibility_request"], receipt(request))
        self.assertEqual(self.events, ["authenticate", "retired"])
        self.assertEqual(self.calls[-1][0], script(accessibility.SCRIPT))
        self.assertEqual(self.calls[-1][1], {"capture_output": True, "text": True, "timeout": 15})
        self.assertEqual(self.stages, ["authenticate_existing"])

    def test_missing_application_is_added_then_verified(self):
        listing, added = answer("missing_application"), answer("addition_sheet_observed")
        missing, final = answer("missing_application"), answer("enabled")
        state = self.approve(answer("no_sheet"), answer(""), listing, added, missing, final)
        self.assertEqual(state, dict(receipt(final), stage="verify_permission"))
        self.assertEqual(self.report["hammerspoon_accessibility_listing"], receipt(listing))
        self.assertEqual(self.report["hammerspoon_accessibility_addition"], receipt(added))
        self.assertEqual(
            self.report["hammerspoon_accessibility_admission"],
            [receipt(missing), receipt(final)],
        )
        self.assertEqual(self.events, ["authenticate", ("select", "app"), 0.1, "retired"])
        self.assertEqual(self.stages, ["authenticate", "select_application"])
        self.assertEqual(self.calls[3][0], script(accessibility.ADD_SCRIPT))
        self.assertEqual(self.calls[3][1], {"capture_output": True, "text": True, "timeout": 10})
        self.assertEqual(self.calls[4][0], script(accessibility.SCRIPT))
        self.assertEqual(self.calls[4][1], {"capture_output": True, "text": True, "timeout": 15})

    def test_admission_stops_after_three_readings(self):
        missing = answer("missing_application")
        state = self.refused(
            answer("no_sheet"),
            answer(""),
            missing,
            answer("addition_sheet_observed"),
            missing,
            missing,
            missing,
        )
        self.assertEqual(state["stage"], "verify_permission")
        self.assertEqual(len(self.report["hammerspoon_accessibility_admission"]), 3)
        self.assertEqual(self.events[2:4], [0.1, 0.1])
        self.assertEqual(self.events[4], "retired")

    def test_failed_reading_is_not_retried(self):
        self.refused(
            answer("no_sheet"),
            answer(""),
            answer("missing_application"),
            answer("addition_sheet_observed"),
            answer("missing_application", 1),
        )
        self.assertEqual(len(self.report["hammerspoon_accessibility_admission"]), 1)

    def test_failed_listing_or_addition_is_not_advanced(self):
        state = self.refused(answer("no_sheet"), answer(""), answer("missing_application", 1))
        self.assertEqual(state["stage"], "approval")
        self.assertNotIn("hammerspoon_accessibility_listing", self.report)
        for addition in (answer("addition_sheet_observed", 1), answer("other")):
            with self.subTest(addition):
                state = self.refused(
                    answer("no_sheet"), answer(""), answer("missing_application"), addition
                )
                self.assertEqual(state["stage"], "add_application")
                self.assertNotIn("hammerspoon_accessibility_addition", self.report)
        self.assertEqual(self.events, [("retain", "app")])

    def test_failed_request_or_verdict(self):
        state = self.refused(answer("no_sheet"), answer(""), answer("permission_requested", 1))
        self.assertNotIn("hammerspoon_accessibility_request", self.report)
        self.assertEqual(state["stage"], "approval")
        self.refused(answer("no_sheet"), answer(""), answer("enabled", 1))

    def test_native_failures_are_receipted(self):
        error = subprocess.TimeoutExpired("x", 1, output=b"o\xff", stderr="t")
        with self.assertRaises(subprocess.TimeoutExpired):
            self.approve(error)
        self.assertEqual(
            self.report["hammerspoon_accessibility"],
            {
                "stage": "prepare_settings",
                "exit": None,
                "timed_out": True,
                "stdout": "o�",
                "stderr": "t",
            },
        )
        error = subprocess.CalledProcessError(4, "open", output="o", stderr=b"s")
        with self.assertRaises(subprocess.CalledProcessError):
            self.approve(answer("no_sheet"), error)
        self.assertEqual(
            self.report["hammerspoon_accessibility"],
            {"stage": "open_settings", "exit": 4, "timed_out": False, "stdout": "o", "stderr": "s"},
        )


if __name__ == "__main__":
    unittest.main()
