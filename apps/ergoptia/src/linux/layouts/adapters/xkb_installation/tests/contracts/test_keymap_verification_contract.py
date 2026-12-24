"""Exact contracts of keymap verification, manual instructions and the two
desktop phases (activation, deactivation).

What a user reads when a layout cannot be used is what lands in a bug report:
this file pins those texts, the compilers' command lines and the verdicts, on
the fake machine of fake_commands.py.
"""

from __future__ import annotations

import sys
from pathlib import Path
from unittest import main, mock

TESTS_DIR = Path(__file__).resolve().parent
INSTALLER_DIR = TESTS_DIR.parents[1]
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(INSTALLER_DIR))

import desktop_activation as activation  # noqa: E402
import test_desktop_activation_contract as shared  # noqa: E402
from desktop_activation import CleanupStatus, CompileResult, XkbcompProbe  # noqa: E402
from fake_commands import output_of  # noqa: E402
from layout_package import LayoutSpec  # noqa: E402

ERGOPTI = LayoutSpec("ergopti")
LEGACY = LayoutSpec("fr", "Ergopti_v2_2_1")
TYPE = "ERGOPTI_SEVEN_LEVEL"


def keymap(groups=(1,), key_type=TYPE, control="map[Control]= 3; preserve[Control]= Control;"):
    types = "".join('type[%d]= "%s", ' % (group, key_type) for group in groups)
    return (
        'type "%s" { %s };\n' % (TYPE, control)
        + "key <AD01> { %ssymbols[1]= [ egrave, Egrave, z ], symbols[2]= [ x ] };\n" % types
    )


# ===============================
# ===== 1/ Printed guidance =====
# ===============================


class GuidanceTests(shared.ActivationTestCase):
    def test_each_session_reads_its_own_instructions(self):
        manages = (
            "   ℹ️  Votre session gère elle-même sa disposition clavier : elle ne lit ni GNOME "
            "ni KDE."
        )
        replace = "      Dans %s, remplacez la disposition actuelle par :"
        reload = "      Puis rechargez la configuration du compositeur ou reconnectez-vous."
        for tokens, kind, lines in (
            (
                {"gnome"},
                "wayland",
                [
                    "   ℹ️  Réessayez depuis votre session graphique, sans sudo :",
                    "        gsettings set org.gnome.desktop.input-sources sources "
                    "\"[('xkb', 'fr+Ergopti_v2_2_1')]\"",
                ],
            ),
            (
                {"kde"},
                "x11",
                [
                    "   ℹ️  Ajoutez la disposition depuis Configuration › Clavier › Dispositions, "
                    "ou en ligne de commande :",
                    "        kwriteconfig6 --file kxkbrc --group Layout --key LayoutList fr",
                    "        kwriteconfig6 --file kxkbrc --group Layout --key VariantList "
                    "Ergopti_v2_2_1",
                    "        kwriteconfig6 --file kxkbrc --group Layout --key Use true",
                ],
            ),
            (
                {"river"},
                "unknown",
                [
                    manages,
                    replace % "~/.config/river/init",
                    "        riverctl keyboard-layout -variant Ergopti_v2_2_1 fr",
                    reload,
                ],
            ),
            (
                {"other"},
                "wayland",
                [
                    manages,
                    replace % "~/.config/environment.d/90-ergopti.conf",
                    "        XKB_DEFAULT_LAYOUT=fr",
                    "        XKB_DEFAULT_VARIANT=Ergopti_v2_2_1",
                    reload,
                ],
            ),
            ({"other"}, "x11", []),
        ):
            with self.subTest(tokens):
                self.assertEqual(activation.manual_instructions(LEGACY, tokens, kind), lines)

    def test_how_to_keep_the_layout(self):
        first = "   ℹ️  Pour conserver la disposition après déconnexion :"
        commands = self.commands("localectl")
        for spec, line in (
            (ERGOPTI, "sudo localectl set-x11-keymap ergopti pc105"),
            (LEGACY, "sudo localectl set-x11-keymap fr pc105 Ergopti_v2_2_1"),
        ):
            self.assertEqual(activation.persistence_instructions(spec), [first, "        " + line])
        commands.tools.clear()
        for spec, layout, variants in (
            (ERGOPTI, "ergopti", []),
            (LEGACY, "fr", ['            Option "XkbVariant" "Ergopti_v2_2_1"']),
        ):
            self.assertEqual(
                activation.persistence_instructions(spec),
                [
                    first,
                    "        (dans /etc/X11/xorg.conf.d/00-keyboard.conf)",
                    '        Section "InputClass"',
                    '            Identifier "system-keyboard"',
                    '            MatchIsKeyboard "on"',
                    '            Option "XkbLayout" "%s"' % layout,
                ]
                + variants
                + ["        EndSection"],
            )


