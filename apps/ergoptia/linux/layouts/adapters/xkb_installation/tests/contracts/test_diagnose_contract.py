"""Exact contract of the diagnostic report.

The report is what a user pastes into a bug report, so each line is part of
the program's promise: this file pins every section on a fake machine
(fake_commands.py), with each tool present, absent and failing.
test_diagnose.py runs the real program without any tool.
"""

from __future__ import annotations

import os
import platform
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
INSTALLER_DIR = TESTS_DIR.parents[1]
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(INSTALLER_DIR))

import xkb_diagnose as diagnose  # noqa: E402
from desktop_activation import XkbcompProbe  # noqa: E402
from fake_commands import TIMEOUT, Commands, Settings, output_of  # noqa: E402
from layout_package import InstallerRoots, LayoutSpec  # noqa: E402

TYPE = "ERGOPTI_SEVEN_LEVEL"


def row(label, value):
    return label.ljust(30) + ": " + value + "\n"


def rows(*pairs):
    return "".join(row(*pair) for pair in pairs)


class ReportTestCase(unittest.TestCase):
    """One temporary folder, no environment and no tool."""

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)
        self.home = self.folder / "home"
        self.system = self.folder / "xkb"
        self.roots = InstallerRoots(
            self.folder / "extensions", self.system, self.folder / "cache", True
        )
        self.start(mock.patch.dict(os.environ, {}, clear=True))
        self.replace("resolve_user_identity", return_value=(self.home, 12, 34))
        self.root_user = self.replace("running_as_root", return_value=False)
        self.machine = Commands().install(self)

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def replace(self, name, **options):
        return self.start(mock.patch.object(diagnose, name, **options))

    def write(self, name, content=""):
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def report(self, function, *arguments):
        """The printed text, without the temporary folder."""
        return output_of(function, *arguments)[1].replace(str(self.folder), "~")


# ======================
# ===== 1/ Helpers =====
# ======================


class HelperTests(ReportTestCase):
    def test_the_layout_of_the_report(self):
        self.assertEqual(output_of(diagnose.section, "T")[1], "\n=== T ===\n")
        self.assertEqual(
            output_of(diagnose.item, "Label", 5)[1], "Label                         : 5\n"
        )

        def explode():
            print("before")
            raise ValueError("why")

        self.assertEqual(
            output_of(diagnose.guarded, "T", explode)[1],
            "\n=== T ===\nbefore\n   ⚠️  section interrompue : ValueError: why\n",
        )

    def test_the_output_of_a_command(self):
        run = diagnose.command_output
        self.assertEqual(run(["tool"]), (None, "commande introuvable"))
        self.machine.tools.add("tool")
        self.machine.answer("tool", " out\n", 3, "err\n")
        self.assertEqual(run(["tool"]), (3, "out\nerr"))
        self.assertEqual(self.machine.options[-1]["timeout"], 15)
        self.assertEqual(self.machine.options[-1]["errors"], "replace")
        self.assertEqual(self.machine.options[-1]["encoding"], "utf-8")
        run(["tool"], 4)
        self.assertEqual(self.machine.options[-1]["timeout"], 4)
        self.machine.answer("tool", error=OSError("denied"))
        self.assertEqual(run(["tool"]), (None, "denied"))
        self.machine.answer("tool", error=TIMEOUT)
        self.assertEqual(run(["tool"]), (None, str(TIMEOUT)))
        self.assertEqual(diagnose.first_line("\n a \nb"), "a ")
        self.assertEqual(diagnose.first_line(" \n"), "")

    def test_what_a_path_is(self):
        target = self.write("target", "12345")
        link = self.folder / "link"
        link.symlink_to("target")
        for path, words in (
            (link, "lien symbolique → " + os.path.realpath(str(target))),
            (self.folder, "répertoire"),
            (target, "fichier de 5 octets"),
            (self.folder / "none", "absent"),
        ):
            self.assertEqual(diagnose.describe_path(path), words)
        with mock.patch.object(Path, "is_symlink", side_effect=OSError("denied")):
            self.assertEqual(diagnose.describe_path(target), "illisible (denied)")
        target.chmod(0o640)
        self.assertEqual(diagnose.mode_string(target), "0o640")
        self.assertEqual(diagnose.mode_string(self.folder / "none"), "?")

    def test_the_mentions(self):
        path = self.folder / "file"
        path.write_bytes(b"ERGOPTI ergopti\n\xff ergopti\nergo\nother\n")
        self.assertEqual(diagnose.count_mentions(path), 2)
        self.assertEqual(diagnose.count_mentions(path, "other"), 1)
        self.assertIsNone(diagnose.count_mentions(self.folder / "none"))


