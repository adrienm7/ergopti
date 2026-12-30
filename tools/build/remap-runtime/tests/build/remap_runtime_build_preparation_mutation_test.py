# tools/build/remap-runtime/tests/build/remap_runtime_build_preparation_mutation_test.py
"""The unsigned preparation inside one compile owner, and the fixed signing facts.

Covers: Preparation, SigningAdmission, Facts.
"""

import contextlib
import dataclasses
import hashlib
import io
import shutil
import time
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import (
    BUILD,
    PRODUCTS,
    REPOSITORY,
    STAGED,
    SigningCase,
    put,
)


class Preparation(SigningCase):
    def sink(self, identity=None):
        info = self.owner.lstat()
        stamp = identity or (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        deadline = time.monotonic() + 120
        return BUILD._PreparationSink(REPOSITORY, self.owner, deadline, stamp), deadline

    def inputs(self, deadline):
        digest = hashlib.sha256(b"retained input\n").hexdigest()
        return BUILD.snapshot_inputs(self.source_root, {"input.txt": digest}, deadline)

    def captured(self):
        sink, deadline = self.sink()
        for target in ("duktape", "core", "console", "cli"):
            sink.capture(target, self.stage, deadline)
        return sink, deadline

    def refused_with(self, code, operation):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            operation()
        self.assertEqual(caught.exception.code, code)
        return str(caught.exception)

    def test_another_owner_than_the_compiling_one_is_refused(self):
        info = self.owner.lstat()
        stamp = (info.st_dev, info.st_ino + 1, info.st_uid, info.st_mode)
        message = self.refused_with("owner_identity", lambda: self.sink(identity=stamp))
        self.assertEqual(message, "The original compile owner changed before artifact admission")

    def test_the_budgets_shrink_by_what_each_snapshot_holds(self):
        sink, deadline = self.sink()
        members, size = sink.module.MAX_MEMBERS, sink.module.MAX_TOTAL_BYTES
        sink.capture("duktape", self.stage, deadline)
        self.assertEqual((sink.snapshots, sink.members, sink.bytes), ([], members, size))
        sink.capture("core", self.stage, deadline)
        product = self.stage / STAGED["core"]
        entries = [product, *product.rglob("*")]
        self.assertEqual(sink.members, members - len(entries))
        self.assertEqual(
            sink.bytes, size - sum(path.stat().st_size for path in entries if path.is_file())
        )

    def test_a_refused_snapshot_is_reported_as_an_unfinished_compilation(self):
        sink, deadline = self.sink()
        (self.stage / STAGED["cli"]).chmod(0o700)
        message = self.refused_with(
            "unsafe_path", lambda: sink.capture("cli", self.stage, deadline)
        )
        self.assertEqual(
            message, "Unsigned snapshot preparation refused; compilation is incomplete"
        )

    def test_an_owner_that_changes_is_refused_at_the_next_check(self):
        sink, deadline = self.sink()
        self.owner.chmod(0o755)
        self.refused_with("identity_changed", lambda: sink.current(deadline))

    def test_a_snapshot_that_changes_is_refused_at_the_next_check(self):
        sink, deadline = self.captured()
        sink.current(deadline)
        put(self.stage / STAGED["cli"], b"other program", 0o755)
        self.refused_with("identity_changed", lambda: sink.current(deadline))

    def test_the_prepared_copy_is_returned_beside_the_compilation(self):
        sink, deadline = self.captured()
        result = sink.prepare({"record": 2}, self.inputs(deadline), None, [], deadline)
        self.assertEqual(result.compilation, {"record": 2})
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        with self.assertRaises(dataclasses.FrozenInstanceError):
            result.compilation = None

    def failed(self, code, change, retained=()):
        sink, deadline = self.captured()
        inputs = self.inputs(deadline)
        change()
        with contextlib.redirect_stderr(io.StringIO()):
            result = sink.prepare({"record": 2}, inputs, None, list(retained), deadline)
        self.assertEqual(
            (result.compilation, result.preparation),
            ({"record": 2}, BUILD.PreparationFailure(code)),
        )
        self.assertEqual(result.preparation.status, "refused")

    def test_a_changed_input_or_product_refuses_the_preparation_only(self):
        edit = self.source_root / "input.txt"
        self.failed("source_identity", lambda: edit.write_bytes(b"edited"))
        self.assertFalse((self.owner / ".unsigned-runtime-preparation").exists())
        self.setUp()
        self.failed("source_identity", lambda: shutil.rmtree(self.source_root))
        self.setUp()
        root = self.base / "products"
        put(root / "image", b"compiled image", 0o755)
        retained = [(BUILD.product_snapshot(root / "image", root), root)]
        self.failed("source_identity", lambda: (root / "image").write_bytes(b"other"), retained)

    def test_a_refusal_of_the_copy_itself_keeps_its_code(self):
        self.failed(
            "unsafe_path",
            lambda: (self.owner / ".unsigned-runtime-preparation").mkdir(),
        )


class SigningAdmission(SigningCase):
    def test_the_sink_is_checked_once_more_before_it_is_handed_out(self):
        load = BUILD._load

        def loading(*arguments):
            self.owner.chmod(0o755)
            return load(*arguments)

        with patch.object(BUILD, "_load", loading):
            with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
                self.make_sink(time.monotonic() + 120)
        self.assertEqual(caught.exception.code, "identity_changed")

    def test_a_credential_may_sit_at_most_64_folders_deep(self):
        for folders, status in ((64, "prepared_signed_snapshot"), (65, "refused")):
            with self.subTest(folders=folders):
                self.setUp()
                folder = self.base / "deep"
                while len((folder / "k").parents) < folders:
                    folder /= "d"
                keychain = folder / "k"
                put(keychain, b"keychain bytes", 0o600)
                self.keychain = keychain
                self.assertEqual(len(keychain.parents), folders)
                self.assertEqual(self.sign().signing.status, status, self.log)


class Facts(unittest.TestCase):
    IDENTITY = "A" * 40

    def test_a_bundle_signs_its_program_then_itself_with_one_seal(self):
        seal = "R/a.app/Contents/_CodeSignature/CodeResources"
        self.assertEqual(
            BUILD._signing_targets("R/a.app", "a"),
            (("R/a.app/Contents/MacOS/a", seal), ("R/a.app", seal)),
        )
        self.assertEqual(BUILD._signing_targets("R/bin/cli", None), (("R/bin/cli", None),))

    def test_the_products_and_their_identifiers(self):
        self.assertEqual(
            [identifier.rsplit(".", 1)[1] for _, identifier, _ in PRODUCTS],
            ["core", "console", "cli"],
        )
        self.assertEqual(
            [executable is None for _, _, executable in PRODUCTS], [False, False, True]
        )

    def test_the_certificate_option_is_attached_to_its_prefix(self):
        self.assertEqual(
            BUILD.leaf_extraction_command("/w/p_", "arm64", "/t"),
            [
                "/usr/bin/codesign",
                "--display",
                "--extract-certificates=/w/p_",
                "--architecture",
                "arm64",
                "/t",
            ],
        )

    def test_the_pinned_identity_is_listed_once_whatever_its_case(self):
        listed = BUILD.signing_identity_listed
        line = '  1) %s "Ergo"' % self.IDENTITY
        self.assertTrue(listed(line, self.IDENTITY))
        self.assertTrue(listed(line.lower(), self.IDENTITY))
        self.assertTrue(listed(line + " (CSSMERR_TP_NOT_TRUSTED)\n", self.IDENTITY))
        self.assertTrue(listed("Policy\n" + line + "\n  1 identities\n", self.IDENTITY))
        self.assertFalse(listed("", self.IDENTITY))
        self.assertFalse(listed(line + "\n" + line, self.IDENTITY))
        self.assertFalse(listed(line + " (CSSMERR_TP_CERT_EXPIRED)", self.IDENTITY))
        self.assertFalse(listed(line.replace("A", "B", 1), self.IDENTITY))
        self.assertFalse(listed("x" + line, self.IDENTITY))

    def test_outcomes_qualify_nothing_and_cannot_be_edited(self):
        outcome = BUILD.SignedPreparationOutcome("root", ())
        rows = (
            (outcome, "prepared_signed_snapshot"),
            (BUILD.SigningFailure("code"), "refused"),
            (BUILD.PreparationFailure("code"), "refused"),
        )
        for row, status in rows:
            self.assertEqual(row.status, status)
            with self.assertRaises(dataclasses.FrozenInstanceError):
                row.status = "other"
        self.assertEqual(
            (
                outcome.shipping_qualified,
                outcome.installation_qualified,
                outcome.authentication_qualified,
            ),
            (False, False, False),
        )
        compilation = BUILD.CompilationSigning({}, None, None)
        with self.assertRaises(dataclasses.FrozenInstanceError):
            compilation.signing = outcome


if __name__ == "__main__":
    unittest.main()
