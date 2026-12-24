"""Exact contracts of the user-level layout installer.

test_user_layout_installer.py installs real conversions and
test_wayland_live_replace.py drives real tools. This file pins, with small
hand-written layouts and no external command, what the daemon reads back
(reports, codes, exit codes), the exact text of the shared files and every
refusal and restoration.
"""

from __future__ import annotations

import io
import json
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(TESTS_DIR.parents[1]))

import user_layout_installer as installer  # noqa: E402
from desktop_activation import CleanupStatus  # noqa: E402
from layout_package import LayoutSpec  # noqa: E402
from product_names import OWNER, PLUS  # noqa: E402

TYPES = 'xkb_types {\n type "ERGOPTI_SEVEN_LEVEL" { };\n};\n'
RULES_MARKER = f"// {OWNER} managed rules: registry layouts"
REGISTRY_MARKER = f"<!-- {OWNER} managed registry: registry layouts -->"
XCOMPOSE_MARKER = f"# {OWNER} managed layouts XCompose"
MANIFEST = f".{PLUS}_layouts.json"
STATE = f".{PLUS}_compose_input_method"
X11 = {"XDG_SESSION_TYPE": " X11 "}


def symbols(version):
    return (
        "partial alphanumeric_keys\n"
        'xkb_symbols "source" { key <A> { type[Group1]= "ERGOPTI_SEVEN_LEVEL", [ %s ] }; };\n'
        % version
    )


class TreeTestCase(unittest.TestCase):
    """A sandbox tree, a sandbox home and a session without tools."""

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        base = Path(owner.name)
        self.root, self.home, self.source = base / "config/xkb", base / "home", base / "source"
        self.home.mkdir()
        self.source.mkdir()
        self.session = ({}, set(), None)
        self.start(mock.patch.object(installer, "probe_input_method", lambda: self.session))
        self.start(mock.patch.object(installer.shutil, "which", return_value=None))

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def replace(self, **functions):
        """Stands in for functions of the module; returns their mocks."""
        return SimpleNamespace(
            **{
                name: self.start(mock.patch.object(installer, name, **options))
                for name, options in functions.items()
            }
        )

    def convert(self, layout_id="ergol", version="a", compose='<a> : "x"\n'):
        (self.source / (layout_id + ".xkb")).write_text(symbols(version), encoding="utf-8")
        (self.source / "xkb_types.txt").write_text(TYPES, encoding="utf-8")
        target = self.source / (layout_id + ".XCompose")
        if compose is None:
            if target.exists():
                target.unlink()
        else:
            target.write_text(compose, encoding="utf-8")

    def install(self, layout_id="ergol", name="Ergo-L", languages=("fr",), environ=None, **more):
        return installer.install(
            layout_id,
            name,
            self.source,
            list(languages),
            self.root,
            self.home,
            {} if environ is None else environ,
            **more,
        )

    def files(self):
        """Every file below the sandbox tree and home, with its text."""
        found = {}
        for base in (self.root, self.home):
            for path in sorted(base.rglob("*")) if base.exists() else ():
                if path.is_file():
                    found[str(path.relative_to(self.root.parents[1]))] = path.read_text(
                        encoding="utf-8"
                    )
        return found

    def refused(self, code, kind, action, *arguments, **options):
        with self.assertRaises(installer.InstallError) as caught:
            action(*arguments, **options)
        self.assertEqual((caught.exception.code, caught.exception.kind), (code, kind))
        self.assertEqual(str(caught.exception), caught.exception.detail)
        return caught.exception.detail


# ====================
# ===== 1/ Paths =====
# ====================


class PathTests(TreeTestCase):
    def test_the_user_tree(self):
        self.assertEqual(
            installer.user_root({"ERGOPTI_XKB_USER_ROOT": "/tree", "XDG_CONFIG_HOME": "/config"}),
            Path("/tree"),
        )
        self.assertEqual(installer.user_root({"XDG_CONFIG_HOME": "/config"}), Path("/config/xkb"))
        with mock.patch.dict(os.environ, {"HOME": "/home/me"}, clear=True):
            self.assertEqual(installer.user_root({}), Path("/home/me/.config/xkb"))
            self.assertEqual(installer.user_root(), Path("/home/me/.config/xkb"))
            self.assertEqual(installer.user_home({}), Path("/home/me"))
            self.assertEqual(installer.user_home(), Path("/home/me"))
            # A given environment replaces the process's, even when it is empty.
            os.environ.update(ERGOPTI_XKB_USER_ROOT="/tree", ERGOPTI_XKB_USER_HOME="/other")
            self.assertEqual(installer.user_root(), Path("/tree"))
            self.assertEqual(installer.user_root({}), Path("/home/me/.config/xkb"))
            self.assertEqual(installer.user_home(), Path("/other"))
            self.assertEqual(installer.user_home({}), Path("/home/me"))

    def test_the_xorg_refusal(self):
        self.assertIs(installer.is_xorg_session(X11), True)
        self.assertIs(installer.is_xorg_session({"XDG_SESSION_TYPE": "wayland"}), False)
        self.assertIs(installer.is_xorg_session({}), False)
        with mock.patch.dict(os.environ, {"XDG_SESSION_TYPE": "x11"}, clear=True):
            self.assertIs(installer.is_xorg_session(), True)
            self.assertIs(installer.is_xorg_session({}), False)
        installer.refuse_xorg_session({})
        self.assertEqual(
            self.refused(3, "xorg_session", installer.refuse_xorg_session, X11),
            "this is an Xorg session, which does not read the user XKB tree; nothing was written",
        )

    def test_the_files_of_a_layout(self):
        self.assertEqual(
            installer.layout_paths(Path("/t"), "ergol"),
            {
                "symbols": Path("/t/symbols/ergol"),
                "types": Path("/t/types/ergol"),
                "compose": Path("/t/compose/ergol.XCompose"),
            },
        )

    def test_layout_ids(self):
        for accepted in ("a", "ergol", "e_9"):
            self.assertIsNotNone(installer.LAYOUT_ID_RE.match(accepted))
        for refused in ("", "9a", "_a", "Ergol", "a-b", "../a", "a b", "ergol\n"):
            with self.subTest(refused):
                self.assertIsNone(installer.LAYOUT_ID_RE.match(refused))


