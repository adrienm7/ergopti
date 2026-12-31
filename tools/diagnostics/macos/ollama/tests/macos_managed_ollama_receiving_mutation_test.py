# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_mutation_test.py
"""Pin the closed, redacted diagnostics of the managed receiver."""

import subprocess
import threading
from types import SimpleNamespace
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner


class ProjectionTests(unittest.TestCase):
    """Diagnostics keep bounded, redacted facts only."""

    def test_command_failure_keeps_the_last_four_clean_lines(self):
        tail = b"\x1b[31ma\x1b[0m\n\n  b /home/x  \nc\td\ne\nf" + b"g" * 300 + b"\xff\n"
        result = owner.native_command_failure(["/bin/ollama", "create"], 1, tail, ("/home/x", ""))
        self.assertEqual(
            result,
            {
                "command": "create",
                "exit": 1,
                "output_tail": ["b <private>", "c d", "e", "f" + "g" * 239],
            },
        )
        for arguments, command in (
            (["x"], "unknown"),
            (["x", "rm"], "unknown"),
            (["x", "serve"], "serve"),
        ):
            self.assertEqual(
                owner.native_command_failure(arguments, True, b"", ())["command"], command
            )
        self.assertIsNone(owner.native_command_failure(["x"], True, b"", ())["exit"])

    def test_pull_errors_are_at_most_four_redacted_texts(self):
        rows = [None, {}, {"error": 1}] + [{"error": f"secret-{n} " + "y" * 300} for n in range(6)]
        errors = owner.fixture_pull_errors(rows, ("secret",))
        self.assertEqual(len(errors), 4)
        self.assertEqual(errors[0], ("<private>-0 " + "y" * 300)[:240])
        self.assertTrue(errors[3].startswith("<private>-3 "))

    def test_origin_requests_keep_the_last_24_projected_rows(self):
        records = [{"event": "origin", "path": str(n), "secret": 1} for n in range(30)] + ["text"]
        fixture = SimpleNamespace(lock=threading.Lock(), records=records)
        result = owner.fixture_origin_requests(fixture)
        self.assertEqual(len(result), 23)
        self.assertEqual(result[0], {"event": "origin", "method": None, "route": None, "path": "7"})

    def test_statuses_are_distinct_masked_and_bounded(self):
        rows = [
            None,
            {"status": 1},
            {"status": "pulling sha256:" + "a" * 64},
            {"status": "pulling sha256-" + "b" * 12},
        ]
        rows += [{"status": "s" * 70}] + [{"status": f"n{n}"} for n in range(20)]
        result = owner.pull_statuses(rows)
        self.assertEqual(result[:2], ["pulling <digest>", "s" * 64])
        self.assertEqual(len(result), 16)
        self.assertEqual(
            owner.pull_statuses([{"status": "sha256:" + "a" * 11}]), ["sha256:" + "a" * 11]
        )

    def test_every_error_word_has_its_class(self):
        cases = (
            ("no such host", "dns"),
            ("lookup x", "dns"),
            ("Certificate bad", "certificate"),
            ("x509", "certificate"),
            ("tls sha256", "certificate"),
            ("proxy", "proxy"),
            ("timeout", "deadline"),
            ("deadline", "deadline"),
            ("connect", "connect"),
            ("refused", "connect"),
            ("not found", "not_found"),
            ("404", "not_found"),
            ("does not exist", "not_found"),
            ("digest", "digest"),
            ("sha256", "digest"),
            ("checksum", "digest"),
            ("redirect", "redirect"),
            ("location", "redirect"),
            ("status code", "status"),
            ("unexpected status", "status"),
            ("http status", "status"),
            ("eof", "eof"),
            ("unexpected end", "eof"),
            ("manifest", "manifest"),
            ("protocol", "protocol"),
            ("malformed", "protocol"),
            ("invalid", "protocol"),
            ("unavailable", "unavailable"),
            ("native", "unavailable"),
            ("zzz", "other"),
        )
        for text, name in cases:
            with self.subTest(text=text):
                self.assertEqual(owner.pull_error_classes([{"error": text}]), [name])
        self.assertEqual(
            owner.pull_error_classes(
                [None, {"error": 1}, {"error": "zzz"}, {"error": "eof"}, {"error": "zzz"}]
            ),
            ["eof", "other"],
        )

    def test_closed_codes(self):
        refusal = owner.QUALIFIED.QualificationRefusal
        code = lambda failure: owner.closed_failure_code(failure)
        for value in ("source", "bytes", "worker", "state", "cleanup", "operation"):
            self.assertEqual(code(refusal(value)), {"family": "qualification", "code": value})
        self.assertEqual(code(refusal("actual_model_bytes"))["code"], "unknown")
        self.assertEqual(code(RuntimeError("source"))["code"], "unknown")
        self.assertEqual(code(RuntimeError("a", "b")), {"family": "receiver", "code": "unknown"})
        self.assertEqual(code(RuntimeError("actual_model_bytes"))["code"], "actual_model_bytes")
        for failure, name in (
            (OSError(1, "x"), "permission"),
            (PermissionError(13, "x"), "permission"),
            (FileNotFoundError(2, "x"), "missing"),
            (FileExistsError(17, "x"), "exists"),
            (IsADirectoryError(21, "x"), "directory"),
            (NotADirectoryError(20, "x"), "not_directory"),
            (OSError(99, "x"), "unknown"),
            (OSError("x"), "unknown"),
        ):
            self.assertEqual(code(failure), {"family": "os", "code": name})
        self.assertEqual(
            code(subprocess.TimeoutExpired("a", 1)), {"family": "command", "code": "deadline"}
        )
        self.assertEqual(
            code(subprocess.CalledProcessError(1, "a")), {"family": "command", "code": "refused"}
        )
        self.assertEqual(
            code(KeyboardInterrupt()), {"family": "cancellation", "code": "interrupted"}
        )
        self.assertEqual(code(SystemExit()), {"family": "cancellation", "code": "process_exit"})
        self.assertEqual(code(ValueError())["exception_class"], "ValueError")
        self.assertEqual(
            code(type("Own", (Exception,), {})()),
            {"family": "unknown", "code": "unknown", "lines": []},
        )

    def test_receiver_lines_keep_the_last_six_frames_of_this_file(self):
        def deep(rows):
            if rows:
                return deep(rows - 1)
            raise ValueError()

        namespace = {}
        source = (
            "def recurse(n):\n    if n:\n        return recurse(n - 1)\n    raise ValueError()\n"
        )
        exec(compile(source, owner.__file__, "exec"), namespace)
        try:
            namespace["recurse"](8)
        except ValueError as failure:
            self.assertEqual(owner.receiver_lines(failure), [3, 3, 3, 3, 3, 4])

    def test_observe_failure_records_the_prepare_step_only_during_prepare(self):
        prepare = SimpleNamespace(stage="prepare", prepare_phase="outgoing_sign", receipt={})
        for stage, phase, expected in (
            ("prepare", "outgoing_sign", "outgoing_sign"),
            ("prepare", "private", "unknown"),
            ("prepare", 1, "unknown"),
            ("pull", "outgoing_sign", None),
        ):
            receipt = {}
            owner.observe_failure(
                receipt,
                "primary_failure",
                RuntimeError("x"),
                SimpleNamespace(stage=stage, prepare_phase=phase),
            )
            self.assertEqual(receipt.get("prepare_phase"), expected)
        receipt = {}
        owner.observe_failure(receipt, "cleanup_failure", RuntimeError("x"), prepare)
        self.assertNotIn("prepare_phase", receipt)

    def test_wrapped_operation_keeps_both_causes(self):
        failure = owner.QUALIFIED.QualificationRefusal("operation")
        failure.primary, failure.cleanup = KeyboardInterrupt(), SystemExit()
        receipt = {}
        owner.observe_failure(receipt, "f", failure)
        self.assertEqual(
            (receipt["f"]["operation_primary"]["code"], receipt["f"]["operation_cleanup"]["code"]),
            ("interrupted", "process_exit"),
        )

    def test_a_broken_projection_is_swallowed(self):
        owner.observe_failure(None, "f", RuntimeError("x"))
        owner._observe_prepare_phase(SimpleNamespace(stage="prepare"))

    def test_class_observation_names_public_facts_only(self):
        self.assertEqual(
            owner._failure_observation(ValueError("deadline")),
            {"exception_class": "ValueError", "code": "deadline"},
        )
        for error in (
            ValueError("private"),
            ValueError("deadline", 2),
            ValueError(5),
            ValueError(),
        ):
            self.assertIsNone(owner._failure_observation(error)["code"])
        self.assertEqual(
            owner._failure_observation(ZeroDivisionError())["exception_class"], "unknown"
        )
        receipt, prepare = (
            {},
            SimpleNamespace(stage="prepare", prepare_phase="peer_load", receipt={}),
        )
        for field, expected in (
            ("cleanup_failure", {}),
            ("primary_failure", {"prepare_phase": "peer_load"}),
        ):
            owner.observe_failure(
                receipt, field, OSError("identity"), prepare, class_observation=True
            )
            self.assertEqual(prepare.receipt, expected)
            self.assertEqual(receipt[field], {"exception_class": "OSError", "code": "identity"})
        prepare.prepare_phase = "outgoing_sign"
        owner._observe_prepare_phase(prepare)
        self.assertEqual(prepare.receipt["prepare_phase"], "unknown")
        prepare.stage, prepare.receipt = "pull", {}
        owner._observe_prepare_phase(prepare)
        self.assertEqual(prepare.receipt, {})


if __name__ == "__main__":
    unittest.main()
