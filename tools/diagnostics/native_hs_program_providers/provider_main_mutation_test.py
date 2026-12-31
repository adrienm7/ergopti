# tools/diagnostics/native_hs_program_providers/provider_main_mutation_test.py
"""The provider probe's command: prerequisites, sources, preference and summary."""

import io
import json
import runpy
import signal
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

import run_native as subject

SHA = "a" * 40
# Stands for the macOS process owner the command loads from its source root.
OWNER = """
class OwnedProcessInterrupted(Exception):
    pass


class NativeProcessGroups:
    pass
"""
ASSET = {"size": 5, "digest": "sha256:" + "0" * 64, "browser_download_url": "https://x.invalid/a"}


class Command(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        for number in (signal.SIGTERM, signal.SIGINT):
            previous = signal.getsignal(number)
            self.addCleanup(signal.signal, number, previous)
        self.root = self.base / "source"
        (self.root / rel("tools", "diagnostics/macos/processes")).mkdir(parents=True)
        (self.root / rel("tools", "diagnostics/macos/processes/macos_owned_process.py")).write_text(
            OWNER
        )
        self.calls = []
        self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
        self.drift = {}
        self.width = 1
        self.platform = "darwin"
        self.version = (3, 13)

    def hashes(self, root, sha, paths=subject.PINS):
        self.calls.append(("hashes", root, sha, paths))
        count = sum(call[0] == "hashes" and call[3] == paths for call in self.calls)
        return {"paths": len(paths), "n": self.drift.get(paths, 1) if count > 1 else 1}

    def tool(self, arguments, native, ownership, accepted=(0,)):
        self.calls.append(("tool", arguments, accepted))
        self.ownership = ownership
        return self.preference.pop(0) if arguments[0] == "/usr/bin/defaults" else (b"", b"", 0)

    def case(self, *arguments):
        self.calls.append(("case", arguments))
        if self.fail_case:
            raise ValueError("case_refused")
        return {"scenario": arguments[0]}

    def main(self, *extra, token=None, fail_case=False):
        self.fail_case = fail_case
        output = self.base / "out"
        argv = ["x", "--source-root", str(self.root), "--source-sha", SHA, "--output", str(output)]
        graphics = SimpleNamespace(
            CGMainDisplayID=mock.Mock(return_value=7),
            CGDisplayPixelsWide=mock.Mock(side_effect=lambda display: self.width),
        )

        def trusted(folder, *, metadata_token):
            self.calls.append(("trusted", folder, metadata_token))
            return ASSET

        def bootstrap(phase, request, *, timeout):
            self.calls.append(("download", phase, request, timeout))
            return io.BytesIO(b"123456789")

        environment = {} if token is None else {subject.METADATA_TOKEN_ENV: token}
        printed = io.StringIO()
        self.graphics = graphics
        with (
            mock.patch.object(sys, "argv", argv + list(extra)),
            mock.patch.object(subject.sys, "platform", self.platform),
            mock.patch.object(subject.sys, "version_info", self.version),
            mock.patch.object(subject, "source_hashes", self.hashes),
            mock.patch.object(subject, "trusted_asset", trusted),
            mock.patch.object(subject, "bootstrap_response", bootstrap),
            mock.patch.object(subject, "owned_tool", self.tool),
            mock.patch.object(subject, "verify_archive", lambda *a: self.calls.append(("zip", a))),
            mock.patch.object(
                subject, "verify_bundle", return_value=("/app/bin", "org.domain")
            ) as bundle,
            mock.patch.object(subject, "run_case", self.case),
            mock.patch.object(subject.ctypes, "CDLL", return_value=graphics) as self.cdll,
            mock.patch.dict(subject.os.environ, environment),
            redirect_stdout(printed),
            redirect_stderr(io.StringIO()),
        ):
            try:
                subject.main()
                self.assertNotIn(subject.METADATA_TOKEN_ENV, subject.os.environ)
            finally:
                self.bundle = bundle
                self.printed = printed.getvalue()
        return output

    def refuses(self, reason, *extra, **options):
        with self.assertRaises(ValueError) as caught:
            self.main(*extra, **options)
        self.assertEqual(str(caught.exception), reason)

    def test_a_supplied_application_gives_the_full_summary(self):
        output = self.main("--app", "/x.app", "--archive", "/x.zip", token="tok")
        self.assertEqual(output.stat().st_mode & 0o777, 0o700)
        summary = json.loads((output / "summary.json").read_text())
        self.assertEqual(
            summary,
            {
                "schema": 1,
                "contract": subject.CONTRACT,
                "source_sha": SHA,
                "native_pass": True,
                "passed": 21,
                "failed": 0,
                "skipped": 0,
                "hammerspoon_version": "1.1.1",
                "asset_digest": ASSET["digest"],
                "source_hashes": {"paths": 9, "n": 1},
                "scope": subject.SCOPE,
                "scenarios": [{"scenario": "full"}, {"scenario": "shim"}],
            },
        )
        text = (output / "summary.json").read_text()
        self.assertTrue(text.endswith("\n"))
        self.assertLess(text.index('"asset_digest"'), text.index('"schema"'))
        self.assertEqual(
            json.loads(self.printed),
            {"contract": subject.CONTRACT, "native_pass": True, "passed": 21, "source_sha": SHA},
        )
        self.assertIn(("trusted", output, "tok"), self.calls)
        self.assertIn(("zip", (Path("/x.zip"), ASSET)), self.calls)
        self.assertEqual(self.bundle.call_args.args[:2], (Path("/x.app"), Path("/x.zip")))
        self.assertEqual(self.graphics.CGDisplayPixelsWide.call_args.args, (7,))
        self.cdll.assert_called_once_with(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        )
        cases = [call[1] for call in self.calls if call[0] == "case"]
        self.assertEqual([c[0] for c in cases], ["full", "shim"])
        for case in cases:
            self.assertEqual(case[1:5], ("/app/bin", self.root, SHA, output))
            self.assertEqual(case[5], {"paths": 9, "n": 1})
            self.assertEqual(case[8], {"paths": 3, "n": 1})
        preference = ["/usr/bin/defaults", "read", "org.domain", "MJConfigFile"]
        self.assertEqual(
            [c for c in self.calls if c[0] == "tool"], [("tool", preference, (0, 1))] * 2
        )

    def test_download_writes_the_bounded_archive_and_extracts_it(self):
        output = self.main("--download")
        archive = output / "Hammerspoon-1.1.1.zip"
        self.assertEqual(archive.read_bytes(), b"123456")
        self.assertIn(("download", "archive_download", "https://x.invalid/a", 30), self.calls)
        self.assertIn(("zip", (archive, ASSET)), self.calls)
        self.assertEqual(
            next(c for c in self.calls if c[0] == "tool"),
            ("tool", ["/usr/bin/ditto", "-x", "-k", str(archive), str(output / "official")], (0,)),
        )
        self.assertEqual(
            self.bundle.call_args.args[:2], (output / "official/Hammerspoon.app", archive)
        )
        self.assertIn(("trusted", output, None), self.calls)

    def test_bootstrap_argument_combinations(self):
        for extra in (
            ("--download", "--app", "/x"),
            ("--download", "--archive", "/x"),
            ("--app", "/x"),
            ("--archive", "/x"),
            (),
        ):
            with self.subTest(extra=extra):
                self.refuses("bootstrap_arguments_refused", *extra)
                (self.base / "out").rmdir()

    def test_prerequisites_and_display(self):
        for self.platform, self.version in (("linux", (3, 13)), ("darwin", (3, 12, 9))):
            self.refuses("native_python_prerequisite_refused", "--download")
        self.platform, self.version, self.width = "darwin", (3, 14), 0
        self.refuses("window_server_unavailable", "--app", "/a", "--archive", "/z")

    def test_every_argument_is_required(self):
        for missing in ("--source-root", "--source-sha", "--output"):
            argv = ["x", "--source-root", "/r", "--source-sha", SHA, "--output", "/nonexistent"]
            index = argv.index(missing)
            del argv[index : index + 2]
            errors = io.StringIO()
            with mock.patch.object(sys, "argv", argv), redirect_stderr(errors):
                with self.assertRaises(SystemExit):
                    subject.main()
            self.assertIn(missing, errors.getvalue())

    def test_an_interrupt_reaches_the_owned_error(self):
        self.main("--app", "/a", "--archive", "/z")
        for number in (signal.SIGTERM, signal.SIGINT):
            with self.assertRaises(self.ownership.OwnedProcessInterrupted) as caught:
                signal.getsignal(number)(number, None)
            self.assertEqual(str(caught.exception), "native_probe_interrupted")

    def test_a_changed_preference_fails_even_a_failed_case(self):
        for after in ((b"w", b"", 0), (b"v", b"", 1)):
            self.preference = [(b"v", b"", 0), after]
            self.refuses("persistent_config_preference_changed", "--app", "/a", "--archive", "/z")
            (self.base / "out").rmdir()
        self.preference = [(b"v", b"", 0), (b"w", b"", 0)]
        self.refuses(
            "persistent_config_preference_changed",
            "--app",
            "/a",
            "--archive",
            "/z",
            fail_case=True,
        )

    def test_a_source_changed_during_the_run_is_refused(self):
        for paths, reason in (
            (subject.PINS, "source_postrun_drift"),
            (subject.DIAGNOSTIC_PINS, "diagnostic_source_postrun_drift"),
        ):
            self.drift = {paths: 2}
            self.calls.clear()
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            self.refuses(reason, "--app", "/a", "--archive", "/z")
            self.assertFalse((self.base / "out/summary.json").exists())
            (self.base / "out").rmdir()


class Entry(unittest.TestCase):
    def run_script(self, argv, **patches):
        printed = io.StringIO()
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", patches.get("platform", "linux")),
            redirect_stdout(printed),
            self.assertRaises(SystemExit) as leaving,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        return leaving.exception.code, json.loads(printed.getvalue())

    def test_a_refusal_prints_one_closed_reason(self):
        argv = ["x", "--source-root", "/r", "--source-sha", SHA, "--output", "/nonexistent/o"]
        self.assertEqual(
            self.run_script(argv),
            (
                1,
                {
                    "contract": subject.CONTRACT,
                    "native_pass": False,
                    "reason": "native_python_prerequisite_refused",
                },
            ),
        )

    def test_a_private_error_text_is_replaced_by_its_type(self):
        argv = ["x", "--source-root", "/r", "--source-sha", SHA, "--output", "/nonexistent/o"]
        for error, reason in (
            (ValueError("Private path /a"), "ValueError"),
            (OSError("private"), "OSError"),
        ):
            with mock.patch("argparse.ArgumentParser.parse_args", side_effect=error):
                self.assertEqual(self.run_script(argv)[1]["reason"], reason)

    def test_importing_the_file_runs_nothing(self):
        done = subprocess.run(
            [sys.executable, "-B", "-c", "import run_native"],
            cwd=Path(subject.__file__).parent,
            capture_output=True,
        )
        self.assertEqual((done.returncode, done.stdout), (0, b""))


if __name__ == "__main__":
    unittest.main()
