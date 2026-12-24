#!/usr/bin/env python3
# tools/dev/field_report_redact_mutation_test.py
"""Patterns and identity collection of field-report-redact.py, all names synthetic."""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script

SCRIPT = DEV / "field-report-redact.py"
MODULE = load_script(SCRIPT, "field_report_redact_m")

EMPTY = {key: set() for key in ("homes", "logins", "domains", "hosts", "names")}


def ident(**values):
    return dict(EMPTY, **{k: set(v) for k, v in values.items()})


class PatternTests(unittest.TestCase):
    def redact(self, text, **values):
        return MODULE.redact_text(text, MODULE.replacements(ident(**values)))

    def test_emails(self) -> None:
        self.assertEqual(self.redact("a.b+c@ex-1.corp.example."), "<email>.")
        for kept in ("uv@0.5.1", "step@Owner.swift", "a@b.py", "a@b.c"):
            self.assertEqual(self.redact(kept), kept)
        self.assertEqual(self.redact("a@b.pyx"), "<email>")

    def test_home_paths_of_anyone(self) -> None:
        cases = {
            "/Users/zed/x": "/Users/<user>/x",
            "/home/zed:": "/home/<user>:",
            r"C:\Users\zed\a": r"C:\Users\<user>\a",
            r"C:\\Users\\zed": r"C:\\Users\\<user>",
            "d:/Users/zed/a": "d:/Users/<user>/a",
        }
        for text, expected in cases.items():
            self.assertEqual(self.redact(text), expected, text)
        for kept in (
            "/Users/Shared/x",
            "/Users/<user>",
            "/home/<user>",
            r"C:\Users\Public",
            r"C:\Users\Default\x",
        ):
            self.assertEqual(self.redact(kept), kept)

    def test_hardware_identifiers(self) -> None:
        self.assertEqual(self.redact("at 0a:1B:2c:3D:4e:5F."), "at <mac>.")
        self.assertEqual(self.redact("0a-1b-2c-3d-4e-5f"), "<mac>")
        for kept in ("0a:1b-2c:3d:4e:5f", "0a:1b:2c:3d:4e", "0a:1b:2c:3d:4e:5f:60"):
            self.assertEqual(self.redact(kept), kept)
        cases = {
            "Serial Number (system): ABC123": "Serial Number (system): <serial>",
            '"IOPlatformUUID" = "1234-ABCD"': '"IOPlatformUUID" = "<serial>"',
            "hardware uuid: zz99": "hardware uuid: <serial>",
            "board_serial=QQQQ": "board_serial=<serial>",
        }
        for text, expected in cases.items():
            self.assertEqual(self.redact(text), expected, text)
        for kept in ("SerialNumber: abc", "SerialNumber: <serial>", "Serial: ABC123"):
            self.assertEqual(self.redact(kept), kept)

    def test_identity_tokens(self) -> None:
        values = dict(
            logins=["zed", "zed@corp.example"],
            domains=["acme"],
            hosts=["box-7"],
            names=["Zed Quux"],
            serials=["SER123456"],
        )
        text = "ZED on Box-7 of acme: Zed Quux, SER123456, zed2 azed"
        self.assertEqual(
            self.redact(text, **values),
            "<user> on <host> of <domain>: <name>, <serial>, zed2 azed",
        )
        pairs = MODULE.replacements(ident(**values))
        self.assertEqual([p for _, p in pairs][-1], "<user>")

    def test_the_longest_home_first_in_every_spelling(self) -> None:
        homes = ["/srv/zed", "/srv/zed/deep"]
        self.assertEqual(self.redact("/srv/zed/deep/f /SRV/ZED f", homes=homes), "~/f ~ f")
        self.assertEqual(self.redact(r"\/srv\/zed", homes=["/srv/zed"]), "~")
        self.assertEqual(self.redact(r"D:\\p\\zed", homes=[r"D:\p\zed"]), "~")
        for kept in ("x/srv/zed", "./srv/zed", "/srv/zed.tsx", "/srv/zed-2", "/srv/zeds"):
            self.assertEqual(self.redact(kept, homes=["/srv/zed"]), kept)

    def test_leaks_lists_every_kind(self) -> None:
        pairs = MODULE.replacements(ident(logins=["zed"]))
        text = "zed q@r.example <user>@corp.x 0a:1b:2c:3d:4e:5f SerialNumber: ABCD /home/bob"
        self.assertEqual(
            MODULE.leaks(text, pairs),
            ["zed", "q@r.example", "<user>@corp.x", "0a:1b:2c:3d:4e:5f", "ABCD", "/home/bob"],
        )
        self.assertEqual(MODULE.leaks("clean <email>", pairs), [])

    def test_binary_leaks_in_either_encoding(self) -> None:
        pairs = MODULE.replacements(ident(logins=["zed"]))
        self.assertIs(MODULE._binary_leaks(b"\xff\x00 zed ", pairs), True)
        self.assertIs(MODULE._binary_leaks(b"\xff\xfe" + " zed ".encode("utf-16-le"), pairs), True)
        self.assertIs(MODULE._binary_leaks(b"\xff\x00 abc", pairs), False)


