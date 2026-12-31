# tools/build/remap-runtime/tests/build/signing/remap_runtime_build_signing_tree_mutation_test.py
"""A signed tree tampered between two signing commands is refused by name.

Covers: Entries, Bytes, Limits, Products.
"""

import os
import shutil
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

from remap_runtime_build_signing_mutation_support import (
    BROKEN_XML_PLIST,
    BUILD,
    CLI,
    CORE,
    CORE_PLIST,
    CORE_PRIMARY,
    CORE_RESOURCE,
    CORE_SIGNATURE,
    PHASES,
    PRODUCTS,
    SIGNED_IMAGE,
    STAGED,
    UNSIGNED_IMAGE,
    SigningCase,
    put,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "source/tests"))
from remap_runtime_macho_mutation_support import X86_64, adhoc, fat, signed, unsigned

AFTER_CORE = "signing_0_0_verify"


def flipped(data, offset):
    return data[:offset] + bytes([data[offset] ^ 1]) + data[offset + 1 :]


class Tampering(SigningCase):
    def tampered(self, code, action, phase=AFTER_CORE):
        self.setUp()
        self.hooks[phase] = action
        result = self.refused(code)
        self.assertEqual(self.calls[-1][0], phase, "nothing runs after the refusal")
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        return result


class Entries(Tampering):
    def test_an_unowned_entry_is_refused_and_named(self):
        for relative, make in (
            ("Runtime/extra", lambda path: put(path, b"x", 0o644)),
            (CORE + "/Contents/Extra", lambda path: path.mkdir(mode=0o755)),
            (CORE_SIGNATURE + "/Other", lambda path: put(path, b"x", 0o644)),
        ):
            with self.subTest(relative=relative):
                self.tampered("signed_inventory", lambda: make(self.tree / relative))
                self.assertIn(
                    "[owned-build] signed tree gained an unowned entry: " + relative, self.log
                )

    def test_a_missing_member_is_refused(self):
        for relative in (CORE_RESOURCE, CORE_PLIST, CLI, CORE_PRIMARY):
            with self.subTest(relative=relative):
                self.tampered("signed_inventory", lambda: (self.tree / relative).unlink())
        folder = CORE + "/Contents/Resources"
        self.tampered("signed_inventory", lambda: shutil.rmtree(self.tree / folder))

    def test_modes_links_and_kinds_are_refused(self):
        def linked():
            os.link(self.tree / CORE_RESOURCE, self.base / "second-name")

        def symlinked():
            path = self.tree / CORE_RESOURCE
            path.rename(self.base / "moved")
            path.symlink_to(self.base / "moved")

        def folder():
            path = self.tree / CORE_RESOURCE
            path.unlink()
            path.mkdir(mode=0o644)

        def file_for_folder():
            path = self.tree / (CORE + "/Contents/Resources")
            shutil.rmtree(path)
            put(path, b"x", 0o755)

        for name, action in (
            ("resource mode", lambda: (self.tree / CORE_RESOURCE).chmod(0o600)),
            ("primary mode", lambda: (self.tree / CORE_PRIMARY).chmod(0o644)),
            ("folder mode", lambda: (self.tree / CORE).chmod(0o700)),
            ("signature folder mode", lambda: (self.tree / CORE_SIGNATURE).chmod(0o700)),
            ("seal mode", lambda: (self.tree / CORE_SIGNATURE / "CodeResources").chmod(0o600)),
            ("hard link", linked),
            ("symlink", symlinked),
            ("folder for a file", folder),
            ("file for a folder", file_for_folder),
        ):
            with self.subTest(name=name):
                phase = "signing_0_1_verify"
                self.tampered("signed_inventory", action, phase)

    def test_a_replaced_folder_or_root_is_refused(self):
        def replaced(path):
            moved = self.base / "moved"
            path.rename(moved)
            shutil.copytree(moved, path, copy_function=os.link)
            path.chmod(moved.stat().st_mode & 0o7777)
            shutil.rmtree(moved)

        for name in (CORE + "/Contents/Resources", CORE_SIGNATURE, "."):
            with self.subTest(name=name):
                self.tampered(
                    "signed_inventory",
                    lambda: replaced(self.tree / name if name != "." else self.tree),
                    "signing_0_1_verify",
                )

        def new_work():
            self.work.rename(self.base / "old-work")
            self.work.mkdir(mode=0o700)

        self.tampered("signed_inventory", new_work)

    def test_an_early_signature_folder_is_printed_as_extra(self):
        def early():
            folder = self.tree / CORE_SIGNATURE
            folder.mkdir(mode=0o755)
            folder.chmod(0o755)

        self.tampered("signed_inventory", early, "signing_identity")
        self.assertIn(
            "[owned-build] signed tree directories differ: extra " + CORE_SIGNATURE + " missing \n",
            self.log,
        )

    def test_a_seal_the_signer_did_not_write_is_printed_as_missing(self):
        self.skipped.add("signing_0_0_sign")
        self.hooks["signing_0_0_sign"] = lambda: self.rewrite(CORE_PRIMARY, SIGNED_IMAGE)
        self.refused("signed_inventory")
        seal = CORE_SIGNATURE + "/CodeResources"
        self.assertIn("signed tree directories differ: extra  missing " + CORE_SIGNATURE, self.log)
        self.setUp()

        def removed():
            (self.tree / CORE_SIGNATURE / "CodeResources").unlink()

        self.hooks["signing_0_0_sign"] = removed
        self.refused("signed_inventory")
        self.assertIn("[owned-build] signed tree files differ: extra  missing " + seal, self.log)


