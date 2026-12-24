#!/usr/bin/env python3
# tools/diagnostics/macos_update_proof_test.py
"""Check the decisions of macos_update_proof.py on any host, without a Mac."""

import base64
import subprocess
import tempfile
import unittest
from pathlib import Path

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
    "previous_retired": True,
}


def release(tag, prerelease=False, draft=False, assets=proof.ARCHIVES):
    """Return one release as GitHub's API describes it."""
    return {
        "tag_name": tag,
        "prerelease": prerelease,
        "draft": draft,
        "assets": [{"name": name} for name in assets],
    }


class ReleaseChoice(unittest.TestCase):
    """Which published releases the proof starts from."""

    def tags(self, releases, excluded=None):
        return [entry["tag"] for entry in proof.choose_releases(releases, excluded)]

    def test_the_oldest_the_last_stable_and_the_last_prerelease_are_chosen(self):
        releases = [
            release("v1.2.1-dev.7", prerelease=True),
            release("v1.2.1-dev.6", prerelease=True),
            release("v1.2.0"),
            release(proof.OLDEST_TAG),
        ]
        self.assertEqual(self.tags(releases), [proof.OLDEST_TAG, "v1.2.0", "v1.2.1-dev.7"])

    def test_the_release_being_published_and_drafts_are_skipped(self):
        releases = [
            release("v1.3.0"),
            release("v1.2.9", draft=True),
            release("v1.2.0"),
            release(proof.OLDEST_TAG),
        ]
        self.assertEqual(self.tags(releases, "v1.3.0"), [proof.OLDEST_TAG, "v1.2.0"])

    def test_a_release_with_only_the_former_name_uses_it(self):
        chosen = proof.choose_releases([release(proof.OLDEST_TAG, assets=proof.ARCHIVES[1:])])
        self.assertEqual(chosen, [{"tag": proof.OLDEST_TAG, "archive": proof.ARCHIVES[1]}])

    def test_a_missing_oldest_release_is_an_error(self):
        with self.assertRaises(RuntimeError):
            proof.choose_releases([release("v1.2.0")])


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
            "previous_retired": False,
        }.items():
            with self.subTest(name):
                self.assertEqual(len(proof.judge({**GOOD, name: value})), 1)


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