# ===============================
# ===== 2/ Host and session =====
# ===============================


class HostTests(ReportTestCase):
    def host(self, *existing):
        with mock.patch.object(Path, "exists", lambda path: str(path) in existing):
            return self.report(diagnose.report_host)

    def test_the_host(self):
        release = self.replace("os_release", return_value={})
        common = [
            ("Noyau / architecture", "%s / %s" % (platform.release(), platform.machine())),
            ("Python", "%s (%s)" % (platform.python_version(), sys.executable)),
        ]
        date, text = self.host().split("\n", 1)
        self.assertRegex(date, r"^Date {26}: \d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$")
        self.assertEqual(
            text,
            rows(
                ("Distribution", "os-release illisible"),
                ("os-release ID / ID_LIKE", "? / -"),
                *common,
                ("Shell", "?"),
                ("Utilisateur", "uid=12 gid=34 home=~/home root=non"),
            ),
        )
        release.return_value = {"PRETTY_NAME": "Mint 1", "ID": "mint", "ID_LIKE": "debian"}
        self.root_user.return_value = True
        os.environ.update(
            SHELL="/bin/sh", SUDO_USER="me", DOAS_USER="you", PKEXEC_UID="12", OTHER="x"
        )
        special = ("/etc/NIXOS", "/run/current-system", "/run/ostree-booted")
        self.assertEqual(
            self.host(*special).split("\n", 1)[1],
            rows(
                ("Distribution", "Mint 1"),
                ("os-release ID / ID_LIKE", "mint / debian"),
                *common,
                ("Shell", "/bin/sh"),
                ("Utilisateur", "uid=12 gid=34 home=~/home root=oui"),
                ("  SUDO_USER", "me"),
                ("  DOAS_USER", "you"),
                ("  PKEXEC_UID", "12"),
                *[
                    (
                        "Système particulier",
                        "%s présent (NixOS / ostree : /usr non modifiable ?)" % path,
                    )
                    for path in special
                ],
            ),
        )

    VARIABLES = (
        "XDG_SESSION_TYPE",
        "WAYLAND_DISPLAY",
        "DISPLAY",
        "XDG_CURRENT_DESKTOP",
        "XDG_SESSION_DESKTOP",
        "DESKTOP_SESSION",
        "XDG_RUNTIME_DIR",
        "DBUS_SESSION_BUS_ADDRESS",
    )

    def test_the_session(self):
        unset = "<non défini>"
        self.assertEqual(
            self.report(diagnose.report_session),
            rows(
                *[(name, unset) for name in self.VARIABLES],
                ("Type de session déduit", "unknown"),
                ("Bureau reconnu", "inconnu (identifiants : aucun)"),
            ),
        )
        os.environ.update({name: "v%d" % n for n, name in enumerate(self.VARIABLES)})
        os.environ.update(XDG_SESSION_TYPE="x11", XDG_CURRENT_DESKTOP="Sway:B")
        shown = dict(XDG_SESSION_TYPE="x11", XDG_CURRENT_DESKTOP="Sway:B")
        self.assertEqual(
            self.report(diagnose.report_session),
            rows(
                *[(name, shown.get(name, "v%d" % n)) for n, name in enumerate(self.VARIABLES)],
                ("Type de session déduit", "x11"),
                ("Bureau reconnu", "compositor (identifiants : b, sway, v4, v5)"),
                ("Fichier du compositeur", "~/.config/sway/config"),
                (
                    "Méthode visible",
                    "Legacy uniquement : Xorg ignore les répertoires d'extensions XKB",
                ),
            ),
        )


