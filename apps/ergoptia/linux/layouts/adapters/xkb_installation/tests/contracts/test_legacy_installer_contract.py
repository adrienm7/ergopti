"""Exact contracts of the legacy installer.

test_legacy_installer_sandbox.py proves complete runs of the program. This
file pins each step alone: the text written to the four system files, every
refusal with the line the user reads, what a failure puts back, and the
argument rules. No compiler, desktop or privilege is used.
"""

from __future__ import annotations

import logging
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
INSTALLER_DIR = TESTS_DIR.parents[1]
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(INSTALLER_DIR))

import test_legacy_installer_sandbox as shipped  # noqa: E402
import xkb_files_installer_legacy as legacy  # noqa: E402
from desktop_activation import CleanupStatus, CompileResult, XkbcompProbe  # noqa: E402
from fake_commands import errors_of, output_of  # noqa: E402
from layout_package import InstallerRoots, LayoutSpec  # noqa: E402
from product_names import PLUS_LABEL  # noqa: E402

TYPE = "ERGOPTI_SEVEN_LEVEL"
SPEC = LayoutSpec("fr", "Ergopti_v9")
SECTION = (
    'xkb_symbols "Ergopti_v9" {\n'
    '    name[Group1]= "Ergopti test";\n'
    '    key <AD01> { type= "%s", [ egrave ] };\n'
    "};"
) % TYPE
SYMBOLS = "// Converted.\npartial alphanumeric_keys\n" + SECTION + "\n"
TYPES = (
    'xkb_types "ergopti" {\n'
    '    type "%s" {\n'
    "        modifiers = Shift;\n"
    "        map[None] = Level1;\n"
    "    };\n"
    "};\n"
) % TYPE
SCRIPT = str(INSTALLER_DIR / "xkb_files_installer_legacy.py")


class Lines(logging.Handler):
    """Keeps the lines the user reads."""

    def __init__(self):
        super().__init__()
        self.lines = []
        self.setFormatter(logging.Formatter("%(levelname)s %(message)s"))

    def emit(self, record):
        self.lines.append(self.format(record))


class LegacyTestCase(unittest.TestCase):
    """A system tree, a home and a keyboard cache under one temporary folder."""

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)
        self.home = self.folder / "home"
        self.system = self.folder / "xkb"
        self.roots = InstallerRoots(
            self.folder / "extensions", self.system, self.folder / "cache", True
        )
        self.start(mock.patch.dict(os.environ, {"ERGOPTI_XKB_USER_HOME": str(self.home)}))
        self.handler = Lines()
        root = logging.getLogger()
        previous, root.handlers = root.handlers, [self.handler]
        self.addCleanup(setattr, root, "handlers", previous)
        self.root_user = self.replace("running_as_root", return_value=False)
        self.verify = self.replace("verify_keymap", return_value=True)
        self.rerun = self.replace("rerun_unprivileged", return_value=0)
        self.deactivate = self.replace("deactivate_layouts", return_value=CleanupStatus.ABSENT)
        self.activate = self.replace("activate_layout", return_value=True)

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def replace(self, name, **options):
        return self.start(mock.patch.object(legacy, name, **options))

    def said(self):
        """The lines logged since the last call, without the temporary folder."""
        lines, self.handler.lines[:] = list(self.handler.lines), []
        return [line.replace(str(self.folder), "~") for line in lines]

    def write(self, name, content):
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def fill(self):
        self.write("xkb/symbols/fr", shipped.SYMBOLS_FR)
        self.write("xkb/types/extra", shipped.TYPES_EXTRA)
        self.write("xkb/rules/evdev.lst", shipped.EVDEV_LST)
        self.write("xkb/rules/evdev.xml", shipped.EVDEV_XML)

    def files(self, name="."):
        """Every file under a folder with its text."""
        base = self.folder / name
        return {
            path.relative_to(base).as_posix(): path.read_text(encoding="utf-8")
            for path in base.rglob("*")
            if path.is_file()
        }

    def refused(self, message, action, *arguments, **options):
        with self.assertRaises(legacy.LegacyInstallError) as caught:
            action(*arguments, **options)
        self.assertEqual(str(caught.exception).replace(str(self.folder), "~"), message)

    def no_write(self, name):
        """Refuses the writes to the files of this name."""
        real = Path.write_text

        def write_text(path, *arguments, **options):
            if path.name == name:
                raise OSError("disk full")
            return real(path, *arguments, **options)

        return mock.patch.object(Path, "write_text", write_text)


# ==========================
# ===== 1/ Identifiers =====
# ==========================


class IdentityTests(LegacyTestCase):
    def test_the_four_files(self):
        paths = legacy.legacy_paths(Path("/x"))
        self.assertEqual(
            [str(path) for path in paths.touched()],
            ["/x/symbols/fr", "/x/types/extra", "/x/rules/evdev.lst", "/x/rules/evdev.xml"],
        )
        with self.assertRaises(AttributeError):
            paths.symbols_fr = Path("/y")

    def test_the_desktop_facing_layout(self):
        self.assertEqual(legacy.legacy_spec("Ergopti_v9"), SPEC)
        self.assertEqual(legacy.legacy_spec("us+intl"), LayoutSpec("us", "intl"))
        self.assertEqual(legacy.legacy_layout_id("Ergopti_v9"), "fr+Ergopti_v9")
        with self.assertRaisesRegex(ValueError, "^legacy activation requires a symbol name$"):
            legacy.legacy_spec("")

    def test_the_privileges(self):
        real = InstallerRoots(self.system, self.system, self.system, False)
        legacy.check_sudo(self.roots)
        self.root_user.return_value = True
        legacy.check_sudo(real)
        self.assertEqual(self.said(), [])
        self.root_user.return_value = False
        with self.assertRaises(SystemExit) as caught:
            legacy.check_sudo(real)
        self.assertEqual(caught.exception.code, 1)
        self.assertEqual(self.said(), ["ERROR This script must be run with sudo privileges."])

    def test_the_names_inside_a_layout_file(self):
        for text, names in (
            (SYMBOLS, ("Ergopti_v9", "Ergopti test")),
            (SYMBOLS + 'xkb_symbols "b" {\nname[Group1]="B";\n', ("Ergopti_v9", "Ergopti test")),
            ('name[Group1]="A";\nxkb_symbols "a" {\nxkb_symbols "b" {\n', ("a", "A")),
            ('xkb_symbols "é" {', ("é", "")),
            ("", ("", "")),
        ):
            with self.subTest(text):
                self.assertEqual(legacy.extract_xkb_info(self.write("layout.xkb", text)), names)
        self.assertEqual(self.said(), [])
        self.assertEqual(legacy.extract_xkb_info(self.folder / "absent"), ("", ""))
        self.assertEqual(
            self.said(),
            ["ERROR Could not read from ~/absent: [Errno 2] No such file or directory: '~/absent'"],
        )


