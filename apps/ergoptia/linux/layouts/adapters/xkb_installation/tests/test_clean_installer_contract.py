"""Exact contracts of the clean installer.

test_clean_installer_sandbox.py proves complete runs of the program. This file
pins each step alone: what is written where and with which mode, every refusal
with the line the user reads, what a failure puts back, and the argument
rules. No compiler, desktop or privilege is used.
"""

from __future__ import annotations

import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))
sys.path.insert(0, str(TESTS_DIR.parent))

import layout_package as package  # noqa: E402
import xkb_files_installer_clean as clean  # noqa: E402
from desktop_activation import CleanupStatus, XkbcompProbe  # noqa: E402
from fake_commands import errors_of, output_of  # noqa: E402
from layout_package import InstallerRoots, LayoutSpec  # noqa: E402

TYPE = "ERGOPTI_SEVEN_LEVEL"
SYMBOLS = (
    "partial alphanumeric_keys\n"
    'xkb_symbols "Ergopti_v9" {\n'
    '    name[Group1]= "Ergopti « test »";\n'
    '    key <AD01> { type= "%s", [ egrave ] };\n'
    "};\n"
) % TYPE
TYPES = (
    'xkb_types "ergopti" {\n'
    '    type "%s" {\n'
    "        modifiers = Shift; // été\n"
    "        map[None] = Level1;\n"
    "    };\n"
    "};\n"
) % TYPE
SCRIPT = str(TESTS_DIR.parent / "xkb_files_installer_clean.py")
MARKER = "# Ergopti managed XCompose"