# ========================
# ===== 2/ Compilers =====
# ========================


class CompilerTests(shared.ActivationTestCase):
    def test_every_outcome(self):
        commands = self.commands("tool")
        run = lambda *more: activation.run_compiler(["tool", "a b"], *more)  # noqa: E731
        commands.answer("tool", "map", err="notes")
        self.environ["KEPT"] = "1"
        result = run({"B": "2"})
        self.assertEqual(result, CompileResult(["tool", "a b"], "map", "notes", {"B": "2"}))
        self.assertIs(result.succeeded, True)
        self.assertEqual(result.command_line(), "B='2' tool 'a b'")
        self.assertEqual(commands.options[-1]["env"], {"KEPT": "1", "B": "2"})
        self.assertEqual(commands.options[-1]["timeout"], 60)
        self.assertEqual(commands.options[-1]["errors"], "replace")
        self.assertEqual(run().environment, {})
        self.assertIsNone(commands.options[-1]["env"])
        for out, code, err, diagnostics in (
            ("map", 2, "", "code de sortie 2, aucune keymap produite"),
            (" \n", 0, " \n", "code de sortie 0, aucune keymap produite"),
            ("map", 1, "the cause", "the cause"),
        ):
            commands.answer("tool", out, code, err)
            result = run({"B": "2"})
            self.assertEqual(result, CompileResult(["tool", "a b"], None, diagnostics, {"B": "2"}))
            self.assertIs(result.succeeded, False)
        commands.answer("tool", error=OSError("denied"))
        self.assertEqual(run().diagnostics, "tool : denied")
        commands.answer("tool", error=shared.TIMEOUT)
        self.assertIsNone(run().keymap)
        commands.tools.clear()
        self.assertEqual(run().diagnostics, "tool : commande introuvable")

    def test_results_cannot_be_changed_later(self):
        for value, field in (
            (CompileResult([], None, "", {}), "keymap"),
            (XkbcompProbe("s", "t"), "types"),
        ):
            with self.assertRaises(AttributeError):
                setattr(value, field, "x")

    def test_the_libxkbcommon_command(self):
        commands = self.commands("xkbcli")
        commands.answer("xkbcli", "map")
        base = (
            "xkbcli compile-keymap --rules evdev --model pc105 "
            "--layout ergopti,fr --variant ,Ergopti_v2_2_1"
        )
        logging = {"XKB_LOG_LEVEL": "warning", "XKB_LOG_VERBOSITY": "10"}
        layouts = [ERGOPTI, LEGACY]
        self.assertEqual(activation.compile_rmlvo("/bin/xkbcli", layouts).environment, logging)
        self.assertEqual(commands.take(), [base])
        result = activation.compile_rmlvo("xkbcli", layouts, [Path("/a"), Path("/b")], Path("/x"))
        self.assertEqual(commands.take(), [base + " --include /a --include /b --include-defaults"])
        self.assertEqual(
            result.environment,
            dict(
                logging,
                XKB_CONFIG_UNVERSIONED_EXTENSIONS_PATH="/x",
                XKB_CONFIG_VERSIONED_EXTENSIONS_PATH="",
            ),
        )

    def test_the_xorg_command(self):
        commands = self.commands("xkbcomp")
        seen = []

        def compile_text(words, _):
            seen.append(Path(words[-2]))
            return seen[-1].read_text(encoding="utf-8")

        commands.answer("xkbcomp", compile_text)
        probe = XkbcompProbe("pc+é", "complete+x", (Path("/a"), Path("/b")))
        result = activation.compile_with_xkbcomp("xkbcomp", probe)
        self.assertEqual(
            result.keymap,
            "xkb_keymap {\n"
            '\txkb_keycodes  { include "evdev+aliases(qwerty)" };\n'
            '\txkb_types     { include "complete+x" };\n'
            '\txkb_compat    { include "complete" };\n'
            '\txkb_symbols   { include "pc+é" };\n'
            '\txkb_geometry  { include "pc(pc105)" };\n'
            "};\n",
        )
        self.assertEqual(commands.calls, ["xkbcomp -I/a -I/b -xkb %s -" % seen[0]])
        self.assertRegex(seen[0].name, r"^ergopti-.*\.xkb$")
        self.assertFalse(seen[0].exists())
        self.assertEqual(XkbcompProbe("s", "t").include_dirs, ())

        def compile_and_lose(words, _):
            Path(words[-2]).unlink()
            return "map"

        commands.answer("xkbcomp", compile_and_lose)
        self.assertTrue(activation.compile_with_xkbcomp("xkbcomp", probe).succeeded)

    def test_the_lines_worth_showing(self):
        relevant = activation.relevant_diagnostics
        noise = [
            "Multiple definitions of the X",
            "Earlier definition ignored, error",
            "deprecated keysym name",
            "Groups are not supported by X",
        ]
        self.assertEqual(relevant("\n".join(noise + ["", " plain "])), noise + ["plain"])
        signals = "Error|can't|cannot|couldn't|could not|Abandon|Exiting|not defined|no such".split(
            "|"
        )
        self.assertEqual(relevant("\n".join(noise + ["  plain"] + signals)), signals)
        self.assertEqual(
            relevant("plain\nabout Fr here\n" + noise[0] + " fr", ("", "FR")),
            ["about Fr here", noise[0] + " fr"],
        )
        many = ["error %d" % number for number in range(14)]
        self.assertEqual(relevant("\n".join(many)), many[-12:])
        self.assertEqual(relevant("\n".join(many), limit=2), many[-2:])


