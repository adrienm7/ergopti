#!/usr/bin/env python3
# tools/dev/tests/field_ips_summary_mutation_test.py
"""Mutation-killing tests for field-ips-summary.py on synthetic crash reports."""

from __future__ import annotations

import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path

from script_loading_mutation_test import DEV, PRODUCTS, load_script, run_script

SCRIPT = DEV / "field-report/field-ips-summary.py"
MODULE = load_script(SCRIPT, "field_ips_summary_m")

APP = PRODUCTS["app.file_stem"]
BUNDLE = f"{APP}.app"
USAGE = "usage: field-ips-summary.py --since <epoch seconds> <reports folder>\n"


def report(header, body):
    return json.dumps(header) + "\n" + json.dumps(body, indent=1)


class SafeTests(unittest.TestCase):
    def test_values_outside_the_closed_set_are_redacted(self) -> None:
        self.assertEqual(MODULE.safe(""), "none")
        self.assertEqual(MODULE.safe("Az09 _.:+-()[]<>,=#$"), "Az09 _.:+-()[]<>,=#$")
        self.assertEqual(MODULE.safe(7), "7")
        self.assertEqual(MODULE.safe("a" * 160), "a" * 160)
        for value in ("a" * 161, "a/b", "a@b", "é", 'q"', "a\nb"):
            self.assertEqual(MODULE.safe(value), "redacted", value)

    def test_the_owned_patterns(self) -> None:
        for name in (f"{APP}-1.ips", "hammerspoon", "OLLAMA", "Python-x", "karabiner_grabber"):
            self.assertTrue(MODULE.OWNED_PROCESSES.match(name), name)
        for name in ("Safari", "xollama", "XXpython"):
            self.assertIsNone(MODULE.OWNED_PROCESSES.match(name), name)
        for name in (APP, "Hammerspoon", "LuaSkin", "lua"):
            self.assertTrue(MODULE.OWNED_IMAGES.match(name), name)
        for name in ("luaX", "xlua", f"{APP}2", "libsystem"):
            self.assertIsNone(MODULE.OWNED_IMAGES.match(name), name)
        self.assertEqual(MODULE.OWNED_IMAGE_PATH, f"/{BUNDLE}/")
        self.assertEqual(MODULE.MAX_FRAMES, 12)


class ParseTests(unittest.TestCase):
    def test_header_line_then_body(self) -> None:
        self.assertEqual(MODULE.parse_report('{"a": 1}\n{"b":\n2}'), ({"a": 1}, {"b": 2}))
        self.assertEqual(MODULE.parse_report('{"a": 1}\n  \n'), ({"a": 1}, {}))
        self.assertEqual(MODULE.parse_report('{"a": 1}'), ({"a": 1}, {}))
        for text in ("Process: x\n", '{"a":1}\nnot json', "[1]\n{}", "{}\n[1]", ""):
            self.assertIsNone(MODULE.parse_report(text), text)


class FrameTests(unittest.TestCase):
    IMAGES = [
        {"name": "libsystem"},
        "not a dict",
        {"name": "lua"},
        {"name": "helper", "path": f"/Applications/{BUNDLE}/Contents/helper"},
        {"path": f"/x/{BUNDLE}/y"},
        {"name": None, "path": None},
    ]

    def test_owned_images_by_name_or_bundle_path(self) -> None:
        self.assertEqual(MODULE.owned_image_indexes({"usedImages": self.IMAGES}), {2, 3, 4})
        self.assertEqual(MODULE.owned_image_indexes({}), set())
        self.assertEqual(MODULE.owned_image_indexes({"usedImages": None}), set())

    def body(self, frames, faulting=1):
        return {
            "usedImages": self.IMAGES,
            "faultingThread": faulting,
            "threads": [{"frames": [{"imageIndex": 3, "symbol": "other"}]}, {"frames": frames}],
        }

    def test_only_the_faulting_thread_and_owned_frames(self) -> None:
        frames = [
            {"imageIndex": 0, "symbol": "kill"},
            {"imageIndex": 2, "symbol": "run", "symbolLocation": 12},
            "junk",
            {"imageIndex": 3, "symbol": "go"},
            {"imageIndex": 4, "imageOffset": 255},
            {"imageIndex": 2},
            {"imageIndex": 2, "symbol": "a/b"},
        ]
        self.assertEqual(
            MODULE.faulting_frames(self.body(frames)),
            [
                "#1 lua run+12",
                "#3 helper go+0",
                "#4 image 0xff",
                "#5 lua 0x0",
                "#6 lua redacted",
            ],
        )

    def test_a_missing_or_invalid_faulting_thread(self) -> None:
        for index in (None, "1", -1, 2):
            self.assertEqual(MODULE.faulting_frames(self.body([], index)), [], index)
        self.assertEqual(MODULE.faulting_frames(self.body([], 0)), ["#0 helper other+0"])
        self.assertEqual(MODULE.faulting_frames({"faultingThread": 0}), [])
        self.assertEqual(MODULE.faulting_frames({"faultingThread": 0, "threads": [{}]}), [])

    def test_frames_stop_at_twelve(self) -> None:
        frames = [{"imageIndex": 2, "symbol": f"s{i}"} for i in range(20)]
        lines = MODULE.faulting_frames(self.body(frames))
        self.assertEqual(len(lines), 12)
        self.assertEqual(lines[-1], "#11 lua s11+0")


