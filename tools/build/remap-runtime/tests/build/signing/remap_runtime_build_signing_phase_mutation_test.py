# tools/build/remap-runtime/tests/build/signing/remap_runtime_build_signing_phase_mutation_test.py
"""What each signing command answers is checked before the next one runs.

Covers: Answers, Leaves, Custody.
"""

import os
import shutil
import unittest
from unittest.mock import patch

from remap_runtime_build_signing_mutation_support import (
    BUILD,
    PRODUCTS,
    REPOSITORY,
    SigningCase,
    put,
)

REQUIREMENT = "signing_0_0_x86_64_requirement"
LEAF = "signing_0_0_x86_64_leaf"
CERTIFICATE = LEAF + "_0"


class Phases(SigningCase):
    def stopped(self, code, phase):
        result = self.refused(code)
        self.assertEqual(self.calls[-1][0], phase, self.log)
        return result


class Answers(Phases):
    def answering(self, phase, data, code):
        self.setUp()
        self.outputs[phase] = data
        self.stopped(code, phase)

    def test_the_identity_must_be_listed_exactly_once(self):
        line = b'  1) %s "Ergo"\n' % self.identity.encode()
        for data in (b"", b"0 valid identities", line * 2, b"\xff" + line):
            with self.subTest(data=data[:20]):
                self.answering("signing_identity", data, "signing_credentials")

    def test_the_designated_requirement_is_exact(self):
        identifier = PRODUCTS[0][1]
        good = self.requirement_text(identifier)
        for data in (
            "",
            good * 2,
            self.requirement_text(PRODUCTS[1][1]),
            good.replace(self.identity, "0" * 40),
            good.replace("\n", " and anchor apple\n"),
            "# " + good,
            "  " + good,
        ):
            with self.subTest(data=data[:40]):
                identity = self.identity
                self.setUp()
                self.identity = identity
                self.answering(REQUIREMENT, data.encode(), "signature_requirement")
        self.answering(REQUIREMENT, b"\xff" + good.encode(), "signature_requirement")

    def test_the_hash_case_and_trailing_space_do_not_matter(self):
        text = self.requirement_text(PRODUCTS[0][1]).replace(self.identity, self.identity.lower())
        self.outputs[REQUIREMENT] = (text.rstrip() + "  \nother line\n").encode()
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)

    def test_an_oversized_or_missing_log_stops_the_run(self):
        self.outputs["signing_0_0_verify"] = b"x" * 65537
        self.stopped("unsafe_path", "signing_0_0_verify")
        self.setUp()
        self.outputs["signing_0_0_verify"] = b"x" * 65536
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        self.setUp()
        self.hooks["signing_0_0_verify"] = lambda: (
            self.owner / "signing_0_0_verify.stderr"
        ).unlink()
        self.stopped("unsafe_path", "signing_0_0_verify")

    def test_a_failed_command_keeps_its_own_code(self):
        def failing(code):
            def raising():
                raise BUILD.BASE.NativeBuildError(code, "child failed")

            return raising

        for code, expected in (("child_failed", "child_failed"), ("phase_deadline", "deadline")):
            with self.subTest(code=code):
                self.setUp()
                self.hooks["signing_0_0_sign"] = failing(code)
                self.stopped(expected, "signing_0_0_sign")
                self.assertIn("[owned-build] signing refused by NativeBuildError " + code, self.log)

    def test_a_failed_command_still_has_its_tree_checked(self):
        def tamper_and_fail():
            put(self.tree / "new", b"x", 0o644)
            raise BUILD.BASE.NativeBuildError("child_failed", "child failed")

        self.hooks["signing_0_0_verify"] = tamper_and_fail
        self.stopped("signed_inventory", "signing_0_0_verify")


class Leaves(Phases):
    def test_the_extracted_certificate_must_be_the_pinned_leaf(self):
        def other():
            (self.work / CERTIFICATE).write_bytes(b"another certificate")

        def private():
            (self.work / CERTIFICATE).chmod(0o600)

        def absent():
            (self.work / CERTIFICATE).unlink()

        for action in (other, private, absent):
            with self.subTest(action=action.__name__):
                self.setUp()
                self.hooks[LEAF] = action
                self.stopped("signature_leaf", LEAF)

    def test_the_verification_folder_holds_only_extracted_leaves(self):
        def extra():
            put(self.work / "extra", b"x", 0o644)

        def folder():
            (self.work / "extra").mkdir()

        def edited():
            (self.work / CERTIFICATE).write_bytes(b"edited later")

        def replaced():
            self.replace_file(self.work / CERTIFICATE)

        def removed():
            (self.work / CERTIFICATE).unlink()

        for phase, action in (
            ("signing_identity", extra),
            ("signing_identity", folder),
            ("signing_0_0_arm64_requirement", edited),
            ("signing_0_0_arm64_requirement", replaced),
            ("signing_0_0_arm64_requirement", removed),
        ):
            with self.subTest(action=action.__name__):
                self.setUp()
                self.hooks[phase] = action
                self.stopped("signature_leaf", phase)