class CommandTests(unittest.TestCase):
    def test_run(self) -> None:
        with mock.patch.object(MODULE.subprocess, "run") as run:
            run.return_value = subprocess.CompletedProcess([], 0, " out \n")
            self.assertEqual(MODULE._run(["a"]), "out")
            run.assert_called_once_with(
                ["a"], capture_output=True, text=True, timeout=10, check=False
            )
            run.return_value = subprocess.CompletedProcess([], 1, "out")
            self.assertEqual(MODULE._run(["a"]), "")
            for error in (OSError(), subprocess.TimeoutExpired("a", 1)):
                run.side_effect = error
                self.assertEqual(MODULE._run(["a"]), "")


class AccountTests(unittest.TestCase):
    def test_the_running_user_and_the_home_owner(self) -> None:
        import pwd

        def entry(uid):
            if uid == 3:
                raise KeyError(uid)
            return mock.Mock(pw_name=f"u{uid}", pw_gecos=f"Full {uid},room,phone")

        for owner, expected in (
            (2, ({"u1", "u2"}, {"Full 1", "Full 2"})),
            (3, ({"u1"}, {"Full 1"})),
        ):
            with (
                mock.patch.object(MODULE.os, "getuid", return_value=1),
                mock.patch.object(MODULE.os, "stat", return_value=mock.Mock(st_uid=owner)),
                mock.patch.object(pwd, "getpwuid", entry),
            ):
                self.assertEqual(MODULE._posix_accounts(), expected)
        with (
            mock.patch.object(MODULE.os, "getuid", return_value=1),
            mock.patch.object(MODULE.os, "stat", side_effect=OSError),
            mock.patch.object(pwd, "getpwuid", entry),
        ):
            self.assertEqual(MODULE._posix_accounts(), ({"u1"}, {"Full 1"}))

    def test_an_unknown_first_account_is_skipped(self) -> None:
        import pwd

        def entry(uid):
            if uid == 1:
                raise KeyError(uid)
            return mock.Mock(pw_name="second", pw_gecos="")

        with (
            mock.patch.object(MODULE.os, "getuid", return_value=1),
            mock.patch.object(MODULE.os, "stat", return_value=mock.Mock(st_uid=2)),
            mock.patch.object(pwd, "getpwuid", entry),
        ):
            self.assertEqual(MODULE._posix_accounts(), ({"second"}, {""}))

    def test_without_a_password_database(self) -> None:
        with mock.patch.dict(sys.modules, {"pwd": None}):
            self.assertEqual(MODULE._posix_accounts(), (set(), set()))


