# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_cask_mutation_test.py
"""Pin the owned Brew prefix, fixture bundle, cask and installed state.

Homebrew, codesign and node are recording fakes.
"""

import unittest
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import sys
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, Scripted

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

ZIP = probe.BUNDLE + ".zip"
XZ = probe.BUNDLE + ".tar.xz"


class BrewTests(Temporary):
    def test_invocation_rechecks_apps_and_uses_the_brew_policy(self):
        children = Scripted(self.root)
        order = []
        with mock.patch.object(
            probe, "refuse_foreign_running_apps", lambda: order.append(len(children.calls))
        ):
            probe.invoke_brew(children, ["brew"])
            probe.invoke_brew(children, ["brew"], check=False)
        self.assertEqual(order, [0, 1])
        self.assertEqual(
            [o for _, o in children.calls],
            [{"confined": True, "check": c, "policy": "sandbox-brew.sb"} for c in (True, False)],
        )

    def admit(self, **faults):
        root = self.root / "r"
        shutil.rmtree(root, ignore_errors=True)
        host = self.root / "host"
        (host / "Library/Homebrew").mkdir(parents=True, exist_ok=True)
        source = self.root / "brew"
        source.write_text("entry")
        for name in ("apps", "cache", "temp", "home"):
            (root / name).mkdir(parents=True)
        prefix = root / "prefix"

        def answer(arguments, options):
            if arguments[1:2] == ["ruby"]:
                (prefix / "ruby").write_text("")
                paths = {
                    "prefix": prefix,
                    "repository": prefix,
                    "library": prefix / "Library",
                    "caskroom": prefix / "Caskroom",
                    "appdir": root / "apps",
                    "cache": root / "cache",
                    "temp": root / "temp",
                    "home": root / "home",
                    "tap": prefix / "Library/Taps/ergopti/homebrew-acceptance",
                    "ruby": prefix / "ruby",
                }
                paths = {k: str(v) for k, v in paths.items()} | {"download_concurrency": 2}
                paths.update(faults.get("paths", {}))
                return 0, json.dumps(paths), ""
            if arguments[1:] == ["--prefix"]:
                return 0, faults.get("prefix", str(prefix) + "\n"), ""
            if arguments[1:] == ["--version"]:
                return 0, faults.get("version", "Homebrew 7\n"), ""
            return 0, "", ""

        children = Scripted(root, answer)
        return children, probe.admit_brew(children, source, host), prefix, host

    def test_an_owned_prefix_is_admitted(self):
        children, (brew, tap, facts), prefix, host = self.admit()
        self.assertEqual(brew, prefix / "bin/brew")
        self.assertEqual(tap, prefix / "Library/Taps/ergopti/homebrew-acceptance")
        self.assertEqual(
            (facts["version"], facts["entrypoint_sha256"]),
            ("Homebrew 7", hashlib.sha256(b"entry").hexdigest()),
        )
        self.assertEqual(os.readlink(prefix / "Library/Homebrew"), str(host / "Library/Homebrew"))
        self.assertEqual(children.environment["PATH"], str(prefix / "bin") + ":/base")
        for name in ("Caskroom", "Cellar", "Library/Taps/homebrew/homebrew-core"):
            self.assertTrue((prefix / name).is_dir(), name)
        self.assertTrue(all(options == {"confined": True} for _, options in children.calls))
        commands = [a for a, _ in children.calls]
        self.assertEqual(
            commands[0],
            [
                "/usr/bin/git",
                "clone",
                "--shared",
                "--no-checkout",
                "--no-hardlinks",
                str(host),
                str(prefix),
            ],
        )
        core = str(prefix / "Library/Taps/homebrew/homebrew-core")
        self.assertEqual(
            commands[-4:],
            [
                ["/usr/bin/git", "-C", str(tap), "init"],
                ["/usr/bin/git", "-C", core, "init"],
                ["/usr/bin/git", "-C", str(tap), "config", "user.name", "Owned acceptance"],
                [
                    "/usr/bin/git",
                    "-C",
                    str(tap),
                    "config",
                    "user.email",
                    "acceptance@example.invalid",
                ],
            ],
        )

    def test_foreign_namespaces_are_refused(self):
        for faults, reason in (
            ({"paths": {"download_concurrency": 1}}, "concurrency"),
            ({"paths": {"cache": "/elsewhere"}}, "Brew cache is not"),
            ({"paths": {"ruby": "/no/ruby"}}, "Ruby runtime"),
            ({"prefix": "/other\n"}, "--prefix disagrees"),
            ({"version": "Homebrew \n"}, "version is absent"),
            ({"version": "Linuxbrew 7\n"}, "version is absent"),
        ):
            with self.subTest(faults=faults):
                self.refuses(reason, self.admit, **faults)