# ====================
# ===== 3/ Tools =====
# ====================


class ToolTests(ReportTestCase):
    ASKED = {
        "xkbcli": "--version",
        "xkbcomp": "-version",
        "setxkbmap": "-version",
        "gsettings": "--version",
        "kreadconfig6": None,
        "kreadconfig5": None,
        "kwriteconfig6": None,
        "kwriteconfig5": None,
        "localectl": "--version",
        "dbus-send": None,
        "git": "--version",
        "fzf": "--version",
        "sudo": None,
        "doas": None,
    }

    def setUp(self):
        super().setUp()
        self.replace("xkbcli_package_hint", return_value="the package")
        self.library = self.replace("libxkbcommon_version", return_value=None)
        self.data = self.replace("xkeyboard_config_version", return_value=None)

    def test_no_tool(self):
        unknown = "version indéterminée"
        self.assertEqual(
            self.report(diagnose.report_tools),
            rows(
                *[(name, "absent") for name in self.ASKED],
                ("Paquet fournissant xkbcli", "the package"),
                ("libxkbcommon", unknown),
                ("xkeyboard-config", unknown),
            ),
        )
        self.assertEqual(self.machine.calls, [])

    def test_every_tool(self):
        self.library.return_value = (1, 13, 0)
        self.data.return_value = (2, 45, 0)
        self.machine.tools |= set(self.ASKED) | {"bash"}
        for name, argument in self.ASKED.items():
            if argument:
                self.machine.answer("%s %s" % (name, argument), "%s 1\nmore" % name)
        self.machine.answer("fzf --version", "\n")
        self.machine.answer("bash", "clean\nreason", 7)
        shown = {
            name: "/bin/%s" % name + ("  (%s 1)" % name if argument and name != "fzf" else "")
            for name, argument in self.ASKED.items()
        }
        needed = "%s (Clean requiert >= %s)"
        self.assertEqual(
            self.report(diagnose.report_tools),
            rows(
                *shown.items(),
                ("libxkbcommon", needed % ("1.13.0", "1.13.0")),
                (
                    "xkeyboard-config",
                    needed
                    % ("2.45.0", diagnose.format_version(diagnose.MIN_XKEYBOARDCONFIG_CLEAN)),
                ),
            )
            + "Détecteur de méthode (code 7) :\n   clean\n   reason\n",
        )
        self.assertEqual(
            self.machine.calls,
            ["%s %s" % pair for pair in self.ASKED.items() if pair[1]]
            + ["bash %s" % (INSTALLER_DIR / "detect_installation_method.sh")],
        )
        with mock.patch.object(Path, "is_file", return_value=False):
            self.assertNotIn("Détecteur", self.report(diagnose.report_tools))


# ====================
# ===== 4/ Files =====
# ====================