# ===========================
# ===== 3/ Verification =====
# ===========================

DEAD = (
    "la touche <AD01> (è) utilise le type %s au lieu de ERGOPTI_SEVEN_LEVEL : les couches Maj "
    "et AltGr resteraient mortes"
)
UNDEFINED = "le type ERGOPTI_SEVEN_LEVEL n'est pas défini dans la keymap compilée"


class InspectionTests(shared.ActivationTestCase):
    def test_every_reason(self):
        for text, group, problems in (
            (keymap(), 1, []),
            (keymap(), 2, [DEAD % "implicite"]),
            (keymap((2,)), 2, []),
            (keymap(key_type="ONE_LEVEL"), 1, [DEAD % "ONE_LEVEL"]),
            (
                "",
                1,
                [
                    UNDEFINED,
                    "la touche <AD01> est absente de la keymap : les symboles Ergopti n'ont pas "
                    "été chargés",
                ],
            ),
            ('key <AD01> { type[1]= "%s" };' % TYPE, 1, [UNDEFINED]),
            (
                keymap(control=""),
                1,
                [
                    "le type ERGOPTI_SEVEN_LEVEL ne définit aucun niveau pour Ctrl : Ctrl+è ne "
                    "donnerait pas Ctrl+Z"
                ],
            ),
            (
                keymap(control="map[Control]= 3;"),
                1,
                [
                    "le type ERGOPTI_SEVEN_LEVEL ne conserve pas Ctrl (preserve) : Ctrl+è "
                    "produirait z sans Ctrl"
                ],
            ),
        ):
            with self.subTest(text=text, group=group):
                self.assertEqual(activation.inspect_keymap(text, TYPE, "<AD01>", group), problems)
        self.assertEqual(activation.inspect_keymap(keymap(), TYPE), [])

    def test_the_summary(self):
        describe = activation.describe_probe
        levels = "<AD01> : 3 niveaux ['egrave', 'Egrave', 'z']"
        self.assertEqual(describe(keymap(), TYPE), levels + ", Ctrl → niveau 3 (z)")
        self.assertEqual(describe(keymap(control=""), TYPE), levels)
        for level, keysym in ((1, "egrave"), (4, "?"), (0, "?")):
            text = keymap(control="map[Control]= %d;" % level)
            self.assertEqual(
                describe(text, TYPE), levels + ", Ctrl → niveau %d (%s)" % (level, keysym)
            )
        self.assertEqual(
            describe(keymap(), TYPE, "<AD01>", 2), "<AD01> : 1 niveaux ['x'], Ctrl → niveau 3 (?)"
        )