class SummaryTests(unittest.TestCase):
    def test_every_field_is_printed_in_order(self) -> None:
        body = {
            "procName": APP,
            "procRole": "Foreground",
            "parentProc": "launchd",
            "responsibleProc": "resp",
            "codeSigningID": "fr.x",
            "codeSigningTeamID": "TEAM",
            "codeSigningFlags": 570425345,
            "codeSigningValidationCategory": 6,
            "codeSigningTrustLevel": 7,
            "userPath": "/Users/x",
            "exception": {
                "type": "EXC",
                "signal": "SIGKILL",
                "subtype": "st",
                "codes": "0x0, 0x1",
                "z": 1,
            },
            "termination": {"namespace": "NS", "code": 9, "indicator": "ind", "flags": 2, "z": 1},
            "faultingThread": 0,
            "threads": [{"frames": [{"imageIndex": 0, "symbol": "f"}]}],
            "usedImages": [{"name": "lua"}],
        }
        self.assertEqual(
            MODULE.summary(f"{APP}-1.ips", report({"bug_type": "309", "app_name": "h"}, body)),
            [
                f"== {APP}-1.ips",
                f"  process: {APP}",
                "  bug_type: 309",
                "  procRole: Foreground",
                "  parentProc: launchd",
                "  responsibleProc: resp",
                "  codeSigningID: fr.x",
                "  codeSigningTeamID: TEAM",
                "  codeSigningFlags: 570425345",
                "  codeSigningValidationCategory: 6",
                "  codeSigningTrustLevel: 7",
                "  exception.type: EXC",
                "  exception.signal: SIGKILL",
                "  exception.subtype: st",
                "  exception.codes: 0x0, 0x1",
                "  termination.namespace: NS",
                "  termination.code: 9",
                "  termination.indicator: ind",
                "  termination.flags: 2",
                "  owned_frames: 1",
                "  #0 lua f+0",
            ],
        )

    def test_fallbacks(self) -> None:
        self.assertEqual(
            MODULE.summary("a@b", report({"app_name": "h"}, {})),
            ["== redacted", "  process: h", "  bug_type: unknown", "  owned_frames: 0"],
        )
        self.assertEqual(MODULE.summary("n", "{}")[1], "  process: unknown")
        self.assertEqual(MODULE.summary("n", "text"), ["== n", "  format: not_ips"])


class MainTests(unittest.TestCase):
    def call(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = MODULE.main(argv)
        return status, out.getvalue(), err.getvalue()

    def test_usage(self) -> None:
        for argv in (
            ["t"],
            ["t", "--since", "1"],
            ["t", "--since", "1", "d", "x"],
            ["t", "--from", "1", "d"],
            ["t", "--since", "-1", "d"],
        ):
            self.assertEqual(self.call(argv), (2, "", USAGE), argv)

    def test_a_missing_folder(self) -> None:
        self.assertEqual(
            self.call(["t", "--since", "0", "/nonexistent-reports"]), (0, "no reports folder\n", "")
        )

    def test_only_recent_owned_files_are_summarized_sorted(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            for name, mtime in (
                ("python-b.ips", 2000),
                (f"{APP}-a.ips", 1000),
                ("ollama-old.ips", 999),
                ("Safari.ips", 3000),
            ):
                (folder / name).write_bytes(b'{"app_name": "' + name.encode() + b'"}\n\xff')
                os.utime(folder / name, (mtime, mtime))
            (folder / "karabiner-dir").mkdir()
            status, out, err = self.call(["t", "--since", "1000", temporary])
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(
            out,
            "owned reports since the run started: 2\n"
            f"== {APP}-a.ips\n  format: not_ips\n== python-b.ips\n  format: not_ips\n",
        )

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)


if __name__ == "__main__":
    unittest.main()