class CleanTestCase(unittest.TestCase):
    """Roots, a home and a keyboard cache under one temporary folder."""

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)
        self.home = self.folder / "home"
        self.system = self.folder / "xkb"
        self.roots = InstallerRoots(
            self.folder / "share/extensions", self.system, self.folder / "cache", True
        )
        self.package = self.roots.package_dir
        self.identity = self.replace("resolve_user_identity", return_value=(self.home, 12, 34))
        self.chown = self.start(mock.patch.object(os, "chown"))
        self.root_user = self.replace("running_as_root", return_value=False)
        self.verify = self.replace("verify_keymap", return_value=True)
        self.rerun = self.replace("rerun_unprivileged", return_value=0)
        self.deactivate = self.replace("deactivate_layouts", return_value=CleanupStatus.ABSENT)
        self.activate = self.replace("activate_layout", return_value=True)

    def start(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def replace(self, name, **options):
        return self.start(mock.patch.object(clean, name, **options))

    def write(self, name, content=""):
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def files(self, name="."):
        """Every file under a folder with its text."""
        base = self.folder / name
        return {
            path.relative_to(base).as_posix(): path.read_text(encoding="utf-8")
            for path in base.rglob("*")
            if path.is_file()
        }

    def printed(self, action, *arguments, **options):
        """The result and the printed text, without the temporary folder."""
        result, text = output_of(action, *arguments, **options)
        return result, text.replace(str(self.folder), "~")

    def leaves(self, code, action, *arguments, **options):
        """Calls an action that ends the program; returns what it printed."""

        def run():
            with self.assertRaises(SystemExit) as caught:
                action(*arguments, **options)
            return caught.exception.code

        ended, text = self.printed(run)
        self.assertEqual(
            ended.replace(str(self.folder), "~") if isinstance(ended, str) else ended, code
        )
        return text


# ==========================
# ===== 1/ Small steps =====
# ==========================


class StepTests(CleanTestCase):
    def test_the_privileges(self):
        real = InstallerRoots(self.system, self.system, self.system, False)
        message = (
            "Erreur : ce script doit être lancé avec sudo (ou avec les variables ERGOPTI_XKB_* "
            "pour un bac à sable)."
        )
        with mock.patch.object(os, "geteuid", return_value=1000) as uid:
            clean.check_root(self.roots)
            self.leaves(message, clean.check_root, real)
            uid.return_value = 0
            clean.check_root(real)
            del os.geteuid
            clean.check_root(real)

    def test_an_unreadable_source(self):
        self.assertEqual(clean.read_text(self.write("a", "é")), "é")
        self.leaves(
            "Erreur : lecture impossible de ~/b ([Errno 2] No such file or directory: '~/b').",
            clean.read_text,
            self.folder / "b",
        )

    def test_filesystem_errors_name_the_fix(self):
        sudo = " Relancez avec sudo, ou vérifiez les droits du répertoire parent."
        frozen = (
            " Le système de fichiers est en lecture seule (distribution immuable ?) : cet "
            "installeur ne peut pas y écrire."
        )
        for number, hint in ((1, sudo), (13, sudo), (30, frozen), (28, ""), (2, "")):
            error = OSError(number, "why")
            self.assertEqual(
                clean.filesystem_error("écriture", Path("/x"), error).code,
                "Erreur : écriture impossible dans /x ([Errno %d] why).%s" % (number, hint),
            )
        self.assertEqual(
            clean.filesystem_error("écriture", Path("/x"), OSError("why")).code,
            "Erreur : écriture impossible dans /x (why).",
        )

    def test_the_library_must_read_the_package(self):
        version = self.replace("libxkbcommon_version", return_value=(1, 12, 9))
        real = InstallerRoots(self.system, self.system, self.system, False)
        run = lambda: output_of(clean.enforce_clean_prerequisites, real)[1]  # noqa: E731
        self.assertEqual(output_of(clean.enforce_clean_prerequisites, self.roots), (None, ""))
        version.assert_not_called()
        self.leaves(
            "Erreur : libxkbcommon 1.12.9 détecté, la méthode Clean requiert >= 1.13.0 "
            "(répertoires d'extensions XKB). Relancez avec --installation-method legacy.",
            clean.enforce_clean_prerequisites,
            real,
        )
        version.return_value = (1, 13, 0)
        self.assertEqual(run(), "   ✅ libxkbcommon 1.13.0 lit les répertoires d'extensions XKB.\n")
        version.return_value = None
        self.assertEqual(
            run(),
            "   ⚠️  Version de libxkbcommon indéterminée : la méthode Clean requiert libxkbcommon "
            ">= 1.13.0 ; la compilation de contrôle tranchera.\n",
        )

    def test_modes_every_session_can_read(self):
        self.write("p/a/b", "x").chmod(0o600)
        for name in ("p/a", "p"):
            (self.folder / name).chmod(0o700)
        self.assertEqual(self.printed(clean.make_world_readable, self.folder / "p"), (None, ""))
        self.assertEqual(
            [stat.S_IMODE((self.folder / name).stat().st_mode) for name in ("p", "p/a", "p/a/b")],
            [0o755, 0o755, 0o644],
        )
        with mock.patch.object(Path, "chmod", side_effect=OSError("refused")):
            text = self.printed(clean.make_world_readable, self.folder / "p")[1]
        self.assertEqual(
            text,
            "   ⚠️  Droits du paquet non normalisés (refused) : vérifiez que ~/p est lisible par "
            "tous.\n",
        )

    def test_the_cache(self):
        self.assertEqual(self.printed(clean.purge_cache, self.roots), (None, ""))
        kept = self.write("outside/kept")
        self.write("cache/keymap.xkm")
        self.write("cache/folder/deep")
        (self.folder / "cache/link").symlink_to(kept.parent)
        done = "   🧹 Cache XKB purgé.\n"
        self.assertEqual(self.printed(clean.purge_cache, self.roots), (None, done))
        self.assertEqual(list((self.folder / "cache").iterdir()), [])
        self.assertTrue(kept.exists())
        self.write("cache/keymap.xkm")
        with mock.patch.object(Path, "unlink", side_effect=OSError("busy")):
            self.assertEqual(
                self.printed(clean.purge_cache, self.roots)[1],
                "   ⚠️  Cache XKB : élément non supprimé keymap.xkm (busy)\n" + done,
            )

    def test_a_system_keymap_of_an_older_install(self):
        status = self.replace("run_capture")
        for output, pair in (
            ("X11 Layout: fr\nX11 Variant: Ergopti_v2_2_1\n", "fr + Ergopti_v2_2_1"),
            ("X11 Layout: Ergopti_v2_0_0\n", "Ergopti_v2_0_0"),
        ):
            status.return_value = output
            self.assertEqual(
                output_of(clean.warn_stale_system_keymap, "ergopti_plus")[1],
                "   ⚠️  Le clavier système pointe encore sur une ancienne installation Ergopti "
                "(%s).\n"
                "       Ses couches Shift/AltGr sont mortes : si vous la sélectionnez, le bug "
                "revient.\n"
                "       Corrigez avec : sudo localectl set-x11-keymap ergopti pc105 ergopti_plus\n"
                % pair,
            )
        status.assert_called_with(["localectl", "status"])
        for output in (None, "X11 Layout: us\n", "X11 Layout: ergopti\nX11 Variant: ergopti\n"):
            status.return_value = output
            self.assertEqual(
                output_of(clean.warn_stale_system_keymap, "ergopti"), (None, ""), output
            )

    def leftovers(self):
        self.write("xkb/symbols/Ergopti_v2_0_0", "old bridge")
        self.write(
            "xkb/rules/evdev", "! layout = types\n  Ergopti_v2_0_0 = +Ergopti_v2_0_0\n  a = b\n"
        )

    def test_older_installations(self):
        self.assertEqual(self.printed(clean.cleanup_previous_installations, self.roots), (None, ""))
        self.leftovers()
        for name in ("symbols/fr", "rules/evdev.lst"):
            self.write("xkb/" + name, "ergopti")
            self.write("xkb/" + name + ".1", "original")
        self.assertEqual(
            self.printed(clean.cleanup_previous_installations, self.roots)[1],
            "   🧹 1 lien(s) hérité(s) supprimé(s) dans ~/xkb.\n"
            "   🧹 1 ligne(s) de règles héritée(s) retirée(s) de ~/xkb/rules/evdev.\n"
            "   🧹 Ancienne installation Legacy retirée de symbols/fr, rules/evdev.lst (fichiers "
            "restaurés depuis leur sauvegarde d'origine).\n",
        )
        self.assertEqual(
            self.files("xkb"),
            {
                "rules/evdev": "! layout = types\n  a = b\n",
                "symbols/fr": "original",
                "rules/evdev.lst": "original",
            },
        )


class CompilationTests(CleanTestCase):
    @staticmethod
    def label(name):
        return "   🔎 Compilation de contrôle du paquet mis en scène (layout %s)…\n" % name

    def test_each_address_is_compiled(self):
        root = Path("/stage")
        probe = XkbcompProbe(
            "pc+ergopti+inet(evdev)", "complete+ergopti", (Path("/stage/ergopti"),)
        )
        run = lambda *more: output_of(  # noqa: E731
            clean.compile_validation, root, "ergopti", *more
        )
        names = ["ergopti", "ergopti(ergopti_plus)", "fr(ergopti_plus)"]
        specs = [
            LayoutSpec("ergopti"),
            LayoutSpec("ergopti", "ergopti_plus"),
            LayoutSpec("fr", "ergopti_plus"),
        ]
        self.assertEqual(run("ergopti_plus"), (True, "".join(map(self.label, names))))
        self.assertEqual(
            self.verify.call_args_list,
            [mock.call(spec, TYPE, extensions_root=root, xkbcomp_probe=probe) for spec in specs],
        )
        self.assertEqual(run(), (True, self.label("ergopti")))
        unverified = (
            "   ⚠️  Paquet installé sans vérification par un compilateur (validation structurelle "
            "OK).\n"
        )
        self.verify.return_value = None
        self.assertEqual(run(), (True, self.label("ergopti") + unverified))
        self.verify.side_effect = [None, True, None]
        self.assertEqual(run("ergopti_plus"), (True, "".join(map(self.label, names))))
        self.verify.side_effect = [None, False]
        self.assertEqual(
            run("ergopti_plus"),
            (
                False,
                "".join(map(self.label, names[:2]))
                + "   ❌ Le paquet ne fournit pas ses couches pour ergopti(ergopti_plus) ; "
                "installation annulée, rien n'a été modifié.\n",
            ),
        )
        with self.assertRaises(ValueError):
            run("not a variant")


class SwapTests(CleanTestCase):
    def setUp(self):
        super().setUp()
        self.rollback = self.package.with_name(".ergopti.rollback")
        self.package.parent.mkdir(parents=True)

    def put(self, folder, text):
        folder.mkdir(parents=True)
        (folder / "x").write_text(text, encoding="utf-8")
        return folder

    def test_an_interrupted_swap_is_recovered(self):
        clean.recover_interrupted_package_swap(self.package)
        self.assertEqual(self.files(), {})
        self.put(self.rollback, "good")
        clean.recover_interrupted_package_swap(self.package)
        self.assertEqual(self.files("share/extensions"), {"ergopti/x": "good"})
        self.put(self.rollback, "older")
        clean.recover_interrupted_package_swap(self.package)
        self.assertEqual(self.files("share/extensions"), {"ergopti/x": "good"})
        self.assertFalse(self.rollback.exists())

    def test_the_package_is_replaced_as_a_whole(self):
        for text in ("one", "two"):
            clean.commit_staged_package(self.put(self.folder / "stage", text), self.package)
            self.assertEqual(self.files(), {"share/extensions/ergopti/x": text})
            self.assertFalse(self.rollback.exists())

    def test_a_swap_after_an_interrupted_one_leaves_no_trace(self):
        self.put(self.rollback, "good")
        clean.commit_staged_package(self.put(self.folder / "stage", "new"), self.package)
        self.assertEqual(self.files(), {"share/extensions/ergopti/x": "new"})

    def test_a_failed_swap_puts_the_package_back(self):
        real = Path.rename
        for previous in (True, False):
            for partial in (True, False):

                def rename(source, target, partial=partial):
                    if source.name == "stage":
                        if partial:
                            self.put(self.package, "half")
                        raise KeyboardInterrupt
                    return real(source, target)

                with self.subTest(previous=previous, partial=partial):
                    if previous:
                        self.put(self.package, "good")
                    with mock.patch.object(Path, "rename", rename):
                        with self.assertRaises(KeyboardInterrupt):
                            clean.commit_staged_package(self.folder / "stage", self.package)
                    self.assertEqual(
                        self.files(), {"share/extensions/ergopti/x": "good"} if previous else {}
                    )
                    self.assertIs(self.package.exists(), previous)
                    if previous:
                        clean.shutil.rmtree(self.package)

    def test_a_partial_package_that_resists_does_not_hide_the_failure(self):
        real = Path.rename

        def rename(source, target):
            if source.name == "stage":
                self.put(self.package, "half")
                raise KeyboardInterrupt
            return real(source, target)

        with mock.patch.object(Path, "rename", rename), mock.patch.object(
            os, "rmdir", side_effect=PermissionError
        ):
            with self.assertRaises(KeyboardInterrupt):
                clean.commit_staged_package(self.folder / "stage", self.package)


# ===========================
# ===== 2/ User Compose =====
# ===========================


class ComposeTests(CleanTestCase):
    def setUp(self):
        super().setUp()
        self.source = self.write("rules", '<a> : "é"\n<b> : "long"\n')
        self.block = (
            '%s\ninclude "%%L"\ninclude "%s"\n<a> : "é"\n# End of Ergopti managed XCompose\n'
            % (MARKER, self.source)
        )
        self.target = self.home / ".XCompose"

    def test_the_block_is_added_once_and_removed(self):
        added = "   ✅ Inclusion Ergopti ajoutée à ~/.XCompose.\n"
        removed = "   🗑️  Inclusion Ergopti retirée de ~/.XCompose.\n"
        self.write("home/.XCompose", "# mine é\nsecond\n")
        self.target.chmod(0o640)
        install = lambda: output_of(clean.install_user_xcompose, self.source)  # noqa: E731
        remove = lambda: output_of(clean.remove_user_xcompose_include)  # noqa: E731
        self.assertEqual(install(), (True, added))
        self.assertEqual(self.files("home"), {".XCompose": "# mine é\nsecond\n" + self.block})
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o640)
        self.assertEqual(self.chown.call_args[0][1:], (12, 34))
        self.assertEqual(install(), (False, "   ℹ️  Inclusion ~/.XCompose déjà en place.\n"))
        self.source.write_text('<c> : "c"\n', encoding="utf-8")
        self.assertEqual(install(), (True, added))
        self.assertEqual(self.target.read_text(encoding="utf-8").count(MARKER), 1)
        self.chown.reset_mock()
        self.assertEqual(remove(), (CleanupStatus.CHANGED, removed))
        self.assertEqual(self.files("home"), {".XCompose": "# mine é\nsecond\n"})
        self.assertEqual(self.chown.call_args[0][1:], (12, 34))
        self.assertEqual(remove(), (CleanupStatus.ABSENT, ""))

    def test_a_file_of_ours_alone_goes_away(self):
        clean_home = self.folder / "deep/home"
        self.identity.return_value = (clean_home, 12, 34)
        run = lambda: output_of(clean.remove_user_xcompose_include)[0]  # noqa: E731
        self.assertEqual(run(), CleanupStatus.ABSENT)
        output_of(clean.install_user_xcompose, self.source)
        self.assertEqual(self.files("deep/home"), {".XCompose": self.block})
        self.assertEqual(stat.S_IMODE((clean_home / ".XCompose").stat().st_mode), 0o600)
        self.assertEqual(run(), CleanupStatus.CHANGED)
        self.assertEqual(self.files("deep"), {})

    def test_a_given_home_keeps_the_owner(self):
        other = self.folder / "other"
        output_of(clean.install_user_xcompose, self.source, other)
        self.write("other/.XCompose", "mine\n" + self.files("other")[".XCompose"])
        output_of(clean.remove_user_xcompose_include, other)
        self.assertEqual(self.files("other"), {".XCompose": "mine\n"})
        self.assertFalse(self.home.exists())
        self.chown.assert_not_called()

    def test_failures_are_told(self):
        self.source.unlink()
        self.assertEqual(
            self.printed(clean.install_user_xcompose, self.source),
            (
                False,
                "   ⚠️  Inclusion .XCompose non installée : [Errno 2] No such file or directory: "
                "'~/rules'\n",
            ),
        )
        self.write("home/.XCompose", MARKER + "\nmine\n")
        with mock.patch.object(os, "replace", side_effect=OSError("disk full")):
            self.assertEqual(
                self.printed(clean.remove_user_xcompose_include),
                (
                    CleanupStatus.FAILED,
                    "   ⚠️  Inclusion .XCompose non retirée : disk full\n",
                ),
            )
        self.assertEqual(self.files("home"), {".XCompose": MARKER + "\nmine\n"})

    def test_a_user_file_is_replaced_atomically(self):
        target = self.write("home/a", "old")
        seen = []
        real = os.replace

        def replace(source, destination):
            seen.append(Path(source))
            real(source, destination)

        with mock.patch.object(os, "replace", replace):
            clean.write_user_text(target, "é\n", 1, 2)
        self.assertEqual(target.read_bytes(), "é\n".encode("utf-8"))
        self.assertEqual(seen[0].parent, target.parent)
        self.assertTrue(seen[0].name.startswith(".a.ergopti-"), seen[0].name)
        self.chown.assert_called_once_with(seen[0], 1, 2)
        for uid, gid in ((None, 2), (1, None), (None, None)):
            clean.write_user_text(target, "b", uid, gid)
        self.assertEqual(self.chown.call_count, 1)
        with mock.patch.object(os, "chown", None):
            clean.write_user_text(target, "c", 1, 2)
        self.assertEqual(self.files("home"), {"a": "c"})