class FileTests(ReportTestCase):
    VARIABLES = (
        "XKB_DEFAULT_RULES",
        "XKB_DEFAULT_MODEL",
        "XKB_DEFAULT_LAYOUT",
        "XKB_DEFAULT_VARIANT",
        "XKB_DEFAULT_OPTIONS",
        "XKB_CONFIG_ROOT",
        "XKB_CONFIG_EXTRA_PATH",
        "XKB_CONFIG_UNVERSIONED_EXTENSIONS_PATH",
        "XKB_CONFIG_VERSIONED_EXTENSIONS_PATH",
    )
    SANDBOX = ("Bac à sable", "variables ERGOPTI_XKB_* actives, chemins non standard")

    def tree(self):
        return self.report(diagnose.report_xkb_tree, self.roots)

    def test_an_empty_sandbox(self):
        self.assertEqual(
            self.tree(),
            rows(
                self.SANDBOX,
                ("~/xkb", "absent"),
                ("~/extensions", "absent"),
                ("Paquet Clean ~/extensions/ergopti", "absent"),
            )
            .replace("~/xkb".ljust(30), str(self.system).ljust(30).replace(str(self.folder), "~"))
            .replace(
                "~/extensions ".ljust(30),
                str(self.roots.extensions_root).ljust(30).replace(str(self.folder), "~"),
            ),
        )

    def lines(self, function, *arguments):
        """The report as label and value pairs, whatever the folder's length."""
        text = self.report(function, *arguments)
        return [
            tuple(part.rstrip() for part in line.split(": ", 1)) if ": " in line else line
            for line in text.splitlines()
        ]

    def test_an_installed_package(self):
        self.write("extensions/ergopti/symbols/ergopti", "12345").chmod(0o644)
        self.write("extensions/ergopti/rules/evdev.post", "! a\n  b\n").chmod(0o600)
        self.write("extensions/zed/x")
        self.write("xkb/x")
        os.environ.update({name: "v%d" % n for n, name in enumerate(self.VARIABLES)})
        self.assertEqual(
            self.lines(diagnose.report_xkb_tree, self.roots),
            [
                self.SANDBOX,
                ("~/xkb", "répertoire"),
                ("~/extensions", "répertoire"),
                ("  paquets présents", "ergopti, zed"),
                ("Paquet Clean ~/extensions/ergopti", "répertoire"),
                ("  rules/evdev.post", "8 octets, mode 0o600"),
                ("  symbols/ergopti", "5 octets, mode 0o644"),
                "  rules/evdev.post :",
                "     ! a",
                "       b",
            ]
            + [(name, "v%d" % n) for n, name in enumerate(self.VARIABLES)],
        )
        (self.roots.package_dir / "rules/evdev.post").write_bytes(b"caf\xe9\n")
        self.assertIn("     caf\ufffd\n", self.tree())
        (self.roots.package_dir / "rules/evdev.post").unlink()
        self.assertNotIn("rules/evdev.post", self.tree())

    def test_a_real_system_has_two_extension_folders(self):
        real = InstallerRoots(self.roots.extensions_root, self.system, self.folder, False)
        self.roots.extensions_root.mkdir()
        shown = self.start(
            mock.patch.object(diagnose, "describe_path", side_effect=lambda path: "<%s>" % path)
        )
        labels = [str(line[0]) for line in self.lines(diagnose.report_xkb_tree, real)]
        self.assertEqual(
            [label for label in labels if label != "  paquets présents"],
            [
                "~/xkb",
                "/usr/share/xkeyboard-config-2",
                "~/extensions",
                "/usr/share/xkeyboard-config-2.d",
                "Paquet Clean ~/extensions/ergopti",
            ],
        )
        self.assertEqual(shown.call_count, 5)

    def test_an_extension_folder(self):
        folder = self.roots.extensions_root
        folder.mkdir()
        report = lambda: self.lines(diagnose.report_extensions_root, folder)[-1]  # noqa: E731
        self.assertEqual(report(), ("  paquets présents", "aucun"))
        with mock.patch.object(Path, "iterdir", side_effect=OSError("denied")):
            self.assertEqual(report(), ("  paquets présents", "illisible (denied)"))

    LEGACY = ("symbols/fr", "types/extra", "rules/evdev", "rules/evdev.lst", "rules/evdev.xml")

    def test_no_legacy_file(self):
        self.assertEqual(
            self.lines(diagnose.report_legacy, self.roots),
            [("~/xkb/" + name, "absent; sauvegardes : aucune") for name in self.LEGACY]
            + [
                ("Sections Legacy dans symbols/fr", "aucune"),
                ("Liens hérités (génération 2)", "aucun"),
            ],
        )

    def test_the_legacy_files(self):
        self.write(
            "xkb/symbols/fr",
            'xkb_symbols "Ergopti_a" {\nxkb_symbols  "Ergopti_b" {\nxkb_symbols "c"',
        )
        with (self.system / "symbols/fr").open("ab") as symbols:
            symbols.write(b" // caf\xe9")
        for name in ("fr.1", "fr.2", "fr.old", "Ergopti_v2_0_0", "Ergopti_v2_0_1"):
            self.write("xkb/symbols/" + name)
        self.write("xkb/rules/evdev.lst", "none")
        lines = dict(self.lines(diagnose.report_legacy, self.roots))
        mentions = "%d ligne(s) mentionnant ergopti; sauvegardes : %s"
        self.assertEqual(lines["~/xkb/symbols/fr"], mentions % (2, "fr.1, fr.2"))
        self.assertEqual(lines["~/xkb/rules/evdev.lst"], mentions % (0, "aucune"))
        self.assertEqual(lines["Sections Legacy dans symbols/fr"], "Ergopti_a, Ergopti_b")
        self.assertEqual(
            lines["Liens hérités (génération 2)"],
            "~/xkb/symbols/Ergopti_v2_0_0, ~/xkb/symbols/Ergopti_v2_0_1",
        )