# ======================
# ===== 2/ Backups =====
# ======================


class BackupTests(LegacyTestCase):
    def test_numbered_copies(self):
        target = self.write("a/file.x", "one")
        self.assertIsNone(legacy.backup_file(self.folder / "absent"))
        rollback = []
        first = legacy.backup_file(target, rollback)
        self.assertEqual(rollback, [(target, first)])
        target.write_text("two", encoding="utf-8")
        second = legacy.backup_file(target)
        self.assertEqual(self.files("a"), {"file.x": "two", "file.x.1": "one", "file.x.2": "two"})
        self.assertEqual(second.name, "file.x.2")
        self.assertEqual(
            self.said(),
            ["INFO Created backup: ~/a/file.x.1", "INFO Created backup: ~/a/file.x.2"],
        )

    def test_a_failed_copy(self):
        target = self.write("a/fr", "one")
        with mock.patch.object(legacy.shutil, "copy", side_effect=OSError("disk full")):
            self.refused(
                "Failed to create backup for ~/a/fr: disk full", legacy.backup_file, target
            )
        with mock.patch.object(legacy.tempfile, "mkstemp", side_effect=OSError("read only")):
            self.refused(
                "Failed to create backup for ~/a/fr: read only", legacy.backup_file, target
            )
        self.assertEqual(self.files("a"), {"fr": "one"})

    def test_the_temporary_copy_is_hidden_beside_the_file(self):
        target = self.write("a/fr", "one")
        seen = []
        real = os.link

        def link(source, destination):
            seen.append(Path(source))
            real(source, destination)

        opened = len(os.listdir("/proc/self/fd"))
        with mock.patch.object(os, "link", link):
            legacy.backup_file(target)
        self.assertEqual(seen[0].parent, target.parent)
        self.assertTrue(seen[0].name.startswith("." + "fr" + ".ergopti-backup-"), seen[0].name)
        self.assertEqual(len(os.listdir("/proc/self/fd")), opened, "no descriptor is left open")

    def test_a_number_taken_meanwhile_is_skipped(self):
        target = self.write("a/fr", "one")
        real = os.link

        def link(source, destination):
            if str(destination).endswith(".1"):
                Path(destination).write_text("another run", encoding="utf-8")
            real(source, destination)

        with mock.patch.object(os, "link", link):
            self.assertEqual(legacy.backup_file(target).name, "fr.2")
        self.assertEqual(self.files("a"), {"fr": "one", "fr.1": "another run", "fr.2": "one"})

    def test_the_copies_oldest_first(self):
        for name in ("fr", "fr.10", "fr.2", "fr.1", "fr.old", "fr.", "frx.3", "fr.1x"):
            self.write("a/" + name, "")
        self.assertEqual(
            [path.name for path in legacy.find_backups(self.folder / "a/fr")],
            ["fr.1", "fr.2", "fr.10"],
        )

    def test_restoration(self):
        first, second = self.write("a/x", "new x"), self.write("a/y", "new y")
        pairs = [
            (first, self.write("a/x.1", "x")),
            (first, self.write("a/x.2", "middle x")),
            (self.folder / "gone/z", self.write("a/z.1", "z")),
            (second, self.write("a/y.1", "y")),
        ]
        legacy.restore_backups(pairs)
        self.assertEqual(self.files("a"), {"x": "x", "y": "y", "z.1": "z"})
        self.assertEqual(
            self.said(),
            [
                "INFO Restored ~/a/y from y.1",
                "ERROR Could not restore ~/gone/z from ~/a/z.1: [Errno 2] No such file or "
                "directory: '~/gone/z'",
                "INFO Restored ~/a/x from x.2",
                "INFO Restored ~/a/x from x.1",
            ],
        )


# ===========================
# ===== 3/ System files =====
# ===========================


class VariantListTests(LegacyTestCase):
    NEW = "  Ergopti_v9      fr: Ergopti test\n"

    def update(self, text, name="Ergopti_v9", rollback=None):
        self.path = self.write("evdev.lst", text)
        backup = legacy.update_lst_file(self.path, name, "Ergopti test", rollback)
        return backup, self.path.read_text(encoding="utf-8")

    def test_a_new_variant(self):
        rollback = []
        backup, text = self.update(shipped.EVDEV_LST, rollback=rollback)
        self.assertEqual(text, shipped.EVDEV_LST.replace("  oss ", self.NEW + "  oss "))
        self.assertEqual(rollback, [(self.path, backup)])
        self.assertEqual(backup.read_text(encoding="utf-8"), shipped.EVDEV_LST)
        self.assertEqual(
            self.said(),
            ["INFO Created backup: ~/evdev.lst.1", "INFO Added variant in ~/evdev.lst."],
        )

    def test_the_only_section(self):
        self.assertEqual(self.update(" ! variant \n")[1], " ! variant \n" + self.NEW)
        self.assertEqual(
            self.update("! variant\n  é x: É\n")[1], "! variant\n" + self.NEW + "  é x: É\n"
        )

    def test_a_long_name_keeps_its_space(self):
        self.assertEqual(
            self.update("! variant\n", "Ergopti_v9_plus_long")[1],
            "! variant\n  Ergopti_v9_plus_long fr: Ergopti test\n",
        )

    def test_a_known_variant_is_replaced_where_it_is(self):
        for before, after in (
            (
                "! x\n  Ergopti_v9 a\n! variant\n  a b\n\n  Ergopti_v9 old\n  Ergopti_v9 twin\n",
                "! x\n  Ergopti_v9 a\n! variant\n  a b\n\n" + self.NEW + "  Ergopti_v9 twin\n",
            ),
            ("! variant\n  Ergopti_v9 old\n! option\n", "! variant\n" + self.NEW + "! option\n"),
            (
                "! variant\n  a b\n! option\n  Ergopti_v9 x\n",
                "! variant\n" + self.NEW + "  a b\n! option\n  Ergopti_v9 x\n",
            ),
            (
                "! variant\n! option\n  Ergopti_v9 x\n",
                "! variant\n" + self.NEW + "! option\n  Ergopti_v9 x\n",
            ),
            ("! variant\n  Ergopti_v9x a\n", "! variant\n" + self.NEW + "  Ergopti_v9x a\n"),
        ):
            with self.subTest(before):
                self.assertEqual(self.update(before)[1], after)
        self.said()
        self.update("! variant\n  Ergopti_v9 old\n")
        self.assertEqual(self.said()[-1], "INFO Updated variant in ~/evdev.lst.")

    def test_refusals(self):
        self.assertIsNone(legacy.update_lst_file(self.folder / "absent", "a", "b"))
        self.assertEqual(self.said(), ["WARNING LST file not found, variant not listed: ~/absent"])
        self.refused(
            "Could not find '! variant' section in ~/evdev.lst.", self.update, "! layout\n"
        )
        self.assertEqual(self.files(), {"evdev.lst": "! layout\n"})
        self.write("evdev.lst", "! variant\n")
        with self.no_write("evdev.lst"):
            self.refused(
                "Failed to update ~/evdev.lst: disk full",
                legacy.update_lst_file,
                self.folder / "evdev.lst",
                "a",
                "b",
            )


