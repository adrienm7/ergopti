#!/usr/bin/env python3
# tools/dev/field-report/field_report_redact_identity_cases_test.py
"""What field-report-redact.py learns about a made-up machine, on each system."""

from __future__ import annotations

import contextlib
import os
import subprocess
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-report-redact.py"
MODULE = load_script(SCRIPT, "field_report_redact_identity_cases_m")

HOME = str(Path("/srv/pw-home"))
MACHINE_FILES = {
    "/sys/class/dmi/id/product_serial": "PS-778899\n",
    "/sys/class/dmi/id/product_uuid": "PU-112233\n",
    "/sys/class/dmi/id/board_serial": "BS-445566\n",
    "/sys/class/dmi/id/chassis_serial": "CS-990011\n",
    "/etc/machine-id": "MID-246810\n",
}
BIOS_COMMAND = (
    "(Get-CimInstance Win32_BIOS).SerialNumber; (Get-CimInstance Win32_ComputerSystemProduct).UUID; "
    "(Get-ItemProperty 'HKLM:\\SOFTWARE\\Microsoft\\Cryptography').MachineGuid"
)
POWERSHELL = ("powershell", "-NoProfile", "-NonInteractive", "-Command", BIOS_COMMAND)


def answers(table):
    """A subprocess.run that knows only the commands of the table."""

    def run(command, **_options):
        output = table.get(tuple(command))
        if output is None:
            return subprocess.CompletedProcess(command, 1, "not found", "")
        return subprocess.CompletedProcess(command, 0, output, "")

    return run


@contextlib.contextmanager
def machine(
    system="Linux",
    environment=None,
    accounts=None,
    user="",
    host="",
    fqdn="",
    commands=None,
    files=None,
    home_uid=1001,
):
    """Replaces every source of identity with made-up values."""
    accounts = accounts or {}
    fake_pwd = types.SimpleNamespace(
        getpwuid=lambda uid: types.SimpleNamespace(
            pw_name=accounts[uid][0], pw_gecos=accounts[uid][1]
        )
    )
    real_stat = os.stat

    def stat(path, *args, **kwargs):
        if str(path) == HOME:
            return types.SimpleNamespace(st_uid=home_uid)
        return real_stat(path, *args, **kwargs)

    def read_text(path, **_options):
        content = (files or {}).get(path.as_posix())
        if content is None:
            raise OSError("unreadable")
        return content

    with (
        mock.patch.dict(os.environ, environment or {}, clear=True),
        mock.patch.dict(sys.modules, {"pwd": fake_pwd}),
        mock.patch.object(MODULE.os, "getuid", lambda: 1001, create=True),
        mock.patch.object(MODULE.os, "stat", stat),
        mock.patch.object(MODULE.pathlib.Path, "home", return_value=Path(HOME)),
        mock.patch.object(MODULE.pathlib.Path, "read_text", read_text),
        mock.patch.object(MODULE.getpass, "getuser", return_value=user),
        mock.patch.object(MODULE.platform, "system", return_value=system),
        mock.patch.object(MODULE.socket, "gethostname", return_value=host),
        mock.patch.object(MODULE.socket, "getfqdn", return_value=fqdn),
        mock.patch.object(MODULE.subprocess, "run", answers(commands or {})),
    ):
        yield