class Bytes(Tampering):
    def test_a_member_edited_after_signing_is_refused(self):
        for relative in (CORE_RESOURCE, CORE_PLIST, CLI):
            with self.subTest(relative=relative):
                self.tampered("signed_content", lambda: self.rewrite(relative))
        self.tampered(
            "signed_content",
            lambda: self.rewrite(CORE_PRIMARY, flipped(SIGNED_IMAGE, len(SIGNED_IMAGE) - 1)),
        )
        self.tampered(
            "signed_content",
            lambda: self.rewrite(CORE_SIGNATURE + "/CodeResources"),
        )

    def test_the_same_bytes_in_a_new_file_are_refused_and_named(self):
        self.tampered("signed_inventory", lambda: self.replace_file(self.tree / CORE_RESOURCE))
        self.assertIn("[owned-build] signed file changed: " + CORE_RESOURCE + " (", self.log)

    def test_signing_one_product_may_not_edit_another(self):
        self.tampered("signed_content", lambda: self.rewrite(CLI), "signing_0_0_sign")
        self.tampered("signed_content", lambda: self.rewrite(CORE_RESOURCE), "signing_0_0_sign")

    def test_a_signed_image_that_changes_the_program_is_refused(self):
        x86 = fat([signed(cpu=X86_64, fill=b"\x5a"), signed()])
        for code, data in (
            ("signed_content", x86),
            ("signed_shape", UNSIGNED_IMAGE),
            ("signed_shape", b"not a program"),
        ):
            with self.subTest(code=code, size=len(data)):
                self.tampered(code, lambda: self.rewrite(CORE_PRIMARY, data), "signing_0_0_sign")
                self.assertIn("Mach-O comparison of " + CORE_PRIMARY, self.log)

    def test_both_slices_must_keep_the_fixed_order(self):
        swapped = fat([adhoc(), unsigned(cpu=X86_64)])
        put(self.stage / STAGED["cli"], swapped, 0o755)
        self.hooks["signing_2_0_sign"] = lambda: self.rewrite(
            CLI, fat([signed(), signed(cpu=X86_64)])
        )
        self.refused("signed_shape")

    def test_a_seal_that_is_not_a_dictionary_is_refused(self):
        seal = CORE_SIGNATURE + "/CodeResources"
        for data in (b"not a property list", BROKEN_XML_PLIST, b"<plist><array/></plist>"):
            with self.subTest(data=data):
                self.tampered(
                    "signed_inventory", lambda: self.rewrite(seal, data), "signing_0_0_sign"
                )


class Limits(Tampering):
    def measure(self):
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        entries = list(self.tree.rglob("*"))
        files = [path.stat().st_size for path in entries if path.is_file()]
        return len(entries), max(files), sum(files)

    def limited(self, name, value):
        self.setUp()
        self.hooks["signing_2_0_arm64_leaf"] = lambda: setattr(self.sink.module, name, value)
        return self.sign().signing

    def limited_members(self, value):
        """Lower the member limit for the signed scan only, not the unsigned one."""
        self.setUp()
        read, recheck, usual = BUILD._ordinary, BUILD.current_inputs, []

        def reading(path, root, maximum):
            if usual and path == self.public_leaf:
                self.sink.module.MAX_MEMBERS = value
            return read(path, root, maximum)

        def rechecking(*arguments, **keywords):
            if usual:
                self.sink.module.MAX_MEMBERS = usual[0]
            return recheck(*arguments, **keywords)

        self.hooks["signing_2_0_arm64_leaf"] = lambda: usual.append(self.sink.module.MAX_MEMBERS)
        with patch.object(BUILD, "_ordinary", reading):
            with patch.object(BUILD, "current_inputs", rechecking):
                return self.sign().signing

    def test_each_limit_admits_the_exact_size_of_the_tree(self):
        count, largest, total = self.measure()
        self.assertEqual(self.limited_members(count - 6).status, "prepared_signed_snapshot")
        self.assertEqual(self.limited_members(count - 7).code, "signed_inventory")
        for name, exact in (
            ("MAX_FILE_BYTES", largest),
            ("MAX_TOTAL_BYTES", total),
        ):
            with self.subTest(name=name):
                self.assertEqual(self.limited(name, exact).status, "prepared_signed_snapshot")
                self.assertEqual(self.limited(name, exact - 1).code, "signed_inventory")


class Products(Tampering):
    def test_a_bundle_missing_its_program_is_refused_before_any_command(self):
        programs = self.stage / STAGED["core"] / "Contents/MacOS"
        (programs / PRODUCTS[0][2]).rename(programs / "Other")
        with self.assertRaises(Exception) as caught:
            self.sign()
        self.assertEqual(getattr(caught.exception, "code", ""), "inventory")
        self.assertEqual(self.calls, [])

    def test_every_phase_is_followed_by_a_full_recheck(self):
        for phase in (PHASES[0], PHASES[len(PHASES) // 2], PHASES[-1]):
            with self.subTest(phase=phase):
                self.tampered(
                    "signed_inventory", lambda: put(self.tree / "new", b"x", 0o644), phase
                )


if __name__ == "__main__":
    unittest.main()
