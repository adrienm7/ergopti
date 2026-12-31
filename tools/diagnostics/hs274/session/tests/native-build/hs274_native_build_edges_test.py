# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_edges_test.py
"""Pinned identities, exact bounds, durability and undecodable output of the native build."""

import io
import json
import os
from pathlib import Path
import runpy
import stat
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[5] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build
import hs274_native_build_candidate_test as candidate
import hs274_native_build_compile_test as compilation
from hs274_native_build_inputs_test import Refusals
from hs274_native_build_zip_test import archive, ordinary

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

ROOT = repo_root(Path(build.__file__))


class Flushing(io.StringIO):
    """A log stream that remembers what had been flushed."""

    flushed = ""

    def flush(self):
        self.flushed = self.getvalue()


class Pins(unittest.TestCase):
    def test_sources_match_what_the_shipped_runtime_was_built_from(self):
        manifest = ROOT / rel("ergoptia.macos", "vendor/remap-runtime/manifest.json")
        self.assertIn(f'"{build.UPSTREAM}"', manifest.read_text(encoding="utf-8"))
        owner = (ROOT / rel("tools.build", "remap-runtime/remap_runtime_patch.py")).read_text(
            encoding="utf-8"
        )
        for name, value in (("UPSTREAM", build.UPSTREAM), ("CPM", build.CPM)):
            self.assertIn(f'{name} = "{value}"', owner)
        self.assertIn(f'VHD = "{build.VIRTUAL_HID}"', owner)

    def test_the_tool_binary_identity_is_the_reviewed_one(self):
        self.assertEqual(
            build.XCODEGEN_BINARY_SHA256,
            "8774da746668bc18fe74e54cbaf10f2631a1fb05947cd374179aa912f14f99db",
        )


class Durability(Refusals):
    def test_evidence_is_on_disk_before_the_write_returns(self):
        synced = []
        path = self.root / "evidence"
        with patch.object(build.os, "fsync", lambda fd: synced.append(os.fstat(fd).st_size)):
            build.write_exclusive(path, b"data")
        self.assertEqual(synced, [4])

    def test_a_foreground_phase_syncs_both_logs(self):
        synced = []
        real = os.fstat
        script = "import sys; print('out'); sys.stderr.write('error')"
        with (
            patch.object(build.os, "fsync", lambda fd: synced.append(real(fd).st_size)),
            patch.object(build, "_report_phase"),
        ):
            build.run_phase(
                "p",
                [sys.executable, "-c", script],
                self.root,
                self.root,
                build.time.monotonic() + 60,
            )
        self.assertIn(4, synced)
        self.assertIn(5, synced)

    def test_progress_lines_are_flushed_at_once(self):
        log = Flushing()
        with patch.object(build.sys, "stderr", log):
            build._report_phase("p", "started")
        self.assertEqual(log.flushed, "[native-phase] p: started\n")


class Undecodable(Refusals):
    def test_foreign_bytes_never_break_the_progress_report(self):
        path = self.root / "out"
        path.write_bytes(b"\xff bad\n")
        self.assertEqual(build._last_action(path), "\ufffd bad")
        path.write_bytes(b"kept\n x\n")
        self.assertEqual(build._last_action(path), "kept")
        path.write_bytes(b"A" + b"\n" * 65536)
        self.assertEqual(build._last_action(path), "")
        answer = SimpleNamespace(stdout=b"used \xff")
        with (
            patch.object(build.sys, "platform", "darwin"),
            patch.object(build.subprocess, "run", return_value=answer),
        ):
            self.assertEqual(build._swap_usage(), ", swap used \ufffd")
        table = SimpleNamespace(stdout=b"3 2\n\xff \xff\n")
        with patch.object(build.subprocess, "run", return_value=table):
            self.assertEqual(build.process_tree(2), {2, 3})

    def test_a_host_without_load_average_reports_it_unknown(self):
        real = os.getloadavg
        del build.os.getloadavg
        try:
            with patch.object(build, "_swap_usage", return_value=""):
                line = build._progress_line(0.0, 1.0, self.root / "absent")
        finally:
            build.os.getloadavg = real
        self.assertIn("load nan,", line)


