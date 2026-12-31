# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_golog_mutation_test.py
"""Admission of a go test -json transcript and the summary of a failed one."""

import json
import unittest

from build_macos_managed_ollama_mutation_support import BUILDER, ProducerCase, sha

PACKAGE = "example/pkg"
REQUIRED = ["TestA", "TestB/sub"]
POLICY_REFUSED = "The native Go receiving policy or log size was refused"
INCOMPLETE = "The native Go transcript is incomplete"
ENVELOPE = "The native Go event package or terminal order was refused"
NEVER = "The native Go package never completed"
CENSUS = "The native Go receiving census is incomplete"


def event(action, test=None, package=PACKAGE, **extra):
    record = {"Action": action, "Package": package, **extra}
    if test is not None:
        record["Test"] = test
    return record


def good():
    return [
        event("start"),
        event("output", Output="compiling\n"),
        event("run", "TestA"),
        event("pause", "TestA"),
        event("cont", "TestA"),
        event("output", "TestA", Output="ok\n"),
        event("pass", "TestA"),
        event("run", "TestB/sub"),
        event("pass", "TestB/sub"),
        event("pass"),
    ]


class Admission(ProducerCase):
    def log(self, events, raw=None):
        path = self.tmp / "log.jsonl"
        data = raw if raw is not None else "".join(json.dumps(e) + "\n" for e in events).encode()
        path.write_bytes(data)
        return path

    def refused(self, events, reason, raw=None, required=REQUIRED, maximum=100000):
        path = self.log(events, raw)
        with self.assertRaises(ValueError) as caught:
            BUILDER.admit_go_test_log(path, PACKAGE, required, maximum)
        self.assertEqual(str(caught.exception), reason)

    def test_a_complete_run_is_counted(self):
        path = self.log(good())
        data = path.read_bytes()
        self.assertEqual(
            BUILDER.admit_go_test_log(path, PACKAGE, REQUIRED, len(data)),
            {
                "passed": 2,
                "top_level_passed": 1,
                "subtests_passed": 1,
                "failed": 0,
                "skipped": 0,
                "package_completed": True,
                "transcript_sha256": sha(data),
                "transcript_bytes": len(data),
            },
        )
        self.refused(None, POLICY_REFUSED, data, maximum=len(data) - 1)

    def test_an_unusable_policy_is_refused(self):
        for required in ([], ["TestA", "TestA"], ["TestA", 3], ["Other"]):
            with self.subTest(required=required):
                self.refused(good(), POLICY_REFUSED, required=required)
        for maximum in (0, -1, True, 100000.0, "100000"):
            with self.subTest(maximum=maximum):
                self.refused([], POLICY_REFUSED, b"", maximum=maximum)
        self.refused([], NEVER, b"", maximum=1)

    def test_a_truncated_or_blank_line_is_refused(self):
        whole = self.log(good()).read_bytes()
        self.refused(None, INCOMPLETE, whole[:-1])
        self.refused(None, INCOMPLETE, b"  \n" + whole)

    def test_duplicate_fields_are_refused(self):
        self.refused(
            None,
            "A native Go event contains duplicate fields",
            f'{{"Action":"fail","Action":"start","Package":"{PACKAGE}"}}\n'.encode(),
        )

    def test_foreign_or_late_events_are_refused(self):
        self.refused([["start"]], ENVELOPE)
        self.refused([event("start", package="other")], ENVELOPE)
        self.refused(good() + [event("output", Output="late\n")], ENVELOPE)

    def test_a_failed_or_skipped_subject_is_refused(self):
        for action in ("fail", "skip"):
            self.refused(
                [event("start"), event(action, "TestA")],
                "A native Go subject failed or was skipped",
            )

    def test_the_package_starts_once_and_first(self):
        twice = "A native Go package started more than once"
        self.refused([event("start"), event("start")], twice)
        self.refused([event("start", "TestA")], twice)
        self.refused([event("run", "TestA")], "A native Go event precedes package ownership")

    def test_only_frozen_subjects_run_once(self):
        reason = "A native Go subject is foreign or duplicated"
        self.refused([event("start"), event("run", "TestZ")], reason)
        self.refused([event("start"), event("run", "TestA"), event("run", "TestA")], reason)

    def test_every_required_subject_must_run_and_pass(self):
        ran_all = [event("start")] + [event("run", name) for name in REQUIRED]
        self.refused([event("start"), event("pass")], CENSUS)
        self.refused(ran_all + [event("pass")], CENSUS)
        self.refused(ran_all + [event("pass", "TestA"), event("pass")], CENSUS)
        self.refused(ran_all, NEVER)

    def test_a_pass_needs_one_run(self):
        reason = "A native Go subject passed without a unique run"
        self.refused([event("start"), event("pass", "TestA")], reason)
        once = [event("start"), event("run", "TestA"), event("pass", "TestA")]
        self.refused(once + [event("pass", "TestA")], reason)

    def test_output_needs_text_and_an_admitted_subject(self):
        reason = "A native Go output has no admitted subject"
        self.refused([event("start"), event("output", Output=1)], reason)
        self.refused([event("start"), event("output", "TestA", Output="x")], reason)

    def test_a_continuation_needs_a_live_subject(self):
        reason = "A native Go continuation has no live subject"
        passed = [event("start"), event("run", "TestA"), event("pass", "TestA")]
        for action in ("pause", "cont"):
            self.refused([event("start"), event(action, "TestA")], reason)
            self.refused(passed + [event(action, "TestA")], reason)

    def test_an_unknown_action_is_refused(self):
        self.refused([event("start"), event("bench")], "A native Go event action is unsupported")


class Summary(unittest.TestCase):
    def summary(self, events, errors=b"", **options):
        transcript = "\n".join(
            entry if isinstance(entry, str) else json.dumps(entry) for entry in events
        )
        return BUILDER.native_go_failure_summary(transcript.encode(), errors, **options)

    def test_failed_subjects_are_named_with_their_output(self):
        events = [
            "not json",
            "[1]",
            event("output", "TestA", Output="a1\n"),
            event("output", "TestA", Output=None),
            event("output", "TestOk", Output="quiet\n"),
            event("output", Output="package line\n"),
            event("run", "TestA", Output="not an output event\n"),
            event("fail", "TestA"),
            event("fail", "TestA"),
            event("fail"),
            {"Action": "fail", "Test": 7},
            event("fail", "TestSilent"),
        ]
        self.assertEqual(
            self.summary(events, b"boom\n\xff"), "FAIL TestA\n    a1\nFAIL TestSilent\nboom\n\ufffd"
        )

    def test_without_a_failed_subject_the_package_output_is_shown(self):
        events = [event("output", Output="panic\n"), {"Action": "output", "Test": 7, "Output": "n"}]
        self.assertEqual(self.summary(events), "panic\nn")

    def test_only_the_last_forty_lines_are_kept(self):
        lines = [f"l{index}" for index in range(41)]
        expected = "\n".join(lines[1:])
        package = [event("output", Output=line + "\n") for line in lines]
        self.assertEqual(self.summary(package), expected)
        failed = [event("output", "T", Output=line + "\n") for line in lines] + [event("fail", "T")]
        self.assertEqual(
            self.summary(failed), "FAIL T\n" + "\n".join("    " + line for line in lines[1:])
        )
        self.assertEqual(self.summary([], "\n".join(lines).encode()), expected)


if __name__ == "__main__":
    unittest.main()