# ============================
# ===== 2/ Shared files =====
# ============================


class SharedFilesTests(TreeTestCase):
    def test_the_rules(self):
        rules = installer.build_rules(["b", "a"])
        self.assertTrue(rules.startswith(RULES_MARKER + "\n! include %S/evdev\n\n! layout\t"))
        self.assertLess(rules.index("+a\n"), rules.index("+b\n"))
        self.assertEqual(rules.count("\n\n! layout\t=\ttypes\n"), 2)

    def test_the_registry(self):
        text = installer.build_registry(
            {
                "zeta": {"name": 'A & <B> "c"', "languages": ["fr", "xx", "en"]},
                "alpha": {"name": "Alpha", "languages": ["xx"]},
                "beta": {"name": "Beta"},
            }
        )
        self.assertEqual(
            text.splitlines()[:5],
            [
                '<?xml version="1.0" encoding="UTF-8"?>',
                REGISTRY_MARKER,
                '<!DOCTYPE xkbConfigRegistry SYSTEM "xkb.dtd">',
                '<xkbConfigRegistry version="1.1">',
                "  <layoutList>",
            ],
        )
        self.assertTrue(text.endswith("    </layout>\n  </layoutList>\n</xkbConfigRegistry>\n"))
        root = ET.fromstring(text.encode("utf-8"))
        described = [
            (
                node.findtext("name"),
                node.findtext("shortDescription"),
                node.findtext("description"),
                [code.text for code in node.findall("languageList/iso639Id")],
            )
            for node in root.findall("layoutList/layout/configItem")
        ]
        self.assertEqual(
            described,
            [
                ("alpha", "alp", "Alpha", []),
                ("beta", "bet", "Beta", []),
                ("zeta", "zet", 'A & <B> "c"', ["fra", "eng"]),
            ],
        )
        self.assertEqual(text.count("languageList>"), 2, "no empty language list")
        self.assertIn(
            "</description>\n        <languageList><iso639Id>fra</iso639Id>"
            "<iso639Id>eng</iso639Id></languageList>\n      </configItem>",
            text,
        )

    def test_the_registry_of_one_layout_without_language(self):
        self.assertEqual(
            installer.build_registry({"beta": {"name": "Beta"}}).split("  <layoutList>\n")[1],
            "    <layout>\n"
            "      <configItem>\n"
            "        <name>beta</name>\n"
            "        <shortDescription>bet</shortDescription>\n"
            "        <description>Beta</description>\n"
            "      </configItem>\n"
            "    </layout>\n"
            "  </layoutList>\n"
            "</xkbConfigRegistry>\n",
        )

    def test_the_registry_lists_the_layouts_one_after_the_other(self):
        two = installer.build_registry({"a": {"name": "A"}, "b": {"name": "B"}})
        self.assertIn("    </layout>\n    <layout>\n", two)

    def test_the_language_codes(self):
        self.assertEqual(
            installer.ISO639_2,
            {
                "de": "ger",
                "en": "eng",
                "es": "spa",
                "fr": "fra",
                "it": "ita",
                "nl": "dut",
                "pt": "por",
            },
        )

    def test_an_atomic_write(self):
        path = self.root / "a/b/file"
        installer.write_text(path, "é\n")
        self.assertEqual(path.read_bytes(), "é\n".encode("utf-8"))
        # The parent now exists: writing again is not an error.
        seen = {}
        real = os.replace

        def observe(temporary, target):
            seen["name"] = Path(temporary).name
            seen["folder"] = Path(temporary).parent
            seen["old"] = path.read_text(encoding="utf-8")
            real(temporary, target)

        with mock.patch.object(os, "replace", observe):
            installer.write_text(path, "new\n")
        self.assertEqual((seen["folder"], seen["old"]), (path.parent, "é\n"))
        self.assertTrue(seen["name"].startswith(".file."))
        self.assertEqual(path.read_text(encoding="utf-8"), "new\n")
        with mock.patch.object(os, "replace", side_effect=OSError("full")):
            with self.assertRaisesRegex(OSError, "full"):
                installer.write_text(path, "lost\n")
        self.assertEqual([item.name for item in path.parent.iterdir()], ["file"])
        self.assertEqual(path.read_text(encoding="utf-8"), "new\n")

    def test_the_manifest(self):
        self.assertEqual(installer.read_manifest(self.root), {})
        layouts = {"b": {"name": "É"}, "a": {}}
        installer.write_manifest(self.root, layouts)
        path = self.root / MANIFEST
        self.assertEqual(
            path.read_text(encoding="utf-8"),
            '{\n\t"layouts": {\n\t\t"a": {},\n\t\t"b": {\n\t\t\t"name": "É"\n\t\t}\n\t},\n'
            '\t"schema_version": 1\n}\n',
        )
        self.assertEqual(installer.read_manifest(self.root), layouts)
        for body in ("[]", '{"schema_version": 2, "layouts": {}}', '{"schema_version": 1}'):
            path.write_text(body, encoding="utf-8")
            detail = self.refused(3, "", installer.read_manifest, self.root)
            self.assertEqual(detail, "the layout manifest %s has an unknown shape" % path)
        path.write_text("{", encoding="utf-8")
        detail = self.refused(3, "", installer.read_manifest, self.root)
        self.assertTrue(detail.startswith("the layout manifest %s is unreadable: " % path))

    def test_ownership_is_read_in_the_first_lines(self):
        path = self.root / "file"
        self.assertIs(installer.owned_by_us(path, "MARK"), False)
        for text, owned in (
            ("x" * 508 + "MARK", True),
            ("x" * 509 + "MARK", False),
            ("none", False),
        ):
            installer.write_text(path, text)
            self.assertIs(installer.owned_by_us(path, "MARK"), owned)
        path.write_bytes(b"\xff MARK")
        self.assertIs(installer.owned_by_us(path, "MARK"), True)

    def test_the_session_probe(self):
        with mock.patch.dict(os.environ, {"GTK_IM_MODULE": "x"}, clear=True), mock.patch.object(
            installer, "running_process_names", return_value={"bash"}
        ), mock.patch.object(installer.shutil, "which", side_effect=lambda name: "/bin/" + name):
            environ, running, daemon = ORIGINAL_PROBE()
        self.assertEqual(
            (environ, running, daemon), ({"GTK_IM_MODULE": "x"}, {"bash"}, "/bin/ibus-daemon")
        )