# ============================
# ===== 3/ Installation =====
# ============================


class InstallTests(CleanTestCase):
    def setUp(self):
        super().setUp()
        self.symbols = self.write("in/l.xkb", SYMBOLS)
        self.types = self.write("in/types.txt", TYPES)
        self.compose = self.write("in/compose", '<a> : "é"\n')

    def install(self, compose=None, variant="ergopti", roots=None, **options):
        clean.install_clean(
            self.symbols, self.types, compose, variant, roots or self.roots, **options
        )

    def expected(self, variant, description):
        """The package, from the builders test_layout_package_contract.py pins."""
        symbols = package.patch_symbols_default(SYMBOLS)
        return {
            "symbols/ergopti": package.add_variant_alias(symbols, variant, "ergopti"),
            "symbols/fr": package.build_french_variant_symbols(variant, "ergopti"),
            "types/ergopti": TYPES,
            "rules/evdev.xml": package.build_registry_xml(
                "ergopti", description, [(variant, description)], parent_layout="fr"
            ),
            "rules/evdev.post": package.build_evdev_post("ergopti", variant),
        }

    HEAD = (
        "🔎 Validation structurelle du paquet (symbols ↔ types)…\n"
        "   ✅ Chaque type référencé par les symboles est bien défini.\n"
    )
    TAIL = (
        "🧼 Nettoyage des installations précédentes…\n"
        "📦 Paquet installé dans ~/share/extensions/ergopti.\n"
    )

    def compiled(self, variant):
        names = ("ergopti", "ergopti(%s)" % variant, "fr(%s)" % variant)
        return "".join(map(CompilationTests.label, names))

    def test_the_installed_package(self):
        self.write("cache/x")
        umask = os.umask(0o077)
        self.addCleanup(os.umask, umask)
        for variant, description, compose in (
            ("ergopti", "Français — Ergopti", None),
            ("ergopti_plus", "Français — Ergopti+", self.compose),
            ("ergopti", "Français — Ergopti", None),
        ):
            self.write("cache/x")
            _, text = self.printed(self.install, compose, variant)
            files = self.expected(variant, description)
            if compose:
                files["compose/ergopti.XCompose"] = '<a> : "é"\n'
            self.assertEqual(self.files("share/extensions/ergopti"), files)
            self.assertEqual(os.listdir(str(self.folder / "share")), ["extensions"])
            changed = "   ✅ Inclusion Ergopti ajoutée à ~/.XCompose.\n" if compose else ""
            self.assertEqual(
                text.replace("   🗑️  Inclusion Ergopti retirée de ~/.XCompose.\n", ""),
                self.HEAD
                + self.compiled(variant)
                + self.TAIL
                + changed
                + "   🧹 Cache XKB purgé.\n",
            )
            self.assertEqual(
                "include" in self.files().get("home/.XCompose", ""), compose is not None
            )
            self.assertEqual(self.files("cache"), {})
            for path in [self.package.parent, self.package] + list(self.package.rglob("*")):
                self.assertEqual(
                    stat.S_IMODE(path.stat().st_mode), 0o755 if path.is_dir() else 0o644, path
                )
        self.assertEqual(self.activate.call_args_list, [mock.call([LayoutSpec("ergopti")])] * 3)

    def test_the_desktop_is_left_alone_on_request(self):
        self.write("xkb/symbols/Ergopti_v2_0_0", "old bridge")
        output_of(self.install, activate_desktop=False)
        self.activate.assert_not_called()
        self.assertEqual(self.files("xkb"), {}, "older generations are removed")

    def test_what_is_compiled_is_the_staged_package(self):
        seen = []

        def verify(spec, _type, extensions_root, xkbcomp_probe):
            seen.append(extensions_root)
            self.assertFalse(self.package.exists())
            self.assertIn("symbols/ergopti", self.files(extensions_root / "ergopti"))
            return True

        self.verify.side_effect = verify
        output_of(self.install)
        self.assertEqual(seen[0].parent, self.folder / "share", "outside the folder libraries read")
        self.assertTrue(seen[0].name.startswith(".ergopti.staging-"), seen[0].name)

    def test_only_a_real_system_is_checked_and_warned(self):
        version = self.replace("libxkbcommon_version", return_value=(1, 13, 0))
        warned = self.replace("warn_stale_system_keymap")
        output_of(self.install)
        warned.assert_not_called()
        version.assert_not_called()
        real = InstallerRoots(*self.roots.__dict__.values())
        object.__setattr__(real, "sandboxed", False)
        output_of(self.install, None, "ergopti_plus", real)
        warned.assert_called_once_with("ergopti_plus")
        version.assert_called_once_with()

    def test_refusals_before_any_write(self):
        self.leaves(
            "Erreur : variante non prise en charge. Choisissez 'ergopti' ou 'ergopti_plus'.",
            self.install,
            variant="other",
        )
        self.types.write_text("", encoding="utf-8")
        text = self.leaves(3, self.install)
        lines = text.splitlines()
        self.assertEqual(lines[0] + "\n", self.HEAD.splitlines(True)[0])
        self.assertEqual(
            lines[1:-1], ["   ❌ " + line for line in package.validate_layout_files(SYMBOLS, "")]
        )
        self.assertGreater(len(lines), 2)
        self.assertEqual(
            lines[-1], "Erreur : le paquet de disposition est incohérent ; installation annulée."
        )
        self.assertFalse((self.folder / "share").exists())

    def test_a_package_that_does_not_compile(self):
        output_of(self.install)
        before = self.files()
        self.verify.return_value = False
        self.leaves(3, self.install, None, "ergopti_plus")
        self.assertEqual(self.files(), before)
        self.assertEqual(self.activate.call_count, 1)

    def test_an_interrupted_swap_survives_a_failed_install(self):
        self.write("share/extensions/.ergopti.rollback/x", "good")
        self.verify.return_value = False
        self.leaves(3, self.install)
        self.assertEqual(self.files("share"), {"extensions/ergopti/x": "good"})

    def test_filesystem_refusals_name_the_step(self):
        refusal = OSError(13, "refused")
        hint = " Relancez avec sudo, ou vérifiez les droits du répertoire parent."
        for patcher, step, path in (
            (
                mock.patch.object(Path, "chmod", side_effect=refusal),
                "création du répertoire d'extensions",
                "~/share/extensions",
            ),
            (
                mock.patch.object(clean.tempfile, "TemporaryDirectory", side_effect=refusal),
                "mise en scène du paquet",
                "~/share",
            ),
            (
                mock.patch.object(clean, "commit_staged_package", side_effect=refusal),
                "installation du paquet",
                "~/share/extensions/ergopti",
            ),
        ):
            with patcher:
                self.leaves(
                    "Erreur : %s impossible dans %s ([Errno 13] refused).%s" % (step, path, hint),
                    self.install,
                )
        with mock.patch.object(clean, "make_world_readable", side_effect=refusal):
            with self.assertRaises(SystemExit) as caught:
                output_of(self.install)
        self.assertRegex(
            str(caught.exception.code).replace(str(self.folder), "~"),
            r"^Erreur : écriture du paquet impossible dans ~/share/\.ergopti\.staging-\w+/ergopti "
            r"\(\[Errno 13\] refused\)\.",
        )
        self.assertFalse(self.package.exists())