class Admissions(Refusals):
    def test_a_directory_member_needs_no_unix_mode(self):
        data = archive(ordinary(("xcodegen/plain/", b"", 0)))
        self.assertIn(("xcodegen/plain", True, b""), build._xcodegen_members(data))

    def test_download_validates_token_and_url_before_any_opener(self):
        with patch.object(build.urllib.request, "build_opener") as opener:
            self.refused(
                "xcodegen_metadata_token",
                "Official tool metadata credential is malformed",
                build._download_tool_input,
                build.XCODEGEN_METADATA_URL,
                1,
                build.time.monotonic() + 60,
                True,
                metadata_token="a b",
            )
            self.refused(
                "xcodegen_transport",
                "Official tool URL redirects outside verified HTTPS",
                build._download_tool_input,
                "https://example.com/a",
                1,
                build.time.monotonic() + 60,
            )
        opener.assert_not_called()

    def test_half_a_second_of_budget_still_sends_the_request(self):
        sent = []

        def opening(request, timeout):
            sent.append(timeout)
            raise TimeoutError

        opener = SimpleNamespace(open=opening)
        with (
            patch.object(build.urllib.request, "build_opener", return_value=opener),
            patch.object(build.time, "monotonic", return_value=10.0),
            self.assertRaises(build.NativeBuildError),
        ):
            build._download_tool_input("https://github.com/a", 1, 10.5)
        self.assertEqual(sent, [0.5])

    def test_compilation_validates_its_credential_and_owner_first(self):
        self.refused(
            "xcodegen_metadata_token",
            "Official tool metadata credential is malformed",
            build.compile_native,
            self.root,
            self.root,
            1,
            metadata_token="a b",
        )
        self.root.chmod(0o755)
        self.refused(
            "owner_mode",
            "Owned directory must have mode 0700",
            build.compile_native,
            self.root,
            self.root,
            1,
        )
        for entry in (
            lambda: build.run_phase("p", ["x"], self.root, self.root, 1e18),
            lambda: build.begin_phase("p", ["x"], self.root, self.root, 1e18, self.fail),
        ):
            with self.assertRaisesRegex(build.NativeBuildError, "mode 0700"):
                entry()
        self.root.chmod(0o700)


class LogBound(Refusals):
    def phase(self, name, size):
        script = f"import os; os.ftruncate(1, {size})"
        with patch.object(build, "_report_phase"):
            return build.run_phase(
                name,
                [sys.executable, "-c", script],
                self.root,
                self.root,
                build.time.monotonic() + 60,
            )

    def test_a_log_of_thirty_two_mebibytes_is_the_last_one_accepted(self):
        self.assertEqual(self.phase("p", 32 * 1024 * 1024)["status"], "passed")
        self.refused(
            "phase_log_limit",
            "Native phase output exceeded its retained evidence bound",
            self.phase,
            "q",
            32 * 1024 * 1024 + 1,
        )

    def test_a_completion_after_the_deadline_is_coded_as_such(self):
        moments = iter([1.0, 2.0, 200.0])
        with (
            patch.object(build, "wait_within_deadline", return_value=(0, False)),
            patch.object(build.time, "monotonic", lambda: next(moments)),
            patch.object(build.subprocess, "Popen"),
            patch.object(build, "_report_phase"),
        ):
            self.refused(
                "phase_deadline",
                "Native phase completed after calibration deadline: p",
                build.run_phase,
                "p",
                ["x"],
                self.root,
                self.root,
                100.0,
            )