ORIGINAL_PROBE = installer.probe_input_method


# =========================
# ===== 3/ Installing =====
# =========================


class InstallTests(TreeTestCase):
    def test_the_files_of_an_installation(self):
        self.convert()
        self.assertEqual(
            self.install(),
            {"ok": True, "verified": None, "detail": "installed in %s" % self.root},
        )
        files = self.files()
        compose = self.root / "compose/ergol.XCompose"
        self.assertEqual(
            files,
            {
                "config/xkb/symbols/ergol": f"// {OWNER} managed layout: ergol\n"
                + symbols("a")
                .replace('"source"', '"default"')
                .replace("partial", "default partial"),
                "config/xkb/types/ergol": f"// {OWNER} managed layout: ergol\n" + TYPES,
                "config/xkb/compose/ergol.XCompose": '<a> : "x"\n',
                "config/xkb/rules/evdev": installer.build_rules(["ergol"]),
                "config/xkb/rules/evdev.xml": installer.build_registry(
                    {"ergol": {"name": "Ergo-L", "languages": ["fr"]}}
                ),
                "config/xkb/" + MANIFEST: files["config/xkb/" + MANIFEST],
                "config/xkb/" + STATE: "no_ibus\n",
                "home/.XCompose": '%s\ninclude "%%L"\ninclude "%s"\n<a> : "x"\n'
                f"# End of {OWNER} managed layouts XCompose\n" % (XCOMPOSE_MARKER, compose),
            },
        )
        self.assertEqual(
            installer.read_manifest(self.root), {"ergol": {"name": "Ergo-L", "languages": ["fr"]}}
        )

    def test_an_update_without_compose_removes_the_old_one(self):
        self.convert()
        self.install()
        self.convert(version="b", compose=None)
        self.install(name="Renamed", languages=())
        files = self.files()
        self.assertIn("[ b ]", files["config/xkb/symbols/ergol"])
        self.assertNotIn("config/xkb/compose/ergol.XCompose", files)
        self.assertNotIn("config/xkb/" + STATE, files)
        self.assertNotIn("home/.XCompose", files, "an empty file the installer created goes")
        self.assertEqual(
            installer.read_manifest(self.root), {"ergol": {"name": "Renamed", "languages": []}}
        )

    def test_a_layout_that_never_had_compose(self):
        self.convert(compose=None)
        self.assertTrue(self.install()["ok"])
        self.assertNotIn("home/.XCompose", self.files())

    def test_the_users_compose_lines_survive(self):
        xcompose = self.home / ".XCompose"
        xcompose.write_text('<u> : "é"', encoding="utf-8")
        self.convert()
        self.install()
        self.assertTrue(
            xcompose.read_text(encoding="utf-8").startswith('<u> : "é"\n' + XCOMPOSE_MARKER)
        )
        installer.uninstall("ergol", self.root, self.home, deactivate=False)
        self.assertEqual(self.files(), {"home/.XCompose": '<u> : "é"\n'})
        # A blank file holds no rule of the user.
        xcompose.write_text("\n \n", encoding="utf-8")
        installer.publish_shared_files(self.root, self.home, {})
        self.assertFalse(xcompose.exists())

    def test_unchanged_shared_files_are_not_rewritten(self):
        """GNOME Shell's knowledge of a layout is judged by the registry's date."""
        self.convert()
        self.install()
        registry, xcompose = self.root / "rules/evdev.xml", self.home / ".XCompose"
        for path in (registry, xcompose):
            os.utime(str(path), (1000, 1000))
        self.convert(version="b")
        self.install()
        self.assertEqual([path.stat().st_mtime for path in (registry, xcompose)], [1000, 1000])
        self.install(name="Renamed")
        self.assertNotEqual(registry.stat().st_mtime, 1000)
        self.assertIn("Renamed", registry.read_text(encoding="utf-8"))

    def test_the_input_method_belongs_to_the_configuration_folder(self):
        self.convert()
        self.session = ({}, set(), "/usr/bin/ibus-daemon")
        self.install()
        environment = self.root.parent / "environment.d/90-ergopti-ibus.conf"
        self.assertTrue(environment.exists())
        self.assertEqual((self.root / STATE).read_text(encoding="utf-8"), "ibus_enabled\n")
        layouts = installer.read_manifest(self.root)
        given = lambda: ({"GTK_IM_MODULE": "fcitx"}, set(), None)  # noqa: E731
        self.assertEqual(
            installer.publish_shared_files(self.root, self.home, layouts, given), "other_active"
        )
        self.assertFalse(environment.exists())
        self.assertEqual(installer.publish_shared_files(self.root, self.home, {}), "none")

    def test_refusals_before_anything_is_written(self):
        self.convert()
        self.refused(3, "xorg_session", self.install, environ=X11)
        self.assertEqual(self.files(), {})
        self.assertTrue(self.install(environ=X11, allow_xorg=True)["ok"])

    def test_an_inconsistent_conversion(self):
        self.convert()
        (self.source / "xkb_types.txt").write_text(" ", encoding="utf-8")
        self.assertEqual(
            self.refused(3, "", self.install),
            "the converted layout is inconsistent: types file is empty; "
            "symbols reference undefined key type 'ERGOPTI_SEVEN_LEVEL'; "
            "types file defines no key type at all",
        )
        self.assertEqual(self.files(), {})

    def test_symbols_without_a_section_are_refused(self):
        self.convert()
        (self.source / "ergol.xkb").write_text("// empty\n", encoding="utf-8")
        self.assertEqual(
            self.refused(3, "", self.install),
            "the converted layout is inconsistent: symbols file declares no xkb_symbols section",
        )
        self.assertEqual(self.files(), {})

    def test_the_users_own_files_are_conflicts(self):
        self.convert()
        for name in ("symbols/ergol", "types/ergol", "compose/ergol.XCompose"):
            path = self.root / name
            installer.write_text(path, "mine")
            self.assertEqual(
                self.refused(3, "conflict", self.install),
                f"%s exists and was not installed by {OWNER}" % path,
            )
            path.unlink()
        for name, marker in (("evdev", RULES_MARKER), ("evdev.xml", REGISTRY_MARKER)):
            path = self.root / "rules" / name
            installer.write_text(path, "mine")
            self.assertEqual(
                self.refused(3, "conflict", self.install),
                f"%s is your own file; {OWNER} will not replace it" % path,
            )
            self.assertEqual(path.read_text(encoding="utf-8"), "mine")
            installer.write_text(path, marker + "\n")
        self.assertTrue(self.install()["ok"])

    def test_a_write_error_puts_the_previous_layout_back(self):
        self.convert()
        self.install()
        before = self.files()
        self.convert(version="b", compose='<b> : "y"\n')
        real = installer.write_manifest
        failing = self.replace(
            write_manifest={"side_effect": [OSError("disk full"), mock.DEFAULT], "wraps": real}
        )
        self.assertEqual(
            self.refused(4, "", self.install, name="Other"),
            "cannot write the user XKB tree: disk full",
        )
        self.assertEqual(failing.write_manifest.call_count, 2)
        self.assertEqual(self.files(), before)

    def test_a_write_error_on_a_new_layout_leaves_nothing(self):
        self.convert()
        self.replace(write_manifest={"side_effect": OSError("disk full")})
        self.refused(4, "", self.install)
        self.assertEqual(self.files(), {})

    def test_a_write_error_on_the_second_file_removes_the_first(self):
        self.convert()
        real = installer.write_text

        def refuse_types(path, content):
            if path.parent.name == "types":
                raise OSError("disk full")
            real(path, content)

        self.replace(write_text={"side_effect": refuse_types})
        self.assertEqual(
            self.refused(4, "", self.install), "cannot write the user XKB tree: disk full"
        )
        self.assertEqual(self.files(), {})

    def test_a_restoration_that_fails_says_so(self):
        self.convert()
        self.replace(publish_shared_files={"side_effect": OSError("read-only")})
        self.assertEqual(
            self.refused(4, "", self.install),
            "cannot restore the user XKB tree after a failed installation: read-only",
        )

    def test_a_layout_that_does_not_compile_is_withdrawn(self):
        self.convert()
        self.install()
        before = self.files()
        self.convert(version="b")
        self.replace(verify={"return_value": False})
        self.assertEqual(
            self.install(),
            {
                "ok": False,
                "verified": False,
                "detail": "the converted layout does not compile with its key types; "
                "the tree is unchanged",
            },
        )
        self.assertEqual(self.files(), before)

    def test_verification(self):
        compiled = self.replace(compile_rmlvo={}).compile_rmlvo
        self.assertIsNone(installer.verify(self.root, "ergol"))
        compiled.assert_not_called()
        with mock.patch.object(installer.shutil, "which", side_effect=lambda name: "/bin/" + name):
            for keymap, verdict in (
                ('type "ERGOPTI_SEVEN_LEVEL" {', True),
                ('type "OTHER" {', False),
                (None, False),
            ):
                compiled.return_value = SimpleNamespace(keymap=keymap)
                self.assertIs(installer.verify(self.root, "ergol"), verdict)
        compiled.assert_called_with("/bin/xkbcli", [LayoutSpec("ergol")], include_roots=[self.root])

    def test_an_update_reaches_the_live_copy(self):
        self.convert()
        self.install()
        self.install("ergol_live", source_id="ergol")
        self.convert(version="b")
        checked = self.replace(verify={"return_value": True}).verify
        self.assertEqual(
            self.install(name="New", languages=["en"], environ=X11, allow_xorg=True),
            {"ok": True, "verified": True, "detail": "installed in %s" % self.root},
        )
        self.assertEqual([call.args[1] for call in checked.call_args_list], ["ergol", "ergol_live"])
        for name in ("ergol", "ergol_live"):
            self.assertIn("[ b ]", self.files()["config/xkb/symbols/" + name])
            self.assertEqual(
                installer.read_manifest(self.root)[name], {"name": "New", "languages": ["en"]}
            )
        # The copy's failure is the update's failure.
        checked.side_effect = [True, False]
        self.assertEqual(self.install()["ok"], False)

    def test_installing_one_slot_from_the_other_id_does_not_mirror(self):
        self.convert()
        self.install("ergol_live", source_id="ergol")
        self.convert(version="b")
        self.install("ergol", source_id="ergol")
        self.assertIn("[ a ]", self.files()["config/xkb/symbols/ergol_live"])