class VerdictTests(shared.ActivationTestCase):
    PROBE = XkbcompProbe("pc+fr(x)", "complete")

    def setUp(self):
        super().setUp()
        self.machine = self.commands("xkbcli", "xkbcomp")
        self.start(mock.patch.object(activation, "xkbcli_package_hint", return_value="the package"))
        self.machine.answer("xkbcli", lambda words, _: self.per_layout(words))
        self.machine.answer("xkbcomp", keymap())
        self.broken = {}

    def per_layout(self, words):
        """A keymap whose Ergopti group is where the layout is listed."""
        layouts = words[words.index("--layout") + 1].split(",")
        if len(layouts) in self.broken:
            return self.broken[len(layouts)]
        return keymap((layouts.index("ergopti") + 1,))

    def verify(self, **more):
        return output_of(activation.verify_keymap, ERGOPTI, TYPE, **more)

    def test_a_usable_layout_is_proven_alone_and_in_both_orders(self):
        summary = "<AD01> : 3 niveaux ['egrave', 'Egrave', 'z'], Ctrl → niveau 3 (z)"
        first = (
            "   ✅ Keymap vérifiée par libxkbcommon : « ergopti » compile avec "
            "ERGOPTI_SEVEN_LEVEL, seule et à côté de « us » (%s).\n" % summary
        )
        second = (
            "   ✅ Keymap vérifiée par xkbcomp (Xorg) : « pc+fr(x) » compile avec "
            "ERGOPTI_SEVEN_LEVEL (%s).\n" % summary
        )
        self.assertEqual(
            self.verify(include_roots=[Path("/r")], extensions_root=Path("/x")), (True, first)
        )
        compiled = [call.split("--layout ")[1] for call in self.machine.take()]
        self.assertEqual(
            compiled,
            [
                "%s --variant %s --include /r --include-defaults" % pair
                for pair in (("ergopti", ""), ("ergopti,us", ","), ("us,ergopti", ","))
            ],
        )
        self.assertEqual(
            self.machine.options[0]["env"]["XKB_CONFIG_UNVERSIONED_EXTENSIONS_PATH"], "/x"
        )
        self.assertEqual(self.verify(xkbcomp_probe=self.PROBE), (True, first + second))

    def test_a_layout_libxkbcommon_rejects(self):
        self.machine.answer("xkbcli", "", 1, "error: no ergopti\nchatter\n")
        verdict, text = self.verify()
        self.assertIs(verdict, False)
        self.assertEqual(
            text,
            "   ❌ libxkbcommon : la configuration « ergopti » ne compile pas, la disposition "
            "n'est pas visible par libxkbcommon.\n"
            "      Commande : XKB_LOG_LEVEL='warning' XKB_LOG_VERBOSITY='10' /bin/xkbcli "
            "compile-keymap --rules evdev --model pc105 --layout ergopti --variant ''\n"
            "      | error: no ergopti\n",
        )
        self.assertEqual(len(self.machine.take()), 1)

    def test_a_layout_dead_beside_another_one(self):
        self.broken[2] = (0, keymap(key_type="ONE_LEVEL"))
        verdict, text = self.verify()
        self.assertIs(verdict, False)
        self.assertTrue(
            text.startswith(
                "   ❌ libxkbcommon : « ergopti,us » compile mais la disposition est "
                "inutilisable.\n      • %s\n      Commande : XKB" % (DEAD % "ONE_LEVEL")
            ),
            text,
        )

    def test_a_layout_xorg_rejects(self):
        for answer, text in (
            (
                {"code": 1, "err": "cannot\n%s mentioned" % TYPE},
                "   ❌ xkbcomp (Xorg) rejette la disposition.\n      Commande : /bin/xkbcomp",
            ),
            (
                {"out": keymap(key_type="X")},
                "   ❌ xkbcomp (Xorg) compile la disposition mais elle est inutilisable.\n"
                "      • %s\n      Commande" % (DEAD % "X"),
            ),
        ):
            self.machine.answer("xkbcomp", **answer)
            verdict, printed = self.verify(xkbcomp_probe=self.PROBE)
            self.assertIs(verdict, False)
            self.assertIn(text, printed)
        self.machine.answer("xkbcomp", code=1, err="chatter\n%s mentioned" % TYPE)
        printed = self.verify(xkbcomp_probe=self.PROBE)[1]
        self.assertTrue(printed.endswith("\n      | %s mentioned\n" % TYPE))

    def test_the_diagnostics_kept_are_those_naming_the_layout(self):
        spec = LayoutSpec("lay", "var")
        noise = "%s earlier definition ignored"
        names = [noise % name for name in (TYPE, "lay", "var", "Ergopti")]
        diagnostics = "\n".join(names + [noise % "other"])
        for command, call in (
            ("xkbcli", lambda: activation.verify_keymap(spec, TYPE)),
            (
                "xkbcomp",
                lambda: activation._verify_with_xkbcomp("xkbcomp", self.PROBE, spec, TYPE, "<A>"),
            ),
        ):
            for answer in ({"code": 1}, {"out": "map"}):
                self.machine.answer(command, err=diagnostics, **answer)
                printed = output_of(call)[1]
                shown = [line[8:] for line in printed.splitlines() if line.startswith("      | ")]
                self.assertEqual(shown, names)

    def test_absent_compilers(self):
        no_cli = (
            "   ℹ️  xkbcli absent : la résolution de la disposition par libxkbcommon (sessions "
            "Wayland) ne peut pas être vérifiée. Paquet à installer : the package.\n"
        )
        no_xorg = "   ℹ️  xkbcomp absent : la compilation Xorg n'est pas vérifiée.\n"
        none = (
            "   ⚠️  Aucun compilateur XKB disponible (xkbcli, xkbcomp) : la disposition "
            "installée n'a pas pu être vérifiée.\n"
        )
        self.machine.tools = {"xkbcomp"}
        verdict, text = self.verify(xkbcomp_probe=self.PROBE)
        self.assertIs(verdict, True)
        self.assertTrue(text.startswith(no_cli + "   ✅"))
        self.machine.answer("xkbcomp", code=1)
        self.assertIs(self.verify(xkbcomp_probe=self.PROBE)[0], False)
        self.machine.tools = set()
        self.assertEqual(self.verify(xkbcomp_probe=self.PROBE), (None, no_cli + no_xorg + none))
        self.assertEqual(self.verify(), (None, no_cli + none))

    def test_a_failure_of_one_compiler_is_the_verdict(self):
        self.broken[1] = (1, "")
        self.assertIs(self.verify(xkbcomp_probe=self.PROBE)[0], False)