# ===============================
# ===== 5/ Desktop settings =====
# ===============================


class SettingsTests(ReportTestCase):
    NONE = rows(
        ("gsettings", "absent (pas de bureau GNOME, ou outils non installés)"),
        ("kxkbrc", "kreadconfig absent (pas de KDE Plasma)"),
    )

    def settings(self):
        """The report, its last line apart: where the Compose file is."""
        text = self.report(diagnose.report_desktop_settings)
        return text.split("~/home/.XCompose")[0]

    def test_no_tool(self):
        self.assertEqual(self.settings(), self.NONE)

    def test_gnome_and_kde(self):
        machine = Settings("gsettings", "kreadconfig5", LayoutList="us", VariantList="x")
        machine.values.update({"sources": "[a]", "mru-sources": None, "Use": None})
        machine.install(self)
        machine.answer(
            "gsettings get org.gnome.desktop.input-sources mru-sources", "", 3, "why\nmore\n"
        )
        expected = rows(
            ("gsettings sources", "[a]"),
            ("gsettings mru-sources", "échec (code 3) : why"),
            ("kxkbrc LayoutList", "us"),
            ("kxkbrc VariantList", "x"),
            ("kxkbrc Use", "échec (code 1)"),
        )
        self.assertEqual(self.settings(), expected)
        self.assertEqual(
            machine.calls[2], "kreadconfig5 --file kxkbrc --group Layout --key LayoutList"
        )
        machine.tools.add("kreadconfig6")
        machine.take()
        self.assertEqual(self.settings(), expected)
        self.assertEqual(
            machine.calls[2], "kreadconfig6 --file kxkbrc --group Layout --key LayoutList"
        )

    def test_the_system_keyboard(self):
        self.machine.tools.add("localectl")
        for layout, variant, pair in (
            ("us", "intl", None),
            ("fr", "Ergopti_v2_2_1", "fr + Ergopti_v2_2_1"),
            ("Ergopti_v2_0_0", "", "Ergopti_v2_0_0"),
        ):
            status = " Locale: x\n VC Keymap: us\n X11 Layout: %s\n X11 Variant: %s\n"
            self.machine.answer("localectl status", status % (layout, variant))
            expected = [
                ("localectl", "VC Keymap: us"),
                ("localectl", "X11 Layout: %s" % layout),
                ("localectl", ("X11 Variant: %s" % variant).strip()),
            ]
            if pair:
                expected += [
                    (
                        "localectl (obsolete)",
                        "le clavier systeme pointe encore sur %s : ancienne installation Ergopti, "
                        "ses couches Shift/AltGr sont mortes" % pair,
                    ),
                    ("  correction", "sudo localectl set-x11-keymap ergopti pc105 ergopti"),
                ]
            self.assertEqual(self.settings(), self.NONE + rows(*expected))

    def test_the_x_keymap(self):
        self.machine.tools.add("setxkbmap")
        self.machine.answer("setxkbmap -query", "rules: evdev\n layout: us\n")
        self.assertEqual(self.settings(), self.NONE)
        os.environ["DISPLAY"] = ":7"
        query = "rules: evdev, layout: us"
        self.assertEqual(self.settings(), self.NONE + row("setxkbmap -query", query))
        os.environ["WAYLAND_DISPLAY"] = "w"
        note = " (Xwayland : peut ne pas refléter le compositeur)"
        self.assertEqual(self.settings(), self.NONE + row("setxkbmap -query", query + note))
        self.machine.answer("setxkbmap -query", "x", 3)
        self.assertEqual(
            self.settings(), self.NONE + row("setxkbmap -query", "échec (code 3)" + note)
        )
        self.machine.tools.clear()
        self.assertEqual(self.settings(), self.NONE)

    def test_the_compose_file(self):
        report = lambda: self.report(  # noqa: E731
            diagnose.report_desktop_settings
        ).split("~/home/.XCompose")[1]
        self.assertEqual(report().strip(), ": absent")
        self.write("home/.XCompose", ' include "%L"\n# Ergopti x\n<a> : "b"\n')
        size, kept = report().split("\n", 1)
        self.assertEqual(size.strip(), ": fichier de 36 octets")
        self.assertEqual(kept, rows(("  ", 'include "%L"'), ("  ", "# Ergopti x")))
        (self.home / ".XCompose").write_bytes(b"# Ergopti caf\xe9\n")
        self.assertEqual(report().split("\n", 1)[1], row("  ", "# Ergopti caf\ufffd"))