# ==============================
# ===== 4/ Other commands =====
# ==============================


class UninstallTests(TreeTestCase):
    def test_both_slots_go_and_the_neighbours_stay(self):
        desktop = self.replace(deactivate_layouts={"return_value": CleanupStatus.CHANGED})
        for layout_id in ("ergol", "other"):
            self.convert(layout_id)
            self.install(layout_id)
        self.install("ergol_live", source_id="ergol")
        self.assertEqual(
            installer.uninstall("ergol", self.root, self.home),
            {"ok": True, "verified": None, "detail": "uninstalled (desktop sources: changed)"},
        )
        self.assertEqual(list(installer.read_manifest(self.root)), ["other"])
        self.assertEqual([path.name for path in (self.root / "symbols").iterdir()], ["other"])
        owned = desktop.deactivate_layouts.call_args[0][0]
        self.assertEqual(
            [owned(LayoutSpec(name)) for name in ("ergol", "ergol_live", "other")],
            [True, True, False],
        )

    def test_a_file_of_the_user_named_like_the_live_slot_stays(self):
        self.convert()
        self.install()
        own = self.root / "symbols/ergol_live"
        installer.write_text(own, "mine")
        installer.uninstall("ergol", self.root, self.home, deactivate=False)
        self.assertEqual(self.files(), {"config/xkb/symbols/ergol_live": "mine"})

    def test_without_the_desktop(self):
        desktop = self.replace(deactivate_layouts={"return_value": CleanupStatus.CHANGED})
        self.convert(compose=None)
        self.install()
        report = installer.uninstall("ergol", self.root, self.home, deactivate=False)
        self.assertEqual(report["detail"], "uninstalled (desktop sources: absent)")
        desktop.deactivate_layouts.assert_not_called()
        self.assertEqual(self.files(), {})

    def test_refusals(self):
        self.assertEqual(
            self.refused(3, "", installer.uninstall, "ergol", self.root, self.home),
            f"the layout ergol was not installed by {OWNER}",
        )
        self.convert()
        self.install()
        self.replace(publish_shared_files={"side_effect": OSError("read-only")})
        self.assertEqual(
            self.refused(4, "", installer.uninstall, "ergol", self.root, self.home),
            "cannot update the user XKB tree: read-only",
        )


