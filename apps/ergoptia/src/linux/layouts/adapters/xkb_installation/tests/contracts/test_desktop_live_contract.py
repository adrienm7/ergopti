"""Exact contracts of the live replacement of a running keymap.

test_wayland_live_replace.py and test_desktop_activation.py run real X tools
where they are installed. This file pins, with fake commands and a fake clock,
the command lines, the closed codes, the bounds of each wait and the
restoration after every refusal, on X11 and on GNOME, KDE and Hyprland.
"""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest import main, mock

TESTS_DIR = Path(__file__).resolve().parent
INSTALLER_DIR = TESTS_DIR.parents[1]
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(INSTALLER_DIR))

import desktop_activation as activation  # noqa: E402
import test_desktop_activation_contract as shared  # noqa: E402
from desktop_activation import DesktopSelection  # noqa: E402
from fake_commands import output_of  # noqa: E402
from layout_package import LayoutSpec  # noqa: E402

ERGOPTI = LayoutSpec("ergopti")
LEGACY = LayoutSpec("fr", "Ergopti_v2_2_1")
SLOTS = ("ergol", "ergol_live")
TREE = Path("/tree")
ROW = ("TLDE",) + tuple("AE%02d" % number for number in range(1, 13))


def keymap(name, rows, changed=None):
    """A keymap as xkbcomp prints it: ``rows`` maps a group to its first letter."""
    keys = []
    for key in ROW:
        cells = [
            "symbols[Group%d]= [ %s%s ]" % (group, letter, "x" if changed == (key, group) else key)
            for group, letter in rows.items()
        ]
        keys.append("key <%s> { %s };" % (key, ", ".join(cells)))
    return 'xkb_keymap {\nxkb_symbols "%s" {\n%s\n};\n};\n' % (name, "\n".join(keys))


# ==================
# ===== 1/ X11 =====
# ==================


