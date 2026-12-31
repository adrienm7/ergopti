#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_update_proof_mutation_test.py
"""Pin every command, verdict line and file of the published-update proof.

security, codesign, ditto, defaults, openssl, node, ps and the launcher are
fakes; /Applications and HOME are temporary folders and time is scripted.
"""

import base64
import hashlib
import importlib.util
import json
import os
import plistlib
import sys
import tempfile
import unittest
import urllib.request
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
APP = PRODUCTS["app.file_stem"]

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(DIAGNOSTICS.parent / "lib" / "_generated"))
SPEC = importlib.util.spec_from_file_location(
    "macos_update_proof", DIAGNOSTICS / "macos/update/macos_update_proof.py"
)
proof = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(proof)

ROOT = DIAGNOSTICS.parents[1]


def done(code=0, stdout="", stderr=""):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


class Temporary(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()


class Constants(unittest.TestCase):
    def test_declared_names_and_deadlines(self):
        self.assertEqual(proof.CURRENT_BUNDLE, f"{APP}.app")
        self.assertEqual(proof.APPLICATIONS, Path("/Applications"))
        self.assertEqual(proof.CURRENT_APP, Path(f"/Applications/{APP}.app"))
        self.assertEqual(proof.ARCHIVES, (f"{APP}.app.zip", proof.FORMER_BUNDLE + ".zip"))
        self.assertEqual(proof.PREVIOUS_SUFFIX, ".previous")
        self.assertEqual(proof.UPDATE_COMMAND, "{scheme}://updater/check")
        self.assertEqual(proof.CONFIRMATIONS, (1, 2))
        self.assertEqual((proof.NEW_VERSION, proof.NEW_BUILD), ("99.0.0", "999999"))
        self.assertEqual(proof.PREFERENCE_KEY, "ergopti.update_proof")
        self.assertEqual(proof.CERTIFICATE_NAME, f"{APP} update proof (throwaway)")
        self.assertEqual(
            (proof.UPDATE_SECONDS, proof.RETIREMENT_SECONDS, proof.POLL_SECONDS), (300, 150, 1)
        )
        self.assertEqual(proof.PERMISSION_SECONDS, 60)
        self.assertEqual(proof.PERMISSION_GRANTED, "The accessibility permission reads granted.")
        self.assertEqual(
            proof.PERMISSION_ASKED,
            ("Onboarding wizard opened.", "Waiting for the Accessibility permission"),
        )


class Commands(Temporary):
    def test_command_returns_output_or_names_the_tool(self):
        with mock.patch.object(proof.subprocess, "run", return_value=done(stdout="o")) as run:
            self.assertEqual(proof.command("a", "b", environment={"E": "1"}), "o")
        run.assert_called_once_with(
            ("a", "b"), capture_output=True, text=True, env={"E": "1"}, check=False
        )
        with mock.patch.object(proof.subprocess, "run", return_value=done(3, stderr=" bad \n")):
            with self.assertRaisesRegex(RuntimeError, r"^a failed \(3\): bad$"):
                proof.command("a")

    def test_identity_files_and_openssl_invocations(self):
        identity = self.root / "deep/identity"
        calls = []

        def command(*arguments, environment=None):
            calls.append((arguments, environment))
            if arguments[0] == "node":
                return json.dumps({"seed": "SEED", "public": "PUBLIC"})
            if "-export" in arguments:
                Path(arguments[-1]).write_bytes(b"p12")
            return ""

        with mock.patch.object(proof, "command", command):
            proof.create_identity(identity)
        self.assertEqual(identity.stat().st_mode & 0o777, 0o700)

        def read(name):
            return (identity / name).read_text()

        self.assertEqual(read("sparkle-private-key"), "SEED")
        self.assertEqual(read("sparkle-public-key"), "PUBLIC")
        password = read("certificate-password")
        self.assertRegex(password, "^[0-9a-f]{32}$")
        self.assertEqual(read("certificate-base64"), base64.b64encode(b"p12").decode())
        self.assertEqual(
            read("certificate.cnf"),
            (
                f"[ req ]\ndistinguished_name = subject\nprompt = no\nx509_extensions = signing\n[ subject ]\nCN = {APP} update proof (throwaway)\n[ signing ]\nbasicConstraints = critical, CA:false\nkeyUsage = critical, digitalSignature\nextendedKeyUsage = critical, codeSigning\n"
            ),
        )
        (node, request, export) = calls
        self.assertEqual(node[0][:2], ("node", "-e"))
        self.assertIsNone(node[1])
        key, certificate = str(identity / "certificate.key"), str(identity / "certificate.pem")
        self.assertEqual(
            request[0],
            (
                "openssl", "req", "-x509", "-newkey", "rsa:3072", "-sha256", "-days", "2",
                "-config", str(identity / "certificate.cnf"), "-keyout", key,
                "-passout", "env:PROOF_PASSWORD", "-out", certificate,
            ),
        )  # fmt: skip
        self.assertEqual(
            export[0],
            (
                "openssl", "pkcs12", "-export", "-keypbe", "PBE-SHA1-3DES", "-certpbe",
                "PBE-SHA1-3DES", "-macalg", "sha1", "-name", f"{APP} update proof (throwaway)",
                "-inkey", key, "-passin", "env:PROOF_PASSWORD", "-in", certificate,
                "-passout", "env:PROOF_PASSWORD", "-out", str(identity / "certificate.p12"),
            ),
        )  # fmt: skip
        for call in (request, export):
            self.assertEqual(call[1]["PROOF_PASSWORD"], password)
            self.assertEqual(call[1]["PATH"], os.environ["PATH"])

    def test_build_environment_carries_the_throwaway_identity(self):
        for name in ("sparkle-public-key", "certificate-base64", "certificate-password"):
            (self.root / name).write_text(name)
        inherited = {"GITHUB_REPOSITORY": "o/r", "KEEP": "1"}
        self.assertEqual(
            proof.build_environment(self.root, "abc", inherited),
            {
                **inherited,
                "ERGOPTI_BUILD_COMMIT": "abc",
                "ERGOPTI_VERSION": "99.0.0",
                "ERGOPTI_BUILD": "999999",
                "ERGOPTI_CHANNEL": "main",
                "ERGOPTI_RELEASE": "false",
                "GH_OWNER": "o",
                "GH_REPO": "r",
                "SPARKLE_PUBLIC_KEY": "sparkle-public-key",
                "MACOS_SIGNING_CERTIFICATE_BASE64": "certificate-base64",
                "MACOS_SIGNING_CERTIFICATE_PASSWORD": "certificate-password",
            },
        )

    def test_build_compiles_then_archives(self):
        calls = []
        with (
            mock.patch.object(proof, "create_identity", lambda path: calls.append(path)),
            mock.patch.object(
                proof, "command", lambda *a: calls.append(a) or ("abc\n" if "git" in a else "")
            ),
            mock.patch.object(proof, "build_environment", lambda *a: calls.append(a) or {"E": "1"}),
            mock.patch.object(proof.subprocess, "run") as run,
        ):
            proof.build_new_application(self.root)
        run.assert_called_once_with(
            ["/bin/bash", str(ROOT / rel("tools.build", "macos/build_macos_app.sh"))],
            cwd=ROOT,
            env={"E": "1"},
            check=True,
        )
        identity = self.root / "identity"
        self.assertEqual(
            calls,
            [
                identity,
                ("git", "-C", str(ROOT), "rev-parse", "HEAD"),
                (identity, "abc", os.environ),
                (
                    "ditto", "-c", "-k", "--keepParent", str(ROOT / f"build/macos/{APP}.app"),
                    str(self.root / f"{APP}.app.zip"),
                ),
            ],
        )  # fmt: skip


class Keychain(Temporary):
    def test_lives_only_while_open_and_restores_the_search_list(self):
        (self.root / "certificate-password").write_text("pw")
        calls = []
        found = "  1) " + "AB" * 20 + ' "x"\n'

        def command(*arguments):
            calls.append(arguments)
            if arguments[1] == "list-keychains" and "-s" not in arguments:
                return '    "/a.keychain"\n    "/b.keychain"\n'
            return found if arguments[1] == "find-identity" else ""

        with mock.patch.object(proof, "command", command):
            with proof.SigningKeychain(self.root) as keychain:
                folder, path = keychain.folder, str(keychain.path)
                self.assertTrue(folder.name.startswith("ergopti-update-proof-"))
                self.assertEqual(keychain.path, folder / "signing.keychain-db")
                self.assertEqual(keychain.certificate, "AB" * 20)
                opened = list(calls)
                calls.clear()
                keychain.seal(Path("/app"))
                sealed = calls.pop()
        self.assertFalse(folder.exists())
        password = opened[0][3]
        self.assertRegex(password, "^[0-9a-f]{32}$")
        listing = ("security", "list-keychains", "-d", "user")
        self.assertEqual(
            opened,
            [
                ("security", "create-keychain", "-p", password, path),
                ("security", "set-keychain-settings", "-lut", "3600", path),
                ("security", "unlock-keychain", "-p", password, path),
                listing,
                (*listing, "-s", path, "/a.keychain", "/b.keychain"),
                (
                    "security", "import", str(self.root / "certificate.p12"), "-k", path,
                    "-f", "pkcs12", "-P", "pw", "-T", "/usr/bin/codesign",
                ),
                (
                    "security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:",
                    "-s", "-k", password, path,
                ),
                ("security", "find-identity", "-p", "codesigning", path),
            ],
        )  # fmt: skip
        self.assertEqual(
            sealed,
            (
                "codesign", "--force", "--sign", "AB" * 20, "--keychain", path, "--timestamp=none",
                "--preserve-metadata=identifier,entitlements", "/app",
            ),
        )  # fmt: skip
        self.assertEqual(
            calls,
            [
                (*listing, "-s", "/a.keychain", "/b.keychain"),
                ("security", "delete-keychain", path),
            ],
        )


class Feed(Temporary):
    def test_info_is_read_from_the_bundle(self):
        (self.root / "Contents").mkdir()
        (self.root / "Contents/Info.plist").write_bytes(plistlib.dumps({"a": 1}))
        self.assertEqual(proof.read_info(self.root), {"a": 1})

    def test_local_plist_allows_only_local_networking(self):
        self.assertEqual(
            proof.point_to_local_feed({"k": 1}, "key", "feed"),
            {
                "k": 1,
                "SUPublicEDKey": "key",
                "SUFeedURL": "feed",
                "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},
            },
        )

    def test_exactly_one_download(self):
        one = 'url="https://h/a/App.zip"'
        for feed, count in (("", 0), (one + " " + one, 2)):
            with self.assertRaisesRegex(
                RuntimeError, f"^The feed names {count} downloads instead of one.$"
            ):
                proof.local_feed(feed, "x")

    def test_feed_is_built_by_the_release_tools(self):
        app, identity, folder = self.root / "New.app", self.root / "id", self.root / "feed"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents/Info.plist").write_bytes(
            plistlib.dumps({"CFBundleShortVersionString": "9.9", "CFBundleVersion": "7"})
        )
        folder.mkdir()
        calls = []

        def command(*arguments, environment=None):
            calls.append((arguments, environment))
            if arguments[2] == "appcast":
                (folder / "appcast.xml").write_text("FEED")
            return ""

        with (
            mock.patch.object(proof, "command", command),
            mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "o/r"}),
        ):
            self.assertEqual(proof.build_feed(app, identity, Path("/sign"), folder), "FEED")
        tool = str(ROOT / rel("tools.build", "macos/release/macos-release-aliases.cjs"))
        self.assertEqual(
            [c[0] for c in calls],
            [
                ("node", tool, "archive", str(app), str(folder)),
                ("node", tool, "sign", str(folder), "/sign", str(identity / "sparkle-private-key")),
                ("node", tool, "appcast"),
            ],
        )
        environment = calls[2][1]
        expected = {
            "ERGOPTI_VERSION": "9.9",
            "ERGOPTI_BUILD": "7",
            "ERGOPTI_CHANNEL": "main",
            "ARCHIVE_DIR": str(folder),
            "GH_OWNER": "o",
            "GH_REPO": "r",
            "OUTPUT_PATH": str(folder / "appcast.xml"),
        }
        self.assertEqual({k: environment[k] for k in expected}, expected)
        self.assertEqual(environment["PATH"], os.environ["PATH"])

    def test_server_is_local_and_records_requests(self):
        (self.root / "f.txt").write_text("body")
        server, asked = proof.serve(self.root)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.assertEqual(server.server_address[0], "127.0.0.1")
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(f"http://127.0.0.1:{server.server_port}/f.txt", timeout=10) as reply:
            self.assertEqual(reply.read(), b"body")
        self.assertEqual(asked, ["/f.txt"])