class IdentityTests(unittest.TestCase):
    def identity(
        self,
        system,
        environment,
        login="zed",
        answers=None,
        host="box.lan.example",
        accounts=(set(), set()),
        serials=frozenset(),
    ):
        answers = answers or {}
        getuser = (
            {"side_effect": login} if isinstance(login, Exception) else {"return_value": login}
        )
        with (
            mock.patch.dict(MODULE.os.environ, environment, clear=True),
            mock.patch.object(
                MODULE, "_posix_accounts", return_value=(set(accounts[0]), set(accounts[1]))
            ),
            mock.patch.object(MODULE, "_machine_serials", return_value=set(serials)),
            mock.patch.object(MODULE.getpass, "getuser", **getuser),
            mock.patch.object(MODULE.platform, "system", return_value=system),
            mock.patch.object(MODULE.socket, "gethostname", return_value="node"),
            mock.patch.object(MODULE.socket, "getfqdn", return_value=host),
            mock.patch.object(MODULE, "_run", lambda command: answers.get(tuple(command), "")),
            mock.patch.object(MODULE.pathlib.Path, "home", return_value=Path("/srv/zed")),
        ):
            return MODULE.identity()

    def test_the_environment_and_the_account_database(self) -> None:
        result = self.identity(
            "Linux",
            {
                "USER": "alice",
                "LOGNAME": "bob",
                "USERNAME": r"ACME\carol",
                "USERDOMAIN": "WIDGETS",
                "USERDNSDOMAIN": "team.acme.example",
                "COMPUTERNAME": "PC9.zone",
                "HOME": "/h/alice",
                "USERPROFILE": "/h/profile",
            },
            login="dan@sales.example",
            accounts=({"erin"}, {"Erin Example"}),
            serials={"123456", "12345", ""},
        )
        self.assertEqual(
            result["logins"],
            {"alice", "bob", r"ACME\carol", "carol", "dan@sales.example", "dan", "erin"},
        )
        self.assertEqual(
            result["domains"],
            {
                "ACME",
                "WIDGETS",
                "team.acme.example",
                "team",
                "acme",
                "example",
                "sales.example",
                "sales",
            },
        )
        self.assertEqual(result["hosts"], {"PC9.zone", "PC9", "node", "box.lan.example", "box"})
        self.assertEqual(result["names"], {"Erin Example"})
        self.assertEqual(result["homes"], {"/srv/zed", "/h/alice", "/h/profile"})
        self.assertEqual(result["serials"], {"123456"})

    def test_generic_and_short_names_name_nobody(self) -> None:
        generic = [
            "localhost",
            "localhost.localdomain",
            "local",
            "workgroup",
            "root",
            "user",
            "admin",
            "administrator",
            "runner",
            "guest",
            "login",
            "corp",
            "ad",
            "lan",
            "intra",
            "intranet",
            "domain",
            "com",
            "net",
            "org",
            "fr",
        ]
        for name in generic:
            result = self.identity("Linux", {"USERDOMAIN": name.upper()}, login=name, host=name)
            self.assertNotIn(name, result["logins"] | result["domains"] | result["hosts"], name)
        result = self.identity("Linux", {"USER": "ab", "LOGNAME": "abc"}, login=OSError())
        self.assertEqual(result["logins"], {"abc"})

    def test_macos_asks_the_directory_and_scutil(self) -> None:
        answers = {
            ("id", "-F"): "Full Name",
            ("stat", "-f", "%Su", "/srv/zed"): "zed@dir.example",
            ("scutil", "--get", "ComputerName"): "Studio",
            ("scutil", "--get", "LocalHostName"): "studio-local",
            ("scutil", "--get", "HostName"): "desk.example",
        }
        result = self.identity("Darwin", {}, login=KeyError(), answers=answers)
        self.assertEqual(result["names"], {"Full Name"})
        self.assertEqual(result["logins"], {"zed@dir.example", "zed"})
        self.assertLessEqual({"Studio", "studio-local", "desk.example", "desk"}, result["hosts"])
        other = self.identity("Linux", {}, login="zed", answers=answers)
        self.assertEqual((other["names"], other["logins"]), (set(), {"zed"}))


class SerialTests(unittest.TestCase):
    def serials(self, system, run="", files=None):
        def read(path, encoding=None):
            self.assertEqual(encoding, "utf-8")
            if str(path) not in (files or {}):
                raise OSError(str(path))
            return files[str(path)]

        self.commands = []

        def fake(command):
            self.commands.append(command)
            return run

        with (
            mock.patch.object(MODULE.platform, "system", return_value=system),
            mock.patch.object(MODULE, "_run", fake),
            mock.patch.object(MODULE.pathlib.Path, "read_text", read),
        ):
            return MODULE._machine_serials()

    def test_macos(self) -> None:
        text = '  "IOPlatformSerialNumber" = "C02X"\n  "IOPlatformUUID" = "AA-BB"\n'
        self.assertEqual(self.serials("Darwin", text), {"C02X", "AA-BB"})
        self.assertEqual(self.commands, [["ioreg", "-rd1", "-c", "IOPlatformExpertDevice"]])
        self.assertEqual(self.serials("Darwin", ""), set())

    def test_linux(self) -> None:
        base = "/sys/class/dmi/id/"
        files = {
            base + "product_serial": " P1 \n",
            base + "product_uuid": "P2",
            base + "board_serial": "P3",
            base + "extra": "Default String",
            base + "chassis_serial": "P4",
            "/etc/machine-id": "P5",
        }
        self.assertEqual(self.serials("Linux", files=files), {"P1", "P2", "P3", "P4", "P5"})
        files[base + "board_serial"] = "Default String"
        self.assertNotIn("Default String", self.serials("Linux", files=files))
        self.assertEqual(self.serials("Linux", files={}), set())

    def test_windows_and_elsewhere(self) -> None:
        self.assertEqual(
            self.serials("Windows", "W1 \n To be filled by O.E.M.\nNone\n0\nSystem Serial Number"),
            {"W1"},
        )
        command = self.commands[0]
        self.assertEqual(command[:4], ["powershell", "-NoProfile", "-NonInteractive", "-Command"])
        self.assertEqual(
            command[4],
            "(Get-CimInstance Win32_BIOS).SerialNumber; (Get-CimInstance "
            "Win32_ComputerSystemProduct).UUID; (Get-ItemProperty "
            "'HKLM:\\SOFTWARE\\Microsoft\\Cryptography').MachineGuid",
        )
        self.assertEqual(self.serials("Plan9", "x123456"), set())


if __name__ == "__main__":
    unittest.main()