# ==========================
# ===== 6/ Compilation =====
# ==========================


class CompilationTests(ReportTestCase):
    def setUp(self):
        super().setUp()
        self.verify = self.replace("verify_keymap", return_value=True)

    def compile(self, roots=None):
        return self.report(diagnose.report_compilation, roots or self.roots)

    @staticmethod
    def result(name, verdict, *configurations):
        return (
            "%s :\n" % name
            + row("  verdict", verdict)
            + "  Configurations testées : %s\n" % ", ".join(configurations)
        )

    def test_nothing_to_compile(self):
        self.assertEqual(
            self.compile(),
            row("Compilation", "impossible : ni xkbcli ni xkbcomp n'est installé"),
        )
        nothing = row(
            "Compilation",
            "aucune disposition Ergopti installée (ni paquet Clean, ni section Legacy)",
        )
        for tool in ("xkbcli", "xkbcomp"):
            self.machine.tools = {tool}
            self.assertEqual(self.compile(), nothing)
        self.verify.assert_not_called()

    def install_both(self):
        self.write("extensions/ergopti/x")
        self.write("xkb/symbols/fr", 'xkb_symbols "Ergopti_v9" {')

    def test_each_installed_layout(self):
        self.install_both()
        self.machine.tools = {"xkbcomp"}
        clean = self.result(
            "paquet Clean « ergopti »",
            "%s",
            *[
                diagnose.describe_rmlvo(specs)
                for specs in (
                    [LayoutSpec("ergopti")],
                    [LayoutSpec("ergopti"), LayoutSpec("us")],
                    [LayoutSpec("us"), LayoutSpec("ergopti")],
                )
            ],
        )
        spec = LayoutSpec("fr", "Ergopti_v9")
        legacy = self.result(
            "installation Legacy « fr+Ergopti_v9 »",
            "%s",
            *[
                diagnose.describe_rmlvo(specs)
                for specs in ([spec], [spec, LayoutSpec("us")], [LayoutSpec("us"), spec])
            ],
        )
        for first, second, words in (
            (True, False, ("utilisable", "INUTILISABLE")),
            (None, True, ("non vérifiable", "utilisable")),
        ):
            self.verify.side_effect = [first, second]
            self.assertEqual(self.compile(), clean % words[0] + legacy % words[1])
        self.verify.side_effect = None
        package = self.roots.package_dir
        for roots, include, extensions, tree in (
            (self.roots, [self.system], self.roots.extensions_root, (self.system,)),
            (
                InstallerRoots(self.roots.extensions_root, self.system, self.folder, False),
                None,
                None,
                (),
            ),
        ):
            self.verify.reset_mock()
            self.compile(roots)
            common = {"include_roots": include, "extensions_root": extensions}
            self.assertEqual(
                self.verify.call_args_list,
                [
                    mock.call(
                        LayoutSpec("ergopti"),
                        TYPE,
                        xkbcomp_probe=XkbcompProbe(
                            "pc+ergopti+inet(evdev)", "complete+ergopti", (package,)
                        ),
                        **common,
                    ),
                    mock.call(
                        spec,
                        TYPE,
                        xkbcomp_probe=XkbcompProbe(
                            "pc+fr(Ergopti_v9)+inet(evdev)", "complete", tree
                        ),
                        **common,
                    ),
                ],
            )

    def registry(self, roots=None):
        text = self.compile(roots)
        self.assertEqual(text.count("Registre"), 1)
        return "Registre" + text.split("Registre")[1]

    def test_the_registry(self):
        self.install_both()
        self.machine.tools = {"xkbcli"}
        shown = lambda value: row("Registre (xkbcli list)", value)  # noqa: E731
        self.machine.answer("xkbcli list", " - layout: Ergopti\nother\n", err=" ergopti 2\n")
        self.assertEqual(self.registry(), shown("- layout: Ergopti; ergopti 2"))
        environment = self.machine.options[-1]["env"]
        self.assertEqual(
            environment,
            {
                "XKB_CONFIG_UNVERSIONED_EXTENSIONS_PATH": str(self.roots.extensions_root),
                "XKB_CONFIG_VERSIONED_EXTENSIONS_PATH": "",
            },
        )
        self.assertEqual(self.machine.options[-1]["timeout"], 30)
        self.assertEqual(self.machine.options[-1]["errors"], "replace")
        self.assertEqual(self.machine.options[-1]["encoding"], "utf-8")
        self.registry(InstallerRoots(self.roots.extensions_root, self.system, self.folder, False))
        self.assertIsNone(self.machine.options[-1]["env"])
        self.machine.answer("xkbcli list", "other", 1)
        self.assertEqual(self.registry(), shown("aucune entrée Ergopti"))
        self.machine.answer("xkbcli list", error=OSError("no ergopti"))
        self.assertEqual(self.registry(), shown("xkbcli list : no ergopti"))
        self.machine.answer("xkbcli list", error=TIMEOUT)
        self.assertEqual(self.registry(), shown("aucune entrée Ergopti"))


