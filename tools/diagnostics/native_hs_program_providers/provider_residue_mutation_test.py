# tools/diagnostics/native_hs_program_providers/provider_residue_mutation_test.py
"""Unknown scenarios, flushed progress, file modes, descriptors and the command's files."""

import io
import json
import os
import stat
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import provider_main_mutation_test as main_controls
import provider_run_mutation_test as run_controls
import run_native as subject
from test_receipt import DIAGNOSTIC_HASHES, HASHES, NONCE, SHA, facts, packet


class Flushed(io.StringIO):
    def __init__(self):
        super().__init__()
        self.flushes = []

    def flush(self):
        self.flushes.append(self.getvalue().count("\n"))


class Scenario(unittest.TestCase):
    def test_an_unknown_scenario_is_not_the_shim_census(self):
        value = packet()
        value["scenario"] = "other"
        value["cases"] = [{"id": n, "status": "passed"} for n in subject.SHIM]
        value["counts"] = {"passed": 5, "failed": 0, "skipped": 0}
        with self.assertRaisesRegex(ValueError, "^receipt_census_refused$"):
            subject.validate_receipt(value, "other", SHA, NONCE, 123, HASHES)
        detail = facts()
        detail["scenario"] = "other"
        detail["case_facts"] = [{"case": n, "kind": "none", "ordinal": 0} for n in subject.SHIM]
        with self.assertRaisesRegex(ValueError, "^diagnostic_census_refused$"):
            subject.validate_diagnostic_facts(
                detail, value, "other", SHA, NONCE, 123, DIAGNOSTIC_HASHES
            )

    def test_diagnostic_lines_are_flushed(self):
        output = Flushed()
        with redirect_stdout(output):
            subject.report_diagnostic_facts(
                facts(), packet(), "full", SHA, NONCE, 123, dict(DIAGNOSTIC_HASHES)
            )
        self.assertEqual(output.flushes, [1])
        output = Flushed()
        with mock.patch.object(subject, "urlopen", side_effect=TimeoutError()):
            with redirect_stdout(output), self.assertRaises(TimeoutError):
                with subject.bootstrap_response("archive_download", "r", timeout=1):
                    pass
        self.assertEqual(output.flushes, [1])

    def test_an_owned_tool_is_read_from_its_first_byte(self):
        def acquire(arguments, native, register, stdout, stderr):
            stdout.write(b"first")
            stderr.write(b"other")
            group = SimpleNamespace(
                settle=lambda: True,
                wait_for_exit=lambda timeout: None,
                process=SimpleNamespace(returncode=0),
            )
            register(group)
            return group

        out, err, _ = subject.owned_tool(["t"], None, SimpleNamespace(acquire_owned=acquire))
        self.assertEqual((out, err), (b"first", b"other"))


class Tree(unittest.TestCase):
    folder = run_controls.Refusing.folder

    def test_private_modes_contents_and_descriptors(self):
        base = self.folder()
        before = set(os.listdir("/proc/self/fd"))
        subject.prepare(base, Path("/src"), SHA, NONCE, HASHES, "full")
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)
        config = base / "configuration 日本 e\u0301/scripts"
        invalid = os.fsencode(base / "invalid-configuration/scripts") + b"/invalid-\xff.sh"
        for path in (config / "literal.bash", config / "pipe.sh"):
            self.assertEqual(stat.S_IMODE(path.lstat().st_mode), 0o600, path.name)
        self.assertEqual(stat.S_IMODE(os.stat(invalid).st_mode), 0o600)
        private = config / "no-read.sh"
        private.chmod(0o400)
        self.assertEqual(private.read_bytes(), b"PRIVATE\n")
        self.assertEqual({p.stat().st_size for p in (base / "bounded").iterdir()}, {0})

    def test_reading_a_packet_keeps_no_descriptor(self):
        path = self.folder() / "p"
        path.write_text("{}")
        before = set(os.listdir("/proc/self/fd"))
        subject.read_packet(path)
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)


class Case(unittest.TestCase):
    """The owned case controls' harness, without rerunning those."""

    folder = run_controls.Refusing.folder
    run_case = run_controls.OwnedCase.run_case
    template = run_controls.OwnedCase.template
    origin = None

    def test_the_fixture_input_keeps_native_text_and_the_record_is_a_line(self):
        self.run_case()
        escaped = self.record["startup"].split("<<")[1].strip('"')
        raw = bytes(int(n) for n in escaped.split("\\")[1:]).decode("utf-8")
        self.assertIn("日本", raw)
        base = next(self.output.iterdir())
        self.assertTrue((base / "physical-group.json").read_text().endswith("}\n"))

    def test_the_receipt_is_awaited_before_it_is_read(self):
        awaited = []
        real = subject.await_packet

        def await_packet(path, group):
            awaited.append(path.name)
            real(path, group)

        with mock.patch.object(subject, "await_packet", await_packet):
            self.run_case()
        self.assertEqual(awaited, ["receipt.json"])

    def test_the_shim_progress_names_its_five_cases_and_is_flushed(self):
        output = Flushed()
        with mock.patch.object(run_controls.io, "StringIO", return_value=output):
            self.run_case("shim")
        lines = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual([line["case"] for line in lines[:5]], list(subject.SHIM))
        self.assertEqual(output.flushes, [1, 2, 3, 4, 5, 6])


class Command(unittest.TestCase):
    """The command controls' harness, without rerunning those."""

    setUp = main_controls.Command.setUp
    hashes = main_controls.Command.hashes
    tool = main_controls.Command.tool
    case = main_controls.Command.case
    main = main_controls.Command.main

    def test_the_output_is_created_whole_and_only_once(self):
        self.base = self.base / "a" / "b"
        self.main("--app", "/a", "--archive", "/z")
        self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
        with self.assertRaises(FileExistsError):
            self.main("--app", "/a", "--archive", "/z")

    def test_a_download_prepares_its_folder_and_types_the_display_calls(self):
        output = self.main("--download")
        self.assertTrue((output / "official").is_dir())
        graphics, types = self.graphics, subject.ctypes
        self.assertIs(graphics.CGMainDisplayID.restype, types.c_uint32)
        self.assertEqual(graphics.CGDisplayPixelsWide.argtypes, [types.c_uint32])
        self.assertIs(graphics.CGDisplayPixelsWide.restype, types.c_size_t)


if __name__ == "__main__":
    unittest.main()
