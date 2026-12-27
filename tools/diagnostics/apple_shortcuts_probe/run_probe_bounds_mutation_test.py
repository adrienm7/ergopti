# tools/diagnostics/apple_shortcuts_probe/run_probe_bounds_mutation_test.py
"""Exact bounds of the capture, the parsers and the file leases, each alone."""

import io
import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_probe as subject

LIMIT = 65536


def owned(raw=b"ok", errors=b"", status=0, terminal=(321, 1, None), running=0, pid=321):
    """An ownership whose one group writes the given streams and then exits."""
    polls = []

    def acquire(arguments, native, register, stdout, stderr, **options):
        group = SimpleNamespace(process=SimpleNamespace(pid=pid, returncode=None))
        code = status if terminal[2] is None else terminal[2]

        def observe():
            polls.append(1)
            if len(polls) <= running:
                return None
            return SimpleNamespace(si_pid=terminal[0], si_code=terminal[1], si_status=code)

        def settle():
            group.process.returncode = status
            return True

        group.observe_exit, group.settle = observe, settle
        group.receipt = lambda: {"closed": True}
        register(group)
        stdout.write(raw)
        stderr.write(errors)
        stdout.flush()
        stderr.flush()
        return group

    return SimpleNamespace(acquire_owned=acquire)


class Capture(unittest.TestCase):
    def capture(self, role="cli_help", **options):
        keywords = {
            name: options.pop(name)
            for name in ("allow_empty", "budget", "deadline", "environment")
            if name in options
        }
        self.evidence = []
        with mock.patch.object(subject.time, "sleep"):
            return subject.capture(
                ["x"], "native", owned(**options), self.evidence, role, **keywords
            )

    def refused(self, kind, **options):
        with self.assertRaises(subject.ProbeObservationRefused) as caught:
            self.capture(**options)
        self.assertEqual(caught.exception.kind, kind)
        self.assertEqual(str(caught.exception), "probe_refused")
        return self.evidence[-1]["observation"]

    def test_output_exactly_at_the_limit_is_kept(self):
        self.assertEqual(self.capture(raw=b"a" * LIMIT, running=1), b"a" * LIMIT)

    def test_output_over_the_limit_is_refused_after_exit(self):
        observation = self.refused("output_bound", raw=b"a" * (LIMIT + 1))
        self.assertEqual(observation["failure"], "output_bound")

    def test_output_over_the_limit_stops_a_running_tool(self):
        for stream in ({"raw": b"a" * (LIMIT + 1)}, {"errors": b"a" * (LIMIT + 1)}):
            self.refused("output_bound", running=10**6, **stream)

    def test_a_running_tool_at_the_limit_is_not_stopped(self):
        self.assertEqual(self.capture(raw=b"a" * LIMIT, running=3), b"a" * LIMIT)
        self.refused("diagnostic_shape", errors=b"a" * LIMIT, running=3)

    def test_empty_output_needs_an_explicit_permission(self):
        self.assertEqual(self.capture(raw=b"", allow_empty=True), b"")
        self.assertEqual(self.refused("output_bound", raw=b"")["failure"], "output_bound")
        self.assertEqual(self.capture(raw=b"a"), b"a")

    def test_errors_up_to_the_limit_are_judged_as_diagnostics(self):
        self.refused("diagnostic_shape", errors=b"a" * LIMIT)
        self.refused("diagnostic_shape", errors=b"a" * (LIMIT + 1))

    def test_an_oversized_diagnostic_stream_never_parses(self):
        observation = self.refused(
            "output_bound", role="discovery", errors=b"x" * (LIMIT + 5), running=10**6
        )
        self.assertEqual(observation["metadata_failure"], "diagnostic_shape")
        self.assertIs(observation["metadata_available"], False)

    def test_the_terminal_sample_must_name_the_owned_child(self):
        for terminal, pid in (
            ((322, 1, None), 321),
            ((0, 1, None), 0),
            ((-1, 1, None), -1),
            ((321, 0, None), 321),
            ((321, 7, None), 321),
            ((321, 1, -1), 321),
            ((321, 1, 256), 321),
            ((True, 1, None), 1),
        ):
            with self.subTest(terminal=terminal):
                self.refused("terminal_shape", terminal=terminal, pid=pid)

    def test_the_terminal_sample_bounds_are_admitted(self):
        for code, status in ((1, 0), (6, 255)):
            self.capture(terminal=(321, code, status))
            self.assertEqual(
                self.evidence[0]["observation"]["terminal_before_retirement"],
                {"pid": 321, "code": code, "status": status},
            )

    def test_each_diagnostic_shape_clause(self):
        good = {"valid": True, "last": 0}
        for checkpoint in (
            None,
            [],
            {**good, "extra": 1},
            {"valid": 1, "last": 0},
            {"valid": True, "last": True},
            {"valid": True, "last": -1},
            {"valid": True, "last": 5},
            {"valid": False, "last": 1},
        ):
            with self.subTest(checkpoint=checkpoint):
                with mock.patch.object(
                    subject, "_checkpoint_from_capture", return_value=checkpoint
                ):
                    observation = self.refused("diagnostic_shape")
                self.assertEqual(observation["metadata_failure"], "diagnostic_shape")
                self.assertEqual(observation["failure"], "diagnostic_shape")
        for last, valid in ((4, True), (0, False)):
            with mock.patch.object(
                subject, "_checkpoint_from_capture", return_value={"valid": valid, "last": last}
            ):
                self.capture()

    def test_an_unexpected_diagnostic_error_is_a_refused_capture(self):
        with mock.patch.object(subject, "_checkpoint_from_capture", side_effect=ValueError):
            observation = self.refused("capture_refused")
        self.assertEqual(observation["metadata_failure"], "capture_refused")

    def test_the_elapsed_time_is_bounded(self):
        for start, end, expected in ((10.0, 10.0, 0), (10.0, 9.0, 0), (0.0, 1e9, 86400000000)):
            times = iter([start, start, end])
            with mock.patch.object(subject.time, "monotonic", lambda: next(times, end)):
                try:
                    self.capture()
                except subject.ProbeObservationRefused:
                    pass
            self.assertEqual(self.evidence[0]["observation"]["elapsed_us"], expected)


