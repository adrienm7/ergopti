# tools/build/remap-runtime/tests/build/signing/remap_runtime_build_signing_flow_mutation_test.py
"""The signing continuation: the fixed command plan, the tree it leaves, its refusals.

Covers: Accepted, Credentials, Metadata.
"""

import hashlib
import os
import stat
import unittest
from unittest.mock import patch

from remap_runtime_build_signing_mutation_support import (
    BROKEN_XML_PLIST,
    BUILD,
    CORE,
    CORE_PLIST,
    CORE_PRIMARY,
    PHASES,
    PRODUCTS,
    SIGNED_IMAGE,
    STAGED,
    SigningCase,
    plist_for,
    put,
)


class Accepted(SigningCase):
    deep = True

    def test_the_three_products_are_signed_and_left_private(self):
        result = self.sign()
        outcome = result.signing
        self.assertEqual(outcome.status, "prepared_signed_snapshot", self.log)
        self.assertEqual(outcome.root, self.tree)
        self.assertEqual(outcome.products, tuple(row[0] for row in PRODUCTS))
        self.assertFalse(outcome.shipping_qualified)
        self.assertFalse(outcome.installation_qualified)
        self.assertFalse(outcome.authentication_qualified)
        self.assertEqual(result.compilation, {"record": 1})
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        self.assertEqual([call[0] for call in self.calls], PHASES)
        self.assertEqual({call[2] for call in self.calls}, {self.tree})
        self.assertEqual((self.tree / CORE_PRIMARY).read_bytes(), SIGNED_IMAGE)
        self.assertEqual(stat.S_IMODE((self.tree / CORE_PRIMARY).stat().st_mode), 0o755)
        self.assertEqual(stat.S_IMODE((self.tree / CORE_PLIST).stat().st_mode), 0o644)
        for path in [self.tree, self.work]:
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o700)
        for path in self.tree.rglob("*"):
            if path.is_dir():
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o755, path)

    def test_the_commands_name_the_pinned_identity_and_requirement(self):
        self.sign()
        commands = {name: command for name, command, _ in self.calls}
        self.assertEqual(
            commands["signing_identity"],
            ["/usr/bin/security", "find-identity", "-p", "codesigning", str(self.keychain)],
        )
        requirement = 'identifier "%s" and certificate leaf = H"%s"' % (
            PRODUCTS[0][1],
            self.identity,
        )
        inner = str(self.tree / CORE_PRIMARY)
        self.assertEqual(
            commands["signing_0_0_sign"],
            [
                "/usr/bin/codesign",
                "--force",
                "--sign",
                self.identity,
                "--keychain",
                str(self.keychain),
                "--timestamp=none",
                "--identifier",
                PRODUCTS[0][1],
                "--requirements",
                "=designated => " + requirement,
                inner,
            ],
        )
        self.assertEqual(commands["signing_0_1_sign"][-1], str(self.tree / CORE))
        self.assertEqual(
            commands["signing_0_0_verify"],
            [
                "/usr/bin/codesign",
                "--verify",
                "--strict",
                "--all-architectures",
                "-R",
                "=" + requirement,
                inner,
            ],
        )
        for architecture in ("x86_64", "arm64"):
            self.assertEqual(
                commands["signing_0_0_%s_requirement" % architecture],
                ["/usr/bin/codesign", "-d", "-r-", "--architecture", architecture, inner],
            )
            prefix = self.work / ("signing_0_0_%s_leaf_" % architecture)
            self.assertEqual(
                commands["signing_0_0_%s_leaf" % architecture],
                BUILD.leaf_extraction_command(prefix, architecture, inner),
            )
        self.assertEqual(len(list(self.work.iterdir())), 10)

    def test_credentials_given_as_text_and_lower_case_identity_are_accepted(self):
        result = self.sign(
            identity=self.identity.lower(),
            keychain=str(self.keychain),
            public_leaf=str(self.public_leaf),
        )
        self.assertEqual(result.signing.status, "prepared_signed_snapshot", self.log)


