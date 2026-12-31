#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_update_proof_test.py
"""Check the decisions of macos_update_proof.py on any host, without a Mac."""

import base64
import subprocess
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_update_proof as proof

GOOD = {
    "pressed": ["pressed\tUpdate\tInstall", "pressed\tUpdate\tRestart"],
    "expected_build": "9",
    "installed_build": "9",
    "applications": [proof.CURRENT_BUNDLE],
    "signature": "intact",
    "expected_certificate": "AA",
    "certificate": "AA",
    "launcher_runs": True,
    "engine_runs": True,
    "expected_preference": "kept",
    "preference": "kept",
    "permission": "asked",
    "previous_retired": True,
}


class Feed(unittest.TestCase):
    """What the published application is given to read."""

    def test_only_the_download_address_changes(self):
        feed = (
            '<a xmlns:x="http://x"/><enclosure url="https://h/o/r/download/v9/App.zip" length="1"/>'
        )
        self.assertEqual(
            proof.local_feed(feed, "http://127.0.0.1:8"),
            '<a xmlns:x="http://x"/><enclosure url="http://127.0.0.1:8/App.zip" length="1"/>',
        )

    def test_a_feed_without_one_download_is_an_error(self):
        with self.assertRaises(RuntimeError):
            proof.local_feed("<rss/>", "http://127.0.0.1:8")

    def test_the_published_plist_keeps_everything_else(self):
        published = {"CFBundleVersion": "5", "SUPublicEDKey": "old", "SUFeedURL": "old"}
        changed = proof.point_to_local_feed(published, "new", "http://127.0.0.1:8/appcast.xml")
        self.assertEqual(changed["CFBundleVersion"], "5")
        self.assertEqual(changed["SUPublicEDKey"], "new")
        self.assertEqual(published["SUPublicEDKey"], "old")


class Build(unittest.TestCase):
    """The application the published ones update to."""

    def test_it_is_newer_stamped_and_signed_with_the_throwaway_identity_only(self):
        with tempfile.TemporaryDirectory() as folder:
            identity = Path(folder)
            for name in ("sparkle-public-key", "certificate-base64", "certificate-password"):
                (identity / name).write_text("throwaway " + name)
            built = proof.build_environment(identity, "c" * 40, {"GITHUB_REPOSITORY": "o/r"})
        self.assertEqual(built["ERGOPTI_BUILD_COMMIT"], "c" * 40)
        self.assertEqual(built["ERGOPTI_RELEASE"], "false")
        self.assertEqual((built["GH_OWNER"], built["GH_REPO"]), ("o", "r"))
        signed = [value for value in built.values() if value.startswith("throwaway ")]
        self.assertEqual(len(signed), 3)


class Verdict(unittest.TestCase):
    """Each thing a user can lose turns the verdict red on its own."""

    def test_a_complete_update_passes(self):
        self.assertEqual(proof.judge(GOOD), [])

    def test_a_launcher_that_asks_once_passes(self):
        self.assertEqual(proof.judge({**GOOD, "pressed": GOOD["pressed"][:1]}), [])

    def test_every_single_loss_is_reported(self):
        for name, value in {
            "pressed": [],
            "installed_build": "5",
            "applications": [proof.CURRENT_BUNDLE, proof.FORMER_BUNDLE],
            "signature": "a sealed resource is missing",
            "certificate": "BB",
            "launcher_runs": False,
            "engine_runs": False,
            "preference": "",
            "permission": "silent",
            "previous_retired": False,
        }.items():
            with self.subTest(name):
                self.assertEqual(len(proof.judge({**GOOD, name: value})), 1)


class Permission(unittest.TestCase):
    """The new application keeps the Accessibility permission or asks for it."""

    def test_a_permission_still_granted_is_kept(self):
        log = "[INFO] [onboarding.permissions] The accessibility permission reads granted."
        self.assertEqual(proof.permission_state(log), "granted")

    def test_the_setup_assistant_or_the_steps_ask(self):
        for line in (
            "[INFO] [onboarding] Onboarding wizard opened.",
            "[INFO] [accessibility_wait] Waiting for the Accessibility permission, for as long as",
        ):
            with self.subTest(line):
                self.assertEqual(proof.permission_state(line), "asked")

    def test_an_application_that_only_waits_is_silent(self):
        log = "[WARNING] [init] Accessibility permission is missing; everything else starts now."
        self.assertEqual(proof.permission_state(log), "silent")

    def test_the_published_application_answers_nothing_for_the_new_one(self):
        old = "2026-12-25 02:17:59:336 [INFO] [onboarding] Onboarding wizard opened."
        new = "2026-12-25 02:19:04:100 [INFO] [init] Hammerspoon boot SUCCESSFUL."
        own = proof.lines_since(f"{old}\n{new}", "2026-12-25 02:19:03")
        self.assertEqual(own, new)
        self.assertEqual(proof.permission_state(own), "silent")


class Identity(unittest.TestCase):
    """The throwaway key and certificate both applications are signed with."""

    def test_the_key_pair_and_the_certificate_are_usable(self):
        with tempfile.TemporaryDirectory() as folder:
            identity = Path(folder) / "identity"
            proof.create_identity(identity)
            for half in ("sparkle-private-key", "sparkle-public-key"):
                self.assertEqual(len(base64.b64decode((identity / half).read_text())), 32)
            password = (identity / "certificate-password").read_text()
            opened = subprocess.run(
                [
                    "openssl", "pkcs12", "-in", str(identity / "certificate.p12"),
                    "-passin", f"pass:{password}", "-nokeys",
                ],
                capture_output=True,
                check=False,
                text=True,
            )  # fmt: skip
            self.assertIn(proof.CERTIFICATE_NAME, opened.stdout + opened.stderr)
            self.assertIn(b"ENCRYPTED", (identity / "certificate.key").read_bytes())


if __name__ == "__main__":
    unittest.main()