class ActivateTests(TreeTestCase):
    WAYLAND = {"XDG_SESSION_TYPE": "wayland"}

    def setUp(self):
        super().setUp()
        self.desktop = self.replace(
            activate_layout={"return_value": True},
            deactivate_layouts={"return_value": CleanupStatus.ABSENT},
            wayland_live_desktop={"return_value": None},
        )
        self.convert()

    def activate(self, environ=None):
        return installer.activate("ergol", self.root, self.WAYLAND if environ is None else environ)

    def test_refusals(self):
        self.refused(3, "xorg_session", self.activate, X11)
        self.assertEqual(self.refused(3, "", self.activate), "the layout ergol is not installed")
        self.desktop.activate_layout.assert_not_called()

    def test_an_accepted_activation(self):
        self.install()
        success = {"ok": True, "verified": None, "detail": "activated"}
        self.assertEqual(self.activate(), success)
        self.desktop.activate_layout.assert_called_once_with([LayoutSpec("ergol")], self.WAYLAND)
        self.desktop.deactivate_layouts.assert_not_called()
        self.install("ergol_live", source_id="ergol")
        self.assertEqual(self.activate(), success)
        owned = self.desktop.deactivate_layouts.call_args[0][0]
        self.assertEqual(
            [owned(LayoutSpec(name)) for name in ("ergol", "ergol_live")], [False, True]
        )

    def test_a_live_slot_that_stays_listed_is_a_failure(self):
        self.install()
        self.install("ergol_live", source_id="ergol")
        self.desktop.deactivate_layouts.return_value = CleanupStatus.FAILED
        self.desktop.wayland_live_desktop.return_value = "gnome"
        self.assertEqual(
            self.activate(),
            {"ok": False, "verified": None, "detail": "the desktop did not accept the layout"},
        )

    def test_a_refused_activation(self):
        self.install()
        self.install("ergol_live", source_id="ergol")
        self.desktop.activate_layout.return_value = False
        refused = {
            "ok": False,
            "verified": None,
            "detail": "the desktop did not accept the layout",
        }
        self.assertEqual(self.activate({"XDG_SESSION_TYPE": "tty"}), refused)
        self.assertEqual(
            self.activate(),
            {
                "ok": False,
                "verified": None,
                "code": "session_unsupported",
                "detail": "this compositor selects its layout only in its own configuration file",
            },
        )
        self.desktop.wayland_live_desktop.assert_called_once_with(self.WAYLAND)
        self.desktop.deactivate_layouts.assert_not_called()


