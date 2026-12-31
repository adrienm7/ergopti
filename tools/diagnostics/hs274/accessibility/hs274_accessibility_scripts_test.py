# tools/diagnostics/hs274/accessibility/hs274_accessibility_scripts_test.py
"""Each step hands osascript a script that can act; an inert one is never admitted."""

from contextlib import contextmanager
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_accessibility as accessibility
import hs274_accessibility_auth as authentication
import hs274_accessibility_picker as picker
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "target"))
import hs274_hammerspoon_registration as registration

# What each script has to drive to get its answer, in the order a first approval runs.
CONTRACTS = (
    (("org.pqrs.Karabiner-DriverKit-VirtualHIDDevice", "System Settings"), "no_sheet"),
    (("Hammerspoon", "AXCheckBox", "System Settings"), "missing_application"),
    (("AXButton", "addition did not open a sheet"), "addition_sheet_observed"),
    (("Hammerspoon", "AXCheckBox", "System Settings"), "enabled"),
)


class Interpreter:
    """Answer a script only when it drives what the step needs; else say nothing."""

    def __init__(self, contracts):
        self.contracts = list(contracts)

    def __call__(self, command, **options):
        if command[0] != "/usr/bin/osascript":
            return SimpleNamespace(returncode=0, stdout="", stderr="")
        needed, answer = self.contracts.pop(0)
        answered = all(part in command[2] for part in needed)
        return SimpleNamespace(returncode=0, stdout=answer if answered else "", stderr="")


@contextmanager
def admitted(*args):
    yield


class ApprovalScripts(unittest.TestCase):
    def test_a_first_approval_drives_the_owned_sheets_to_the_end(self):
        report = {}
        with (
            patch.object(accessibility.subprocess, "run", Interpreter(CONTRACTS)),
            patch.object(accessibility, "authenticate_accessibility", admitted),
            patch.object(accessibility, "select_application"),
        ):
            accessibility.approve_accessibility(report, "/Apps/Hammerspoon.app")
        self.assertEqual(report["hammerspoon_accessibility"]["stage"], "verify_permission")
        self.assertEqual(report["hammerspoon_accessibility"]["stdout"], "enabled")

    def test_authentication_types_the_temporary_account_into_the_sheet(self):
        @contextmanager
        def account(output, state):
            yield "hs274_user", "secret"

        interpreter = Interpreter(
            [
                (
                    ("HS274_APPROVAL_USER", "HS274_APPROVAL_PASSWORD", "Modify Settings"),
                    "authentication_submitted",
                )
            ]
        )
        with (
            patch.object(authentication, "approval_account", account),
            patch.object(authentication.subprocess, "run", interpreter),
            patch.dict(authentication.os.environ, {"RUNNER_TEMP": "/tmp"}),
        ):
            with authentication.authenticate_accessibility({}):
                admitted_once = True
        self.assertTrue(admitted_once)

    def test_picker_and_registration_drive_the_owned_application(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory).resolve() / "Hammerspoon.app"
            (app / "Contents/MacOS").mkdir(parents=True)
            (app / "Contents/MacOS/Hammerspoon").write_bytes(b"")
            chosen = Interpreter(
                [(("System Settings", 'button "Open"', "keystroke"), "application_selected")]
            )
            with (
                patch.object(picker.subprocess, "run", chosen),
                patch.dict(picker.os.environ, {"RUNNER_TEMP": directory}),
            ):
                picker.select_application(app, {})
            resolved = json.dumps(
                {"identifier": "org.hammerspoon.Hammerspoon", "status": 0, "after": str(app)}
            )

            def native(command, **options):
                script = command[command.index("-e") + 1]
                acts = "LSRegisterURL(target" in script and "bundleWithURL" in script
                return SimpleNamespace(returncode=0, stdout=resolved if acts else "", stderr="")

            report = {}
            with patch.object(registration.subprocess, "run", native):
                registration.register_application(report, app)
            self.assertEqual(report["hammerspoon_registration"]["resolution"]["status"], 0)


if __name__ == "__main__":
    unittest.main()
