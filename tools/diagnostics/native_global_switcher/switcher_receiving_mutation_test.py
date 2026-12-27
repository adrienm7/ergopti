# tools/diagnostics/native_global_switcher/switcher_receiving_mutation_test.py
"""Source pins, receipt decoding and the gates before any native allocation."""

import contextlib
import hashlib
import io
import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_native_probe as subject


class Base(unittest.TestCase):
    def folder(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Path(directory.name).resolve()


class Pins(Base):
    def test_digest_and_pin_describe_the_exact_file(self):
        path = self.folder() / "f"
        path.write_bytes(b"bytes")
        expected = hashlib.sha256(b"bytes").hexdigest()
        self.assertEqual(subject.digest(str(path)), expected)
        info = path.stat()
        self.assertEqual(
            subject.file_pin(str(path)),
            {"path": str(path), "dev": info.st_dev, "ino": info.st_ino, "sha256": expected},
        )

    def test_a_replaced_file_is_refused_while_captured(self):
        path = self.folder() / "f"
        path.write_bytes(b"")
        real = Path.stat
        for field in (1, 2):
            seen = []

            def stat(name, *arguments, field=field, seen=seen, **options):
                current = real(name, *arguments, **options)
                if name != path or options:
                    return current
                seen.append(1)
                if len(seen) < 2:
                    return current
                values = list(current)
                values[field] += 1
                return subject.os.stat_result(values)

            with mock.patch.object(Path, "stat", stat):
                with self.assertRaisesRegex(RuntimeError, "Source identity changed"):
                    subject.file_pin(path)

    def test_current_pins_notice_any_change_or_loss(self):
        base = self.folder()
        (base / "a").write_bytes(b"1")
        (base / "b").write_bytes(b"2")
        pins = [subject.file_pin(base / "a"), subject.file_pin(base / "b")]
        self.assertIs(subject.pins_current(pins), True)
        self.assertIs(subject.pins_current([]), True)
        (base / "b").write_bytes(b"3")
        self.assertIs(subject.pins_current(pins), False)
        (base / "b").unlink()
        self.assertIs(subject.pins_current(pins), False)

    def test_only_the_pinned_bytes_execute(self):
        path = self.folder() / "m.py"
        path.write_bytes(b"NAME = __name__\nFILE = __file__\n")
        with mock.patch.dict(subject.DEPENDENCIES, {"ownership": subject.digest(path)}):
            module = subject.pinned_module(str(path), "ownership")
            self.assertEqual((module.NAME, module.FILE), ("global_switcher_ownership", str(path)))
            path.write_bytes(b"raise SystemExit\n")
            with self.assertRaisesRegex(RuntimeError, "source pin differs"):
                subject.pinned_module(path, "ownership")


class Receipts(Base):
    def read(self, raw):
        path = self.folder() / "r.json"
        path.write_bytes(raw)
        return subject.read_receipt(path)

    def test_bounded_unambiguous_json_only(self):
        limit = 32768
        self.assertEqual(self.read(b'{"a": 1}'), {"a": 1})
        self.assertEqual(self.read(b'"' + b"x" * (limit - 2) + b'"'), "x" * (limit - 2))
        self.assertIsNone(self.read(b'"' + b"x" * (limit - 1) + b'"'))
        for raw in (b"{", b"\xff", b'{"a":1,"a":2}'):
            self.assertIsNone(self.read(raw))
        self.assertIsNone(subject.read_receipt(self.folder() / "absent"))


class Gates(Base):
    REQUIRED = ["--owner-library", "o", "--inventory-library", "i"]

    def main(self, *extra, platform="linux", scratch=None):
        scratch = str(self.folder()) if scratch is None else scratch
        printed, errors = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(subject.sys, "platform", platform),
            mock.patch.dict(subject.os.environ, {"ERGOPTI_NATIVE_HS_METADATA_TOKEN": "t"}),
            contextlib.redirect_stdout(printed),
            contextlib.redirect_stderr(errors),
        ):
            try:
                status = subject.main([*self.REQUIRED, "--scratch", scratch, *extra])
            finally:
                self.assertNotIn("ERGOPTI_NATIVE_HS_METADATA_TOKEN", subject.os.environ)
                self.printed, self.errors = printed.getvalue(), errors.getvalue()
        return status

    def test_either_a_download_or_a_complete_pair(self):
        for extra in (
            (),
            ("--hammerspoon-app", "a"),
            ("--hammerspoon-archive", "z"),
            ("--download", "--hammerspoon-app", "a"),
            ("--download", "--hammerspoon-archive", "z"),
        ):
            with self.subTest(extra=extra), self.assertRaises(SystemExit) as leaving:
                self.main(*extra)
            self.assertEqual(leaving.exception.code, 2)
            self.assertIn("Choose official bootstrap or an archive/app pair", self.errors)
        for extra in (("--download",), ("--hammerspoon-app", "a", "--hammerspoon-archive", "z")):
            self.assertEqual(self.main(*extra), 77)

    def test_every_option_is_required(self):
        for missing in ("--owner-library", "--inventory-library", "--scratch"):
            argv = ["--download", "--owner-library", "o", "--inventory-library", "i"]
            argv += ["--scratch", "s"]
            index = argv.index(missing)
            del argv[index : index + 2]
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors), self.assertRaises(SystemExit):
                subject.main(argv)
            self.assertIn(missing, errors.getvalue())

    def test_other_systems_stay_unexecuted(self):
        self.assertEqual(self.main("--download"), 77)
        self.assertEqual(
            json.loads(self.printed),
            {
                "status": "unexecuted",
                "reason": "macos_required",
                "native_switcher_qualified": False,
            },
        )

    def test_the_fixture_directory_must_be_private_and_empty(self):
        for mode in (0o755, 0o770, 0o500):
            scratch = self.folder()
            scratch.chmod(mode)
            with self.assertRaisesRegex(RuntimeError, "must be private"):
                self.main("--download", platform="darwin", scratch=str(scratch))
            scratch.chmod(0o700)
        scratch = self.folder()
        (scratch / "left").write_bytes(b"")
        with self.assertRaisesRegex(RuntimeError, "must be empty"):
            self.main("--download", platform="darwin", scratch=str(scratch))

    def test_missing_native_ownership_is_reported_as_blocked(self):
        def refuse():
            raise OSError("no libproc")

        modules = {
            "ownership": SimpleNamespace(NativeProcessGroups=refuse),
            "inventory": SimpleNamespace(validate_metadata_token=lambda token: token),
        }
        with mock.patch.object(subject, "pinned_module", lambda path, kind: modules[kind]):
            self.assertEqual(self.main("--download", platform="darwin"), 77)
        self.assertEqual(
            json.loads(self.printed),
            {
                "status": "externally_blocked_native_ownership",
                "native_switcher_qualified": False,
            },
        )

    def test_the_script_exits_with_the_status(self):
        argv = ["x", "--download", "--scratch", "s", *self.REQUIRED]
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", "linux"),
            contextlib.redirect_stdout(io.StringIO()),
            self.assertRaises(SystemExit) as leaving,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(leaving.exception.code, 77)


if __name__ == "__main__":
    unittest.main()