class Credentials(SigningCase):
    def check(self, code="signing_credentials", **options):
        result = self.refused(code, **options)
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")
        self.assertEqual(self.calls, [])
        self.assertFalse(self.tree.exists())

    def test_an_identity_that_is_not_the_leaf_digest_is_refused(self):
        for identity in ("0" * 40, self.identity[:-1], self.identity + "0", None, b"x", "g" * 40):
            with self.subTest(identity=identity):
                self.setUp()
                self.check(identity=identity)

    def test_credential_paths_must_be_paths(self):
        for name in ("keychain", "public_leaf"):
            with self.subTest(name=name):
                self.setUp()
                self.check(**{name: None})

    def test_leaf_file_custody(self):
        self.public_leaf.chmod(0o600)
        self.check()
        self.setUp()
        self.public_leaf.write_bytes(b"")
        self.check(identity=hashlib.sha1(b"").hexdigest())
        self.setUp()
        big = b"c" * (1024 * 1024 + 1)
        self.public_leaf.write_bytes(big)
        self.check(identity=hashlib.sha1(big).hexdigest())
        self.setUp()
        self.public_leaf.unlink()
        self.check()

    def test_a_leaf_of_exactly_one_mebibyte_is_admitted(self):
        data = b"c" * (1024 * 1024)
        self.public_leaf.write_bytes(data)
        self.identity = hashlib.sha1(data).hexdigest().upper()
        # The faked extraction writes these bytes back within the same bound.
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)

    def test_keychain_custody(self):
        def empty():
            self.keychain.write_bytes(b"")

        def readable():
            self.keychain.chmod(0o644)

        def linked():
            os.link(self.keychain, self.keychain.with_name("second"))

        def folder():
            self.keychain.unlink()
            self.keychain.mkdir(mode=0o600)

        def redirected():
            real = self.keychain.with_name("real")
            self.keychain.rename(real)
            self.keychain.symlink_to(real)

        for tamper in (empty, readable, linked, folder, redirected, self.keychain.unlink):
            with self.subTest(tamper=getattr(tamper, "__name__", "unlink")):
                self.setUp()
                tamper = self.keychain.unlink if tamper.__name__ == "unlink" else tamper
                tamper()
                self.check()

    def test_a_keychain_of_another_user_is_refused(self):
        stranger = patch.object(BUILD.os, "getuid", lambda: self.keychain.stat().st_uid + 1)
        self.addCleanup(patch.stopall)
        result = self.sign(before=stranger.start)
        self.assertEqual(result.signing.status, "refused")
        self.assertEqual(self.calls, [])

    def test_credential_paths_must_be_absolute(self):
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.keychain.parent)
        for name, value in (("keychain", self.keychain.name), ("public_leaf", "leaf.cer")):
            with self.subTest(name=name):
                self.setUp()
                os.chdir(self.keychain.parent)
                self.check(**{name: value})

    def test_a_tree_left_by_an_earlier_run_is_never_reused(self):
        for name in (".signed-runtime-preparation", ".signed-runtime-verification"):
            with self.subTest(name=name):
                self.setUp()
                (self.owner / name).mkdir(mode=0o700)
                self.refused("signed_collision")
                self.assertEqual(self.calls, [])
        self.setUp()
        (self.owner / ".signed-runtime-preparation").symlink_to(self.base / "nowhere")
        self.refused("signed_collision")


class Metadata(SigningCase):
    def bad(self, plist):
        path = self.stage / STAGED["core"] / "Contents/Info.plist"
        put(path, plist, 0o644)
        result = self.refused("signed_content")
        self.assertEqual(self.calls, [])
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")

    def test_each_bundle_declaration_is_checked_before_any_command(self):
        identifier, executable = PRODUCTS[0][1], PRODUCTS[0][2]
        for plist in (
            b"not a property list",
            BROKEN_XML_PLIST,
            b"<plist><array/></plist>",
            plist_for("fr.other", executable),
            plist_for(identifier, "Other"),
            plist_for(identifier, executable).replace(b"APPL", b"BNDL"),
        ):
            with self.subTest(plist=plist[:40]):
                self.setUp()
                self.bad(plist)


if __name__ == "__main__":
    unittest.main()