class Script(Refusals):
    def test_running_the_file_reports_the_refusal_as_its_status(self):
        with (
            patch.object(sys, "argv", ["build", str(self.root), str(self.root)]),
            patch.object(sys, "platform", "linux"),
            patch.object(sys, "stderr", io.StringIO()),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(build.__file__, run_name="__main__")
        self.assertEqual(caught.exception.code, 1)


class Toolchain(unittest.TestCase):
    def setUp(self):
        self.case = compilation.Compilation("run")
        self.case.setUp()
        self.addCleanup(self.case.doCleanups)

    def test_headers_outside_the_pinned_json_folder_are_not_counted(self):
        run = self.case.run_phase

        def stray(name, args, cwd, owner, deadline):
            record = run(name, args, cwd, owner, deadline)
            if name == "source_clean":
                (owner / "upstream/vendor/stray.hpp").write_bytes(b"")
            return record

        self.case.run_phase = stray
        self.assertEqual(self.case.compile()[0]["status"], "passed")

    def test_an_oversized_product_is_refused(self):
        run = self.case.run_phase

        def huge(name, args, cwd, owner, deadline):
            record = run(name, args, cwd, owner, deadline)
            if name == "duktape_build":
                os.truncate(cwd / "build/Release/libduktape.a", 128 * 1024 * 1024 + 1)
            return record

        self.case.run_phase = huge
        self.case.refused("unsafe_path", "Input exceeds its bounded file size: libduktape.a")

    def test_every_summary_line_is_flushed(self):
        output = Flushing()
        flushed = []
        output.flush = lambda: flushed.append(output.getvalue().splitlines()[-1][:5])
        with (
            patch.object(build.sys, "platform", "darwin"),
            patch.object(build.shutil, "which", lambda name: "/tools/" + name),
            patch.object(build, "run_phase", self.case.run_phase),
            patch.object(build, "acquire_xcodegen", self.case.acquire),
            patch.object(build.sys, "stdout", output),
        ):
            build.compile_native(self.case.source, self.case.owner, 200)
        self.assertEqual(flushed[0], "PASS ")
        self.assertIn("PHASE", flushed)
        self.assertEqual(flushed[-1], "CANDI")

    def test_the_checkout_is_the_reviewed_upstream_revision(self):
        self.case.compile()
        checkout = next(args for name, args, _ in self.case.commands if name == "checkout")
        self.assertEqual(checkout[-1], "9312593e1a3bf72b94c63c524ebabe2637442e8a")


class Patching(unittest.TestCase):
    def setUp(self):
        self.case = candidate.Candidate("run")
        self.case.setUp()
        self.addCleanup(self.case.doCleanups)

    def test_git_output_is_captured_at_every_step(self):
        real = build.subprocess.run
        captured = []

        def run(args, **options):
            captured.append(options.get("capture_output"))
            return real(args, **options)

        with patch.object(build.subprocess, "run", run):
            self.case.apply(self.case.seal(self.case.good_patch()))
        self.assertEqual(captured, [True, True, True])

    def test_an_inventory_row_with_one_binary_count_is_refused(self):
        def numstat(args, **options):
            return SimpleNamespace(returncode=0, stdout=b"1\t-\ths274-a.hpp\0")

        seal = self.case.seal(self.case.good_patch())
        with patch.object(build.subprocess, "run", numstat):
            self.case.refused(
                "patch_scope", "Binary candidate mutation refused", self.case.apply, seal
            )


class Retention(unittest.TestCase):
    """Bounds and descriptor debts of retained concurrent phases."""

    def setUp(self):
        import hs274_native_build_concurrent_test as concurrent

        self.case = concurrent.Concurrent("run")
        self.case.setUp()
        self.addCleanup(self.case.doCleanups)
        self.owner = self.case.owner

    def stored(self, name):
        return json.loads((self.owner / name).read_text(encoding="utf-8"))

    def test_a_new_operation_records_its_pending_state(self):
        operation = self.case.begin()
        self.assertEqual(
            self.stored("p.begin.json"), {"schema": 1, "phase": "p", "status": "pending"}
        )
        self.assertEqual((operation.record, operation.secondary_failures), (None, ()))
        operation.process.wait()
        with patch.object(build, "wait_within_deadline", return_value=(0, False)) as waiting:
            build.finish_phase(operation)
        self.assertEqual(waiting.call_args.args[3], self.owner / "p.stdout")

    def test_an_interrupt_at_launch_is_raised_without_a_self_cause(self):
        with patch.object(build.subprocess, "Popen", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt) as caught:
                self.case.begin()
        self.assertIsNone(caught.exception.__cause__)

    def test_a_refused_launch_records_its_elapsed_time(self):
        with patch.object(build.time, "monotonic", return_value=50.0):
            with self.assertRaises(build.NativeBuildError):
                self.case.begin(args=[str(self.owner / "absent")])
        with patch.object(build.time, "monotonic", return_value=52.0):
            with self.assertRaises(build.NativeBuildError):
                build.finish_phase(self.case.registered[0])
        self.assertEqual(
            self.stored("p.receipt.json"),
            {"schema": 1, "phase": "p", "status": "launch_refused", "elapsed_seconds": 2.0},
        )

    def test_a_finished_record_states_the_elapsed_time(self):
        with patch.object(build.time, "monotonic", return_value=50.0):
            operation = self.case.begin(seconds=10)
        operation.process.wait()
        with (
            patch.object(build.time, "monotonic", return_value=53.0),
            patch.object(build, "wait_within_deadline", return_value=(0, False)),
        ):
            record = build.finish_phase(operation)
        self.assertEqual((record["schema"], record["elapsed_seconds"]), (1, 3.0))

    def test_a_foreground_launch_refusal_states_the_elapsed_time(self):
        with patch.object(build.time, "monotonic", side_effect=[1.0, 2.0, 5.0]):
            with self.assertRaises(build.NativeBuildError):
                build.run_phase("p", [str(self.owner / "no")], self.owner, self.owner, 100.0)
        self.assertEqual(
            self.stored("p.receipt.json"),
            {"schema": 1, "phase": "p", "status": "launch_refused", "elapsed_seconds": 3.0},
        )

    def test_logs_are_synced_when_a_retained_phase_finishes(self):
        operation = self.case.begin("import sys; print('out'); sys.stderr.write('error')")
        operation.process.wait()
        synced = []
        real = os.fstat
        with patch.object(build.os, "fsync", lambda fd: synced.append(real(fd).st_size)):
            build.finish_phase(operation)
        self.assertEqual(synced[:2], [4, 5])

    def test_a_moved_log_with_a_substitute_is_refused(self):
        operation = self.case.begin()
        operation.process.wait()
        (self.owner / "p.stderr").rename(self.owner / "moved")
        (self.owner / "p.stderr").write_bytes(b"")
        (self.owner / "p.stderr").chmod(stat.S_IRUSR | stat.S_IWUSR)
        with self.assertRaisesRegex(build.NativeBuildError, "output was replaced"):
            build.finish_phase(operation)

    def test_the_first_failure_is_kept_and_later_ones_retained(self):
        operation = self.case.begin("import time; time.sleep(30)", seconds=0.3)
        (self.owner / "p.stderr").rename(self.owner / "moved")
        (self.owner / "p.stderr").write_bytes(b"")
        with self.assertRaises(build.NativeBuildError) as caught:
            build.finish_phase(operation)
        self.assertEqual(caught.exception.code, "phase_deadline")
        self.assertEqual(
            [str(error) for error in operation.secondary_failures],
            ["Native phase output was replaced"],
        )

    def test_streams_are_retired_once_and_failures_are_typed(self):
        operation = self.case.begin()
        operation.process.wait()
        spare = os.open(self.owner / "spare", os.O_WRONLY | os.O_CREAT, 0o600)
        operation.stamps[1] = build._phase_descriptor_identity(os.fstat(spare))
        os.close(spare)
        (failure,) = build._close_phase_streams(operation)
        self.assertEqual(failure.code, "phase_failed")
        self.assertTrue(operation.debt)
        self.assertEqual(build._close_phase_streams(operation), [])

    def test_an_unknown_transfer_debt_is_typed(self):
        operation = build._ConcurrentPhase("p", ("x",), self.owner, self.owner, 1.0)
        descriptor = os.open(self.owner / "f", os.O_WRONLY | os.O_CREAT, 0o600)
        self.addCleanup(os.close, descriptor)
        operation.descriptors.append(descriptor)
        operation.stamps.append(build._phase_descriptor_identity(os.fstat(descriptor)))
        operation.stream_transfer_started.add(0)
        (failure,) = build._close_phase_streams(operation)
        self.assertEqual(failure.code, "phase_failed")


if __name__ == "__main__":
    unittest.main()