class Custody(Phases):
    PHASE = "signing_0_0_verify"

    def changed(self, code, action, **options):
        self.hooks[self.PHASE] = action
        result = self.refused(code, **options)
        self.assertEqual(self.calls[-1][0], self.PHASE, self.log)
        return result

    def test_the_credentials_must_stay_the_ones_admitted(self):
        def new_keychain():
            self.replace_file(self.keychain)

        def linked_keychain():
            os.link(self.keychain, self.base / "second")

        def open_keychain():
            self.keychain.chmod(0o644)

        def redirected_keychain():
            self.keychain.rename(self.base / "moved")
            self.keychain.symlink_to(self.base / "moved")

        def no_keychain():
            self.keychain.unlink()

        def new_leaf():
            self.replace_file(self.public_leaf)

        def edited_leaf():
            self.public_leaf.write_bytes(b"other")

        def new_folder():
            folder = self.keychain.parent
            folder.rename(self.base / "old")
            folder.mkdir()
            for name in ("signing.keychain", "leaf.cer"):
                os.rename(self.base / "old" / name, folder / name)

        for action in (
            new_keychain,
            linked_keychain,
            open_keychain,
            redirected_keychain,
            no_keychain,
            new_leaf,
            edited_leaf,
            new_folder,
        ):
            with self.subTest(action=action.__name__):
                self.setUp()
                self.changed("identity_changed", action)

    def test_the_folders_above_each_credential_must_stay_the_same(self):
        for name, file_name in (("keychain", "signing.keychain"), ("public_leaf", "leaf.cer")):
            with self.subTest(name=name):
                self.setUp()
                folder = self.base / "apart"
                path = folder / file_name
                put(path, getattr(self, name).read_bytes(), getattr(self, name).stat().st_mode)
                setattr(self, name, path)

                def moved(folder=folder, path=path):
                    folder.rename(self.base / "old")
                    folder.mkdir()
                    os.rename(self.base / "old" / path.name, path)

                self.changed("identity_changed", moved)

    def test_a_retained_compilation_input_must_stay_current(self):
        self.changed(
            "source_identity", lambda: (self.source_root / "input.txt").write_bytes(b"edited")
        )
        self.setUp()
        self.changed("source_identity", lambda: shutil.rmtree(self.source_root))

    def test_a_retained_product_must_stay_current(self):
        for edit in (False, True):
            with self.subTest(edit=edit):
                self.setUp()
                root = self.base / "products"
                put(root / "image", b"compiled image", 0o755)
                retained = [(BUILD.product_snapshot(root / "image", root), root)]
                if not edit:
                    self.assertEqual(
                        self.sign(retained_products=retained).signing.status,
                        "prepared_signed_snapshot",
                        self.log,
                    )
                    continue
                self.changed(
                    "source_identity",
                    lambda: (root / "image").write_bytes(b"other image"),
                    retained_products=retained,
                )

    def test_the_comparator_source_must_stay_the_pinned_one(self):
        copy = self.base / "repository"
        for relative in (BUILD.ARTIFACT_RELATIVE, BUILD.MACHO_RELATIVE):
            put(copy / relative, (REPOSITORY / relative).read_bytes(), 0o644)
        self.repository = copy
        comparator = copy / BUILD.MACHO_RELATIVE
        self.changed("source_identity", lambda: comparator.write_bytes(b"# other\n"))

    def test_a_refusal_before_the_unsigned_copy_reports_it_as_refused_too(self):
        result = self.refused("source_identity", before=lambda: shutil.rmtree(self.source_root))
        self.assertEqual(
            (result.preparation.status, result.preparation.code), ("refused", "source_identity")
        )
        self.assertFalse((self.owner / ".unsigned-runtime-preparation").exists())

    def test_an_expired_deadline_signs_nothing(self):
        late = patch.object(BUILD.time, "monotonic", lambda: 1e19)
        self.addCleanup(patch.stopall)
        result = self.refused("deadline", before=late.start)
        self.assertEqual(self.calls, [])
        self.assertEqual(result.preparation.code, "deadline")


if __name__ == "__main__":
    unittest.main()