class X11Tests(shared.ActivationTestCase):
    def test_the_immediate_switch(self):
        commands = self.commands()
        apply = lambda spec, kind: output_of(  # noqa: E731
            activation.apply_x11, spec, {"XDG_SESSION_TYPE": kind}
        )
        self.assertEqual(apply(ERGOPTI, "wayland"), (False, ""))
        self.assertEqual(
            apply(ERGOPTI, "x11"),
            (False, "   ℹ️  setxkbmap absent : application immédiate X11 ignorée.\n"),
        )
        commands.tools.add("setxkbmap")
        commands.answer("setxkbmap")
        for spec, line in (
            (ERGOPTI, "setxkbmap -layout ergopti"),
            (LEGACY, "setxkbmap -layout fr -variant Ergopti_v2_2_1"),
        ):
            self.assertEqual(
                apply(spec, "x11"), (True, "   ✅ X11 : disposition appliquée immédiatement.\n")
            )
            self.assertEqual(commands.take(), [line])

    def test_the_keymap_takes_its_types_from_the_user_tree(self):
        tree = self.folder()
        commands = self.commands("setxkbmap", "xkbcomp")
        self.environ["KEPT"] = "1"
        printed = (
            'xkb_types     { include "complete" };\nxkb_types { include "other" };\n'
            'xkb_compat { include "complete" };\n'
        )
        commands.answer("setxkbmap", printed)
        self.assertEqual(activation.x11_keymap_text(LEGACY, tree, ":7"), printed)
        self.assertEqual(
            commands.take(),
            ["setxkbmap -I%s -layout fr -variant Ergopti_v2_2_1 -print" % tree],
        )
        self.assertEqual(commands.options[-1]["env"], {"DISPLAY": ":7", "KEPT": "1"})
        self.assertEqual(commands.options[-1]["timeout"], 30)
        (tree / "types").mkdir()
        (tree / "types/fr").write_text("x", encoding="utf-8")
        self.assertEqual(
            activation.x11_keymap_text(LEGACY, tree, ":7"),
            printed.replace('{ include "complete"', '{ include "fr"', 1),
        )
        commands.answer("setxkbmap", printed, code=1)
        self.assertIsNone(activation.x11_keymap_text(LEGACY, tree, ":7"))
        commands.answer("xkbcomp", "held")
        self.assertEqual(activation.x11_loaded_keymap(":7"), "held")
        self.assertEqual(commands.calls[-1], "xkbcomp -xkb :7 -")
        self.assertEqual(commands.options[-1]["timeout"], 30)

    def test_the_offline_compilation(self):
        commands = self.commands("xkbcomp")
        compile_text = lambda: activation.compile_keymap_text("text", TREE)  # noqa: E731
        for out, code, expected in (("compiled", 0, "compiled"), ("x", 1, None), ("", 0, None)):
            commands.answer("xkbcomp", out, code)
            self.assertEqual(compile_text(), expected)
        self.assertEqual(commands.calls[-1], "xkbcomp -I/tree -xkb - -")
        self.assertEqual(
            (commands.options[-1]["input"], commands.options[-1]["timeout"]), ("text", 30)
        )
        for error in (OSError("denied"), shared.TIMEOUT):
            commands.answer("xkbcomp", error=error)
            self.assertIsNone(compile_text())

    def test_the_group_of_a_layout(self):
        for name, layout, group in (
            ("pc+us+ergopti:2+inet(evdev)", "ergopti", 2),
            ("pc+us+ergopti:2+inet(evdev)", "us", 1),
            ("pc+fr(oss)+us(intl):3", "us", 3),
            ("pc+fr(oss)", "fr", 1),
            ("pc+fr:x", "fr", 1),
            ("pc+fr", "f", None),
        ):
            with self.subTest(name=name, layout=layout):
                text = 'xkb_symbols "%s" {' % name
                self.assertEqual(activation.keymap_layout_group(text, layout), group)
        for text in (None, "", "xkb_symbols {"):
            self.assertIsNone(activation.keymap_layout_group(text, "fr"))
        self.assertIs(activation.keymap_is_unnamed('xkb_symbols "(unnamed)" {'), True)
        self.assertIs(activation.keymap_is_unnamed('xkb_symbols "pc" {'), False)
        self.assertIs(activation.keymap_is_unnamed(None), False)

    def test_the_cells_of_a_group(self):
        cells = activation.keymap_group_symbols
        text = "key <A> { [ a, A,, b ] };\nkey <B> { symbols[Group2]= [ c ] };\nkey <C> { x };"
        self.assertEqual(cells(text, "A", 1), ["a", "A", "b"])
        self.assertEqual(cells(text, "A", 2), [])
        self.assertEqual(cells(text, "B", 2), ["c"])
        self.assertEqual(cells(text, "C", 1), [])
        self.assertEqual(cells(text, "Z", 1), [])
        typed = 'key <A> { type= "X", actions[1]= [ y ], [ a ] };'
        self.assertEqual(cells(typed, "A", 1), ["a"], "the symbols are the last list")

    def test_which_layout_a_server_holds(self):
        expected = keymap("pc+us+ergol:2", {1: "u", 2: "e"})
        for held, group, carried in (
            (keymap("pc+us+ergol:2", {1: "u", 2: "e"}), 2, True),
            (keymap("pc+ergol", {1: "e"}), 1, True),
            (keymap("pc+us", {1: "e"}), None, False),
            (keymap("(unnamed)", {1: "u", 2: "x", 3: "e"}), 3, True),
            (keymap("(unnamed)", {1: "u", 2: "x"}), None, False),
        ):
            with self.subTest(held=held[:60]):
                self.assertEqual(activation.keymap_held_group(held, expected, "ergol"), group)
                self.assertIs(activation.keymap_carries_layout(held, expected, "ergol"), carried)
        # One changed cell of the number row, first or last key, is another build.
        for key in ROW:
            held = keymap("pc+ergol", {1: "e"}, changed=(key, 1))
            self.assertIs(activation.keymap_carries_layout(held, expected, "ergol"), False, key)
        # A compiled text that does not name the layout proves nothing.
        other = keymap("pc+us", {1: "e"})
        for held in (keymap("(unnamed)", {1: "e"}), keymap("pc+ergol", {1: "e"})):
            self.assertIs(activation.keymap_carries_layout(held, other, "ergol"), False)
        self.assertIsNone(
            activation.keymap_held_group(keymap("(unnamed)", {1: "e"}), other, "ergol")
        )

    def test_an_unnamed_keymap_of_one_bare_group(self):
        bare = keymap("(unnamed)", {1: "e"}).replace("symbols[Group1]= ", "")
        expected = keymap("pc+ergol", {1: "e"})
        self.assertEqual(activation.keymap_held_group(bare, expected, "ergol"), 1)

    def test_a_text_without_the_probe_keys_proves_nothing(self):
        layout = 'xkb_symbols "pc+ergol" {'
        other = 'xkb_symbols "pc+us" {'
        unnamed = 'xkb_symbols "(unnamed)" {'
        self.assertIsNone(activation.keymap_held_group(unnamed, other, "ergol"))
        self.assertIs(activation.keymap_carries_layout(layout, other, "ergol"), False)
        self.assertIs(activation.keymap_carries_layout(other, layout, "ergol"), False)
        # Only the groups a keymap has are candidates, bare or numbered.
        held = keymap("(unnamed)", {1: "e"})
        for text in (held, held.replace("symbols[Group1]= ", "")):
            self.assertIsNone(activation.keymap_held_group(text, layout, "ergol"))

    def test_a_key_outside_the_number_row_is_no_evidence(self):
        expected = keymap("pc+ergol", {1: "e"})
        held = expected.replace("key <TLDE>", "key <AE13> { [ yen ] };\nkey <TLDE>")
        self.assertIs(activation.keymap_carries_layout(held, expected, "ergol"), True)

    def test_the_names_other_programs_read(self):
        """The tray maps the codes to its texts; the kernel gives the process its name."""
        self.assertEqual(activation.WAYLAND_SESSION_UNSUPPORTED, "session_unsupported")
        self.assertEqual(activation.WAYLAND_NEEDS_RELOGIN, "needs_relogin")
        self.assertEqual(activation.GNOME_SHELL_PROCESS, "gnome-shell")

    def test_the_closed_codes(self):
        commands = self.commands()
        environ = {"XDG_SESSION_TYPE": "x11"}
        spec = LayoutSpec("ergol")
        apply = lambda: activation.apply_x11_user_tree(spec, TREE, environ)  # noqa: E731
        self.assertEqual(
            activation.apply_x11_user_tree(spec, TREE, {"DISPLAY": ":7", "WAYLAND_DISPLAY": "w"}),
            (False, "not_x11"),
        )
        self.assertEqual(apply(), (False, "no_display"))
        environ["DISPLAY"] = ":7"
        for tools in ((), ("setxkbmap",), ("xkbcomp",)):
            commands.tools = set(tools)
            self.assertEqual(apply(), (False, "tool_missing"))
        self.assertEqual(commands.calls, [])
        commands.tools = {"setxkbmap", "xkbcomp"}
        commands.answer("setxkbmap", code=1)
        self.assertEqual(apply(), (False, "compile_failed"))
        commands.answer("setxkbmap", "description")
        installed = keymap("pc+ergol", {1: "e"})
        commands.answer("xkbcomp -I/tree -xkb - -", code=1)
        self.assertEqual(apply(), (False, "compile_failed"))
        commands.answer("xkbcomp -I/tree -xkb - -", installed)
        for refusal in ({"code": 1}, {"error": shared.TIMEOUT}, {"error": OSError("denied")}):
            commands.answer("xkbcomp -I/tree - :7", **refusal)
            self.assertEqual(apply(), (False, "compile_failed"))
        commands.answer("xkbcomp -I/tree - :7")
        for held, expected in (
            ({"code": 1}, (False, "not_loaded")),
            ({"out": keymap("pc+us", {1: "e"})}, (False, "not_loaded")),
            ({"out": keymap("(unnamed)", {1: "e"})}, (False, "not_loaded")),
            (
                {"out": keymap("pc+ergol", {1: "e"}, changed=("AE12", 1))},
                (False, "stale_keymap"),
            ),
            ({"out": installed}, (True, "applied")),
        ):
            commands.answer("xkbcomp -xkb :7 -", **held)
            self.assertEqual(apply(), expected)
        commands.take()
        self.environ.update(environ)
        self.assertEqual(activation.apply_x11_user_tree(spec, TREE), (True, "applied"))
        self.assertEqual(
            commands.take(),
            [
                "setxkbmap -I/tree -layout ergol -print",
                "xkbcomp -I/tree -xkb - -",
                "xkbcomp -I/tree - :7",
                "xkbcomp -xkb :7 -",
            ],
        )
        upload = commands.options[-2]
        self.assertEqual((upload["input"], upload["timeout"]), ("description", 30))
        self.assertEqual(
            (upload["stdout"], upload["stderr"], upload["text"]),
            (subprocess.DEVNULL, subprocess.DEVNULL, True),
        )