class LinuxIdentityTests(unittest.TestCase):
    def test_the_commands_of_a_mac_are_not_asked(self) -> None:
        commands = {
            ("id", "-F"): "Full Name",
            ("stat", "-f", "%Su", HOME): "mac-owner",
            ("scutil", "--get", "ComputerName"): "Mac Computer",
        }
        with machine(commands=commands):
            found = MODULE.identity()
        self.assertEqual((found["names"], found["logins"], found["hosts"]), (set(),) * 3)

    def test_every_source_names_something_and_nothing_else_does(self) -> None:
        with machine(
            environment={
                "USER": "env-user",
                "LOGNAME": "env-logname",
                "USERNAME": "env-username",
                "HOME": "/srv/env-home",
                "USERPROFILE": "/srv/profile",
                "COMPUTERNAME": "ENVBOX",
            },
            accounts={
                1001: ("running-as", "Zelda Quux,Room 1"),
                1002: ("home-owner", "Owner Person"),
            },
            home_uid=1002,
            user="getpass-user",
            host="zeldabox.lab-zone.example",
            fqdn="fqdnbox.acme-zone.example",
            files=MACHINE_FILES,
        ):
            found = MODULE.identity()
        self.assertEqual(
            found,
            {
                "homes": {HOME, "/srv/env-home", "/srv/profile"},
                "logins": {
                    "env-user",
                    "env-logname",
                    "env-username",
                    "running-as",
                    "home-owner",
                    "getpass-user",
                },
                "domains": set(),
                "hosts": {
                    "ENVBOX",
                    "zeldabox",
                    "zeldabox.lab-zone.example",
                    "fqdnbox",
                    "fqdnbox.acme-zone.example",
                },
                "names": {"Zelda Quux", "Owner Person"},
                "serials": {"PS-778899", "PU-112233", "BS-445566", "CS-990011", "MID-246810"},
            },
        )

    def test_a_bare_machine_yields_only_its_home(self) -> None:
        with machine():
            found = MODULE.identity()
        self.assertEqual(found.pop("homes"), {HOME})
        self.assertEqual(found, {key: set() for key in found})

    def test_a_directory_login_gives_its_parts_and_domain_labels(self) -> None:
        with machine(
            environment={
                "USER": "zq.pers@acmeworks.example",
                "LOGNAME": "WIDGETDOM\\zq.other",
                "USERDOMAIN": "ENVDOM",
                "USERDNSDOMAIN": "eu.widgets-zone.example",
            }
        ):
            found = MODULE.identity()
        self.assertEqual(
            found["logins"],
            {"zq.pers@acmeworks.example", "zq.pers", "WIDGETDOM\\zq.other", "zq.other"},
        )
        self.assertEqual(
            found["domains"],
            {
                "acmeworks.example",
                "acmeworks",
                "example",
                "WIDGETDOM",
                "ENVDOM",
                "eu.widgets-zone.example",
                "widgets-zone",
            },
        )

    def test_generic_names_and_short_ones_name_nobody(self) -> None:
        generic = (
            "localhost localhost.localdomain local workgroup root user admin administrator runner "
            "guest login corp ad lan intra intranet domain com net org fr ab"
        ).split()
        for word in generic:
            with self.subTest(word=word), machine(user=word.upper(), host=word):
                found = MODULE.identity()
                self.assertEqual((found["logins"], found["hosts"]), (set(), set()))
        with machine(user="abc"):
            self.assertEqual(MODULE.identity()["logins"], {"abc"})

    def test_a_serial_shorter_than_six_is_a_placeholder(self) -> None:
        files = {"/sys/class/dmi/id/product_serial": "12345", "/etc/machine-id": "123456"}
        with machine(files=files):
            self.assertEqual(MODULE.identity()["serials"], {"123456"})

    def test_an_empty_or_firmware_default_serial_names_no_machine(self) -> None:
        for value in (
            "None",
            "Default string",
            "To be filled by O.E.M.",
            "System Serial Number",
            "0",
        ):
            with self.subTest(value=value), machine(files={"/etc/machine-id": value}):
                self.assertEqual(MODULE._machine_serials(), set())
        with machine(files={"/etc/machine-id": "  "}):
            self.assertEqual(MODULE.identity()["serials"], set())

    def test_an_unknown_account_or_home_is_passed_over(self) -> None:
        with machine(accounts={1002: ("home-owner", "")}, home_uid=1002):
            self.assertEqual(MODULE.identity()["logins"], {"home-owner"})
        with machine(accounts={1001: ("running-as", "")}):
            with mock.patch.object(MODULE.os, "stat", side_effect=OSError("gone")):
                self.assertEqual(MODULE.identity()["logins"], {"running-as"})

    def test_a_system_without_a_password_database_still_has_an_identity(self) -> None:
        with machine(user="someone"):
            with mock.patch.dict(sys.modules, {"pwd": None}):
                self.assertEqual(MODULE.identity()["logins"], {"someone"})

    def test_a_login_the_system_cannot_give_is_not_fatal(self) -> None:
        for error in (OSError("none"), KeyError("uid")):
            with machine(environment={"USER": "env-user"}):
                with mock.patch.object(MODULE.getpass, "getuser", side_effect=error):
                    self.assertEqual(MODULE.identity()["logins"], {"env-user"})