class RegistryTests(LegacyTestCase):
    HEAD = "<?xml version='1.0' encoding='utf-8'?>\n"
    NEW = (
        "<variant><configItem><name>Ergopti_v9</name>"
        "<description>Ergopti « test »</description></configItem></variant>"
    )

    def update(self, text, rollback=None):
        self.path = self.write("evdev.xml", text)
        backup = legacy.update_xml_file(self.path, "Ergopti_v9", "Ergopti « test »", rollback)
        return backup, self.path.read_text(encoding="utf-8")

    @staticmethod
    def layout(name, content):
        return "<layout><configItem><name>%s</name></configItem>%s</layout>" % (name, content)

    def registry(self, french):
        return "<r><layoutList>%s%s%s</layoutList><empty></empty></r>" % (
            "<layout></layout>",
            self.layout("us", "<variantList></variantList>"),
            self.layout("fr", french) + self.layout("fr", ""),
        )

    def test_a_new_variant(self):
        other = "<variant><configItem><name>oss</name></configItem></variant>"
        for before, after in (
            ("", "<variantList>%s</variantList>" % self.NEW),
            (
                "<variantList>%s</variantList>" % other,
                "<variantList>%s%s</variantList>" % (self.NEW, other),
            ),
            (
                "<variantList><variant></variant></variantList>",
                "<variantList>%s<variant></variant></variantList>" % self.NEW,
            ),
        ):
            with self.subTest(before):
                rollback = []
                backup, text = self.update(self.registry(before), rollback)
                self.assertEqual(text, self.HEAD + self.registry(after))
                self.assertEqual(rollback, [(self.path, backup)])
        self.assertEqual(self.said()[-1], "INFO Added variant 'Ergopti_v9' to ~/evdev.xml.")

    def test_a_known_variant_changes_its_description(self):
        variant = "<variant><configItem><name>Ergopti_v9</name>%s</configItem></variant>"
        twin = variant % "<description>Twin</description>"
        for before, after in (
            ("<description>Old</description>", "<description>Ergopti « test »</description>"),
            ("", ""),
        ):
            pattern = "<variantList>" + variant + twin + "</variantList>"
            self.assertEqual(
                self.update(self.registry(pattern % before))[1],
                self.HEAD + self.registry(pattern % after),
            )
        self.assertEqual(self.said()[-1], "INFO Updated variant 'Ergopti_v9' in ~/evdev.xml.")

    def test_refusals(self):
        self.assertIsNone(legacy.update_xml_file(self.folder / "absent", "a", "b"))
        self.assertEqual(
            self.said(), ["WARNING XML registry not found, variant not listed: ~/absent"]
        )
        self.refused(
            "Failed to parse ~/evdev.xml: no element found: line 1, column 3", self.update, "<r>"
        )
        self.refused(
            "French layout section not found in ~/evdev.xml.",
            self.update,
            "<r>%s</r>" % self.layout("us", ""),
        )
        self.assertEqual(self.said(), [], "nothing was copied")
        with mock.patch.object(legacy.ET.ElementTree, "write", side_effect=OSError("disk full")):
            self.refused("Failed to update ~/evdev.xml: disk full", self.update, self.registry(""))


class SymbolsAndTypesTests(LegacyTestCase):
    def symbols(self, text, source=SYMBOLS, rollback=None):
        self.path = self.write("fr", text)
        backup = legacy.update_xkb_symbols_file(
            self.write("layout.xkb", source), "Ergopti_v9", self.path, rollback
        )
        return backup, self.path.read_text(encoding="utf-8")

    def test_the_section_is_added_at_the_end(self):
        rollback = []
        backup, text = self.symbols("// été\n\n\n", rollback=rollback)
        self.assertEqual(text, "// été\n\n" + SECTION + "\n")
        self.assertEqual(backup.read_text(encoding="utf-8"), "// été\n\n\n")
        self.assertEqual(rollback, [(self.path, backup)])
        self.assertEqual(self.said()[-1], "INFO Appended new symbols section to ~/fr.")

    def test_the_section_is_replaced_where_it_is(self):
        old = 'xkb_symbols "Ergopti_v9" {\n    { nested };\n old \\1\n};'
        other = '\nxkb_symbols "o" {\n};\n'
        source = SYMBOLS.replace("egrave", r"\1\n")
        self.assertEqual(
            self.symbols("a\n" + old + other + old + other, source)[1],
            "a\n" + SECTION.replace("egrave", r"\1\n") + other + old + other,
        )
        self.assertEqual(self.said()[-1], "INFO Replaced existing symbols section in ~/fr.")

    def test_symbols_refusals(self):
        self.refused(
            "Could not find symbol section in ~/layout.xkb.", self.symbols, "", 'xkb_symbols "x" {'
        )
        self.refused(
            "System symbols file ~/none not found; is xkeyboard-config installed?",
            legacy.update_xkb_symbols_file,
            self.write("layout.xkb", SYMBOLS),
            "Ergopti_v9",
            self.folder / "none",
        )
        self.path = self.write("fr", "")
        with self.no_write("fr"):
            self.refused(
                "Failed to update symbols file ~/fr: disk full",
                legacy.update_xkb_symbols_file,
                self.folder / "layout.xkb",
                "Ergopti_v9",
                self.path,
            )

    def test_the_types(self):
        types = self.write("types.txt", TYPES)
        extra = self.write("extra", shipped.TYPES_EXTRA)
        rollback = []
        backup = legacy.update_xkb_types_file(types, extra, rollback)
        self.assertEqual(rollback, [(extra, backup)])
        self.assertEqual(backup.read_text(encoding="utf-8"), shipped.TYPES_EXTRA)
        merged = extra.read_text(encoding="utf-8")
        self.assertIn('type "%s"' % TYPE, merged)
        self.assertEqual(merged, legacy.insert_type_sections(shipped.TYPES_EXTRA, TYPES)[0])
        self.assertEqual(
            self.said(),
            ["INFO Created backup: ~/extra.1", "INFO Merged type(s) %s into ~/extra." % TYPE],
        )
        two = TYPES.replace(TYPE, "A") + TYPES.replace(TYPE, "B")
        legacy.update_xkb_types_file(self.write("types.txt", two), extra)
        self.assertEqual(self.said()[-1], "INFO Merged type(s) A, B into ~/extra.")
        self.refused(
            "System types file ~/none not found; is xkeyboard-config installed?",
            legacy.update_xkb_types_file,
            types,
            self.folder / "none",
        )
        empty = self.write("empty", "")
        with self.assertRaisesRegex(
            legacy.LegacyInstallError, "^Cannot merge types into %s: ." % empty
        ):
            legacy.update_xkb_types_file(types, empty)
        self.assertFalse((self.folder / "empty.1").exists())
        with self.no_write("extra"):
            self.refused(
                "Failed to update types file ~/extra: disk full",
                legacy.update_xkb_types_file,
                types,
                extra,
            )