class ApplyX11Tests(TreeTestCase):
    def test_the_reports(self):
        loaded = self.replace(apply_x11_user_tree={}).apply_x11_user_tree
        self.assertEqual(
            self.refused(3, "", installer.apply_x11, "ergol", self.root),
            "the layout ergol is not installed",
        )
        self.convert()
        self.install()
        for answer, report in (
            (
                (True, "applied"),
                {"ok": True, "verified": True, "detail": "loaded into the running X server"},
            ),
            (
                (False, "not_x11"),
                {
                    "ok": False,
                    "verified": False,
                    "detail": "not loaded: not_x11",
                    "code": "not_x11",
                },
            ),
        ):
            loaded.return_value = answer
            self.assertEqual(installer.apply_x11("ergol", self.root, X11), report)
        loaded.assert_called_with(LayoutSpec("ergol"), self.root, X11)


class ApplyWaylandTests(TreeTestCase):
    ENVIRON = {"XDG_SESSION_TYPE": "wayland"}
    SLOTS = ("ergol", "ergol_live")

    def setUp(self):
        super().setUp()
        self.selection = SimpleNamespace(slot_in_use=None)
        self.desktop = self.replace(
            wayland_live_desktop={"return_value": "kde"},
            live_readback_refusal={"return_value": None},
            running_as_root={"return_value": False},
            read_desktop_selection={"return_value": self.selection},
            process_started_at={"return_value": 5.0},
            gnome_shell_knows_layout={"return_value": True},
            select_live_slot={"return_value": (True, "applied")},
        )
        self.convert()

    def apply(self):
        return installer.apply_wayland(
            "ergol", "Ergo-L", self.source, ["fr"], self.root, self.home, self.ENVIRON
        )

    def refusal(self, code, detail):
        self.assertEqual(
            self.apply(), {"ok": False, "verified": False, "code": code, "detail": detail}
        )

    def test_nothing_is_written_when_the_session_cannot_be_driven(self):
        desktop = self.desktop
        desktop.wayland_live_desktop.return_value = None
        self.refusal("session_unsupported", "no live layout path in this session")
        desktop.wayland_live_desktop.return_value = "gnome"
        desktop.live_readback_refusal.return_value = "no_display"
        self.refusal("no_display", "the loaded layout cannot be read back: no_display")
        desktop.live_readback_refusal.return_value = None
        desktop.running_as_root.return_value = True
        self.refusal("select_refused", "the desktop setting cannot be written as root")
        desktop.running_as_root.return_value = False
        desktop.read_desktop_selection.return_value = None
        self.refusal("select_refused", "the gnome layout setting is unreadable")
        desktop.read_desktop_selection.return_value = self.selection
        desktop.process_started_at.return_value = None
        self.refusal("select_refused", "no gnome-shell process of this user")
        self.assertEqual(self.files(), {})
        desktop.wayland_live_desktop.assert_called_with(self.ENVIRON)
        desktop.live_readback_refusal.assert_called_with(self.ENVIRON)
        desktop.read_desktop_selection.assert_called_with("gnome", self.SLOTS)

    def test_the_slot_alternates(self):
        for in_use, slot in ((None, "ergol"), ("ergol", "ergol_live"), ("ergol_live", "ergol")):
            self.selection.slot_in_use = in_use
            self.assertEqual(
                self.apply(),
                {
                    "ok": True,
                    "verified": True,
                    "slot": slot,
                    "detail": "loaded by the kde desktop",
                },
            )
            self.desktop.select_live_slot.assert_called_with(
                slot, self.SLOTS, self.selection, self.root, self.ENVIRON
            )
            self.assertEqual(set(installer.read_manifest(self.root)), set(self.SLOTS))
        self.desktop.process_started_at.assert_not_called()

    def test_the_other_slot_is_rewritten_only_after_the_switch(self):
        self.selection.slot_in_use = "ergol"
        self.install("ergol", source_id="ergol")
        self.convert(version="b")

        def switch(*_):
            files = self.files()
            self.assertIn("[ b ]", files["config/xkb/symbols/ergol_live"])
            self.assertIn("[ a ]", files["config/xkb/symbols/ergol"])
            return True, "applied"

        self.desktop.select_live_slot.side_effect = switch
        self.apply()
        self.assertIn("[ b ]", self.files()["config/xkb/symbols/ergol"])

    def test_a_refused_selection(self):
        self.desktop.select_live_slot.return_value = (False, "not_loaded")
        self.refusal("not_loaded", "not loaded: not_loaded")
        self.assertEqual(list(installer.read_manifest(self.root)), ["ergol"])
        self.desktop.select_live_slot.return_value = (False, "gnome_extension_missing")
        self.refusal(
            "gnome_extension_missing",
            "the Ergopti GNOME Shell extension (focus@ergopti.fr) is not running: it switches "
            "GNOME's layout; a new login loads it after an install or an update",
        )

    def test_a_layout_that_does_not_compile(self):
        verify = self.replace(verify={"side_effect": [False]}).verify
        self.assertEqual(self.apply()["verified"], False)
        self.desktop.select_live_slot.assert_not_called()
        # The switch already happened: the unused copy only keeps its old build.
        verify.side_effect = [True, False]
        self.assertEqual(
            self.apply(),
            {
                "ok": True,
                "verified": True,
                "slot": "ergol",
                "detail": "loaded by the kde desktop; "
                "the unused copy ergol_live keeps the previous build",
            },
        )

    def test_a_shell_that_never_read_the_layout_needs_a_login(self):
        registry = self.root / "rules/evdev.xml"
        self.desktop.wayland_live_desktop.return_value = "gnome"
        self.desktop.gnome_shell_knows_layout.side_effect = lambda path, slot, started: (
            self.assertEqual((path, started, path.exists()), (registry, 5.0, False))
        )
        detail = (
            "GNOME Shell reads %s only at login: log out and back in, then apply again" % registry
        )
        self.refusal("needs_relogin", detail)
        self.desktop.process_started_at.assert_called_once_with("gnome-shell")
        self.assertEqual(self.desktop.gnome_shell_knows_layout.call_args[0][1], "ergol")
        self.assertEqual(set(installer.read_manifest(self.root)), set(self.SLOTS))
        self.desktop.select_live_slot.assert_not_called()

    def test_the_slot_in_use_is_never_rewritten_before_a_login(self):
        self.desktop.wayland_live_desktop.return_value = "gnome"
        self.desktop.gnome_shell_knows_layout.return_value = False
        self.selection.slot_in_use = "ergol"
        self.assertEqual(self.apply()["code"], "needs_relogin")
        self.assertEqual(list(installer.read_manifest(self.root)), ["ergol_live"])

    def test_the_second_registration_can_fail(self):
        self.desktop.wayland_live_desktop.return_value = "gnome"
        self.desktop.gnome_shell_knows_layout.return_value = False
        self.replace(verify={"side_effect": [True, False]})
        report = self.apply()
        self.assertNotIn("code", report)
        self.assertIn("does not compile", report["detail"])