class Observation(Temporary):
    def test_running_matches_the_exact_executable(self):
        table = " 3 /a/b c\n4 /a/bc\n5\n 6 /a/b c\n"
        with mock.patch.object(proof.subprocess, "run", return_value=done(stdout=table)) as run:
            self.assertEqual(proof.running(Path("/a/b c")), [3, 6])
        run.assert_called_once_with(
            ["ps", "-axo", "pid=,comm="], capture_output=True, text=True, check=False
        )

    def test_certificate_is_the_leaf_digest(self):
        calls = []

        def command(*arguments):
            calls.append(arguments)
            (self.root / "leaf0").write_bytes(b"cert")

        with mock.patch.object(proof, "command", command):
            digest = proof.certificate_of(Path("/app"), self.root)
        self.assertEqual(digest, hashlib.sha1(b"cert").hexdigest().upper())
        self.assertEqual(
            calls,
            [("codesign", "-d", f"--extract-certificates={self.root / 'leaf'}", "/app")],
        )

    def test_each_verdict_line(self):
        good = {
            "pressed": ["a"],
            "installed_build": "9",
            "expected_build": "9",
            "applications": [f"{APP}.app"],
            "signature": "intact",
            "certificate": "A",
            "expected_certificate": "A",
            "launcher_runs": True,
            "engine_runs": True,
            "preference": "p",
            "expected_preference": "p",
            "permission": "granted",
            "previous_retired": True,
        }
        self.assertEqual(proof.judge(good), [])
        self.assertEqual(proof.judge({**good, "permission": "asked"}), [])
        for change, line in (
            ({"pressed": ["a"] * 3}, "the published launcher asked 3 times"),
            ({"installed_build": "8"}, "the installed build is 8, not 9"),
            ({"applications": []}, "these copies remain in /Applications: []"),
            ({"signature": "broken"}, "the installed signature is not intact: broken"),
            ({"certificate": "B"}, "the installed application is signed by another certificate"),
            ({"launcher_runs": False}, "the new launcher does not run"),
            ({"engine_runs": False}, "the new engine does not run"),
            ({"preference": ""}, "a preference of the former application was lost"),
            (
                {"permission": "silent"},
                "the new application neither has the Accessibility permission nor asks",
            ),
            (
                {"previous_retired": False},
                "the older copy left beside the application did not go to the Trash",
            ),
        ):
            self.assertEqual(proof.judge({**good, **change}), [line])

    def test_the_permission_is_granted_asked_or_silent(self):
        granted, asked = proof.PERMISSION_GRANTED, proof.PERMISSION_ASKED
        for log, state in (
            ("", "silent"),
            ("Boot done.", "silent"),
            (asked[0], "asked"),
            (asked[1], "asked"),
            (f"{asked[0]}\n{granted}", "granted"),
        ):
            self.assertEqual(proof.permission_state(log), state, log)

    def test_waiting_polls_until_the_deadline(self):
        now, naps = [10.0], []

        def sleep(seconds):
            naps.append(seconds)
            now[0] += seconds

        clock = SimpleNamespace(monotonic=lambda: now[0], sleep=sleep)
        with mock.patch.object(proof, "time", clock):
            answers = iter([False, False, True])
            self.assertIs(proof.wait_for(lambda: next(answers), 5), True)
            self.assertEqual(naps, [1, 1])
            naps.clear()
            self.assertIs(proof.wait_for(lambda: [], 2), False)
            self.assertEqual(naps, [1, 1])
            naps.clear()
            self.assertIs(proof.wait_for(lambda: 1, 0), True)
            self.assertEqual(naps, [])

    def test_launcher_logs_of_both_names(self):
        for name in (f"{APP}/launcher.log", "ErgoptOld/launcher-2.log", "Other/launcher.log",
                     f"{APP}/driver.log"):  # fmt: skip
            path = self.root / "Library/Logs" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(name.encode() + b"\xff")
        with mock.patch.dict(os.environ, {"HOME": str(self.root)}):
            logs = proof.launcher_logs()
            text = proof.log_text()
        self.assertEqual(
            [str(p.relative_to(self.root / "Library/Logs")) for p in logs],
            ["ErgoptOld/launcher-2.log", f"{APP}/launcher.log"],
        )
        self.assertEqual(text, f"ErgoptOld/launcher-2.log�\n{APP}/launcher.log�")

    def test_button_library_is_universal(self):
        with mock.patch.object(proof, "command") as command:
            self.assertEqual(proof.build_button_library(self.root), self.root / "buttons.dylib")
        command.assert_called_once_with(
            "xcrun", "clang", "-dynamiclib", "-fobjc-arc", "-arch", "arm64", "-arch", "x86_64",
            "-framework", "AppKit", "-Wall", "-Werror", "-o", str(self.root / "buttons.dylib"),
            str(DIAGNOSTICS / "macos/update/macos_update_proof_buttons.m"),
        )  # fmt: skip


if __name__ == "__main__":
    unittest.main()