# =================================
# ===== 4/ The home and cache =====
# =================================


class ComposeTests(LegacyTestCase):
    def setUp(self):
        super().setUp()
        self.source = self.write("source", "rules")
        self.identity = self.replace("resolve_user_identity", return_value=(self.home, 1234, 5678))
        self.chown = self.start(mock.patch.object(os, "chown"))

    def install(self, **options):
        legacy.install_xcompose_file(self.source, **options)
        return self.files("home")

    def test_a_home_without_a_compose_file(self):
        self.identity.return_value = (self.home / "deep", 1234, 5678)
        sentinel = "# Ergopti legacy installer: no .XCompose existed before the installation\n"
        self.assertEqual(self.install(), {"deep/.XCompose": "rules", "deep/.XCompose.1": sentinel})
        self.assertEqual(
            self.chown.call_args_list,
            [
                mock.call(self.home / "deep/.XCompose.1", 1234, 5678),
                mock.call(self.home / "deep/.XCompose", 1234, 5678),
            ],
        )
        self.assertEqual(self.said(), ["INFO Installed .XCompose file to ~/home/deep/.XCompose"])

    def test_the_owner_changes_only_when_known(self):
        for identity in ((None, None), (1234, None), (None, 5678)):
            self.identity.return_value = (self.home,) + identity
            for path in self.home.glob(".X*") if self.home.exists() else ():
                path.unlink()
            self.install()
        self.chown.assert_not_called()
        self.identity.return_value = (self.home, 1, 2)
        for path in self.home.glob(".X*"):
            path.unlink()
        with mock.patch.object(os, "chown", None):
            self.assertEqual(self.install()[".XCompose"], "rules")

    def test_a_backup_without_a_file_is_kept(self):
        self.write("home/.XCompose.1", "mine")
        self.assertEqual(self.install(), {".XCompose": "rules", ".XCompose.1": "mine"})

    def test_an_existing_file(self):
        self.write("home/.XCompose", "mine")
        self.assertEqual(self.install(), {".XCompose": "rules", ".XCompose.1": "mine"})
        self.assertEqual(
            self.said(),
            [
                "INFO Existing ~/home/.XCompose detected and force flag set: backing up and "
                "overwriting.",
                "INFO Created backup: ~/home/.XCompose.1",
                "INFO Installed .XCompose file to ~/home/.XCompose",
            ],
        )

    def ask(self, answer):
        self.write("home/.XCompose", "mine")
        tty = mock.Mock()
        tty.readline.return_value = answer
        with mock.patch.object(legacy, "open", create=True, return_value=tty) as opened:
            files = self.install(force=False)
        opened.assert_called_once_with("/dev/tty", "r+", encoding="utf-8")
        self.assertEqual(
            [call[0] for call in tty.method_calls], ["write", "flush", "readline", "close"]
        )
        self.assertEqual(
            tty.write.call_args[0][0],
            "%s/.XCompose already exists. Overwrite? [Y/n] (Enter = yes): " % self.home,
        )
        return files

    def test_the_answer_of_the_user(self):
        for answer in ("n\n", "no\n", "x"):
            self.assertEqual(self.ask(answer), {".XCompose": "mine"})
            self.assertEqual(
                self.said(), ["INFO User declined to overwrite ~/home/.XCompose; skipping."]
            )
        for number, answer in enumerate(("\n", " Y\n", "YES\n"), start=1):
            files = self.ask(answer)
            self.assertEqual(files[".XCompose"], "rules")
            self.assertEqual(files[".XCompose.%d" % number], "mine")

    def test_no_terminal(self):
        self.write("home/.XCompose", "mine")
        with mock.patch.object(legacy, "open", create=True, side_effect=OSError("no tty")):
            with self.assertRaises(SystemExit) as caught:
                self.install(force=False)
        self.assertEqual(caught.exception.code, 2)
        self.assertEqual(self.files("home"), {".XCompose": "mine"})
        self.assertEqual(
            self.said(),
            [
                "ERROR ~/home/.XCompose already exists and no terminal is available to ask the "
                "user. Run the installer interactively or pass --force-xcompose."
            ],
        )

    def test_failures_are_told(self):
        with self.no_write(".XCompose.1"):
            self.assertEqual(self.install(), {})
        self.assertEqual(
            self.said(), ["ERROR Failed to record the absence of ~/home/.XCompose: disk full"]
        )
        with mock.patch.object(legacy.shutil, "copy", side_effect=OSError("disk full")):
            self.install()
        self.assertEqual(self.said(), ["ERROR Failed to install .XCompose file: disk full"])