class UninstallTests(CleanTestCase):
    def uninstall(self, **options):
        return self.printed(clean.uninstall_clean, self.roots, **options)

    def test_nothing_to_remove(self):
        self.assertEqual(self.uninstall(), (False, "ℹ️  Rien à désinstaller.\n"))
        self.deactivate.assert_called_once_with()
        self.uninstall(deactivate_desktop=False)
        self.assertEqual(self.deactivate.call_count, 1)

    def test_each_trace_alone_is_an_installation(self):
        self.write("share/extensions/ergopti/x")
        self.assertEqual(self.uninstall(), (True, "🗑️  ~/share/extensions/ergopti supprimé.\n"))
        self.assertFalse(self.package.exists())
        for name in ("symbols", "types"):
            link = self.write("xkb/%s/other" % name).with_name("ergopti")
            link.symlink_to("other")
            self.assertEqual(
                self.uninstall(), (True, "🗑️  Lien hérité supprimé : ~/xkb/%s/ergopti\n" % name)
            )
            self.assertFalse(link.is_symlink())
        self.write("xkb/symbols/Ergopti_v2_0_0", "old bridge")
        self.assertEqual(
            self.uninstall(), (True, "🗑️  1 lien(s) d'anciennes générations supprimé(s).\n")
        )
        self.write(
            "xkb/rules/evdev", "! layout = types\n  Ergopti_v2_0_0 = +Ergopti_v2_0_0\n  a = b\n"
        )
        self.assertEqual(
            self.uninstall(),
            (
                True,
                "🗑️  1 ligne(s) de règles héritée(s) retirée(s) du fichier evdev système.\n",
            ),
        )
        self.write("home/.XCompose", MARKER + "\n")
        self.assertIs(self.uninstall()[0], True)
        self.deactivate.return_value = CleanupStatus.CHANGED
        self.assertEqual(self.uninstall(), (True, ""))

    def test_a_reference_that_stays_keeps_the_package(self):
        self.write("share/extensions/ergopti/x")
        refused = (
            False,
            "❌ Désinstallation interrompue : une référence utilisateur Ergopti n'a pas pu être "
            "retirée. Le paquet est conservé.\n",
        )
        self.deactivate.return_value = CleanupStatus.FAILED
        self.assertEqual(self.uninstall(), refused)
        self.deactivate.return_value = CleanupStatus.ABSENT
        with mock.patch.object(
            clean, "remove_user_xcompose_include", return_value=CleanupStatus.FAILED
        ):
            self.assertEqual(self.uninstall(), refused)
        self.assertTrue(self.package.exists())