class BundleTests(Temporary):
    def test_signed_fixture_bundle(self):
        children = Scripted(self.root)
        real = shutil.copyfile
        (self.root / "true").write_bytes(b"macho")
        with mock.patch.object(probe.shutil, "copyfile", lambda s, d: real(self.root / "true", d)):
            app = probe.signed_bundle(children, "9.9")
        self.assertEqual(app, self.root / f"source-9.9/{probe.BUNDLE}")
        plist = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        self.assertEqual(
            plist,
            {
                "CFBundleIdentifier": "com.ergopti.brew-private-fixture",
                "CFBundleName": "Owned Brew acceptance fixture",
                "CFBundleExecutable": "OwnedFixture",
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "9.9",
                "CFBundleVersion": "9.9",
                "LSMinimumSystemVersion": "11.0",
            },
        )
        self.assertEqual(probe.file_mode(app / "Contents/MacOS/OwnedFixture"), 0o755)
        self.assertEqual(os.readlink(app / "Contents/Resources/owned-link"), probe.RESOURCE_NAME)
        self.assertEqual(
            (app / "Contents/Resources" / probe.RESOURCE_NAME).read_bytes(), probe.RESOURCE
        )
        self.assertEqual(
            [a for a, _ in children.calls],
            [
                ["/usr/bin/codesign", "--force", "--sign", "-", str(app)],
                ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)],
            ],
        )

    def test_both_production_archives_are_required(self):
        app = self.root / "built" / probe.BUNDLE
        app.parent.mkdir()
        for produced in ((ZIP, XZ), (ZIP,), (XZ,)):
            shutil.rmtree(app.parent / "archives", ignore_errors=True)

            def answer(arguments, options):
                for name in produced:
                    (Path(arguments[-1]) / name).write_text("")
                return 0, "", ""

            children = Scripted(self.root, answer)
            with mock.patch.object(probe.shutil, "which", return_value="/n/node"):
                if len(produced) == 2:
                    self.assertEqual(
                        probe.archives(children, Path("/repo"), app), app.parent / "archives"
                    )
                    self.assertEqual(
                        children.calls[0][0],
                        [
                            "/n/node",
                            "/repo/"
                            + rel("tools.build", "macos/release/macos-release-archives.cjs"),
                            str(app),
                            str(app.parent / "archives"),
                        ],
                    )
                else:
                    self.refuses(
                        "archive output is missing", probe.archives, children, Path("/repo"), app
                    )

    def render(self, text, archive_name=ZIP, checksum=None):
        tap = self.root / "tap"
        tap.mkdir(exist_ok=True)
        archive = self.root / archive_name
        archive.write_bytes(b"data")

        def answer(arguments, options):
            if arguments[0] == "/n":
                (tap / "c.rb").write_text(text)
                return 0, str(tap / "c.rb") + "\n", ""
            return 0, "", ""

        children = Scripted(self.root, answer)
        with mock.patch.object(probe.shutil, "which", return_value="/n"):
            return (
                children,
                tap,
                probe.render_cask(children, Path("/repo"), tap, "3", archive, checksum),
            )

    def cask(self, checksum, fmt="zip"):
        return (
            f'  sha256 "{checksum}"\n'
            f'  url "https://github.com/adrienm7/ergopti/releases/download/v#{{version}}/{probe.BUNDLE}.{fmt}"\n'
            f'  app "{probe.BUNDLE}"\n'
        )

    def test_generated_cask_is_verified_then_committed(self):
        real = hashlib.sha256(b"data").hexdigest()
        children, tap, file = self.render(self.cask(real))
        self.assertEqual(file, tap / "c.rb")
        first = children.calls[0][0]
        self.assertEqual(
            first[2:],
            [
                "/repo/" + rel("tools.build", "macos/release/homebrew-cask.cjs"),
                "v3",
                real,
                ZIP,
                str(tap),
            ],
        )
        self.assertIn("owner.renderCask(", Path(first[1]).read_text())
        self.assertEqual(
            [a for a, _ in children.calls[1:]],
            [
                ["/usr/bin/git", "-C", str(tap), "add", "--", "c.rb"],
                ["/usr/bin/git", "-C", str(tap), "commit", "-m", "Owned native fixture 3"],
            ],
        )
        self.render(self.cask("abc"), checksum="abc")
        self.render(self.cask(real, "tar.xz"), XZ)
        for text in (
            self.cask("0"),
            self.cask(real, "tar.xz"),
            self.cask(real).replace('app "', 'bin "'),
        ):
            self.refuses("checksum|origin", self.render, text)

    def installed(self, version="2", mode=0o755):
        root = self.root / "i"
        shutil.rmtree(root, ignore_errors=True)
        app = root / "apps" / Path(probe.BUNDLE)
        (app / "Contents/Resources").mkdir(parents=True)
        (app / "Contents/MacOS").mkdir()
        (app / "Contents/Info.plist").write_bytes(
            plistlib.dumps({"CFBundleShortVersionString": version})
        )
        (app / "Contents/Resources" / probe.RESOURCE_NAME).write_bytes(probe.RESOURCE)
        (app / "Contents/Resources/owned-link").symlink_to(probe.RESOURCE_NAME)
        (app / "Contents/MacOS/OwnedFixture").write_text("x")
        (app / "Contents/MacOS/OwnedFixture").chmod(mode)
        source = root / "source.app"
        shutil.copytree(app, source, symlinks=True)
        receipt = root / "prefix/Caskroom/c/.metadata/2/t/Casks"
        receipt.mkdir(parents=True)
        (receipt / "c.json").write_text("{}")
        (root / "prefix/Caskroom/c/2").mkdir()
        return root, app, source

    def verify(self, root, source):
        children = Scripted(root)
        return children, probe.verify_installed(children, "2", source, "c")

    def test_installed_state_is_verified(self):
        root, app, source = self.installed()
        children, state = self.verify(root, source)
        self.assertEqual(state["version"], "2")
        self.assertEqual(state["bundle"], probe.tree_receipt(app))
        self.assertEqual(state["caskroom"], probe.tree_receipt(root / "prefix/Caskroom/c"))
        self.assertEqual(
            children.calls,
            [
                (
                    ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)],
                    {"confined": True},
                )
            ],
        )

    def test_every_installed_difference_is_refused(self):
        def case(reason, mutate, **options):
            root, app, source = self.installed(**options)
            mutate(root, app, source)
            self.refuses(reason, self.verify, root, source)

        case("version differs", lambda *a: None, version="3")
        case("mode changed", lambda *a: None, mode=0o700)
        case("mode changed", lambda r, a, s: (s / "Contents/MacOS/OwnedFixture").chmod(0o700))
        case(
            "resource bytes",
            lambda r, a, s: (a / "Contents/Resources" / probe.RESOURCE_NAME).write_text("no"),
        )

        def relink(root, app, source):
            (app / "Contents/Resources/owned-link").unlink()
            (app / "Contents/Resources/owned-link").symlink_to("x")

        case("symlink changed", relink)
        case("signed source", lambda r, a, s: (a / "extra").write_text(""))
        case("lacks expected version", lambda r, a, s: (r / "prefix/Caskroom/c/2").rmdir())
        case("receipt is absent", lambda r, a, s: shutil.rmtree(r / "prefix/Caskroom/c/.metadata"))

        def linked(root, app, source):
            app.rename(root / "moved")
            app.symlink_to(root / "moved")

        case("did not install", linked)
        case("did not install", lambda r, a, s: shutil.rmtree(a))

    def test_caskfile_receipts(self):
        room = self.root / "token"
        meta = room / ".metadata/2"
        for stamp, names in (("b", ["token.rb"]), ("a", ["token.json", "token.rb", "other.json"])):
            (meta / stamp / "Casks").mkdir(parents=True)
            for name in names:
                (meta / stamp / "Casks" / name).write_text("")
        (meta / "c").write_text("")
        (meta / "d").symlink_to(meta / "a")
        (meta / "e/Casks").mkdir(parents=True)
        (meta / "e/Casks/token.json").symlink_to(meta / "a/Casks/token.json")
        self.assertEqual(
            probe.installed_caskfiles(room, "2"),
            [meta / "a/Casks/token.json", meta / "a/Casks/token.rb", meta / "b/Casks/token.rb"],
        )
        self.assertEqual(probe.installed_caskfiles(room, "3"), [])

    def test_host_receipt(self):
        source = self.root / "brew"
        source.write_text("s")
        host, prefix = self.root / "host", self.root / "prefix"
        for folder in (host / "Library/Homebrew", host / "Caskroom", prefix):
            folder.mkdir(parents=True)
        (prefix / "b").write_text("")
        (prefix / "a").write_text("")
        self.assertEqual(
            probe.host_receipt(source, host, prefix),
            {
                "entrypoint": hashlib.sha256(b"s").hexdigest(),
                "library": {},
                "taps": None,
                "caskrooms": {str(host / "Caskroom"): {}, str(prefix / "Caskroom"): None},
                "prefix_entries": ["a", "b"],
            },
        )


if __name__ == "__main__":
    unittest.main()
