#!/usr/bin/env python3
# tools/diagnostics/macos/text-input/macos_tsm_refusal_mutation_test.py
"""Pin every classification, parsing and annotation rule of the TSM refusal owner.

The transcripts, snapshots and diagnostic records below are written by hand, and
every expected receipt and annotation is spelled literally, so a changed branch,
literal or comparison in macos_tsm_refusal.py fails a named assertion.
"""

import importlib.util
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parent / "macos_tsm_refusal.py"
SPEC = importlib.util.spec_from_file_location("macos_tsm_refusal", SOURCE)
tsm = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tsm)

FRENCH = "com.apple.keylayout.French"
US = "com.apple.keylayout.US"
MESSAGE = (
    "Hammer[1:2] TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED(-1) "
    "to send to port com.apple.tsm.uiserver"
)
DEADLINE = "Native selection was not observed before the fixture deadline"


def present(value):
    return {"state": "present", "value": value}


def source(identity, enabled=True, selected=True):
    return {"id": present(identity), "enabled": present(enabled), "selected": present(selected)}


def event(phase, uptime, status=0, **states):
    return {"phase": phase, "uptime": uptime, "status": status, **states}


def receipt_for(case, events):
    return {"test": present(case), "events": events}


class Parsing(unittest.TestCase):
    def test_method_reads_the_closed_bracket_or_the_trailing_name(self):
        self.assertEqual(tsm.method("-[Probe testOne]:" + FRENCH), "testOne")
        self.assertEqual(tsm.method("Probe.testTwo"), "testTwo")
        self.assertEqual(tsm.method("testA] then testB"), "testA")
        self.assertEqual(tsm.method("no case here"), "no case here")
        self.assertEqual(tsm.method("contest_x"), "contest_x")

    def test_agent_phases_keep_only_the_agent_block_of_each_phase(self):
        snapshot = "\n".join(
            [
                "  state = stray",
                "## gui/501/com.apple.TextInputMenuAgent",
                "  state = before any phase",
                "phase=before at=1",
                "  state = before the header",
                "## gui/501/com.apple.TextInputMenuAgent  ",
                "  state = running ",
                "  pid = 42",
                "  runs = 1",
                "  last exit code = 0",
                "  last terminating signal = Killed: 9",
                "  other = ignored",
                "## gui/501/com.apple.TextInputSwitcher",
                "  pid = 99",
                "## gui/501/com.apple.TextInputMenuAgent",
                "phase=after at=2",
                "  pid = 100",
                "## gui/501/com.apple.TextInputMenuAgentHelper",
                "  pid = 101",
                "xphase=no at=3",
            ]
        )
        self.assertEqual(
            tsm.agent_phases(snapshot),
            [
                {
                    "phase": "before",
                    "state": "running",
                    "pid": "42",
                    "runs": "1",
                    "last_exit_code": "0",
                    "last_terminating_signal": "Killed: 9",
                },
                {"phase": "after"},
            ],
        )

    def test_records_are_read_in_order_and_refused_when_malformed(self):
        with tempfile.TemporaryDirectory() as folder:
            session = Path(folder)
            for name, value in (("record-000002.dat", 2), ("record-000001.dat", 1)):
                (session / name).write_bytes(b'TIS_TEST_EVIDENCE {"n": %d}\n' % value)
            for ignored in ("record-1.dat", "xrecord-000003.dat", "record-000004.dat.bak"):
                (session / ignored).write_bytes(b"garbage")
            self.assertEqual(tsm.tis_receipts(session), [{"n": 1}, {"n": 2}])
            for payload in (b'OTHER {"n": 1}\n', b'TIS_TEST_EVIDENCE {"n": 1}'):
                (session / "record-000003.dat").write_bytes(payload)
                with self.assertRaisesRegex(ValueError, "^record-000003.dat is not a TIS"):
                    tsm.tis_receipts(session)

    def test_source_state_names_the_identity_and_both_flags(self):
        self.assertIsNone(tsm.source_state(None))
        self.assertEqual(
            tsm.source_state(source(FRENCH, True, False)),
            FRENCH + " enabled=true selected=false",
        )
        unread = {"state": "unread"}
        self.assertEqual(
            tsm.source_state({"id": unread, "enabled": {"state": "failed"}, "selected": unread}),
            "unread enabled=failed selected=unread",
        )

    def test_case_events_join_only_the_receipts_of_the_case(self):
        receipts = [
            receipt_for("-[P testA]:one", [1]),
            receipt_for("-[P testB]", [2]),
            {"test": {"state": "absent"}, "events": [3]},
            receipt_for("-[P testA]:two", [4, 5]),
        ]
        self.assertEqual(tsm.case_events(receipts, "testA"), [1, 4, 5])
        self.assertIsNone(tsm.case_events(receipts, "testC"))

    def test_present_reads_only_present_fields(self):
        self.assertIsNone(tsm.present(None, "id"))
        self.assertIsNone(tsm.present({}, "id"))
        self.assertIsNone(tsm.present({"id": {"state": "failed", "value": 1}}, "id"))
        self.assertEqual(tsm.present({"id": present("x")}, "id"), "x")