# ==========================
# ===== 7/ The program =====
# ==========================


class ProgramTests(ReportTestCase):
    def test_help(self):
        for argument in ("-h", "--help"):
            self.assertEqual(
                output_of(diagnose.main, ["x", argument]),
                (
                    0,
                    "Usage : python3 xkb_diagnose.py\nAffiche un rapport de diagnostic de "
                    "l'installation Ergopti XKB.\n",
                ),
            )

    def test_every_section_in_order(self):
        self.replace("resolve_roots", return_value=self.roots)
        titles = {
            "report_host": "Système",
            "report_session": "Session graphique",
            "report_tools": "Outils et versions",
            "report_xkb_tree": "Arborescence XKB",
            "report_legacy": "Méthode Legacy (fichiers système)",
            "report_desktop_settings": "Réglages de bureau",
            "report_compilation": "Compilation des dispositions installées",
        }
        for name in titles:
            self.replace(name, side_effect=lambda *roots, name=name: print(name, len(roots)))
        given = {"report_xkb_tree", "report_legacy", "report_compilation"}
        self.assertEqual(
            output_of(diagnose.main, []),
            (
                0,
                "===== Diagnostic Ergopti XKB (format 1) =====\n"
                "Copiez l'intégralité de ce rapport dans le rapport de bug.\n"
                + "".join(
                    "\n=== %s ===\n%s %d\n" % (title, name, name in given)
                    for name, title in titles.items()
                )
                + "\n===== Fin du diagnostic =====\n",
            ),
        )
        for name in given:
            getattr(diagnose, name).assert_called_once_with(self.roots)
        self.assertEqual(
            output_of(diagnose.main, ["--other"]), output_of(diagnose.main, []), "no other option"
        )


if __name__ == "__main__":
    unittest.main()
