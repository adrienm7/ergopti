#!/usr/bin/env python3
# tools/diagnostics/updates/windows_update_proof_mutation_test.py
"""The Windows API, process and click layer of windows_update_proof.py, on a fake user32."""

import contextlib
import ctypes
import hashlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import windows_update_proof as proof


def folder(case):
    temporary = tempfile.TemporaryDirectory()
    case.addCleanup(temporary.cleanup)
    return Path(temporary.name)


class Constants(unittest.TestCase):
    def test_the_messages_and_bounds_are_those_of_windows_and_the_application(self):
        # WM_USER+4 is the tray callback; NIN_BALLOONUSERCLICK and BM_CLICK are Windows'.
        self.assertEqual(
            (proof.TRAY_MESSAGE, proof.NOTIFICATION_CLICKED, proof.BUTTON_CLICK),
            (1028, 1029, 245),
        )
        self.assertEqual(
            (
                proof.OFFER_SECONDS,
                proof.WINDOW_SECONDS,
                proof.REPLACEMENT_SECONDS,
                proof.READY_SECONDS,
                proof.CLEAN_SECONDS,
                proof.POLL_SECONDS,
                proof.LOG_LINES,
            ),
            (180, 60, 240, 120, 60, 0.5, 80),
        )
        self.assertEqual(proof.OFFER_LINE, "New release available: v99.0.0")
        self.assertEqual(proof.ARCHIVES, (proof.CURRENT_EXE, proof.FORMER_EXE))
        self.assertTrue(proof.CURRENT_EXE.endswith(".exe"))
        self.assertNotEqual(proof.CURRENT_EXE, proof.FORMER_EXE)
        self.assertEqual(
            proof.REGISTRY_KEYS,
            (
                "HKCU\\Software\\" + proof.IDENTIFIERS["app"]["name"],
                "HKCU\\Software\\Ergopti",
            ),
        )
        self.assertIn("schema_version = 20\n", proof.CONFIGURATION)


class User32:
    """Just enough of user32: two windows of process 7, one of process 8."""

    def __init__(self):
        self.posted, self.accepts = [], True
        self.classes = {
            1: "Main",
            2: "Dialog",
            3: "Other",
            21: "Button",
            22: "Static",
            23: "Button",
        }
        self.owners = {1: 7, 2: 7, 3: 8}
        for name in (
            "PostMessageW", "GetWindowThreadProcessId", "GetClassNameW", "GetWindowTextW",
            "EnumChildWindows", "EnumWindows", "IsWindowVisible",
        ):  # fmt: skip
            implementation = getattr(self, "_" + name)
            setattr(self, name, mock.Mock(side_effect=implementation))

    def _PostMessageW(self, *arguments):
        self.posted.append(arguments)
        return self.accepts

    def _GetWindowThreadProcessId(self, window, reference):
        reference._obj.value = self.owners[window]

    def _GetClassNameW(self, window, buffer, size):
        assert size == 256
        buffer.value = self.classes[window]

    def _GetWindowTextW(self, window, buffer, size):
        assert size == 256
        buffer.value = f"text {window}"

    def _EnumWindows(self, callback, _):
        for window in (1, 2, 3):
            assert callback(window, None), "the enumeration must go on"

    def _EnumChildWindows(self, window, callback, _):
        assert window == 2
        for child in (21, 22, 23):
            assert callback(child, None), "the enumeration must go on"

    def _IsWindowVisible(self, window):
        return True


class DesktopCalls(unittest.TestCase):
    def setUp(self):
        self.user = User32()
        patches = (
            mock.patch.object(ctypes, "windll", SimpleNamespace(user32=self.user), create=True),
            mock.patch.object(ctypes, "WINFUNCTYPE", lambda *kinds: lambda f: f, create=True),
        )
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.desktop = proof.Desktop()

    def test_windows_are_filtered_by_process_and_buttons_by_class(self):
        self.assertEqual(self.desktop.windows({7: None}), [1, 2])
        self.assertEqual(self.desktop.windows({8: None}), [3])
        self.assertEqual(self.desktop.buttons(2), [21, 23])
        self.assertEqual(self.desktop.class_of(1), "Main")
        self.assertEqual(self.desktop.text_of(3), "text 3")

    def test_pointer_arguments_are_declared_so_handles_are_not_cut(self):
        pointer = ctypes.c_void_p
        self.assertEqual(
            self.user.PostMessageW.argtypes, [pointer, ctypes.c_uint, pointer, pointer]
        )
        self.assertEqual(self.user.GetWindowThreadProcessId.argtypes, [pointer, pointer])
        for function in (self.user.GetClassNameW, self.user.GetWindowTextW):
            self.assertEqual(function.argtypes, [pointer, ctypes.c_wchar_p, ctypes.c_int])
        self.assertEqual(
            self.user.EnumChildWindows.argtypes, [pointer, self.desktop.visit, pointer]
        )
        self.assertEqual(self.user.EnumWindows.argtypes, [self.desktop.visit, pointer])
        self.assertEqual(self.user.IsWindowVisible.argtypes, [pointer])

    def test_a_posted_message_keeps_its_detail_and_a_refusal_raises(self):
        self.desktop.post(1, 5, 9)
        self.desktop.post(2, 6)
        self.assertEqual(self.user.posted, [(1, 5, 0, 9), (2, 6, 0, 0)])
        self.user.accepts = False
        with self.assertRaises(RuntimeError) as caught:
            self.desktop.post(1, 5)
        self.assertEqual(str(caught.exception), "Windows refused a click on the application.")