class Staleness(unittest.TestCase):
    def stale(self, phase="select.after", status=0, wanted=None, current=None, system=None):
        role = "target" if phase == "select.after" else "original"
        chosen = event(phase, 10.25, status, current=current or source(US, True, True))
        chosen[role] = wanted or source(FRENCH)
        if system is not None:
            chosen["systemLayout"] = system
        return tsm.stale_current([event("begin", 10.0), chosen])

    def test_every_selecting_call_reports_its_stale_current_source(self):
        for phase in ("select.after", "restore.inner.after", "restore.outer.after"):
            self.assertEqual(
                self.stale(phase),
                {
                    "phase": phase,
                    "offset_ms": 250,
                    "wanted": FRENCH + " enabled=true selected=true",
                    "current": US + " enabled=true selected=true",
                    "system_layout": None,
                    "located": None,
                },
            )

    def test_system_layout_locates_the_stale_source(self):
        for system, layout, located in (
            (present(US), US, "system"),
            (present(FRENCH), FRENCH, "process"),
            (present("com.apple.keylayout.Other"), "com.apple.keylayout.Other", None),
            ({"state": "failed", "value": US}, None, None),
        ):
            found = self.stale(system=system)
            self.assertEqual((found["system_layout"], found["located"]), (layout, located))

    def test_nothing_is_stale_without_a_complete_contradiction(self):
        self.assertIsNone(tsm.stale_current(None))
        self.assertIsNone(tsm.stale_current([]))
        self.assertIsNone(self.stale(phase="enable.after"))
        self.assertIsNone(self.stale(status=-50))
        self.assertIsNone(self.stale(status=None))
        self.assertIsNone(self.stale(wanted=source(FRENCH, False, True)))
        self.assertIsNone(self.stale(wanted=source(FRENCH, True, False)))
        self.assertIsNone(self.stale(current=source(FRENCH)))
        unread = {"id": {"state": "failed"}, "enabled": present(True), "selected": present(True)}
        self.assertIsNone(self.stale(current=unread))

    def test_an_unread_wanted_identity_is_not_located_in_the_process(self):
        wanted = {"id": {"state": "failed"}, "enabled": present(True), "selected": present(True)}
        found = self.stale(wanted=wanted)
        self.assertIsNone(found["located"])

    def test_offsets_are_milliseconds(self):
        selected = event("select.after", 110.0, target=source(FRENCH), current=source(US))
        found = tsm.stale_current([event("begin", 100.0), selected])
        self.assertEqual(found["offset_ms"], 10000)


class Timeline(unittest.TestCase):
    def test_timeline_keeps_selection_calls_with_offsets_from_the_first_event(self):
        self.assertIsNone(tsm.selection_timeline(None))
        self.assertEqual(tsm.selection_timeline([]), [])
        events = [
            event("event.probe", 1.0),
            event("select.after", 1.5, 0, target=source(FRENCH), current=source(US)),
            {"phase": "restore.before", "uptime": 2.0, "original": source(US)},
            event("x.event.after", 3.0),
        ]
        timeline = tsm.selection_timeline(events)
        self.assertEqual(
            timeline,
            [
                {
                    "phase": "select.after",
                    "offset_ms": 500,
                    "status": 0,
                    "target": FRENCH + " enabled=true selected=true",
                    "original": None,
                    "current": US + " enabled=true selected=true",
                },
                {
                    "phase": "restore.before",
                    "offset_ms": 1000,
                    "status": None,
                    "target": None,
                    "original": US + " enabled=true selected=true",
                    "current": None,
                },
                {
                    "phase": "x.event.after",
                    "offset_ms": 2000,
                    "status": 0,
                    "target": None,
                    "original": None,
                    "current": None,
                },
            ],
        )

    def test_timeline_text_names_each_call(self):
        row = {"status": None, "target": None, "original": None, "current": "c"}
        steps = [
            {**row, "phase": "select.after", "offset_ms": 1, "status": 0, "target": "t"},
            {**row, "phase": "restore.outer.after", "offset_ms": 2, "original": "o"},
            {**row, "phase": "select.before", "offset_ms": 3, "original": "o"},
            {**row, "phase": "restore.inner.after", "offset_ms": 4},
        ]
        self.assertEqual(
            tsm.timeline_text(steps),
            "select.after +1ms status=0 target=t; current=c"
            " | restore.outer.after +2ms original=o; current=c"
            " | select.before +3ms current=c"
            " | restore.inner.after +4ms current=c",
        )