class Parsers(unittest.TestCase):
    def document(self, **changes):
        value = {"version": 1, "status": "observed", "choices": [], "truncated": False}
        value.update(changes)
        return json.dumps(value).encode()

    def refused(self, function, *arguments):
        with self.assertRaisesRegex(ValueError, "^probe_refused$"):
            function(*arguments)

    def test_the_catalog_bytes_are_bounded(self):
        raw = self.document()
        self.assertEqual(subject.validate(raw + b" " * (LIMIT - len(raw)))["observed_choices"], 0)
        self.refused(subject.validate, raw + b" " * (LIMIT - len(raw) + 1))
        self.refused(subject.validate, bytearray(raw))

    def test_a_stale_reply_is_a_closed_refusal(self):
        for stage in (1, 5):
            raw = json.dumps(
                {"version": 1, "status": "stale", "stage": stage, "reason": "native_refused"}
            ).encode()
            self.assertEqual(subject.validate(raw)["status"], "stale")
        for stage in (0, 6):
            raw = json.dumps(
                {"version": 1, "status": "stale", "stage": stage, "reason": "native_refused"}
            ).encode()
            self.refused(subject.validate, raw)

    def test_each_row_clause(self):
        def rows(**changes):
            row = {"id": "a", "name": "n", "accepts_input": False}
            row.update(changes)
            return self.document(choices=[row])

        self.assertTrue(subject.validate(rows(id="i" * 256, name="n" * 4096))["observed"])
        self.assertTrue(subject.validate(rows(name=""))["observed"])
        for changes in (
            {"extra": 1},
            {"id": ""},
            {"id": "i" * 257},
            {"name": "n" * 4097},
            {"id": "a\0"},
            {"name": "a\0"},
            {"accepts_input": 0},
        ):
            with self.subTest(changes=changes):
                self.refused(subject.validate, rows(**changes))
        many = [{"id": str(n), "name": "", "accepts_input": False} for n in range(65)]
        self.assertEqual(subject.validate(self.document(choices=many[:64]))["observed_choices"], 64)
        self.refused(subject.validate, self.document(choices=many))

    def test_the_preflight_record_must_be_bytes(self):
        raw = b'{"mode":"permission_preflight","status":0,"version":1}\n'
        self.assertEqual(subject.validate_permission_preflight(raw), 0)
        self.refused(subject.validate_permission_preflight, bytearray(raw))

    def test_an_sdk_answer_is_one_terminated_line(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary).resolve() / "d\n"
            folder.mkdir()
            self.refused(subject.sdk_tool_path, str(folder).encode() + b"y")

    def test_a_refused_catalog_reports_the_refusal_as_permission(self):
        raw = json.dumps(
            {
                "version": 1,
                "status": "refused",
                "stage": 1,
                "reason": "automation_permission_refused",
            }
        ).encode()
        fields, failed = subject.preflight_outcome(0, raw)
        self.assertEqual(fields["permission"], "refusal_code_observed")
        self.assertIs(failed, True)


class Leases(unittest.TestCase):
    def path(self, data=b"abc"):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "f"
        path.write_bytes(data)
        return path

    def test_only_a_nonempty_bounded_regular_file_is_leased(self):
        path = self.path()
        self.assertEqual(subject.lease_file(path, 3)[0], path)
        for target, maximum in ((self.path(b""), 3), (path, 2), (path.parent, 10**6)):
            with self.assertRaises(ValueError):
                subject.lease_file(target, maximum)

    def test_a_file_changed_while_read_is_refused(self):
        path = self.path()
        real = subject.hashlib.file_digest

        def digest(stream, name):
            result = real(stream, name)
            path.chmod(0o600)
            path.write_bytes(b"abcd")
            return result

        with mock.patch.object(subject.hashlib, "file_digest", digest):
            with self.assertRaises(ValueError):
                subject.lease_file(path, 10)


class Readback(unittest.TestCase):
    def test_the_checkpoint_is_read_from_the_start(self):
        stream = io.BytesIO(b"ASCP:1\nASCP:2\n")
        stream.seek(3)
        self.assertEqual(
            subject._checkpoint_from_capture(stream, "discovery"), {"valid": True, "last": 2}
        )
        self.assertTrue(stat.S_ISREG(os.stat(__file__).st_mode))


if __name__ == "__main__":
    unittest.main()