class CacheTests(LegacyTestCase):
    def test_the_cache_is_emptied(self):
        legacy.purge_cache(self.roots)
        self.assertEqual(self.said(), [])
        outside = self.write("outside/kept", "x")
        self.write("cache/keymap.xkm", "x")
        self.write("cache/folder/deep", "x")
        (self.folder / "cache/link").symlink_to(outside.parent)
        legacy.purge_cache(self.roots)
        self.assertEqual(list((self.folder / "cache").iterdir()), [])
        self.assertTrue(outside.exists())
        self.assertEqual(self.said(), ["INFO XKB cache purged."])
        self.write("cache/keymap.xkm", "x")
        self.write("cache/other", "x")
        with mock.patch.object(Path, "unlink", side_effect=OSError("busy")):
            legacy.purge_cache(self.roots)
        self.assertEqual(
            sorted(self.said()),
            [
                "INFO XKB cache purged.",
                "WARNING XKB cache entry not removed keymap.xkm (busy)",
                "WARNING XKB cache entry not removed other (busy)",
            ],
        )

    def test_the_clean_package(self):
        legacy.remove_conflicting_clean_package(self.roots)
        self.assertEqual(self.said(), [])
        self.write("extensions/ergopti/symbols/x", "x")
        self.write("extensions/other/x", "x")
        legacy.remove_conflicting_clean_package(self.roots)
        self.assertEqual(self.files("extensions"), {"other/x": "x"})
        self.assertFalse((self.folder / "extensions/ergopti").exists())
        self.assertEqual(
            self.said(),
            ["INFO Removed conflicting clean-method package directory: ~/extensions/ergopti"],
        )

    def leftovers(self):
        self.write("xkb/symbols/Ergopti_v2_0_0", "old bridge")
        self.write(
            "xkb/rules/evdev", "! layout = types\n  Ergopti_v2_0_0 = +Ergopti_v2_0_0\n  a = b\n"
        )

    def test_older_generations(self):
        legacy.cleanup_previous_generations(self.roots)
        self.assertEqual(self.said(), [])
        self.leftovers()
        legacy.cleanup_previous_generations(self.roots)
        self.assertEqual(
            self.said(),
            [
                "INFO Removed 1 stale bridge link(s) in ~/xkb.",
                "INFO Removed 1 inherited Ergopti rule line(s) from rules/evdev.",
            ],
        )
        self.assertEqual(self.files("xkb"), {"rules/evdev": "! layout = types\n  a = b\n"})

    def test_uninstall_removes_them_too(self):
        self.leftovers()
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual(
            self.said()[:2],
            [
                "INFO Removed 1 inherited Ergopti rule line(s).",
                "INFO Removed 1 stale bridge link(s).",
            ],
        )
        for name in ("symbols/Ergopti_v2_0_0", "rules/evdev"):
            self.leftovers()
            (self.system / name).unlink()
            self.assertIs(legacy.uninstall_legacy(self.roots), True, name)


# ===========================
# ===== 5/ Verification =====
# ===========================


class VerificationTests(LegacyTestCase):
    REAL = InstallerRoots(Path("/e"), Path("/s"), Path("/c"), False)

    def test_the_components_for_xorg(self):
        probe = legacy.xkbcomp_probe_for
        self.assertEqual(
            probe(self.roots, SPEC),
            XkbcompProbe("pc+fr(Ergopti_v9)+inet(evdev)", "complete", (self.system,)),
        )
        self.assertEqual(
            probe(self.REAL, LayoutSpec("us")),
            XkbcompProbe("pc+us+inet(evdev)", "complete", ()),
        )

    def test_the_verdict_comes_from_the_compilers(self):
        for roots, include in ((self.roots, [self.system]), (self.REAL, None)):
            for verdict in (True, False, None):
                self.verify.return_value = verdict
                self.assertIs(legacy.compile_check(roots, SPEC), verdict)
            self.verify.assert_called_with(
                SPEC,
                TYPE,
                include_roots=include,
                xkbcomp_probe=legacy.xkbcomp_probe_for(roots, SPEC),
            )

    def test_xorg_alone(self):
        which = self.start(mock.patch.object(legacy.shutil, "which", return_value=None))
        self.assertIsNone(legacy.xkbcomp_check(self.roots, SPEC))
        self.assertEqual(self.said(), ["INFO xkbcomp absent: Xorg-side compilation check skipped."])
        which.assert_called_once_with("xkbcomp")
        which.return_value = "/bin/xkbcomp"
        compiled = self.replace("compile_with_xkbcomp")
        inspected = self.replace("inspect_keymap", return_value=[])
        compiled.return_value = CompileResult(["/bin/xkbcomp"], "map", "", {})
        self.assertIs(legacy.xkbcomp_check(self.roots, SPEC), True)
        compiled.assert_called_once_with("/bin/xkbcomp", legacy.xkbcomp_probe_for(self.roots, SPEC))
        inspected.assert_called_once_with("map", TYPE)
        self.assertEqual(self.said(), ["INFO xkbcomp compiled the layout with the %s type." % TYPE])
        inspected.return_value = ["dead", "keys"]
        self.assertIs(legacy.xkbcomp_check(self.roots, SPEC), False)
        self.assertEqual(
            self.said(),
            [
                "ERROR xkbcomp compiled the layout but it is unusable:",
                "ERROR    dead",
                "ERROR    keys",
            ],
        )
        notes = "\n" + "\n".join("l%d" % number for number in range(14)) + "\n"
        compiled.return_value = CompileResult(["/bin/xkbcomp", "x"], None, notes, {})
        self.assertIs(legacy.xkbcomp_check(self.roots, SPEC), False)
        self.assertEqual(
            self.said(),
            ["ERROR xkbcomp rejected the installed layout (/bin/xkbcomp x):"]
            + ["ERROR    l%d" % number for number in range(12)],
        )


# ===============================
# ===== 6/ Install and back =====
# ===============================


