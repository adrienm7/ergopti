# tools/diagnostics/native_hs_program_providers/provider_bundle_mutation_test.py
"""The application bundle must equal its archive, byte for byte."""

import plistlib
import stat
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

import run_native as subject

IDENTIFIER = "org.hammerspoon.Hammerspoon"


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments):
        with self.assertRaises(ValueError) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), reason)

    def folder(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Path(directory.name).resolve()


class Bundle(Refusing):
    def build(self, version="1.1.1", identifier=IDENTIFIER, mode=0o755):
        """An app folder and the archive that describes it byte for byte."""
        base = self.folder()
        app = base / "Hammerspoon.app"
        (app / "Contents/MacOS").mkdir(parents=True)
        info = plistlib.dumps(
            {
                "CFBundleShortVersionString": version,
                "CFBundleIdentifier": identifier,
                "CFBundleExecutable": "Hammerspoon",
            }
        )
        members = {"Contents/Info.plist": info, "Contents/MacOS/Hammerspoon": b"binary"}
        for name, data in members.items():
            (app / name).write_bytes(data)
        (app / "Contents/MacOS/Hammerspoon").chmod(mode)
        (app / "link").symlink_to("Contents/Info.plist")
        (app / "folder-link").symlink_to("Contents")
        archive = base / "a.zip"
        with zipfile.ZipFile(archive, "w") as zipped:
            zipped.writestr("Hammerspoon.app/Contents/", b"")
            zipped.writestr("Other/ignored", b"x")
            for name, data in members.items():
                zipped.writestr("Hammerspoon.app/" + name, data)
            for name, target in (("link", "Contents/Info.plist"), ("folder-link", "Contents")):
                entry = zipfile.ZipInfo("Hammerspoon.app/" + name)
                entry.external_attr = (stat.S_IFLNK | 0o755) << 16
                zipped.writestr(entry, target)
        return app, archive

    def verify(self, app, archive):
        with mock.patch.object(subject, "owned_tool") as tool:
            result = subject.verify_bundle(app, archive, "native", "owner")
        self.tool = tool
        return result

    def test_admits_the_exact_signed_bundle(self):
        app, archive = self.build()
        self.assertEqual(
            self.verify(app, archive), (app / "Contents/MacOS/Hammerspoon", IDENTIFIER)
        )
        self.tool.assert_called_once_with(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], "native", "owner"
        )

    def test_refuses_any_drift(self):
        for reason, change in (
            ("bundle_file_drift", lambda a: (a / "Contents/Info.plist").write_bytes(b"x")),
            ("bundle_file_drift", lambda a: (a / "Contents/Info.plist").unlink()),
            ("bundle_symlink_drift", lambda a: (a / "link").unlink()),
            (
                "bundle_symlink_drift",
                lambda a: ((a / "link").unlink(), (a / "link").symlink_to("Contents")),
            ),
            ("bundle_inventory_drift", lambda a: (a / "extra").write_bytes(b"")),
            ("bundle_inventory_drift", lambda a: (a / "Contents/extra").symlink_to("MacOS")),
        ):
            app, archive = self.build()
            change(app)
            self.refuses(reason, self.verify, app, archive)

    def test_a_member_replaced_by_a_link_is_refused(self):
        app, archive = self.build()
        member = app / "Contents/MacOS/Hammerspoon"
        copy = self.folder() / "copy"
        copy.write_bytes(b"binary")
        copy.chmod(0o755)
        member.unlink()
        member.symlink_to(copy)
        self.refuses("bundle_file_drift", self.verify, app, archive)

    def test_refuses_an_empty_inventory_and_a_foreign_bundle(self):
        app, archive = self.build()
        with zipfile.ZipFile(archive, "w") as zipped:
            zipped.writestr("Other/file", b"x")
        self.refuses("bundle_inventory_empty", self.verify, app, archive)
        self.refuses("bundle_version_refused", self.verify, *self.build(version="1.1.0"))
        self.refuses("bundle_identity_refused", self.verify, *self.build(identifier="x"))
        self.refuses("bundle_executable_refused", self.verify, *self.build(mode=0o600))


if __name__ == "__main__":
    unittest.main()