# ================================
# ===== 2/ The running Shell =====
# ================================


class ShellKnowledgeTests(shared.ActivationTestCase):
    def process(self, proc, pid, name, ticks):
        folder = proc / str(pid)
        folder.mkdir()
        (folder / "comm").write_text(name + "\n", encoding="utf-8")
        fields = " ".join(["f"] * 19 + [str(ticks), "999999"])
        (folder / "stat").write_text("%s (a ) b) %s\n" % (pid, fields), encoding="utf-8")
        return folder

    def test_when_the_shell_started(self):
        proc = self.folder()
        (proc / "stat").write_text("cpu 1 2\nbtime 1000\nprocesses 5\n", encoding="utf-8")
        started = lambda name="gnome-shell": activation.process_started_at(name, proc)  # noqa: E731
        with mock.patch.object(os, "sysconf", return_value=100) as asked:
            self.assertIsNone(started())
            asked.assert_called_with("SC_CLK_TCK")
            self.process(proc, 10, "gnome-shell", 250)
            self.assertEqual(started(), 1002.5)
            self.process(proc, 11, "gnome-shell", 900)
            self.process(proc, 12, "gnome-shell", 300)
            self.process(proc, 13, "gnome-shell-x", 5000)
            (proc / "self").mkdir()
            (proc / "14").mkdir()
            self.assertEqual(started(), 1009.0, "the newest one")
            self.assertEqual(started("gnome-shell-x"), 1050.0)
            for error in (ProcessLookupError, PermissionError):
                with mock.patch.object(Path, "stat", side_effect=error):
                    self.assertIsNone(started())
            with mock.patch.object(os, "getuid", return_value=os.getuid() + 1):
                self.assertIsNone(started(), "another user's shell")

    def test_the_system_process_table_is_the_default(self):
        with mock.patch.object(
            Path, "read_text", autospec=True, side_effect=FileNotFoundError
        ) as read:
            with self.assertRaises(FileNotFoundError):
                activation.process_started_at("x")
        read.assert_called_once_with(Path("/proc/stat"), encoding="ascii")

    def test_a_table_without_boot_time_is_an_error(self):
        proc = self.folder()
        (proc / "stat").write_text("cpu 1\n", encoding="utf-8")
        with self.assertRaisesRegex(RuntimeError, "^%s/stat has no btime line$" % proc):
            activation.process_started_at("x", proc)

    def test_the_registry_the_shell_read(self):
        registry = self.folder() / "evdev.xml"
        knows = lambda started, name="ergol": activation.gnome_shell_knows_layout(  # noqa: E731
            registry, name, started
        )
        self.assertIs(knows(5000.0), False)
        registry.write_text("<name>ergol</name>", encoding="utf-8")
        os.utime(str(registry), (1000, 1000))
        self.assertIs(knows(1001.5), True)
        self.assertIs(knows(1001.0), False, "within the second of doubt")
        self.assertIs(knows(500.0), False)
        self.assertIs(knows(5000.0, "ergo"), False)
        self.assertIs(activation.registry_lists_layout(registry, "ergol"), True)


