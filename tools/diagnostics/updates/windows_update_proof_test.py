#!/usr/bin/env python3
# tools/diagnostics/updates/windows_update_proof_test.py
"""Check the decisions of windows_update_proof.py on any host, without Windows."""

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import application_logs
import windows_update_proof as proof

GOOD = {
    "hurried": False,
    "offered": True,
    "timely": True,
    "asked": True,
    "replaced": True,
    "ready": True,
    "clean": True,
    "programs": [],
    "personal_file": True,
}


class FakeDesktop:
    """A main window, a hidden dialog and the update window."""

    def __init__(self, buttons=proof.PROMPT_BUTTONS):
        self.posted = []
        self.classes = {1: "Other", 2: proof.MAIN_WINDOW_CLASS, 3: proof.DIALOG_CLASS}
        self.count = buttons
        self.user = mock.Mock()
        self.user.IsWindowVisible.side_effect = lambda window: window == 3

    def windows(self, _):
        return list(self.classes)

    def class_of(self, window):
        return self.classes[window]

    def text_of(self, window):
        return str(window)

    def buttons(self, _):
        return [30 + index for index in range(self.count)]

    def post(self, window, message, detail=0):
        self.posted.append((window, message, detail))


class Clicks(unittest.TestCase):
    """What the proof does in the user's place."""

    def accept(self, desktop):
        with (
            mock.patch.object(proof, "running", return_value={1: Path("a.exe")}),
            mock.patch.object(proof.time, "sleep"),
        ):
            return proof.accept_update(desktop, Path(), 0, 0)

    def test_the_notification_then_the_first_button_are_clicked(self):
        desktop = FakeDesktop()
        self.assertTrue(self.accept(desktop))
        self.assertEqual(
            desktop.posted,
            [
                (2, proof.TRAY_MESSAGE, proof.NOTIFICATION_CLICKED),
                (30, proof.BUTTON_CLICK, 0),
            ],
        )

    def test_another_dialog_is_never_answered(self):
        desktop = FakeDesktop(buttons=1)
        self.assertFalse(self.accept(desktop))
        self.assertEqual(len(desktop.posted), 1)


class Verdict(unittest.TestCase):
    """Each thing a user would miss turns the verdict red."""

    def test_a_complete_update_is_accepted(self):
        self.assertEqual(proof.judge(GOOD), [])

    def test_each_missing_part_is_named(self):
        for name in GOOD.keys() - {"programs", "hurried"}:
            with self.subTest(name):
                self.assertEqual(len(proof.judge({**GOOD, name: False})), 1)

    def test_a_click_at_the_other_moment_names_the_proof_that_is_missing(self):
        settled = proof.judge({**GOOD, "timely": False})
        self.assertIn("did not finish its start", settled[0])
        hurried = proof.judge({**GOOD, "hurried": True, "timely": False})
        self.assertIn("a hurried click is not proven", hurried[0])

    def test_a_machine_that_used_the_application_is_refused(self):
        with (
            mock.patch.object(proof, "registry_keys", return_value=["HKCU"]),
            self.assertRaises(RuntimeError),
        ):
            proof.run(Path("a.exe"), Path("unused"), disposable=False)

    def test_a_disposable_machine_forgets_its_earlier_starts(self):
        with (
            mock.patch.object(proof, "registry_keys", return_value=["HKCU\\one", "HKCU\\two"]),
            mock.patch.object(proof, "command") as command,
        ):
            proof.clear_registry(disposable=True)
        self.assertEqual(
            [call.args for call in command.call_args_list],
            [("reg", "delete", "HKCU\\one", "/f"), ("reg", "delete", "HKCU\\two", "/f")],
        )

    def test_a_file_being_replaced_has_no_digest(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertIsNone(proof.digest(Path(folder) / "absent.exe"))


class Logs(unittest.TestCase):
    """The logs are read while the updater deletes its own."""

    def test_a_log_deleted_after_it_was_listed_is_left_out(self):
        with tempfile.TemporaryDirectory() as folder:
            older, newer, gone = (Path(folder) / name for name in ("b.log", "a.log", "swap.log"))
            for age, log in enumerate((newer, older, gone)):
                log.write_text(log.stem, encoding="utf-8")
                os.utime(log, (100 - age, 100 - age))
            listed = list(os.walk(folder))
            gone.unlink()
            with mock.patch.object(application_logs.os, "walk", return_value=listed):
                self.assertEqual(application_logs.read_logs(folder), "b\na")


if __name__ == "__main__":
    unittest.main()
