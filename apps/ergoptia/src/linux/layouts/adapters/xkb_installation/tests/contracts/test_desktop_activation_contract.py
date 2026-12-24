"""Exact contracts of the desktop activation shared by both installers.

test_desktop_activation.py proves the behaviours behind issue #84 one desktop
at a time. This file pins the rest on a machine of fake commands
(fake_commands.py): each command line, what the user reads after it, every
refusal and every read-back.
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
INSTALLER_DIR = TESTS_DIR.parents[1]
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(INSTALLER_DIR))

import desktop_activation as activation  # noqa: E402
from desktop_activation import CleanupStatus, CommandCaptureStatus  # noqa: E402
from fake_commands import Commands, Settings, errors_of, output_of  # noqa: E402
from layout_package import LayoutSpec  # noqa: E402
from product_names import BUS_ROOT  # noqa: E402

ERGOPTI = LayoutSpec("ergopti")
LEGACY = LayoutSpec("fr", "Ergopti_v2_2_1")
GNOME_GET = "gsettings get org.gnome.desktop.input-sources "
GNOME_SET = "gsettings set org.gnome.desktop.input-sources "
KDE_READ = "kreadconfig6 --file kxkbrc --group Layout --key "
KDE_WRITE = "kwriteconfig6 --file kxkbrc --group Layout --key "
TIMEOUT = subprocess.TimeoutExpired("tool", 1)


class ActivationTestCase(unittest.TestCase):
    """No environment, no root, no waiting."""

    def setUp(self):
        self.environ = self.start(mock.patch.dict(os.environ, {}, clear=True))
        self.sleeps = []
        self.clock = [100.0]
        self.start(mock.patch.object(activation, "running_as_root", return_value=False))
        self.start(mock.patch.object(activation.time, "sleep", self.sleep))
        self.start(mock.patch.object(activation.time, "monotonic", lambda: self.clock[0]))

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.clock[0] += seconds

    def commands(self, *tools):
        return Commands(*tools).install(self)

    def settings(self, *tools, **values):
        return Settings(*tools, **values).install(self)

    def folder(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        return Path(owner.name)


# ==============================
# ===== 1/ The process =====
# ==============================


class ProcessGuardTests(ActivationTestCase):
    def test_both_streams_become_utf8(self):
        calls = []
        working = SimpleNamespace(reconfigure=lambda **options: calls.append(options))
        for refusal in (OSError("closed"), ValueError("detached")):
            broken = SimpleNamespace(reconfigure=mock.Mock(side_effect=refusal))
            with mock.patch.object(sys, "stdout", broken), mock.patch.object(
                sys, "stderr", working
            ):
                activation.force_utf8_stdio()
        with mock.patch.object(sys, "stdout", object()), mock.patch.object(sys, "stderr", working):
            activation.force_utf8_stdio()
        self.assertEqual(calls, [{"encoding": "utf-8", "errors": "replace"}] * 3)

    def run_cli(self, main):
        with mock.patch.object(activation, "force_utf8_stdio") as forced:
            result = errors_of(activation.run_cli, main, ["a"])
        forced.assert_called_once_with()
        return result

    def test_a_program_ends_with_a_usable_report(self):
        self.assertEqual(self.run_cli(lambda argv: {"a": 7}[argv[0]]), (7, ""))
        self.assertEqual(
            self.run_cli(mock.Mock(side_effect=KeyboardInterrupt)),
            (130, "\n⚠️  Interrompu par l'utilisateur.\n"),
        )
        with self.assertRaises(SystemExit) as caught:
            self.run_cli(mock.Mock(side_effect=SystemExit(5)))
        self.assertEqual(caught.exception.code, 5)
        code, report = self.run_cli(mock.Mock(side_effect=RuntimeError("the cause")))
        self.assertEqual(code, 4)
        lines = report.splitlines()
        self.assertEqual(
            lines[:3],
            [
                "",
                "❌ Erreur interne de l'installeur. Copiez le bloc ci-dessous dans le rapport "
                "de bug :",
                "Traceback (most recent call last):",
            ],
        )
        self.assertEqual(lines[-2], "RuntimeError: the cause")
        self.assertRegex(lines[-1], r"^   Python \d+\.\d+\.\d+\S* \(%s\) sur \S+" % sys.executable)


class SessionTests(ActivationTestCase):
    def test_the_desktop_names(self):
        tokens = activation.desktop_tokens
        self.assertEqual(
            tokens(
                {
                    "XDG_CURRENT_DESKTOP": "ubuntu:GNOME; ",
                    "XDG_SESSION_DESKTOP": " Pop ;x",
                    "DESKTOP_SESSION": "plasma",
                    "OTHER": "sway",
                }
            ),
            {"ubuntu", "gnome", "pop", "x", "plasma"},
        )
        self.assertEqual(tokens({}), set())
        self.environ["XDG_CURRENT_DESKTOP"] = "KDE"
        self.assertEqual(tokens(), {"kde"})
        self.assertEqual(tokens({}), set())

    def test_the_session_type(self):
        for environ, kind in (
            ({}, "unknown"),
            ({"XDG_SESSION_TYPE": " Wayland "}, "wayland"),
            ({"XDG_SESSION_TYPE": "x11", "WAYLAND_DISPLAY": "w"}, "x11"),
            ({"XDG_SESSION_TYPE": "tty", "WAYLAND_DISPLAY": "w", "DISPLAY": ":0"}, "wayland"),
            ({"DISPLAY": ":0"}, "x11"),
        ):
            self.assertEqual(activation.session_type(environ), kind)
        self.environ["DISPLAY"] = ":0"
        self.assertEqual(activation.session_type(), "x11")
        self.assertEqual(activation.session_type({}), "unknown")

    def test_the_owner_of_the_setting(self):
        owners = {
            "gnome": (
                "gnome gnome-classic gnome-flashback budgie budgie-desktop unity ubuntu "
                "pantheon pop zorin"
            ),
            "kde": "kde plasma kde-plasma",
            "compositor": "hyprland sway niri river wayfire labwc",
            None: "xfce lxqt",
        }
        for owner, names in owners.items():
            for name in names.split():
                with self.subTest(name):
                    self.assertEqual(activation.owning_desktop({name, "other"}), owner)
        self.assertIsNone(activation.owning_desktop(set()))
        self.assertIsNone(activation.compositor_hint({"gnome"}))

    def test_the_session_in_words(self):
        self.assertEqual(activation.describe_session({}), "session unknown, bureau <inconnu>")
        self.environ.update(XDG_CURRENT_DESKTOP="KDE", XDG_SESSION_TYPE="x11")
        self.assertEqual(activation.describe_session(), "session x11, bureau KDE")
        self.assertEqual(activation.describe_session({}), "session unknown, bureau <inconnu>")

    def test_the_snippet_of_each_compositor(self):
        for name, path, plain, variant in (
            (
                "hyprland",
                "~/.config/hypr/hyprland.conf",
                "input {|    kb_layout = ergopti|}",
                "input {|    kb_layout = fr|    kb_variant = Ergopti_v2_2_1|}",
            ),
            (
                "sway",
                "~/.config/sway/config",
                'input * {|    xkb_layout "ergopti"|}',
                'input * {|    xkb_layout "fr"|    xkb_variant "Ergopti_v2_2_1"|}',
            ),
            (
                "niri",
                "~/.config/niri/config.kdl",
                'input {|    keyboard {|        xkb {|            layout "ergopti"|        }|    }|}',
                'input {|    keyboard {|        xkb {|            layout "fr"|'
                '            variant "Ergopti_v2_2_1"|        }|    }|}',
            ),
            (
                "river",
                "~/.config/river/init",
                "riverctl keyboard-layout ergopti",
                "riverctl keyboard-layout -variant Ergopti_v2_2_1 fr",
            ),
            (
                "wayfire",
                "~/.config/wayfire.ini",
                "[input]|xkb_layout = ergopti",
                "[input]|xkb_layout = fr|xkb_variant = Ergopti_v2_2_1",
            ),
            (
                "labwc",
                "~/.config/labwc/environment",
                "XKB_DEFAULT_LAYOUT=ergopti",
                "XKB_DEFAULT_LAYOUT=fr|XKB_DEFAULT_VARIANT=Ergopti_v2_2_1",
            ),
        ):
            with self.subTest(name):
                file, builder = activation.compositor_hint({name})
                self.assertEqual(file, path)
                self.assertEqual("|".join(builder(ERGOPTI)), plain)
                self.assertEqual("|".join(builder(LEGACY)), variant)


class DistributionTests(ActivationTestCase):
    def release(self, texts):
        def read(path, encoding):
            self.assertEqual(encoding, "utf-8")
            if str(path) not in texts:
                raise FileNotFoundError(str(path))
            return texts[str(path)]

        return mock.patch.object(Path, "read_text", read)

    def test_the_release_fields(self):
        text = "ID=arch\nNAME=\"Arch 'x'\"\n Q = 'v' \nnothing\n=orphan\nURL=a=b\n"
        fields = {"ID": "arch", "NAME": "Arch 'x", "Q": "v", "URL": "a=b"}
        with self.release({"/etc/os-release": text, "/usr/lib/os-release": "ID=other"}):
            self.assertEqual(activation.os_release(), fields)
        with self.release({"/usr/lib/os-release": "ID=other"}):
            self.assertEqual(activation.os_release(), {"ID": "other"})
        with self.release({}):
            self.assertEqual(activation.os_release(), {})

    def test_the_package_that_provides_xkbcli(self):
        apt, dnf = "libxkbcommon-tools (apt)", "libxkbcommon-utils (dnf)"
        zypper = "libxkbcommon-tools (zypper)"
        for text, package in (
            ("ID=debian", apt),
            ("ID=Ubuntu", apt),
            ("ID=fedora", dnf),
            ("ID=rhel", dnf),
            ("ID=centos", dnf),
            ("ID=suse", zypper),
            ("ID=opensuse", zypper),
            ("ID=arch", "libxkbcommon (pacman)"),
            ("ID=alpine", "libxkbcommon-tools (apk)"),
            ("ID=void", "libxkbcommon (xbps)"),
            ('ID=mint\nID_LIKE="x debian"', apt),
            ("ID=mint", "libxkbcommon-tools ou libxkbcommon-utils selon la distribution"),
        ):
            with self.subTest(text), self.release({"/etc/os-release": text}):
                self.assertEqual(activation.xkbcli_package_hint(), package)


# =========================
# ===== 2/ Privileges =====
# =========================


class IdentityTests(ActivationTestCase):
    ENTRY = SimpleNamespace(pw_name="me", pw_dir="/home/me", pw_uid=1234, pw_gid=5678)

    def setUp(self):
        super().setUp()
        import pwd

        def named(name):
            if name != "me":
                raise KeyError(name)
            return self.ENTRY

        def numbered(uid):
            if uid not in (0, 1234):
                raise KeyError(uid)
            return self.ENTRY if uid else SimpleNamespace(pw_name="root")

        self.start(mock.patch.object(pwd, "getpwnam", named))
        self.start(mock.patch.object(pwd, "getpwuid", numbered))

    def test_root(self):
        with mock.patch.object(os, "geteuid", return_value=0):
            self.assertIs(ORIGINAL_RUNNING_AS_ROOT(), True)
        with mock.patch.object(os, "geteuid", return_value=1):
            self.assertIs(ORIGINAL_RUNNING_AS_ROOT(), False)
        with mock.patch.object(os, "geteuid", None):
            self.assertIs(ORIGINAL_RUNNING_AS_ROOT(), False)

    def test_the_desktop_user(self):
        for environ, user in (
            ({}, None),
            ({"SUDO_USER": " me "}, "me"),
            ({"SUDO_USER": "root", "DOAS_USER": "you"}, "you"),
            ({"SUDO_USER": "root"}, None),
            ({"PKEXEC_UID": "1234"}, "me"),
            ({"PKEXEC_UID": "0"}, None),
            ({"PKEXEC_UID": "77"}, None),
            ({"PKEXEC_UID": "x"}, None),
        ):
            with self.subTest(environ), mock.patch.dict(os.environ, environ, clear=True):
                self.assertEqual(activation.desktop_user(), user)

    def test_the_home_that_receives_user_files(self):
        self.environ["HOME"] = "/root"
        with mock.patch.object(os, "getuid", return_value=8), mock.patch.object(
            os, "getgid", return_value=9
        ):
            self.assertEqual(activation.resolve_user_identity(), (Path("/root"), 8, 9))
            self.environ["SUDO_USER"] = "gone"
            self.assertEqual(activation.resolve_user_identity(), (Path("/root"), 8, 9))
        with mock.patch.object(os, "getuid", None), mock.patch.object(os, "getgid", None):
            self.assertEqual(activation.resolve_user_identity(), (Path("/root"), None, None))
        self.environ["SUDO_USER"] = "me"
        self.assertEqual(activation.resolve_user_identity(), (Path("/home/me"), 1234, 5678))
        self.environ["ERGOPTI_XKB_USER_HOME"] = "/sandbox"
        self.assertEqual(activation.resolve_user_identity(), (Path("/sandbox"), None, None))

    def test_the_session_bus(self):
        self.assertEqual(activation.session_bus_env("you"), {})
        for exists, expected in (
            (False, {}),
            (
                True,
                {
                    "XDG_RUNTIME_DIR": "/run/user/1234",
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1234/bus",
                },
            ),
        ):
            with mock.patch.object(Path, "is_dir", autospec=True, return_value=exists) as asked:
                self.assertEqual(activation.session_bus_env("me"), expected)
            asked.assert_called_once_with(Path("/run/user/1234"))

    def test_quoting(self):
        self.assertEqual(activation.shell_quote("it's"), "'it'\\''s'")
        self.assertEqual(activation.shell_join(["a", "b c", ""]), "a 'b c' ''")
        self.assertEqual(activation.shell_join(["a"], {"Z": "1", "B": "x y"}), "B='x y' Z='1' a")

    def test_the_command_that_drops_the_privileges(self):
        environment = {"Z": "1", "A": "2 3"}
        for tool, expected in (
            ("runuser", ["runuser", "-u", "me", "--", "env", "A=2 3", "Z=1", "p", "q r"]),
            ("sudo", ["sudo", "-u", "me", "env", "A=2 3", "Z=1", "p", "q r"]),
            ("su", ["su", "me", "-c", "'env' 'A=2 3' 'Z=1' 'p' 'q r'"]),
        ):
            self.assertEqual(
                activation.build_drop_command(tool, "me", environment, ["p", "q r"]), expected
            )

    def test_running_again_without_privileges(self):
        commands = self.commands()
        self.assertEqual(output_of(activation.rerun_unprivileged, ["p"]), (None, ""))
        self.environ["SUDO_USER"] = "me"
        self.assertEqual(output_of(activation.rerun_unprivileged, ["p"]), (None, ""))
        kept = {
            "DISPLAY": ":0",
            "XAUTHORITY": "/x",
            "XDG_CURRENT_DESKTOP": "KDE",
            "XDG_SESSION_TYPE": "x11",
            "WAYLAND_DISPLAY": "w",
            "PATH": "/bin",
        }
        self.environ.update(kept, LD_PRELOAD="/evil")
        line = "   ↩️  Activation relancée sans privilèges pour l'utilisateur me.\n"
        words = " ".join("%s=%s" % pair for pair in sorted({**kept, "BUS": "b"}.items()))
        self.start(mock.patch.object(activation, "session_bus_env", lambda user: {"BUS": "b"}))
        for tool, start in (("su", "su me -c"), ("sudo", "sudo -u me"), ("runuser", "runuser -u")):
            commands.tools.add(tool)
            commands.answer(tool, code=3)
            self.assertEqual(output_of(activation.rerun_unprivileged, ["p"]), (3, line))
            self.assertTrue(commands.calls[-1].startswith(start), commands.calls[-1])
        self.assertEqual(commands.calls[-1], "runuser -u me -- env %s p" % words)
        self.assertEqual(commands.options[-1]["timeout"], 180)
        for name in kept:
            del self.environ[name]
        activation.rerun_unprivileged(["p"])
        self.assertEqual(commands.calls[-1], "runuser -u me -- env BUS=b p")
        commands.answer("runuser", error=OSError("denied"))
        self.assertEqual(
            output_of(activation.rerun_unprivileged, ["p"]),
            (None, line + "   ⚠️  Relance sans privilèges impossible (denied).\n"),
        )
        commands.answer("runuser", error=TIMEOUT)
        self.assertIsNone(activation.rerun_unprivileged(["p"]))

    def test_no_desktop_user_starts_nothing(self):
        commands = self.commands("runuser", "sudo", "su")
        self.assertEqual(output_of(activation.rerun_unprivileged, ["p"]), (None, ""))
        self.assertEqual(commands.calls, [])

    def test_the_home_without_another_user(self):
        self.environ["HOME"] = "/home/here"
        self.assertEqual(
            activation.resolve_user_identity(), (Path("/home/here"), os.getuid(), os.getgid())
        )

    def test_the_announcement_precedes_the_childs_output(self):
        commands = self.commands("su")
        self.environ["SUDO_USER"] = "me"
        printed = []

        def record(*arguments, **options):
            printed.append(options)

        commands.answer("su", lambda *_: self.assertEqual(printed, [{"flush": True}]) or "")
        with mock.patch("builtins.print", record):
            self.assertEqual(activation.rerun_unprivileged(["p"]), 0)


ORIGINAL_RUNNING_AS_ROOT = activation.running_as_root


# ============================
# ===== 3/ Command calls =====
# ============================


class CommandTests(ActivationTestCase):
    def test_capture(self):
        commands = self.commands("tool")
        self.assertIsNone(activation.run_capture(["absent"]))
        commands.answer("tool", "text\n", err="noise")
        self.assertEqual(activation.run_capture(["tool"]), "text\n")
        self.assertEqual(commands.options[-1]["timeout"], 15)
        self.assertIsNone(commands.options[-1]["env"])
        self.environ.update(A="1", B="2")
        activation.run_capture(["tool"], timeout=4, env={"B": "3"})
        self.assertEqual(commands.options[-1]["env"], {"A": "1", "B": "3"})
        self.assertEqual(commands.options[-1]["timeout"], 4)
        commands.answer("tool", "text", code=1)
        self.assertIsNone(activation.run_capture(["tool"]))
        commands.answer("tool", error=TIMEOUT)
        self.assertIsNone(activation.run_capture(["tool"]))

    def test_capture_with_its_status(self):
        commands = self.commands("tool")
        run = activation.run_capture_status
        self.assertEqual(run(["absent"]), (CommandCaptureStatus.ABSENT, ""))
        commands.answer("tool", "text", err="noise")
        self.assertEqual(run(["tool"]), (CommandCaptureStatus.SUCCEEDED, "text"))
        self.assertEqual(commands.options[-1]["timeout"], 15)
        commands.answer("tool", "text", code=1)
        self.assertEqual(run(["tool"]), (CommandCaptureStatus.FAILED, ""))
        for error in (TIMEOUT, PermissionError("denied")):
            commands.answer("tool", error=error)
            self.assertEqual(run(["tool"]), (CommandCaptureStatus.FAILED, ""))

    def test_reported_commands(self):
        commands = self.commands("tool")
        run = lambda: output_of(activation.run_reported, ["tool"], "Label")  # noqa: E731
        commands.answer("tool", "ignored")
        self.assertEqual(run(), (True, "   ✅ Label.\n"))
        self.assertEqual(commands.options[-1]["timeout"], 30)
        lines = ["l%d" % number for number in range(12)]
        commands.answer("tool", "\n" + "\n".join(lines[:4]) + "\n", 3, "\n".join(lines[4:]))
        self.assertEqual(
            run(),
            (
                False,
                "   ⚠️  Label : échec (code 3).\n"
                + "".join("      %s\n" % line for line in lines[:10]),
            ),
        )
        commands.answer("tool", code=4)
        self.assertEqual(run(), (False, "   ⚠️  Label : échec (code 4).\n"))
        commands.answer("tool", error=OSError("denied"))
        self.assertEqual(
            run(), (False, "   ⚠️  Label : impossible de lancer la commande (denied).\n")
        )
        commands.answer("tool", error=TIMEOUT)
        self.assertIs(run()[0], False)

    def test_the_version_probes(self):
        packages = ("libxkbcommon", "xkeyboard-config")
        for function, expected in (
            (
                activation.libxkbcommon_version,
                [
                    "xkbcli --version",
                    "pkg-config --modversion xkbcommon",
                    "pacman -Q " + packages[0],
                    "dpkg-query -W -f=${Version} libxkbcommon0",
                    "rpm -q --queryformat %{VERSION} " + packages[0],
                    "apk list --installed " + packages[0],
                    "xbps-query -p pkgver " + packages[0],
                ],
            ),
            (
                activation.xkeyboard_config_version,
                [
                    "pkg-config --modversion " + packages[1],
                    "pacman -Q " + packages[1],
                    "dpkg-query -W -f=${Version} xkb-data",
                    "rpm -q --queryformat %{VERSION} " + packages[1],
                    "apk list --installed " + packages[1],
                    "xbps-query -p pkgver " + packages[1],
                ],
            ),
        ):
            commands = self.commands(*[line.split()[0] for line in expected])
            self.assertIsNone(self.silent_probe(commands, function))
            self.assertEqual(commands.take(), expected)
            # The first tool that answers a version wins.
            commands.answer(expected[-2], "v 1.2.3")
            commands.answer(expected[-1], "9.9")
            self.assertEqual(function(), (1, 2, 3))
            self.assertEqual(len(commands.take()), len(expected) - 1)
            commands.tools.clear()
            self.assertIsNone(function())
            self.assertEqual(commands.calls, [], "an absent tool is not started")
        self.assertEqual(
            activation.probe_version((["absent"],)), None, "nothing answered, nothing invented"
        )

    @staticmethod
    def silent_probe(commands, function):
        for tool in commands.tools:
            commands.answer(tool, "none")
        return function()

    def test_a_probe_names_the_command_that_answered(self):
        self.commands("tool").answer("tool", "2.4")
        self.assertEqual(activation.probe_version((["tool", "-v"],)), ((2, 4, 0), ["tool", "-v"]))


# ====================
# ===== 4/ GNOME =====
# ====================


class GnomeTests(ActivationTestCase):
    FR, ERG = "('xkb', 'fr')", "('xkb', 'ergopti')"

    def test_the_schema_registry(self):
        commands = self.commands()
        status = activation._gnome_schema_status
        self.assertEqual(status(), CommandCaptureStatus.FAILED)
        self.assertEqual(commands.calls, [])
        commands.tools.add("gsettings")
        self.environ["LC_ALL"] = "fr_FR.UTF-8"
        self.environ["KEPT"] = "1"
        schema = "org.gnome.desktop.input-sources"
        for out, code, err, expected in (
            ("a\n%s\n" % schema, 0, "", CommandCaptureStatus.SUCCEEDED),
            ("a\n%s.other\n" % schema, 0, "", CommandCaptureStatus.ABSENT),
            ("", 1, "No schemas installed\n", CommandCaptureStatus.ABSENT),
            ("", 2, "No schemas installed\n", CommandCaptureStatus.FAILED),
            ("x", 1, "No schemas installed\n", CommandCaptureStatus.FAILED),
            (" \n", 1, "No schemas installed\n", CommandCaptureStatus.ABSENT),
            ("", 1, "Failed to connect", CommandCaptureStatus.FAILED),
        ):
            with self.subTest(out=out, code=code, err=err):
                commands.answer("gsettings list-schemas", out, code, err)
                self.assertEqual(status(), expected)
        self.assertEqual(commands.options[-1]["env"], {"LC_ALL": "C", "KEPT": "1"})
        self.assertEqual(commands.options[-1]["timeout"], 15)
        for error in (TIMEOUT, OSError("denied")):
            commands.answer("gsettings list-schemas", error=error)
            self.assertEqual(status(), CommandCaptureStatus.FAILED)

    def apply(self, tokens=("gnome",), specs=(ERGOPTI,)):
        return output_of(activation.apply_gnome, list(specs), set(tokens))

    def test_the_layout_becomes_the_first_source_and_the_active_one(self):
        machine = self.settings(sources="[%s]" % self.FR)
        machine.values["mru-sources"] = "[%s]" % self.FR
        switched = self.start(mock.patch.object(activation, "_gnome_switch_running_shell"))
        merged = "[%s, %s]" % (self.ERG, self.FR)
        self.assertEqual(
            self.apply(),
            (
                True,
                "   ✅ GNOME : disposition placée en tête de vos sources.\n"
                "   ✅ GNOME : valeur confirmée %s.\n"
                "   ✅ GNOME : disposition marquée comme la plus récente.\n" % merged,
            ),
        )
        self.assertEqual(
            machine.take(),
            [
                GNOME_GET + "sources",
                GNOME_SET + "sources " + merged,
                GNOME_GET + "sources",
                GNOME_GET + "mru-sources",
                GNOME_SET + "mru-sources " + merged,
            ],
        )
        self.assertEqual(self.sleeps, [1.0], "the Shell rewrites its own list first")
        switched.assert_called_once_with("xkb:ergopti")
        # Applying again changes nothing and waits for nothing.
        self.assertEqual(
            self.apply(),
            (
                True,
                "   ✅ GNOME : la disposition est déjà en première position.\n"
                "   ✅ GNOME : déjà la disposition la plus récente.\n",
            ),
        )
        self.assertEqual(machine.take(), [GNOME_GET + "sources", GNOME_GET + "mru-sources"])
        self.assertEqual(self.sleeps, [1.0])
        switched.reset_mock()
        machine.values["mru-sources"] = None
        self.assertEqual(
            self.apply(tokens=("xfce",)),
            (
                True,
                "   ✅ GNOME : la disposition est déjà en première position.\n"
                "   ℹ️  GNOME : liste des dispositions récentes illisible, étape ignorée.\n",
            ),
        )
        switched.assert_not_called()

    def test_each_failure_is_told(self):
        machine = self.settings(sources=None)
        for tokens, text in (
            (
                ("gnome",),
                "   ⚠️  GNOME détecté mais gsettings est injoignable : la disposition n'a pas pu "
                "être activée automatiquement.\n",
            ),
            (("xfce",), "   ℹ️  Schéma GNOME absent : étape GNOME ignorée.\n"),
        ):
            self.assertEqual(self.apply(tokens), (False, text))
        machine.values["sources"] = "garbage"
        self.assertEqual(
            self.apply(),
            (
                False,
                "   ⚠️  Valeur gsettings illisible : elle est laissée intacte (garbage).\n",
            ),
        )
        machine.values["sources"] = "[%s]" % self.FR
        machine.ignored.add("sources")
        placed = "   ✅ GNOME : disposition placée en tête de vos sources.\n"
        lost = (
            "   ❌ GNOME : la valeur n'a pas été enregistrée (relue : %s). Lancez l'activation "
            "depuis votre session graphique, sans sudo.\n"
        )
        self.assertEqual(self.apply(), (False, placed + lost % ("[%s]" % self.FR)))
        answers = iter([(0, "[%s]\n" % self.FR), (1, "")])
        machine.answer(GNOME_GET.strip() + " sources", lambda *_: next(answers))
        self.assertEqual(self.apply(), (False, placed + lost % "[]"))
        machine.answer(GNOME_GET.strip() + " sources", machine.read_gnome)
        machine.refused.add("sources")
        self.assertIs(self.apply()[0], False)
        self.assertNotIn(GNOME_GET + "mru-sources", machine.calls)

    def test_what_the_running_shell_did(self):
        for state, text in (
            ("switched", "   ✅ GNOME : disposition activée dans la session en cours.\n"),
            (
                "extension_missing",
                "   ℹ️  GNOME : l'extension Ergopti n'est pas active ; la disposition sera "
                "active à la prochaine connexion.\n",
            ),
            (
                "unlisted",
                "   ℹ️  GNOME Shell ne connaît pas encore cette disposition : elle sera active "
                "à la prochaine connexion.\n",
            ),
            (
                "failed",
                "   ⚠️  GNOME : la session en cours n'a pas changé de disposition ; elle sera "
                "active à la prochaine connexion.\n",
            ),
        ):
            with mock.patch.object(
                activation, "gnome_activate_when_listed", return_value=state
            ) as asked:
                self.assertEqual(
                    output_of(activation._gnome_switch_running_shell, "xkb:x"), (None, text)
                )
            asked.assert_called_once_with("xkb:x")

    def test_the_extension(self):
        commands = self.commands()
        ask = lambda: activation.gnome_extension_activate("xkb:ergopti")  # noqa: E731
        self.assertEqual(ask(), "failed")
        self.assertEqual(commands.calls, [])
        commands.tools.add("gdbus")
        self.environ.update(LC_ALL="fr", KEPT="1")
        missing = "Error: GDBus.Error:org.freedesktop.DBus.Error.%s: x"
        for out, code, err, state in (
            ("(true,)\n", 0, "", "switched"),
            ("(false,)\n", 0, "", "unlisted"),
            ("()\n", 0, "", "failed"),
            ("(true,)\n", 1, "", "failed"),
            ("", 1, missing % "UnknownMethod", "extension_missing"),
            ("", 1, missing % "UnknownObject", "extension_missing"),
            ("", 1, missing % "UnknownInterface", "extension_missing"),
            ("", 1, missing % "ServiceUnknown", "failed"),
        ):
            with self.subTest(out=out, err=err):
                commands.answer("gdbus", out, code, err)
                self.assertEqual(ask(), state)
        self.assertEqual(
            commands.calls[-1],
            "gdbus call --session --dest org.gnome.Shell --object-path /fr/ergopti/InputSource "
            f"--method {BUS_ROOT}.InputSource1.Activate 'xkb:ergopti'",
        )
        self.assertEqual(commands.options[-1]["env"], {"LC_ALL": "C", "KEPT": "1"})
        self.assertEqual(commands.options[-1]["timeout"], 15)
        for error in (TIMEOUT, OSError("denied")):
            commands.answer("gdbus", error=error)
            self.assertEqual(ask(), "failed")

    def test_the_wait_for_the_shell_is_bounded(self):
        asked = self.start(mock.patch.object(activation, "gnome_extension_activate"))
        asked.side_effect = ["unlisted", "unlisted", "switched"]
        self.assertEqual(activation.gnome_activate_when_listed("xkb:x"), "switched")
        self.assertEqual(asked.call_args_list, [mock.call("xkb:x")] * 3)
        self.assertEqual(self.sleeps, [0.2, 0.2])
        asked.side_effect = None
        asked.return_value = "unlisted"
        started = self.clock[0]
        self.assertEqual(activation.gnome_activate_when_listed("xkb:x"), "unlisted")
        self.assertAlmostEqual(self.clock[0] - started, 10.0, delta=0.21)
        self.assertGreaterEqual(self.clock[0] - started, 10.0)
        self.clock[0] = 0.0
        asked.reset_mock()
        with mock.patch.object(activation, "WAYLAND_READBACK_SECONDS", 0.4):
            activation.gnome_activate_when_listed("xkb:x")
        self.assertEqual(asked.call_count, 3, "the deadline itself is the end")


# ==================
# ===== 5/ KDE =====
# ==================


class KdeTests(ActivationTestCase):
    def apply(self, tokens=("kde",), specs=(ERGOPTI,)):
        return output_of(activation.apply_kde, list(specs), set(tokens))

    def test_the_whole_configuration(self):
        machine = self.settings(LayoutList="us,fr", VariantList=",bepo", DisplayNames="US")
        self.assertEqual(
            self.apply(specs=(LEGACY,)),
            (
                True,
                "   ✅ KDE : dispositions.\n"
                "   ✅ KDE : variantes.\n"
                "   ✅ KDE : noms affichés.\n"
                "   ✅ KDE : liste de dispositions activée.\n",
            ),
        )
        self.assertEqual(
            machine.take(),
            [KDE_READ + key for key in ("LayoutList", "VariantList", "DisplayNames", "Use")]
            + [
                KDE_WRITE + "LayoutList fr,us,fr",
                KDE_WRITE + "VariantList Ergopti_v2_2_1,,bepo",
                KDE_WRITE + "DisplayNames ,US,",
                KDE_WRITE + "Use true",
            ],
        )
        # A second application only reads, then asks the daemon to reread.
        machine.values["Use"] = "True"
        self.assertEqual(
            self.apply(specs=(LEGACY,)),
            (True, "   ✅ KDE : la disposition est déjà en première position.\n"),
        )
        self.assertEqual(len(machine.take()), 4)

    def test_the_daemons_are_told_only_after_a_success(self):
        machine = self.settings("kreadconfig5", "kwriteconfig5", "dbus-send", "qdbus", Use="true")
        for name in ("dbus-send", "qdbus", "qdbus-qt6", "qdbus6"):
            machine.answer(name)
        reload_lines = (
            "   ✅ KDE : rechargement de la configuration clavier.\n"
            "   ✅ KDE : reconfiguration de KWin.\n"
        )
        applied, text = self.apply()
        self.assertEqual(
            (applied, text),
            (True, "   ✅ KDE : dispositions.\n   ✅ KDE : variantes.\n" + reload_lines),
        )
        calls = machine.take()
        self.assertEqual(
            calls[-4:],
            [
                "kwriteconfig5 --file kxkbrc --group Layout --key LayoutList ergopti",
                "kwriteconfig5 --file kxkbrc --group Layout --key VariantList ",
                "dbus-send --session --type=signal /Layouts org.kde.keyboard.reloadConfig",
                "qdbus org.kde.KWin /KWin org.kde.KWin.reconfigure",
            ],
        )
        self.assertTrue(calls[0].startswith("kreadconfig5 "))
        for name in ("qdbus-qt6", "qdbus6"):
            machine.tools.add(name)
            self.apply()
            self.assertEqual(
                machine.take()[-1], name + " org.kde.KWin /KWin org.kde.KWin.reconfigure"
            )
        for key in ("LayoutList", "VariantList", "DisplayNames", "Use"):
            with self.subTest(key):
                machine.values = {"LayoutList": "us", "DisplayNames": "US", "Use": "false"}
                machine.refused = {key}
                self.assertIs(self.apply()[0], False)
                self.assertNotIn("dbus-send", " ".join(machine.take()))
                self.assertEqual(
                    machine.values["Use"], "false" if key == "Use" else "true", "each step is tried"
                )

    def test_the_newest_tools_win(self):
        machine = self.commands("kreadconfig5", "kwriteconfig5")
        self.assertEqual(
            (activation._kde_reader(), activation._kde_writer()), ("kreadconfig5", "kwriteconfig5")
        )
        machine.tools |= {"kreadconfig6", "kwriteconfig6"}
        self.assertEqual(
            (activation._kde_reader(), activation._kde_writer()), ("kreadconfig6", "kwriteconfig6")
        )

    def test_each_failure_is_told(self):
        machine = self.settings("other")
        for tokens, text in (
            (("kde",), "   ⚠️  KDE détecté mais kreadconfig est introuvable : étape ignorée.\n"),
            (("xfce",), "   ℹ️  kreadconfig absent : étape KDE ignorée.\n"),
        ):
            self.assertEqual(self.apply(tokens), (False, text))
        machine.tools.add("kreadconfig6")
        self.assertEqual(
            self.apply(),
            (
                False,
                "   ⚠️  KDE : kwriteconfig introuvable, la liste n'a pas été modifiée.\n",
            ),
        )
        machine.values["LayoutList"] = None
        self.assertEqual(
            self.apply(), (False, "   ⚠️  KDE : lecture de kxkbrc impossible, étape ignorée.\n")
        )

    def test_display_names_follow_their_layout(self):
        us, fr = LayoutSpec("us"), LayoutSpec("fr")
        names = activation._kde_display_names
        self.assertIsNone(names([us], "", [us]))
        self.assertEqual(names([us, fr], "US,FR", [fr, ERGOPTI, us]), "FR,,US")
        self.assertEqual(names([us, fr], "US", [fr, us]), ",US")


# =======================
# ===== 6/ Hyprland =====
# =======================

HYPR_LAYOUT, HYPR_VARIANT = "input:kb_layout", "input:kb_variant"


class HyprlandTests(ActivationTestCase):
    def machine(self, layouts, variants):
        machine = self.settings()
        machine.values = {HYPR_LAYOUT: layouts, HYPR_VARIANT: variants}
        return machine

    def test_an_option_that_cannot_be_read(self):
        commands = self.commands("hyprctl")
        for out, value in (
            ('{"str": " us "}', "us"),
            ('{"str": "[[EMPTY]]"}', ""),
            ('{"str": 5}', None),
            ('{"int": 5}', None),
            ('["str"]', None),
            ("no such option", None),
        ):
            commands.answer("hyprctl", out)
            self.assertEqual(activation.hyprland_get("o"), value)
        self.assertEqual(commands.calls[-1], "hyprctl -j getoption o")
        commands.answer("hyprctl", '{"str": "us"}', code=1)
        self.assertIsNone(activation.hyprland_get("o"))
        machine = self.machine("us", None)
        self.assertIsNone(activation.hyprland_read_layouts())
        machine.values = {HYPR_LAYOUT: None, HYPR_VARIANT: ""}
        self.assertIsNone(activation.hyprland_read_layouts())
        machine.values = {HYPR_LAYOUT: "us", HYPR_VARIANT: ""}
        self.assertEqual(activation.hyprland_read_layouts(), ("us", ""))

    def test_a_write_is_proven_by_reading_it_back(self):
        machine = self.machine("us", "")
        accepted = "   ✅ L (input:kb_layout = 'fr')\n"
        refused = "   ❌ L (input:kb_layout = 'de')\n"
        write = activation.hyprland_set
        self.assertEqual(output_of(write, HYPR_LAYOUT, "fr", "L"), (True, accepted))
        self.assertEqual(
            machine.take(),
            ["hyprctl keyword input:kb_layout fr", "hyprctl -j getoption input:kb_layout"],
        )
        machine.ignored.add(HYPR_LAYOUT)
        self.assertEqual(output_of(write, HYPR_LAYOUT, "de", "L"), (False, refused))
        machine.ignored.clear()
        machine.values[HYPR_LAYOUT] = "de"
        machine.refused.add(HYPR_LAYOUT)
        self.assertEqual(output_of(write, HYPR_LAYOUT, "de", "L"), (False, refused))
        machine.answer("hyprctl keyword", "ok", code=1)
        self.assertEqual(output_of(write, HYPR_LAYOUT, "de", "L"), (False, refused))

    def test_a_layout_never_meets_a_variant_it_lacks(self):
        machine = self.machine("us", "intl")
        writes = lambda: [  # noqa: E731
            call for call in machine.take() if call.startswith("hyprctl keyword")
        ]
        activation.hyprland_write_layouts("ergol,us", ",intl", "L")
        self.assertEqual(
            writes(),
            ["hyprctl keyword input:kb_variant ,intl", "hyprctl keyword input:kb_layout ergol,us"],
        )
        activation.hyprland_write_layouts("us", "intl", "L")
        self.assertEqual(
            writes(),
            ["hyprctl keyword input:kb_layout us", "hyprctl keyword input:kb_variant intl"],
        )
        machine.refused.add(HYPR_VARIANT)
        self.assertIs(activation.hyprland_write_layouts("ergol", "", "L"), False)
        self.assertEqual(len(writes()), 1, "the second list is not written after a refusal")

    def test_activation(self):
        machine = self.machine("us", "intl")
        apply = lambda: output_of(activation.apply_hyprland, [ERGOPTI])  # noqa: E731
        self.assertEqual(
            apply(),
            (
                True,
                "   ✅ Hyprland : dispositions (input:kb_variant = ',intl')\n"
                "   ✅ Hyprland : dispositions (input:kb_layout = 'ergopti,us')\n",
            ),
        )
        self.assertEqual(
            apply(), (True, "   ✅ Hyprland : la disposition est déjà en première position.\n")
        )
        machine.values[HYPR_LAYOUT] = None
        self.assertEqual(
            apply(),
            (
                False,
                "   ⚠️  Hyprland : lecture de input:kb_layout impossible (hyprctl), étape ignorée.\n",
            ),
        )

    def test_deactivation(self):
        machine = self.machine("ergopti,us", ",intl")
        owned = lambda spec: spec.layout == "ergopti"  # noqa: E731
        clean = lambda: output_of(activation.deactivate_hyprland, owned)  # noqa: E731
        self.assertEqual(clean(), (CleanupStatus.ABSENT, ""), "another desktop's session")
        self.environ["XDG_CURRENT_DESKTOP"] = "Hyprland"
        machine.tools.remove("hyprctl")
        self.assertEqual(clean(), (CleanupStatus.ABSENT, ""))
        self.assertEqual(machine.calls, [])
        machine.tools.add("hyprctl")
        label = "Hyprland : dispositions Ergopti retirées"
        self.assertEqual(
            clean(),
            (
                CleanupStatus.CHANGED,
                "   ✅ %s (input:kb_layout = 'us')\n   ✅ %s (input:kb_variant = 'intl')\n"
                % (label, label),
            ),
        )
        self.assertEqual(clean(), (CleanupStatus.ABSENT, ""))
        machine.values = {HYPR_LAYOUT: "ergopti", HYPR_VARIANT: ""}
        self.assertEqual(clean()[0], CleanupStatus.CHANGED)
        self.assertEqual(machine.values[HYPR_LAYOUT], "us", "an empty list is spelled out")
        machine.values[HYPR_LAYOUT] = "ergopti"
        machine.refused.add(HYPR_LAYOUT)
        self.assertEqual(clean()[0], CleanupStatus.FAILED)
        machine.values[HYPR_LAYOUT] = None
        self.assertEqual(clean()[0], CleanupStatus.FAILED)


if __name__ == "__main__":
    unittest.main()
