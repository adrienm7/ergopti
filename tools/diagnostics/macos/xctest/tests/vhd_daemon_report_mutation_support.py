# tools/diagnostics/macos/xctest/tests/vhd_daemon_report_mutation_support.py
"""Frames and transcripts the daemon-report receiver mutation tests share. Not a test module."""

import json
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import vhd_daemon_report_xctest_receiver as subject

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import PRODUCTS

CATALOGUE_BYTES = (
    Path(__file__).resolve().parents[3] / "fixtures/vhd-daemon-report-xctest-cases.json"
).read_bytes()
VALUE = json.loads(CATALOGUE_BYTES)
NAMES = tuple(VALUE["original_cases"] + VALUE["additional_cases"])
SHA = "a" * 40
XCTEST = PRODUCTS["layout.display"] + "PlusTests"
TESTS = subject.PACKAGE + f"/Tests/{XCTEST}/"
REQUIRED = (
    subject.SELF,
    subject.SUPERVISOR,
    subject.CATALOGUE,
    subject.PACKAGE + "/Package.swift",
    *subject.EXTERNAL_COMPILER_HEADERS,
    TESTS + "OwnedVirtualHIDDaemonReportTests.swift",
    TESTS + "OwnedVirtualHIDDaemonReportWorkerTests.swift",
    TESTS + "OwnedVirtualHIDDaemonReportMainOperationTests.swift",
)


def temporary(case):
    directory = tempfile.TemporaryDirectory()
    case.addCleanup(directory.cleanup)
    return Path(directory.name).resolve()


def frame(head=SHA):
    return {
        "head": head,
        "files": [{"path": p, "blob": "b" * 40, "sha256": "c" * 64} for p in REQUIRED],
    }


def transcript(names=NAMES, summary=None):
    lines = ["Test Suite 'Selected tests' started at t"]
    for name in names:
        lines += [
            f"Test Case '{XCTEST}.{name}' started.",
            f"Test Case '{XCTEST}.{name}' passed (0.001 seconds).",
        ]
    lines += [
        "Test Suite 'Selected tests' passed at t",
        summary
        or f"\t Executed {len(names)} tests, with 0 failures (0 unexpected) in 1.0 (1.1) seconds",
    ]
    return ("\n".join(lines) + "\n").encode()


def judge(log=None, expected=NAMES, **changes):
    values = {
        "swift_status": 0,
        "capture_status": 0,
        "retired": True,
        "requested_sha": SHA,
        "before": frame(),
        "after": frame(),
        "architecture": "arm64",
        "observed_architecture": "arm64",
    }
    values.update(changes)
    return subject.judge(transcript() if log is None else log, expected, **values)