# ===========================
# ===== 4/ Deactivation =====
# ===========================


class DeactivationTests(shared.ActivationTestCase):
    US, ERG = "('xkb', 'us')", "('xkb', 'ergopti')"

    def clean(self, *arguments):
        return output_of(activation.deactivate_layouts, *arguments)

    def test_gnome(self):
        machine = self.settings("gsettings", sources="[%s, %s]" % (self.ERG, self.US))
        machine.values["mru-sources"] = "[('ibus', 'ergopti'), ('xkb', 'fr+Ergopti_v2')]"
        self.assertEqual(
            self.clean(),
            (
                CleanupStatus.CHANGED,
                "   ✅ GNOME : sources Ergopti retirées.\n"
                "   ✅ GNOME : dispositions récentes nettoyées.\n",
            ),
        )
        self.assertEqual(
            machine.values, {"sources": "[%s]" % self.US, "mru-sources": "[('ibus', 'ergopti')]"}
        )
        self.assertEqual(self.clean(), (CleanupStatus.ABSENT, ""))
        self.assertEqual(self.clean(lambda spec: spec.layout == "us")[0], CleanupStatus.CHANGED)
        self.assertEqual(machine.values["sources"], "[]")

    def test_each_gnome_list_alone(self):
        machine = self.settings("gsettings")
        dirty, clean = "[%s, %s]" % (self.ERG, self.US), "[%s]" % self.US
        for sources, recent in ((dirty, clean), (clean, dirty), (dirty, "[]")):
            machine.values = {"sources": sources, "mru-sources": recent}
            self.assertEqual(self.clean()[0], CleanupStatus.CHANGED)
        for name in ("ignored", "refused"):
            for key in ("sources", "mru-sources"):
                with self.subTest(name=name, key=key):
                    machine.values = {"sources": dirty, "mru-sources": dirty}
                    setattr(machine, name, {key})
                    self.assertEqual(self.clean()[0], CleanupStatus.FAILED)
                    setattr(machine, name, set())
        for key in ("sources", "mru-sources"):
            machine.values = {"sources": clean, "mru-sources": clean}
            machine.values[key] = "garbage"
            self.assertEqual(self.clean()[0], CleanupStatus.FAILED)

    def test_an_unreadable_setting_is_not_an_absent_one(self):
        machine = self.settings("gsettings")
        machine.answer("gsettings list-schemas", "org.gnome.desktop.input-sources\n")
        self.assertEqual(self.clean(), (CleanupStatus.FAILED, ""))
        machine.answer("gsettings list-schemas", "other\n")
        self.assertEqual(self.clean(), (CleanupStatus.ABSENT, ""))
        machine.tools.clear()
        self.assertEqual(self.clean(), (CleanupStatus.ABSENT, ""))

    def test_kde(self):
        machine = self.settings("kreadconfig6", "kwriteconfig6", "dbus-send")
        machine.answer("dbus-send")
        start = {
            "LayoutList": "ergopti,us,fr",
            "VariantList": ",intl,Ergopti_v2",
            "DisplayNames": "E,US,F",
        }
        machine.values = dict(start)
        self.assertEqual(
            self.clean(),
            (
                CleanupStatus.CHANGED,
                "   ✅ KDE : dispositions Ergopti retirées.\n"
                "   ✅ KDE : variantes.\n"
                "   ✅ KDE : noms affichés.\n"
                "   ✅ KDE : rechargement de la configuration clavier.\n",
            ),
        )
        self.assertEqual(
            machine.values, {"LayoutList": "us", "VariantList": "intl", "DisplayNames": "US"}
        )
        self.assertEqual(self.clean(), (CleanupStatus.ABSENT, ""))
        machine.values = dict(start, DisplayNames="")
        machine.take()
        self.assertEqual(self.clean()[0], CleanupStatus.CHANGED)
        self.assertNotIn(shared.KDE_WRITE + "DisplayNames", " ".join(machine.take()))
        for name in ("ignored", "refused"):
            for key in start:
                with self.subTest(name=name, key=key):
                    machine.values = dict(start)
                    setattr(machine, name, {key})
                    self.assertEqual(self.clean()[0], CleanupStatus.FAILED)
                    self.assertNotIn("dbus-send", " ".join(machine.take()))
                    setattr(machine, name, set())
        for key in start:
            machine.values = dict(start)
            machine.values[key] = None
            self.assertEqual(self.clean(), (CleanupStatus.FAILED, ""))
        machine.values = dict(start)
        machine.tools.remove("kwriteconfig6")
        self.assertEqual(self.clean(), (CleanupStatus.FAILED, ""))

    def test_a_write_its_tool_reports_as_failed_is_a_failure(self):
        """Even when the value read back is the one asked for."""
        machine = self.settings("kreadconfig6", "kwriteconfig6", LayoutList="ergopti,us")
        machine.values.update(VariantList=",", DisplayNames="E,US")

        def write(words, _):
            machine.values["DisplayNames"] = words[-1]
            return 1, "late error\n"

        machine.answer(shared.KDE_WRITE + "DisplayNames", write)
        self.assertEqual(self.clean()[0], CleanupStatus.FAILED)
        self.assertEqual(machine.values["DisplayNames"], "US")

    def test_a_refused_first_kde_write_stops_there(self):
        machine = self.settings("kreadconfig6", "kwriteconfig6", LayoutList="ergopti")
        machine.values["DisplayNames"] = "E"
        machine.refused.add("LayoutList")
        self.clean()
        self.assertEqual(
            [call for call in machine.calls if call.startswith("kwrite")],
            [shared.KDE_WRITE + "LayoutList "],
        )

    def test_hyprland_counts_too(self):
        self.settings("none")
        for status, expected in (
            (CleanupStatus.FAILED, CleanupStatus.FAILED),
            (CleanupStatus.CHANGED, CleanupStatus.CHANGED),
            (CleanupStatus.ABSENT, CleanupStatus.ABSENT),
        ):
            owned = object()
            with mock.patch.object(
                activation, "deactivate_hyprland", return_value=status
            ) as called:
                self.assertEqual(self.clean(owned), (expected, ""))
            called.assert_called_once_with(owned)