# ==================================
# ===== 3/ The desktop setting =====
# ==================================


class SelectionTests(shared.ActivationTestCase):
    def setUp(self):
        super().setUp()
        self.machine = self.settings()
        self.switch = self.start(
            mock.patch.object(activation, "gnome_activate_when_listed", return_value="switched")
        )

    def read(self, desktop):
        return activation.read_desktop_selection(desktop, SLOTS)

    def test_which_sessions_can_be_driven(self):
        for environ, desktop in (
            ({"XDG_SESSION_TYPE": "x11", "XDG_CURRENT_DESKTOP": "GNOME"}, None),
            ({"XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "GNOME"}, "gnome"),
            ({"XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "KDE"}, "kde"),
            ({"XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "Hyprland"}, "hyprland"),
            ({"XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "sway"}, None),
            ({"XDG_SESSION_TYPE": "wayland"}, None),
        ):
            self.assertEqual(activation.wayland_live_desktop(environ), desktop)
        self.assertEqual(activation.live_slots("ergol"), SLOTS)

    def test_gnome(self):
        values = self.machine.values
        values["sources"] = "[('ibus', 'ergol'), ('xkb', 'us'), ('xkb', 'ergol_live')]"
        values["mru-sources"] = " @a(ss) [] "
        self.assertEqual(
            self.read("gnome"),
            DesktopSelection(
                "gnome", {"sources": values["sources"], "mru-sources": "@a(ss) []"}, "ergol_live"
            ),
        )
        values["sources"] = "[('xkb', 'us')]"
        selection = self.read("gnome")
        self.assertIsNone(selection.slot_in_use)
        values["mru-sources"] = "[('xkb', 'ergol'), ('ibus', 'ergol'), ('xkb', 'us')]"
        selection = self.read("gnome")
        self.assertEqual(self.select("ergol_live", selection), "switched")
        self.assertEqual(values["sources"], "[('xkb', 'ergol_live'), ('xkb', 'us')]")
        self.assertEqual(
            values["mru-sources"], "[('xkb', 'ergol_live'), ('ibus', 'ergol'), ('xkb', 'us')]"
        )
        self.switch.assert_called_once_with("xkb:ergol_live")
        self.assertEqual(
            output_of(activation.restore_desktop_selection, selection),
            (True, "   ✅ GNOME : réglage précédent rétabli.\n" * 2),
        )
        self.assertEqual(values["sources"], "[('xkb', 'us')]")
        self.assertEqual(values["mru-sources"], selection.values["mru-sources"])
        self.machine.refused.add("sources")
        self.assertIs(activation.restore_desktop_selection(selection), False)
        self.assertIn(
            shared.GNOME_SET + "mru-sources", self.machine.calls[-1], "the other one is restored"
        )
        for key in ("sources", "mru-sources"):
            for broken in (None, "garbage"):
                kept, values[key] = values[key], broken
                self.assertIsNone(self.read("gnome"))
                values[key] = kept

    def select(self, slot, selection, function=None):
        state, self.printed = output_of(
            function or activation._gnome_select, slot, SLOTS, selection
        )
        return state

    def test_gnome_refusals(self):
        self.machine.values.update({"sources": "[]", "mru-sources": "[]"})
        selection = self.read("gnome")
        for kept, key in (
            ("ignored", "sources"),
            ("refused", "sources"),
            ("ignored", "mru-sources"),
        ):
            getattr(self.machine, kept).add(key)
            self.assertEqual(self.select("ergol", selection), "failed")
            getattr(self.machine, kept).clear()
        self.switch.assert_not_called()
        self.select("ergol", selection)
        self.assertEqual(self.printed, "   ✅ GNOME : disposition ergol.\n" * 2)
        # The read-back can fail after an accepted write.
        self.machine.answer(shared.GNOME_GET.strip(), code=1)
        self.assertEqual(self.select("ergol", selection), "failed")

    def test_kde(self):
        values = self.machine.values
        values.update(LayoutList="us,ergol,ergol", VariantList=",x,", DisplayNames="US,X,E", Use="")
        selection = self.read("kde")
        self.assertEqual(
            selection,
            DesktopSelection("kde", dict(values), "ergol"),
            "a slot with a variant is another layout",
        )
        reloads = self.start(mock.patch.object(activation, "_kde_reload"))
        self.assertIs(self.select("ergol_live", selection, activation._kde_select), True)
        self.assertEqual(
            values,
            {
                "LayoutList": "ergol_live,us,ergol",
                "VariantList": ",,x",
                "DisplayNames": ",US,X",
                "Use": "true",
            },
        )
        self.assertEqual(
            self.printed,
            "   ✅ KDE : dispositions.\n   ✅ KDE : variantes.\n"
            "   ✅ KDE : noms affichés.\n   ✅ KDE : liste activée.\n",
        )
        reloads.assert_called_once_with()
        self.assertEqual(
            output_of(activation.restore_desktop_selection, selection),
            (True, "   ✅ KDE : réglage précédent rétabli.\n" * 4),
        )
        self.assertEqual(values, selection.values)
        self.assertEqual(reloads.call_count, 2)
        for key in selection.values:
            self.machine.refused = {key}
            self.assertIs(activation.restore_desktop_selection(selection), False)
            self.assertIs(self.select("ergol_live", selection, activation._kde_select), False)
        self.machine.refused.clear()
        values["LayoutList"] = "us"
        self.machine.ignored.add("LayoutList")
        self.assertIs(self.select("ergol_live", selection, activation._kde_select), False)
        self.assertEqual(reloads.call_count, 2)

    def test_the_slot_in_use_is_the_one_without_a_variant(self):
        self.machine.values.update(
            {
                "LayoutList": "us,ergol,ergol_live",
                "VariantList": ",x,",
                "input:kb_layout": "us,ergol,ergol_live",
                "input:kb_variant": ",x,",
            }
        )
        for desktop in ("kde", "hyprland"):
            self.assertEqual(self.read(desktop).slot_in_use, "ergol_live", desktop)

    def test_kde_writes_only_what_is_needed(self):
        self.machine.values.update(LayoutList="us", Use="TRUE")
        selection = self.read("kde")
        self.assertIsNone(selection.slot_in_use)
        self.machine.take()
        self.select("ergol", selection, activation._kde_select)
        self.assertEqual(
            self.machine.take(),
            [
                shared.KDE_WRITE + "LayoutList ergol,us",
                shared.KDE_WRITE + "VariantList ,",
                shared.KDE_READ + "LayoutList",
            ],
        )

    def test_a_first_refused_kde_write_stops_the_next_ones(self):
        self.machine.values.update(LayoutList="us", DisplayNames="US", Use="false")
        selection = self.read("kde")
        self.machine.take()
        self.machine.refused.add("LayoutList")
        self.assertIs(self.select("ergol", selection, activation._kde_select), False)
        self.assertEqual(self.machine.take(), [shared.KDE_WRITE + "LayoutList ergol,us"])

    def test_kde_without_its_tools(self):
        selection = self.read("kde")
        for tool in ("kreadconfig6", "kwriteconfig6"):
            self.machine.tools.remove(tool)
            self.assertIsNone(self.read("kde"))
            self.assertIs(self.select("ergol", selection, activation._kde_select), False)
            self.machine.tools.add(tool)
        self.machine.tools.remove("kwriteconfig6")
        self.assertIs(activation.restore_desktop_selection(selection), False)
        self.machine.tools.add("kwriteconfig6")
        for key in ("LayoutList", "VariantList", "DisplayNames", "Use"):
            self.machine.values = {key: None}
            self.assertIsNone(self.read("kde"))

    def test_hyprland(self):
        values = {"input:kb_layout": "ergol,us,ergol", "input:kb_variant": "x,intl,"}
        self.machine.values = dict(values)
        selection = self.read("hyprland")
        self.assertEqual(selection, DesktopSelection("hyprland", values, "ergol"))
        self.assertIs(self.select("ergol_live", selection, activation._hyprland_select), True)
        self.assertEqual(
            self.machine.values,
            {"input:kb_layout": "ergol_live,ergol,us", "input:kb_variant": ",x,intl"},
        )
        self.assertIn("Hyprland : disposition ergol_live (", self.printed)
        restored, printed = output_of(activation.restore_desktop_selection, selection)
        self.assertIs(restored, True)
        self.assertIn("Hyprland : réglage précédent rétabli (", printed)
        self.assertEqual(self.machine.values, values)
        self.machine.values["input:kb_layout"] = "us"
        self.assertIsNone(self.read("hyprland").slot_in_use)
        self.machine.values["input:kb_layout"] = None
        self.assertIsNone(self.read("hyprland"))


class LiveSelectionTests(shared.ActivationTestCase):
    ENVIRON = {"DISPLAY": ":7"}

    def setUp(self):
        super().setUp()
        self.machine = self.commands("setxkbmap", "xkbcomp")
        for name in ("_gnome_select", "_kde_select", "_hyprland_select"):
            self.start(mock.patch.object(activation, name))
        self.wait = self.start(
            mock.patch.object(activation, "wait_for_xwayland_keymap", return_value="applied")
        )
        self.restore = self.start(mock.patch.object(activation, "restore_desktop_selection"))

    def test_why_a_keymap_cannot_be_read_back(self):
        refusal = activation.live_readback_refusal
        self.assertIsNone(refusal(self.ENVIRON))
        self.assertEqual(refusal({}), "no_display")
        self.assertEqual(refusal(), "no_display")
        self.environ["DISPLAY"] = ":1"
        self.assertIsNone(refusal())
        self.assertEqual(refusal({}), "no_display")
        for tool in ("setxkbmap", "xkbcomp"):
            self.machine.tools = {tool}
            self.assertEqual(refusal(self.ENVIRON), "tool_missing")

    def test_each_desktop(self):
        for desktop, name, accepted, refused in (
            ("gnome", "_gnome_select", "switched", "unlisted"),
            ("hyprland", "_hyprland_select", True, False),
            ("kde", "_kde_select", True, False),
        ):
            selection = SimpleNamespace(desktop=desktop)
            select = lambda environ=self.ENVIRON: activation.select_live_slot(  # noqa: E731
                "ergol", SLOTS, selection, TREE, environ
            )
            chosen = getattr(activation, name)
            chosen.return_value = accepted
            with self.subTest(desktop):
                self.assertEqual(select(), (True, "applied"))
                chosen.assert_called_once_with("ergol", SLOTS, selection)
                self.wait.assert_called_with(LayoutSpec("ergol"), TREE, ":7")
                self.restore.assert_not_called()
                self.wait.return_value = "stale_keymap"
                self.assertEqual(select(), (False, "stale_keymap"))
                self.restore.assert_called_once_with(selection)
                self.wait.reset_mock()
                self.wait.return_value = "applied"
                chosen.return_value = refused
                self.assertEqual(select(), (False, "select_refused"))
                self.assertEqual(self.restore.call_count, 2)
                self.wait.assert_not_called()
                self.assertEqual(select({}), (False, "no_display"))
                self.assertEqual(self.restore.call_count, 2, "nothing was changed")
                self.restore.reset_mock()
        activation._gnome_select.return_value = "extension_missing"
        selection = SimpleNamespace(desktop="gnome")
        self.environ["DISPLAY"] = ":9"
        self.assertEqual(
            activation.select_live_slot("ergol", SLOTS, selection, TREE),
            (False, "gnome_extension_missing"),
        )
        self.restore.assert_called_once_with(selection)
        activation._gnome_select.return_value = "switched"
        activation.select_live_slot("ergol", SLOTS, selection, TREE)
        self.wait.assert_called_with(LayoutSpec("ergol"), TREE, ":9")


class XwaylandWaitTests(shared.ActivationTestCase):
    INSTALLED = keymap("pc+ergol", {1: "e"})

    def wait(self, *held):
        answers = list(held)

        def answer(*_):
            return answers.pop(0) if len(answers) > 1 else answers[0]

        self.machine.answer("xkbcomp -xkb :7 -", answer)
        return activation.wait_for_xwayland_keymap(LayoutSpec("ergol"), TREE, ":7")

    def setUp(self):
        super().setUp()
        self.machine = self.commands("setxkbmap", "xkbcomp")
        self.machine.answer("setxkbmap", "description")
        self.machine.answer("xkbcomp -I/tree -xkb - -", self.INSTALLED)

    def test_the_wait_ends_on_the_installed_keymap(self):
        other = keymap("pc+us", {1: "u"})
        self.assertEqual(self.wait(self.INSTALLED), "applied")
        self.assertEqual(self.sleeps, [])
        self.assertEqual(self.wait(other, (1, ""), self.INSTALLED), "applied")
        self.assertEqual(self.sleeps, [0.2, 0.2])

    def test_the_wait_is_bounded_and_names_the_last_state(self):
        stale = keymap("pc+ergol", {1: "e"}, changed=("TLDE", 1))
        other = keymap("pc+us", {1: "u"})
        for held, code in (
            ((other,), "not_loaded"),
            ((stale,), "stale_keymap"),
            ((stale, other), "not_loaded"),
            (((1, ""),), "not_loaded"),
        ):
            started = self.clock[0]
            self.assertEqual(self.wait(*held), code)
            self.assertAlmostEqual(self.clock[0] - started, 10.0, delta=0.21)

    def test_the_deadline_itself_is_the_end(self):
        self.start(mock.patch.object(activation, "WAYLAND_READBACK_SECONDS", 0.0))
        self.assertEqual(self.wait(keymap("pc+us", {1: "u"})), "not_loaded")
        self.assertEqual(self.sleeps, [])

    def test_what_does_not_compile(self):
        self.machine.answer("xkbcomp -I/tree -xkb - -", code=1)
        self.assertEqual(self.wait(self.INSTALLED), "compile_failed")
        self.machine.answer("setxkbmap", code=1)
        self.machine.take()
        self.assertEqual(self.wait(self.INSTALLED), "compile_failed")
        self.assertEqual(len(self.machine.take()), 1, "nothing to compile, nothing compiled")


if __name__ == "__main__":
    main()