class MacIdentityTests(unittest.TestCase):
    def test_the_full_name_directory_owner_computer_names_and_serials(self) -> None:
        commands = {
            ("id", "-F"): "Zelda Quux\n",
            ("stat", "-f", "%Su", HOME): "zq.pers@acmeworks.example\n",
            ("scutil", "--get", "ComputerName"): "Zeldas Mac\n",
            ("scutil", "--get", "LocalHostName"): "Zeldas-Mac\n",
            ("scutil", "--get", "HostName"): "mac7.lab-zone.example\n",
            ("ioreg", "-rd1", "-c", "IOPlatformExpertDevice"): (
                '  "IOPlatformSerialNumber" = "C02FAKE123"\n  "IOPlatformUUID" = "0000AAAA-FAKE"\n'
            ),
        }
        with machine(system="Darwin", commands=commands, files=MACHINE_FILES):
            found = MODULE.identity()
        self.assertEqual(found["names"], {"Zelda Quux"})
        self.assertEqual(found["logins"], {"zq.pers@acmeworks.example", "zq.pers"})
        self.assertEqual(found["domains"], {"acmeworks.example", "acmeworks", "example"})
        self.assertEqual(
            found["hosts"], {"Zeldas Mac", "Zeldas-Mac", "mac7.lab-zone.example", "mac7"}
        )
        self.assertEqual(found["serials"], {"C02FAKE123", "0000AAAA-FAKE"})

    def test_a_mac_that_answers_nothing_has_no_serial(self) -> None:
        with machine(system="Darwin", files=MACHINE_FILES):
            found = MODULE.identity()
        self.assertEqual((found["serials"], found["names"], found["hosts"]), (set(),) * 3)


class WindowsIdentityTests(unittest.TestCase):
    def test_powershell_gives_the_serials(self) -> None:
        commands = {POWERSHELL: "PF-FAKE-11\n  4C4C-FAKE-22  \nabcd-fake-guid\n"}
        with machine(system="Windows", commands=commands, files=MACHINE_FILES):
            found = MODULE.identity()
        self.assertEqual(found["serials"], {"PF-FAKE-11", "4C4C-FAKE-22", "abcd-fake-guid"})
        self.assertEqual(found["names"], set())

    def test_an_unknown_system_reads_no_serial(self) -> None:
        with machine(system="Plan9", commands={POWERSHELL: "PF-FAKE-11"}, files=MACHINE_FILES):
            self.assertEqual(MODULE.identity()["serials"], set())


class CommandTests(unittest.TestCase):
    def test_a_real_command_gives_its_stripped_output(self) -> None:
        self.assertEqual(MODULE._run([sys.executable, "-c", "print('  value  ')"]), "value")

    def test_a_failing_or_missing_command_gives_nothing(self) -> None:
        failing = [sys.executable, "-c", "print('partial'); raise SystemExit(3)"]
        self.assertEqual(MODULE._run(failing), "")
        self.assertEqual(MODULE._run(["no-such-command-zq"]), "")

    def test_a_command_slower_than_ten_seconds_is_given_up(self) -> None:
        def slow(command, timeout=None, **_options):
            if timeout is None or timeout <= 10.5:
                raise subprocess.TimeoutExpired(command, timeout)
            return subprocess.CompletedProcess(command, 0, "late", "")

        with mock.patch.object(MODULE.subprocess, "run", slow):
            self.assertEqual(MODULE._run(["slow"]), "")


if __name__ == "__main__":
    unittest.main()