# =========================
# ===== 5/ Activation =====
# =========================


class ActivationPhaseTests(shared.ActivationTestCase):
    NAMES = ("apply_gnome", "apply_kde", "apply_hyprland", "apply_x11")
    DONE = (
        "   ✅ Disposition activée pour cette session ; elle sera rechargée à la prochaine "
        "connexion.\n"
    )
    NOT_DONE = (
        "   ⚠️  Disposition non activée automatiquement : appliquez les instructions ci-dessus.\n"
    )
    LAST = "   ℹ️  Déconnectez-vous/reconnectez-vous si la disposition n'est pas active.\n"

    def setUp(self):
        super().setUp()
        self.apply = {
            name: self.start(mock.patch.object(activation, name, return_value=False))
            for name in self.NAMES
        }
        self.start(
            mock.patch.object(activation, "manual_instructions", side_effect=lambda *a: ["MANUAL"])
        )
        self.start(
            mock.patch.object(activation, "persistence_instructions", return_value=["PERSIST"])
        )

    def activate(self, desktop, accepting=(), kind="wayland"):
        """Returns the verdict, the printed lines and the desktops asked."""
        for name, function in self.apply.items():
            function.reset_mock()
            function.return_value = name[6:] in accepting
        environ = {"XDG_SESSION_TYPE": kind}
        if desktop:
            environ["XDG_CURRENT_DESKTOP"] = desktop
        self.environ_given = environ
        verdict, text = output_of(activation.activate_layout, [LEGACY, ERGOPTI], environ)
        asked = [name[6:] for name in self.NAMES if self.apply[name].called]
        return verdict, text, asked

    def ignored(self, setting, desktop):
        return "   ℹ️  Réglage %s ignoré : le bureau « %s » ne le lit pas.\n" % (setting, desktop)

    def test_who_is_asked_and_what_is_said(self):
        start = "🚀 Activation de « fr+Ergopti_v2_2_1 » (session %s, bureau %s)…\n"
        for desktop, accepting, kind, verdict, asked, notes, end in (
            ("GNOME", ("gnome",), "wayland", True, ["gnome", "x11"], ("KDE",), self.DONE),
            (
                "GNOME",
                (),
                "wayland",
                False,
                ["gnome", "x11"],
                ("KDE",),
                "MANUAL\n" + self.NOT_DONE,
            ),
            ("GNOME", ("gnome", "x11"), "x11", True, ["gnome", "x11"], ("KDE",), self.DONE),
            ("KDE", ("kde",), "wayland", True, ["kde", "x11"], ("GNOME",), self.DONE),
            ("KDE", ("kde", "x11"), "x11", True, ["kde", "x11"], ("GNOME",), self.DONE),
            (
                "Hyprland",
                ("hyprland",),
                "wayland",
                True,
                ["hyprland", "x11"],
                ("GNOME", "KDE"),
                self.DONE,
            ),
            (
                "sway",
                ("hyprland",),
                "wayland",
                False,
                ["x11"],
                ("GNOME", "KDE"),
                "MANUAL\n" + self.NOT_DONE,
            ),
            ("XFCE", ("x11",), "x11", True, ["gnome", "kde", "x11"], (), "PERSIST\n" + self.DONE),
            # A setting an unidentified session accepts may be read by nobody.
            (
                None,
                ("gnome",),
                "wayland",
                True,
                ["gnome", "kde", "x11"],
                (),
                "MANUAL\n" + self.NOT_DONE,
            ),
            (
                None,
                ("kde",),
                "wayland",
                True,
                ["gnome", "kde", "x11"],
                (),
                "MANUAL\n" + self.NOT_DONE,
            ),
        ):
            with self.subTest(desktop=desktop, accepting=accepting):
                text = (
                    start % (kind, desktop or "<inconnu>")
                    + "".join(self.ignored(setting, desktop) for setting in notes)
                    + end
                    + self.LAST
                )
                self.assertEqual(self.activate(desktop, accepting, kind), (verdict, text, asked))

    def test_what_each_desktop_receives(self):
        specs = [LEGACY, ERGOPTI]
        self.activate(None)
        self.apply["apply_gnome"].assert_called_once_with(specs, set())
        self.apply["apply_kde"].assert_called_once_with(specs, set())
        self.apply["apply_x11"].assert_called_once_with(LEGACY, self.environ_given)
        activation.manual_instructions.assert_called_once_with(LEGACY, set(), "wayland")
        self.activate("Hyprland")
        self.apply["apply_hyprland"].assert_called_once_with(specs)
        self.activate("XFCE", ("x11",), "x11")
        activation.persistence_instructions.assert_called_once_with(LEGACY)

    def test_the_process_environment_is_the_default(self):
        self.environ["XDG_CURRENT_DESKTOP"] = "sway"
        text = output_of(activation.activate_layout, [ERGOPTI])[1]
        self.assertIn(self.ignored("KDE", "sway"), text)
        given = output_of(activation.activate_layout, [ERGOPTI], {"DESKTOP_SESSION": "sway"})[1]
        self.assertIn(self.ignored("KDE", "inconnu"), given)
        self.assertIn(self.ignored("GNOME", "inconnu"), given)

    def test_root_and_no_layout(self):
        activation.running_as_root.return_value = True
        self.assertEqual(
            self.activate("GNOME", ("gnome",)),
            (
                False,
                "🚀 Activation de « fr+Ergopti_v2_2_1 » (session wayland, bureau GNOME)…\n"
                "   ⚠️  Activation lancée en root : dconf et D-Bus appartiennent à votre session "
                "utilisateur, l'écriture serait sans effet.\n",
                [],
            ),
        )
        with self.assertRaisesRegex(ValueError, "^activate_layout requires at least one layout$"):
            activation.activate_layout([])


if __name__ == "__main__":
    main()