class Processes(unittest.TestCase):
    ROOT = Path("/proof/home")

    def rows(self, value):
        return mock.patch.object(proof, "command", return_value=json.dumps(value))

    def test_only_programs_under_the_folder_are_kept(self):
        inside = {"ProcessId": 1, "ExecutablePath": "/proof/home/a/app.exe"}
        outside = {"ProcessId": 2, "ExecutablePath": "/proof/homely/app.exe"}
        with self.rows([inside, outside]) as command:
            self.assertEqual(proof.running(self.ROOT), {1: Path("/proof/home/a/app.exe")})
        self.assertEqual(command.call_args.args[:3], ("powershell", "-NoProfile", "-Command"))
        self.assertIn("Win32_Process", command.call_args.args[3])
        with self.rows(inside):
            self.assertEqual(list(proof.running(self.ROOT)), [1])

    def test_stop_kills_each_tree_without_requiring_success(self):
        with (
            mock.patch.object(proof, "running", return_value={4: 0, 5: 0}) as running,
            mock.patch.object(proof.subprocess, "run") as run,
        ):
            proof.stop(self.ROOT)
        running.assert_called_once_with(self.ROOT)
        self.assertEqual(
            run.call_args_list,
            [
                mock.call(["taskkill", "/F", "/T", "/PID", pid], capture_output=True, check=False)
                for pid in ("4", "5")
            ],
        )


class Clock:
    def __init__(self):
        self.now, self.sleeps = 50.0, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        assert len(self.sleeps) < 2000, "the wait never ends"
        self.now += seconds

    def patches(self):
        return mock.patch.multiple(proof.time, monotonic=self.monotonic, sleep=self.sleep)


class Small(unittest.TestCase):
    def test_wait_for_returns_the_first_truth_or_the_last_answer_after_the_bound(self):
        clock = Clock()
        answers = iter([0, "", "yes", "later"])
        with clock.patches():
            self.assertEqual(proof.wait_for(lambda: next(answers), 10), "yes")
        self.assertEqual(clock.sleeps, [0.5, 0.5])
        clock = Clock()
        with clock.patches():
            self.assertEqual(proof.wait_for(lambda: "", 2), "")
        # The bound itself is still tried: 0, .5, 1, 1.5, 2 and 2.5 seconds.
        self.assertEqual(len(clock.sleeps), 5)

    def test_a_digest_is_absent_while_a_file_cannot_be_read(self):
        root = folder(self)
        (root / "f").write_bytes(b"x")
        self.assertEqual(proof.digest(root / "f"), hashlib.sha256(b"x").hexdigest())
        self.assertIsNone(proof.digest(root / "absent"))

    def test_logs_are_joined_oldest_first(self):
        root = folder(self)
        (root / "a.log").write_bytes(b"new\xff")
        (root / "sub").mkdir()
        (root / "sub/b.log").write_text("old")
        (root / "c.txt").write_text("not a log")
        os.utime(root / "a.log", (20, 20))
        os.utime(root / "sub/b.log", (10, 10))
        self.assertEqual(proof.read_logs(root), "old\nnew\ufffd")

    def test_each_verdict_names_its_reason(self):
        good = dict.fromkeys(
            ("offered", "asked", "replaced", "ready", "clean", "personal_file"), True
        ) | {"programs": ["a", "b"]}
        for name, reason in (
            ("offered", "the published application did not find the new release"),
            ("asked", "the published application did not open its update window"),
            ("replaced", "the published updater did not put the new application in place"),
            ("ready", "the new application did not finish its start"),
            ("clean", "files are left beside the application: ['a', 'b']"),
            ("personal_file", "the user's personal file is not where the new version reads it"),
        ):
            self.assertEqual(proof.judge({**good, name: False}), [reason])


class Window:
    """The desktop accept_update sees: two main windows, three dialogs."""

    def __init__(self, visible=(4,), buttons=3):
        self.posted, self.visible, self.count = [], visible, buttons
        self.classes = {1: "AutoHotkey", 2: "AutoHotkey", 3: "AutoHotkeyGUI", 4: "AutoHotkeyGUI"}
        self.user = SimpleNamespace(IsWindowVisible=lambda window: window in self.visible)

    def windows(self, processes):
        assert processes == {7: Path("a")}
        return list(self.classes)

    def class_of(self, window):
        return self.classes[window]

    def text_of(self, window):
        return f"label {window}"

    def buttons(self, window):
        return [window * 10 + index for index in range(self.count)]

    def post(self, window, message, detail=0):
        self.posted.append((window, message, detail))


class Accepting(unittest.TestCase):
    def accept(self, desktop):
        clock, output = Clock(), io.StringIO()
        with (
            clock.patches(),
            mock.patch.object(proof, "running", return_value={7: Path("a")}),
            contextlib.redirect_stdout(output),
        ):
            return proof.accept_update(desktop, Path("f")), clock.sleeps, output.getvalue()

    def test_every_main_window_is_clicked_then_the_visible_dialog_button(self):
        desktop = Window()
        opened, sleeps, output = self.accept(desktop)
        self.assertTrue(opened)
        self.assertEqual(desktop.posted, [(1, 1028, 1029), (2, 1028, 1029), (40, 245, 0)])
        self.assertEqual(sleeps, [5])
        self.assertEqual(output, "  window « label 4 »\n  click « label 40 »\n")

    def test_a_dialog_with_another_number_of_buttons_or_hidden_is_not_the_prompt(self):
        for desktop in (Window(buttons=2), Window(visible=())):
            opened, sleeps, _ = self.accept(desktop)
            self.assertFalse(opened)
            self.assertEqual(len(desktop.posted), 2)
            self.assertNotIn(5, sleeps)
            self.assertGreaterEqual(sum(sleeps), 60)


if __name__ == "__main__":
    unittest.main()