class InstallTests(LegacyTestCase):
    def setUp(self):
        super().setUp()
        self.fill()
        self.layout = self.write("in/Ergopti_v9.xkb", SYMBOLS)
        self.types = self.write("in/types.txt", TYPES)
        self.compose = self.write("in/x.XCompose", "rules")
        self.before = self.files("xkb")

    def install(self, compose=None, **options):
        return legacy.perform_install(self.roots, self.layout, compose, self.types, **options)

    def test_a_complete_install_and_uninstall(self):
        self.write("cache/x", "x")
        self.write("xkb/symbols/Ergopti_v2_0_0", "old bridge")
        self.assertEqual(self.install(self.compose), SPEC)
        self.assertEqual(
            sorted(self.files("xkb")), sorted(list(self.before) + [n + ".1" for n in self.before])
        )
        self.assertEqual(self.files("cache"), {})
        self.assertIn("Ergopti_v9", self.files("xkb")["rules/evdev.xml"])
        self.assertIn("Ergopti_v9", self.files("xkb")["rules/evdev.lst"])
        self.assertEqual(self.files("home")[".XCompose"], "rules")
        self.said()
        self.write("cache/x", "x")
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual(self.files("xkb"), self.before)
        self.assertEqual(self.files("home"), {})
        self.assertEqual(self.files("cache"), {})
        self.assertEqual(
            self.said(),
            [
                "INFO Restored ~/xkb/symbols/fr from fr.1",
                "INFO Restored ~/xkb/types/extra from extra.1",
                "INFO Restored ~/xkb/rules/evdev.lst from evdev.lst.1",
                "INFO Restored ~/xkb/rules/evdev.xml from evdev.xml.1",
                "INFO Removed ~/home/.XCompose: no file existed before the installation",
                "INFO XKB cache purged.",
                "WARNING Legacy uninstall complete. Log out / log back in, and check ~/.XCompose "
                "if you had custom Compose sequences.",
            ],
        )
        self.deactivate.assert_called_once_with()
        self.assertIs(legacy.uninstall_legacy(self.roots), False)
        self.assertEqual(
            self.said(),
            ["INFO XKB cache purged.", "INFO Nothing to uninstall: no legacy backup found."],
        )

    def test_the_compose_file_is_optional(self):
        for compose in (None, self.folder / "absent"):
            self.said()
            self.install(compose)
            self.assertEqual(self.said()[-1], "INFO No .XCompose file specified. Skipping.")
        self.assertFalse(self.home.exists())
        installed = self.replace("install_xcompose_file")
        self.install(self.compose)
        installed.assert_called_once_with(self.compose, force=False)
        self.install(self.compose, force_xcompose=True)
        installed.assert_called_with(self.compose, force=True)

    def test_an_unnamed_layout(self):
        for text in ('xkb_symbols "a" {\n', 'name[Group1]="A";\n'):
            self.layout.write_text(text, encoding="utf-8")
            self.refused("Could not extract layout info from ~/in/Ergopti_v9.xkb.", self.install)
        self.assertEqual(self.files("xkb"), self.before)

    def test_an_unverified_and_an_unusable_tree(self):
        self.verify.return_value = None
        self.install()
        self.assertIn(
            "WARNING No XKB compiler found (xkbcli or xkbcomp): the installation could not be "
            "verified.",
            self.said(),
        )
        self.verify.return_value = True
        self.install()
        self.assertNotIn("No XKB compiler", "".join(self.said()))
        installed = self.files("xkb")
        self.verify.return_value = False
        self.refused(
            "the patched XKB tree does not compile with the Ergopti key type; every touched "
            "file has been restored",
            self.install,
            self.compose,
        )
        self.assertEqual(self.files("xkb"), installed)
        self.assertFalse(self.home.exists())

    def test_each_step_is_restored(self):
        for name in ("fr", "extra", "evdev.lst"):
            with self.no_write(name), self.assertRaises(legacy.LegacyInstallError):
                self.install()
            self.assertEqual(self.files("xkb"), self.before, name)
        with mock.patch.object(legacy, "update_xml_file", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                self.install()
        self.assertEqual(self.files("xkb"), self.before)
        with mock.patch.object(legacy.ET.ElementTree, "write", side_effect=OSError("full")):
            with self.assertRaises(legacy.LegacyInstallError):
                self.install()
        self.assertEqual(self.files("xkb"), self.before)

    def test_uninstall_waits_for_the_desktop(self):
        self.install()
        installed = self.files("xkb")
        self.said()
        self.deactivate.return_value = CleanupStatus.FAILED
        self.assertIs(legacy.uninstall_legacy(self.roots), False)
        self.assertEqual(self.files("xkb"), installed)
        self.assertEqual(
            self.said(), ["ERROR Desktop entries could not be removed; the system files are kept."]
        )
        self.assertIs(legacy.uninstall_legacy(self.roots, deactivate_desktop=False), True)
        self.assertEqual(self.deactivate.call_count, 1)

    def test_a_file_the_distribution_replaced(self):
        self.write("xkb/symbols/fr", "new distribution file")
        self.write("xkb/symbols/fr.1", "older ERGOPTI")
        self.write("xkb/symbols/fr.2", "older")
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual(
            self.files("xkb"), dict(self.before, **{"symbols/fr": "new distribution file"})
        )
        self.assertEqual(
            self.said()[0],
            "INFO ~/xkb/symbols/fr no longer mentions Ergopti (package upgrade?): kept as is, "
            "backups removed.",
        )

    def test_the_users_own_compose_file_always_comes_back(self):
        self.write("home/.XCompose", "nothing of ours")
        self.write("home/.XCompose.1", "mine")
        self.write("home/.XCompose.2", "later")
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual(self.files("home"), {".XCompose": "mine"})

    def test_a_backup_in_another_encoding_comes_back_byte_for_byte(self):
        self.write("home/.XCompose", "ours")
        self.write("home/.XCompose.1", "").write_bytes(b"\xe9\xff")
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual((self.home / ".XCompose").read_bytes(), b"\xe9\xff")

    def test_what_mentions_ergopti(self):
        path = self.folder / "file"
        for content, expected in ((b"xx \xff ERGOPTI", True), (b"ergo\xffpti", False)):
            path.write_bytes(content)
            self.assertIs(legacy.mentions_ergopti(path), expected)

    def test_a_failure_keeps_the_backup_and_the_other_files_go_on(self):
        self.install()
        (self.system / "symbols/fr").unlink()
        real = legacy.shutil.copy

        def copy(source, target):
            if target.name == "extra":
                raise OSError("disk full")
            return real(source, target)

        self.said()
        with mock.patch.object(legacy.shutil, "copy", copy):
            self.assertIs(legacy.uninstall_legacy(self.roots), False)
        self.assertEqual(
            self.said(),
            [
                "ERROR Could not inspect ~/xkb/symbols/fr; recovery backups retained: [Errno 2] "
                "No such file or directory: '~/xkb/symbols/fr'",
                "ERROR Could not restore ~/xkb/types/extra: disk full",
                "INFO Restored ~/xkb/rules/evdev.lst from evdev.lst.1",
                "INFO Restored ~/xkb/rules/evdev.xml from evdev.xml.1",
                "ERROR Legacy uninstall incomplete; failed targets retain their recovery backups.",
            ],
        )
        self.assertEqual(
            sorted(self.files("xkb")),
            ["rules/evdev.lst", "rules/evdev.xml", "symbols/fr.1", "types/extra", "types/extra.1"],
        )

    def test_each_failure_alone_is_a_failure(self):
        self.write("xkb/symbols/fr.1", "x")
        (self.system / "symbols/fr").unlink()
        self.assertIs(legacy.uninstall_legacy(self.roots), False)
        self.assertEqual(
            self.said()[-1],
            "ERROR Legacy uninstall incomplete; failed targets retain their recovery backups.",
        )
        (self.system / "symbols/fr.1").unlink()
        self.write("home/.XCompose.1", "x")
        with mock.patch.object(legacy.shutil, "copy", side_effect=OSError("full")):
            self.assertIs(legacy.uninstall_legacy(self.roots), False)
        self.assertEqual(
            self.said()[-1],
            "ERROR Legacy uninstall incomplete; failed targets retain their recovery backups.",
        )

    def test_a_backup_that_vanished_is_no_error(self):
        self.write("xkb/symbols/fr", "ergopti")
        ghosts = [self.write("xkb/symbols/fr.1", "x"), self.folder / "vanished"]
        with mock.patch.object(
            legacy,
            "find_backups",
            side_effect=lambda target: ghosts if target.name == "fr" else [],
        ):
            self.assertIs(legacy.uninstall_legacy(self.roots), True)
            self.write("xkb/symbols/fr", "clean")
            self.write("xkb/symbols/fr.1", "x")
            self.assertIs(legacy.uninstall_legacy(self.roots), True)

    def test_a_compose_file_already_gone(self):
        self.write("home/.XCompose.1", legacy.XCOMPOSE_ABSENT_SENTINEL)
        self.assertIs(legacy.uninstall_legacy(self.roots), True)
        self.assertEqual(self.files("home"), {})


# =============================
# ===== 7/ Desktop phases =====
# =============================

CHECKING = "🔎 Vérification de la disposition installée…\n"


class PhaseTests(LegacyTestCase):
    def test_activation(self):
        phase = lambda name="Ergopti_v9": output_of(  # noqa: E731
            legacy.run_activation_phase, name, self.roots
        )
        for name in (None, ""):
            self.assertEqual(phase(name), (4, ""))
            self.assertEqual(self.said(), ["ERROR --activate-only requires --layout-id."])
        self.assertEqual(phase(), (0, CHECKING))
        self.activate.assert_called_once_with([SPEC])
        self.verify.return_value = None
        self.assertEqual(
            phase(),
            (
                0,
                CHECKING + "   ⚠️  Disposition activée sans vérification : installez xkbcli ou "
                "xkbcomp pour la contrôler.\n",
            ),
        )
        self.assertEqual(self.activate.call_count, 2)
        self.verify.return_value = False
        self.assertEqual(
            phase(),
            (
                4,
                CHECKING + "❌ La disposition installée est inutilisable par cette session : "
                "activation annulée.\n   Les fichiers système restent en place pour analyse ; "
                "lancez `install.sh --diagnose` et joignez sa sortie au rapport de bug.\n",
            ),
        )
        self.assertEqual(self.activate.call_count, 2)
        self.rerun.assert_not_called()

    def as_root(self, phase, arguments, fallback):
        """The re-run in the user's session, and its three outcomes."""
        self.root_user.return_value = True
        for executable, shown in ((sys.executable, sys.executable), ("", "python3")):
            self.said()
            with mock.patch.object(sys, "executable", executable):
                for answer, code in ((0, 0), (3, 4), (None, fallback)):
                    self.rerun.return_value = answer
                    self.assertEqual(output_of(phase), (code, ""))
                    self.rerun.assert_called_with([shown, SCRIPT] + arguments)
                    if answer is not None:
                        self.assertEqual(self.said(), [])
        self.activate.assert_not_called()
        self.deactivate.assert_not_called()

    def test_activation_as_root(self):
        self.as_root(
            lambda: legacy.run_activation_phase("Ergopti_v9", self.roots),
            ["--activate-only", "--layout-id", "fr+Ergopti_v9"],
            4,
        )
        self.assertEqual(
            self.said(),
            [
                "ERROR Cannot activate as root and no desktop user was identified; re-run without "
                "sudo: python3 %s --activate-only --layout-id fr+Ergopti_v9" % SCRIPT
            ],
        )

    def test_deactivation_as_root(self):
        self.as_root(legacy.run_deactivation_phase, ["--deactivate-only"], 0)
        self.assertEqual(
            self.said(),
            ["WARNING Cannot reach the desktop session as root; re-run without sudo."],
        )

    def test_the_uninstallers_own_desktop_step_as_root(self):
        self.root_user.return_value = True
        for executable, shown in ((sys.executable, sys.executable), ("", "python3")):
            with mock.patch.object(sys, "executable", executable):
                for answer, status in (
                    (0, CleanupStatus.ABSENT),
                    (3, CleanupStatus.FAILED),
                    (None, CleanupStatus.ABSENT),
                ):
                    self.rerun.return_value = answer
                    self.assertEqual(legacy.deactivate_desktop_entries(), status)
                    self.rerun.assert_called_with([shown, SCRIPT, "--deactivate-only"])
                    self.assertEqual(
                        self.said(),
                        []
                        if answer is not None
                        else [
                            "WARNING Cannot reach the desktop session as root; re-run without "
                            "sudo with --deactivate-only if the layout stays listed."
                        ],
                    )

    def test_deactivation(self):
        for status, code, text in (
            (
                CleanupStatus.FAILED,
                4,
                "   ❌ Les entrées de bureau Ergopti n'ont pas pu être retirées.\n",
            ),
            (CleanupStatus.CHANGED, 0, "   ✅ Entrées de bureau Ergopti retirées.\n"),
            (CleanupStatus.ABSENT, 0, "   ℹ️  Aucune entrée de bureau Ergopti à retirer.\n"),
        ):
            self.deactivate.return_value = status
            self.assertEqual(output_of(legacy.run_deactivation_phase), (code, text))
            self.assertEqual(legacy.deactivate_desktop_entries(), status)
        self.rerun.assert_not_called()


# ==================================
# ===== 8/ The command line =====
# ==================================


class CommandLineTests(LegacyTestCase):
    def setUp(self):
        super().setUp()
        self.fill()
        self.layout = str(self.write("in/Ergopti_v9.xkb", SYMBOLS))
        self.types = str(self.write("in/types.txt", TYPES))
        self.files_given = ["--xkb", self.layout, "--types", self.types]
        self.replace("resolve_roots", return_value=self.roots)
        self.start(mock.patch.object(sys, "argv", ["installer.py"]))
        self.start(mock.patch.dict(os.environ, {"COLUMNS": "400"}))

    def main(self, *arguments):
        return output_of(legacy.main, list(arguments))[0]

    def test_argument_rules(self):
        both = "--activate-only is incompatible with --deactivate-only"
        uninstall = "--activate-only and --deactivate-only are incompatible with --uninstall"
        required = "the following options are required: "
        for arguments, message in (
            (("--activate-only", "--deactivate-only"), both),
            (("--activate-only", "--uninstall"), uninstall),
            (("--deactivate-only", "--uninstall"), uninstall),
            ((), required + "--xkb, --types"),
            (("--xkb", "a"), required + "--types"),
            (("--types", "a"), required + "--xkb"),
        ):

            def parse(given=arguments):
                with self.assertRaises(SystemExit) as caught:
                    legacy.parse_args(list(given))
                return caught.exception.code

            code, text = errors_of(parse)
            self.assertEqual(code, 2)
            self.assertEqual(text.splitlines()[-1], "installer.py: error: " + message)

    def test_the_options(self):
        defaults = dict(
            xkb=None,
            xcompose=None,
            types=None,
            force_xcompose=False,
            uninstall=False,
            skip_activation=False,
            activate_only=False,
            deactivate_only=False,
            layout_id=None,
        )
        for arguments, changes in (
            (("--uninstall",), {"uninstall": True}),
            (("--activate-only",), {"activate_only": True}),
            (("--deactivate-only",), {"deactivate_only": True}),
            (
                (
                    "--xkb a --types b --xcompose c --force-xcompose --skip-activation "
                    "--layout-id d"
                ).split(),
                {
                    "xkb": Path("a"),
                    "types": Path("b"),
                    "xcompose": Path("c"),
                    "force_xcompose": True,
                    "skip_activation": True,
                    "layout_id": "d",
                },
            ),
        ):
            self.assertEqual(vars(legacy.parse_args(list(arguments))), {**defaults, **changes})

    def test_the_help(self):
        def show():
            with self.assertRaises(SystemExit) as caught:
                legacy.parse_args(["--help"])
            return caught.exception.code

        code, text = output_of(show)
        self.assertEqual(code, 0)
        words = " ".join(text.split())
        for line in (
            "Apply Ergopti XKB installation (non-interactive, legacy method).",
            "--xkb XKB Path to the .xkb file (required unless --uninstall).",
            "--xcompose XCOMPOSE Path to the .XCompose file.",
            "--types TYPES Path to the full xkb_types.txt file (required when installing: it owns "
            "the Shift/CapsLock/AltGr layers).",
            "--force-xcompose When provided, overwrite the user's ~/.XCompose without prompting.",
            "--uninstall Restore the files this installer previously backed up.",
            "--skip-activation Install or uninstall the files without touching the desktop session.",
            "--activate-only Activate an already installed layout in the current desktop session.",
            "--deactivate-only Remove the layout from the desktop session without touching any "
            "file.",
            "--layout-id LAYOUT_ID Layout identifier to activate, e.g. fr+Ergopti_v2_2_1.",
        ):
            self.assertIn(line, words)

    def test_the_desktop_phases_touch_no_file(self):
        before = self.files("xkb")
        checked = self.replace("check_sudo")
        self.deactivate.return_value = CleanupStatus.FAILED
        self.assertEqual(self.main("--deactivate-only"), 4)
        self.assertEqual(self.main("--activate-only", "--layout-id", "Ergopti_v9"), 0)
        self.activate.assert_called_once_with([SPEC])
        self.assertEqual(self.main("--activate-only"), 4)
        self.assertEqual(self.files("xkb"), before)
        checked.assert_not_called()

    def test_install_then_uninstall(self):
        self.write("extensions/ergopti/x", "x")
        compose = str(self.write("in/x.XCompose", "rules"))
        self.assertEqual(self.main(*self.files_given, "--xcompose", compose, "--force-xcompose"), 0)
        self.assertIn("INFO Desktop activation identifier: fr+Ergopti_v9", self.said())
        self.activate.assert_called_once_with([SPEC])
        self.assertFalse((self.folder / "extensions/ergopti").exists())
        self.assertEqual(self.files("home")[".XCompose"], "rules")
        self.assertEqual(self.main(*self.files_given, "--skip-activation"), 0)
        self.assertEqual(self.activate.call_count, 1)
        self.verify.side_effect = [True, False]
        self.assertEqual(self.main(*self.files_given), 4, "the activation's own code")
        self.assertEqual(self.main("--uninstall", "--skip-activation"), 0)
        self.deactivate.assert_not_called()
        self.assertEqual(self.main("--uninstall"), 4)
        self.deactivate.assert_called_once_with()

    def test_the_compose_prompt_is_the_default(self):
        installed = self.replace("install_xcompose_file")
        compose = self.write("in/x.XCompose", "rules")
        self.main(*self.files_given, "--xcompose", str(compose))
        installed.assert_called_once_with(compose, force=False)

    def test_refusals_write_nothing(self):
        before = self.files("xkb")
        self.write("extensions/ergopti/x", "x")
        plus = self.write("in/Ergopti_Plus_Plus.xkb", SYMBOLS)
        self.assertEqual(self.main("--xkb", str(plus), "--types", self.types), 3)
        self.assertEqual(
            self.said(),
            [
                "ERROR Ergopti++ is no longer installable (it saturates XCompose). Choose Ergopti "
                f"or {PLUS_LABEL} instead."
            ],
        )
        empty = self.write("in/empty.txt", "")
        self.assertEqual(self.main("--xkb", self.layout, "--types", str(empty)), 3)
        lines = self.said()
        self.assertGreater(len(lines), 1)
        for line in lines[:-1]:
            self.assertRegex(line, "^ERROR Layout package inconsistency: .")
        self.assertEqual(lines[-1], "ERROR Aborting: refusing to write an incoherent layout.")
        self.verify.return_value = False
        self.assertEqual(self.main(*self.files_given), 4)
        self.assertEqual(
            self.said()[-1],
            "ERROR the patched XKB tree does not compile with the Ergopti key type; every touched "
            "file has been restored",
        )
        self.assertEqual(self.files("xkb"), before)
        self.assertEqual(self.files("extensions"), {"ergopti/x": "x"})
        self.activate.assert_not_called()

    def test_the_real_tree_needs_privileges(self):
        real = InstallerRoots(self.system, self.system, self.system, False)
        legacy.resolve_roots.return_value = real
        for arguments in (("--uninstall",), self.files_given):
            with self.assertRaises(SystemExit) as caught:
                self.main(*arguments)
            self.assertEqual(caught.exception.code, 1)

    def test_windows(self):
        with mock.patch.object(sys, "platform", "win32"):
            self.assertEqual(self.main("--uninstall"), 4)
        self.assertEqual(
            self.said(), ["ERROR This script is for Linux and cannot be run on Windows."]
        )


if __name__ == "__main__":
    unittest.main()