# =============================
# ===== 4/ Desktop phases =====
# =============================

CHECKING = "🔎 Vérification du paquet installé…\n"


class PhaseTests(CleanTestCase):
    def test_activation(self):
        phase = lambda roots=self.roots: self.printed(  # noqa: E731
            clean.run_activation_phase, "ergopti_plus", roots
        )
        self.assertEqual(phase(), (0, CHECKING))
        self.activate.assert_called_once_with([LayoutSpec("ergopti")])
        self.verify.assert_called_once_with(
            LayoutSpec("ergopti"),
            TYPE,
            extensions_root=self.roots.extensions_root,
            xkbcomp_probe=XkbcompProbe(
                "pc+ergopti+inet(evdev)", "complete+ergopti", (self.package,)
            ),
        )
        phase(InstallerRoots(Path("/e"), Path("/s"), Path("/c"), False))
        self.assertIsNone(self.verify.call_args[1]["extensions_root"])
        self.verify.return_value = None
        self.assertEqual(
            phase(),
            (
                0,
                CHECKING + "   ⚠️  Disposition activée sans vérification : installez xkbcli pour "
                "la contrôler.\n",
            ),
        )
        self.assertEqual(self.activate.call_count, 3)
        self.verify.return_value = False
        self.assertEqual(
            phase(),
            (
                4,
                CHECKING + "❌ La disposition installée est inutilisable par cette session : "
                "activation annulée.\n   Le paquet reste dans ~/share/extensions/ergopti pour "
                "analyse ; lancez `install.sh --diagnose` et joignez sa sortie au rapport de "
                "bug.\n",
            ),
        )
        self.assertEqual(self.activate.call_count, 3)
        self.rerun.assert_not_called()
        self.activate.return_value = "the outcome"
        self.assertEqual(clean.activate("ergopti", "ergopti"), "the outcome")

    def as_root(self, phase, arguments, outcomes, unreachable):
        """The re-run in the user's session, and its three outcomes."""
        self.root_user.return_value = True
        for executable, shown in ((sys.executable, sys.executable), ("", "python3")):
            with mock.patch.object(sys, "executable", executable):
                for answer, expected in zip((0, 3, None), outcomes):
                    self.rerun.return_value = answer
                    self.assertEqual(
                        output_of(phase), (expected, unreachable if answer is None else "")
                    )
                    self.rerun.assert_called_with([shown, SCRIPT] + arguments)
        self.activate.assert_not_called()
        self.deactivate.assert_not_called()

    def test_activation_as_root(self):
        arguments = ["--activate-only", "--variant", "ergopti_plus"]
        self.as_root(
            lambda: clean.run_activation_phase("ergopti_plus", self.roots),
            arguments,
            (0, 4, 4),
            "   ❌ Activation impossible en root et aucun utilisateur de bureau identifié. "
            "Relancez sans sudo :\n      python3 %s %s\n" % (SCRIPT, " ".join(arguments)),
        )

    def test_deactivation_as_root(self):
        self.as_root(
            clean.run_deactivation_phase,
            ["--deactivate-only"],
            (0, 4, 0),
            "   ⚠️  Retrait de la session impossible en root : relancez sans sudo si la "
            "disposition reste listée.\n",
        )

    def test_the_uninstallers_own_desktop_step_as_root(self):
        self.as_root(
            clean.deactivate_desktop_entries,
            ["--deactivate-only"],
            (CleanupStatus.ABSENT, CleanupStatus.FAILED, CleanupStatus.ABSENT),
            "   ⚠️  Retrait de la session impossible en root : relancez sans sudo avec "
            "--deactivate-only si la disposition reste listée.\n",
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
            self.assertEqual(output_of(clean.run_deactivation_phase), (code, text))
            self.assertEqual(clean.deactivate_desktop_entries(), status)
        self.rerun.assert_not_called()


# ===============================
# ===== 5/ The command line =====
# ===============================


class CommandLineTests(CleanTestCase):
    def setUp(self):
        super().setUp()
        self.given = [
            "--xkb",
            str(self.write("in/l.xkb", SYMBOLS)),
            "--types",
            str(self.write("in/types.txt", TYPES)),
        ]
        self.resolved = self.replace("resolve_roots", return_value=self.roots)
        self.start(mock.patch.object(sys, "argv", ["installer.py"]))
        self.start(mock.patch.dict(os.environ, {"COLUMNS": "400"}))

    def test_argument_rules(self):
        activate = "--activate-only est incompatible avec "
        required = "les options suivantes sont requises : "
        for arguments, message in (
            ("--activate-only --deactivate-only", activate + "--deactivate-only"),
            ("--activate-only --uninstall", activate + "--uninstall et --skip-activation"),
            ("--activate-only --skip-activation", activate + "--uninstall et --skip-activation"),
            (
                "--deactivate-only --uninstall",
                "--deactivate-only est incompatible avec --uninstall",
            ),
            ("", required + "--xkb, --types"),
            ("--xkb a", required + "--types"),
            ("--types a", required + "--xkb"),
        ):

            def parse(given=arguments):
                with self.assertRaises(SystemExit) as caught:
                    clean.parse_args(given.split())
                return caught.exception.code

            code, text = errors_of(parse)
            self.assertEqual(code, 2)
            self.assertEqual(text.splitlines()[-1], "installer.py: error: " + message)

    def test_the_options(self):
        defaults = dict(
            xkb=None,
            types=None,
            xcompose=None,
            variant="ergopti",
            skip_activation=False,
            activate_only=False,
            deactivate_only=False,
            uninstall=False,
        )
        for arguments, changes in (
            ("--uninstall", {"uninstall": True}),
            ("--activate-only", {"activate_only": True}),
            (
                "--deactivate-only --skip-activation",
                {"deactivate_only": True, "skip_activation": True},
            ),
            (
                "--xkb a --types b --xcompose c --variant ergopti_plus",
                {
                    "xkb": Path("a"),
                    "types": Path("b"),
                    "xcompose": Path("c"),
                    "variant": "ergopti_plus",
                },
            ),
        ):
            self.assertEqual(vars(clean.parse_args(arguments.split())), {**defaults, **changes})

    def test_the_help(self):
        def show():
            with self.assertRaises(SystemExit) as caught:
                clean.parse_args(["--help"])
            return caught.exception.code

        code, text = output_of(show)
        self.assertEqual(code, 0)
        words = " ".join(text.split())
        for line in (
            "Installeur Ergopti (méthode clean)",
            "--xkb XKB Fichier .xkb de la disposition",
            "--types TYPES Fichier de types complet (obligatoire sauf --uninstall)",
            "--xcompose XCOMPOSE Fichier .XCompose optionnel",
            "--variant {ergopti,ergopti_plus} Variante installée",
            "--skip-activation Installer le paquet sans toucher à la session de bureau.",
            "--activate-only Activer le paquet déjà installé dans la session de bureau courante.",
            "--deactivate-only Retirer la disposition de la session de bureau, sans toucher aux "
            "fichiers.",
            "--uninstall Désinstaller le paquet",
        ):
            self.assertIn(line, words)

    def main(self, *arguments):
        """The exit code, the printed text and the error text."""
        (code, printed), errors = errors_of(self.printed, clean.main, list(arguments))
        return code, printed, errors.replace(str(self.folder), "~")

    def test_the_whole_program(self):
        compose = str(self.write("in/compose", '<a> : "é"\n'))
        code, printed, errors = self.main(
            *self.given, "--xcompose", compose, "--variant", "ergopti_plus"
        )
        self.assertEqual((code, errors), (0, ""))
        self.assertTrue(
            printed.endswith(
                "\n✨ Installation terminée. Redémarrez la session pour tout prendre en compte.\n"
            )
        )
        self.assertIn("ergopti_plus", self.files(self.package)["symbols/fr"])
        self.assertIn(MARKER, self.files("home")[".XCompose"])
        self.activate.assert_called_once_with([LayoutSpec("ergopti")])
        self.assertEqual(self.main(*self.given, "--skip-activation")[0], 0)
        self.assertEqual(self.activate.call_count, 1)
        self.assertEqual(self.main("--activate-only")[:2], (0, CHECKING))
        self.assertEqual(self.main("--uninstall", "--skip-activation")[0], 0)
        self.deactivate.assert_not_called()
        self.assertEqual(self.main("--uninstall"), (4, "ℹ️  Rien à désinstaller.\n", ""))
        self.deactivate.assert_called_once_with()

    def test_the_phases_keep_the_chosen_variant_and_need_no_privilege(self):
        checked = self.replace("check_root")
        self.root_user.return_value = True
        self.main("--activate-only", "--variant", "ergopti_plus")
        self.assertEqual(self.rerun.call_args[0][0][-1], "ergopti_plus")
        self.rerun.return_value = 3
        self.assertEqual(self.main("--deactivate-only")[0], 4)
        checked.assert_not_called()

    def test_aborts_have_a_reason_and_a_code(self):
        self.verify.return_value = False
        code, _, errors = self.main(*self.given)
        self.assertEqual((code, errors), (3, ""), "the reason is already printed")
        self.assertEqual(
            self.main("--xkb", str(self.folder / "none"), *self.given[2:]),
            (
                4,
                "",
                "❌ Erreur : lecture impossible de ~/none ([Errno 2] No such file or directory: "
                "'~/none').\n",
            ),
        )

    def test_a_real_system_needs_privileges(self):
        self.resolved.return_value = InstallerRoots(self.system, self.system, self.system, False)
        with mock.patch.object(os, "geteuid", return_value=1000):
            for arguments in (["--uninstall"], self.given):
                with self.assertRaises(SystemExit):
                    clean.main(arguments)
        self.assertFalse(self.system.exists())


if __name__ == "__main__":
    unittest.main()