class Evaluate(unittest.TestCase):
    def test_every_refusal_line_is_recognised_with_its_case(self):
        for refusal in (
            "Native selection was not observed before the fixture deadline",
            "Temporary source cleanup remains unresolved",
            'x.swift: caught error: "unavailable"',
            "The captured current source must be enabled and selected",
        ):
            found = tsm.evaluate("Test Case '-[P testA]' started.\r\n" + refusal + "\r\n")
            self.assertEqual(found["state"], "fixture_refusal_unclassified")
            self.assertEqual(found["first_refusal"], {"case": "testA", "line": refusal})

    def test_full_receipt_without_refusal(self):
        self.assertEqual(
            tsm.evaluate("noise\n" + MESSAGE + "\nall passed\n"),
            {
                "schema": 1,
                "state": "no_fixture_refusal",
                "unanswered_count": 1,
                "first_unanswered": {"case": None, "status": -1, "line": MESSAGE},
                "refusal_count": 0,
                "first_refusal": None,
                "agent": [],
                "tis_session": "absent",
                "tis_record_count": None,
                "selection_timeline": None,
                "stale_current": None,
            },
        )

    def test_order_decides_whether_the_server_is_blamed(self):
        before = tsm.evaluate(MESSAGE + "\n" + DEADLINE)
        self.assertEqual(before["state"], "tsm_uiserver_unanswered")
        after = tsm.evaluate(DEADLINE + "\n" + MESSAGE)
        self.assertEqual(after["state"], "fixture_refusal_unclassified")
        self.assertEqual((after["unanswered_count"], after["refusal_count"]), (1, 1))

    def test_counts_and_first_entries_cover_every_line(self):
        transcript = "\n".join(
            [
                "Test Case '-[P testA]' started.",
                MESSAGE,
                MESSAGE.replace("(-1)", "(-2)"),
                DEADLINE,
                "Test Case '-[P testB]' started.",
                "Temporary source cleanup remains unresolved",
            ]
        )
        found = tsm.evaluate(transcript, "phase=before x\n", [])
        self.assertEqual(found["unanswered_count"], 2)
        self.assertEqual(found["first_unanswered"]["status"], -1)
        self.assertEqual(found["refusal_count"], 2)
        self.assertEqual(found["first_refusal"], {"case": "testA", "line": DEADLINE})
        self.assertEqual(found["agent"], [{"phase": "before"}])
        self.assertEqual((found["tis_session"], found["tis_record_count"]), ("read", 0))
        self.assertIsNone(found["selection_timeline"])

    def test_records_of_the_refused_case_decide_the_stale_state(self):
        for system, state in (
            (present(US), "system_current_layout_stale"),
            (present(FRENCH), "process_current_source_stale"),
            (None, "current_source_stale_unlocated"),
        ):
            selected = event("select.after", 1.0, 0, target=source(FRENCH), current=source(US))
            selected["systemLayout"] = system
            found = tsm.evaluate(
                "Test Case '-[P testA]' started.\n" + DEADLINE,
                receipts=[receipt_for("-[P testA]", [selected])],
            )
            self.assertEqual(found["state"], state)
            self.assertEqual(found["tis_record_count"], 1)
            self.assertEqual(found["selection_timeline"][0]["phase"], "select.after")
            self.assertEqual(found["stale_current"]["offset_ms"], 0)

    def test_first_message_and_first_refusal_decide(self):
        self.assertEqual(
            tsm.evaluate("\n".join([MESSAGE, DEADLINE, MESSAGE.replace("-1", "-2")]))["state"],
            "tsm_uiserver_unanswered",
        )
        later = "Temporary source cleanup remains unresolved"
        self.assertEqual(
            tsm.evaluate("\n".join([DEADLINE, MESSAGE, later]))["state"],
            "fixture_refusal_unclassified",
        )
        receipts = [receipt_for("Probe.testA", [event("begin", 1.0)])]
        transcript = "\n".join(
            [
                "Test Case 'Probe.testA' started.",
                DEADLINE,
                "Test Case 'Probe.testB' started.",
                later,
            ]
        )
        found = tsm.evaluate(transcript, receipts=receipts)
        self.assertEqual(found["first_refusal"]["case"], "testA")
        self.assertEqual(found["selection_timeline"][0]["phase"], "begin")

    def test_records_without_a_refusal_are_only_counted(self):
        found = tsm.evaluate("passed", receipts=[])
        self.assertEqual(found["state"], "no_fixture_refusal")
        self.assertIsNone(found["selection_timeline"])


if __name__ == "__main__":
    unittest.main()