# ===========================
# ===== 5/ Command line =====
# ===========================


class CommandLineTests(TreeTestCase):
    def setUp(self):
        super().setUp()
        environment = {
            "ERGOPTI_XKB_USER_ROOT": str(self.root),
            "ERGOPTI_XKB_USER_HOME": str(self.home),
        }
        self.start(mock.patch.dict(os.environ, environment))

    def run_main(self, *arguments):
        output = io.StringIO()
        with redirect_stdout(output):
            code = installer.main(list(arguments))
        lines = output.getvalue().splitlines()
        self.assertEqual(len(lines), 1)
        return code, json.loads(lines[0])

    def test_each_command_reaches_its_function_with_its_arguments(self):
        full = ("--display-name", "Ergo-L", "--source-dir", "/s", "--language", "fr")
        cases = (
            (
                ("install", "--layout-id", "ergol") + full + ("--language", "en"),
                "install",
                mock.call(
                    "ergol",
                    "Ergo-L",
                    Path("/s"),
                    ["fr", "en"],
                    self.root,
                    self.home,
                    allow_xorg=False,
                ),
            ),
            (
                ("install", "--allow-xorg", "--layout-id", "ergol") + full[:4],
                "install",
                mock.call("ergol", "Ergo-L", Path("/s"), [], self.root, self.home, allow_xorg=True),
            ),
            (
                ("apply-wayland", "--layout-id", "ergol") + full,
                "apply_wayland",
                mock.call("ergol", "Ergo-L", Path("/s"), ["fr"], self.root, self.home),
            ),
            (
                ("apply-wayland", "--layout-id", "ergol") + full[:4],
                "apply_wayland",
                mock.call("ergol", "Ergo-L", Path("/s"), [], self.root, self.home),
            ),
            (
                ("uninstall", "--layout-id", "ergol"),
                "uninstall",
                mock.call("ergol", self.root, self.home),
            ),
            (("activate", "--layout-id", "ergol"), "activate", mock.call("ergol", self.root)),
            (("apply-x11", "--layout-id", "ergol"), "apply_x11", mock.call("ergol", self.root)),
        )
        names = ("install", "apply_wayland", "uninstall", "activate", "apply_x11")
        for arguments, name, expected in cases:
            for report, code in (({"ok": True}, 0), ({"ok": False}, 3)):
                with self.subTest(arguments=arguments):
                    functions = self.replace(**{each: {"return_value": report} for each in names})
                    self.assertEqual(self.run_main(*arguments), (code, report))
                    for each in names:
                        called = getattr(functions, each).call_args_list
                        self.assertEqual(called, [expected] if each == name else [])

    def test_refusals_are_reports(self):
        self.assertEqual(
            self.run_main("activate", "--layout-id", "../x"),
            (2, {"ok": False, "verified": None, "detail": "invalid layout id"}),
        )
        functions = self.replace(activate={})
        functions.activate.side_effect = installer.InstallError(4, "why", "conflict")
        self.assertEqual(
            self.run_main("activate", "--layout-id", "ergol"),
            (4, {"ok": False, "verified": None, "detail": "why", "code": "conflict"}),
        )
        functions.activate.side_effect = OSError("denied")
        self.assertEqual(
            self.run_main("activate", "--layout-id", "ergol"),
            (4, {"ok": False, "verified": None, "detail": "denied"}),
        )

    def test_the_process_arguments_are_the_default(self):
        self.replace(activate={"return_value": {"ok": True}})
        output = io.StringIO()
        with mock.patch.object(sys, "argv", ["x", "activate", "--layout-id", "ergol"]):
            with redirect_stdout(output):
                self.assertEqual(installer.main(), 0)

    def test_missing_arguments_are_usage_errors(self):
        full = ["--layout-id", "a", "--display-name", "b", "--source-dir", "c"]
        incomplete = [[]] + [[name] for name in ("uninstall", "activate", "apply-x11")]
        for command in ("install", "apply-wayland"):
            incomplete += [[command] + full[:at] + full[at + 2 :] for at in (0, 2, 4)]
        for arguments in incomplete:
            with self.subTest(arguments=arguments), mock.patch.object(sys, "stderr", io.StringIO()):
                with self.assertRaises(SystemExit) as caught:
                    installer.parse_arguments(arguments)
                self.assertEqual(caught.exception.code, 2)

    def test_the_help_explains_the_xorg_option(self):
        for arguments, text in (
            (["--help"], "Install registry layouts in the user XKB tree."),
            (["install", "--help"], "install in a pure Xorg session (see apply-x11)"),
        ):
            output = io.StringIO()
            with mock.patch.dict(os.environ, {"COLUMNS": "200"}), redirect_stdout(output):
                with self.assertRaises(SystemExit):
                    installer.parse_arguments(arguments)
            self.assertIn(text, output.getvalue())


if __name__ == "__main__":
    unittest.main()
