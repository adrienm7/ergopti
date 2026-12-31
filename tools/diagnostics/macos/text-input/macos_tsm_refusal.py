#!/usr/bin/env python3
# tools/diagnostics/macos/text-input/macos_tsm_refusal.py
"""Name the state behind a native keyboard-source refusal.

TISSelectInputSource returns noErr, but the selection is applied only after
HIToolbox reaches com.apple.tsm.uiserver, the port TextInputMenuAgent serves.
When that agent does not answer, HIToolbox prints one line per message,

    TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED(-1) to send to
    port com.apple.tsm.uiserver

Every hosted refusal seen so far (a selection deadline, an unresolved cleanup,
then "unavailable" for every later case) followed such lines. Stopping
TextInputMenuAgent, or TextInputSwitcher behind it, prints them too, but the
cohort then still passes (probe run 43189848716 on Intel), and so did stopping
both, or stopping or killing either while the cohort selected; a fresh Intel
runner's passing cohort printed four such lines (probe run 43194666371). An
unanswered server is therefore the state the refusals share, not their cause.

This owner reads the cohort transcript and the agent snapshot taken around it
(macos_text_input_agents.sh) and writes a receipt whose state is one of:

- system_current_layout_stale: the refused case's own records show a select
  or restore call after which the source it selected reads enabled and
  selected, yet TISCopyCurrentKeyboardInputSource names another source, and
  so does the current layout com.apple.HIToolbox publishes to every process
  (AppleCurrentKeyboardLayoutInputSourceID, recorded as systemLayout): the
  selected list moved and the system's current layout did not. A fresh
  process reads the same stale layout, and selecting the already-selected
  source again does not move it. The TIS cache probe saw it twice in run
  44025301586 (macOS 26 and Intel, each in its application mode), then not
  once in some 20,000 more steps of every mode, so what triggers it is open;
- process_current_source_stale: the same call, but the system's current
  layout is the selected source: only this process's view is stale;
- current_source_stale_unlocated: the same call in records without the
  system layout, so where the stale source lives is not known. Both
  refusals whose records were read (runs 43277967473 and 43276494558,
  2026-11-12) are this, on the first restore from French to US, with the
  TextInputMenuAgent pid and run count unchanged; every later case then
  captured the stale French as its original, and in run 43276494558 a new
  XCTest process (the next step) read a current source that was not
  selected, so that state outlived the process;
- tsm_uiserver_unanswered: a fixture refusal follows an unanswered message;
- fixture_refusal_unclassified: a fixture refusal without either;
- no_fixture_refusal: the cohort holds no selection refusal.

With --tis-session, it also reads the bounded diagnostic records the cohort's
KeyboardSourceTestDiagnostics published ({tools}/diagnostics/macos/xctest/tis_evidence_transport.cjs
validates that session first) and copies the first refused case's selection
timeline into the receipt and the annotation: each enable, select, restore and
disable call with its offset, status and the target and current sources'
enabled and selected state. The annotation is in the job log, which stays
readable where the uploaded evidence is not.

It never changes the cohort verdict: the selected-receipt judge still fails the
step. It prints a GitHub error annotation naming the state, so a failed run
says what the text-input services were doing instead of only that a deadline
passed.
"""

import argparse
import json
import re
import sys
from pathlib import Path

UNANSWERED = re.compile(
    r"TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED\((-?\d+)\) "
    r"to send to port com\.apple\.tsm\.uiserver"
)
CASE_STARTED = re.compile(r"^Test Case '(.+)' started\.")
# The refusal lines KeyboardSourceSelectionFixture and NumberRowSourceProbeTests write.
REFUSALS = (
    "Native selection was not observed before the fixture deadline",
    "Temporary source cleanup remains unresolved",
    'caught error: "unavailable"',
    "The captured current source must be enabled and selected",
)
AGENT = "com.apple.TextInputMenuAgent"
RECORD_PREFIX = b"TIS_TEST_EVIDENCE "
RECORD_NAME = re.compile(r"^record-\d{6}\.dat$")
# Probe reads around each synthesized event say nothing about the selection.
TIMELINE_SKIPPED = re.compile(r"^event\.")
# The source each selecting call asks for: its target, or the original it restores.
SELECTING_CALLS = {
    "select.after": "target",
    "restore.inner.after": "original",
    "restore.outer.after": "original",
}
# Where the stale current source lives, from the system layout the record holds.
STALE_STATES = {
    "system": "system_current_layout_stale",
    "process": "process_current_source_stale",
    None: "current_source_stale_unlocated",
}
AGENT_FIELDS = re.compile(r"^\s*(state|pid|runs|last exit code|last terminating signal) = (.+)$")


def method(identity):
    """The bare test method of an XCTest case identity.

    NumberRowSourceProbeTests names each selection's record after the case and
    the source it selects ("-[Class testName]:com.apple.keylayout.French"), so
    the method is the one the bracketed identity closes, wherever it ends.
    """
    match = re.search(r"\b(test\w+)\]", identity) or re.search(r"\b(test\w+)$", identity)
    return match.group(1) if match else identity


def agent_phases(snapshot):
    """TextInputMenuAgent's launchd fields for each snapshot phase, in order."""
    phases = []
    current = None
    in_agent = False
    for line in snapshot.splitlines():
        phase = re.match(r"^phase=(\S+) ", line)
        if phase:
            current = {"phase": phase.group(1)}
            phases.append(current)
            in_agent = False
            continue
        if line.startswith("## "):
            in_agent = line.rstrip().endswith("/" + AGENT)
            continue
        if in_agent and current is not None:
            field = AGENT_FIELDS.match(line)
            if field:
                current[field.group(1).replace(" ", "_")] = field.group(2).strip()
    return phases


def tis_receipts(session):
    """The diagnostic receipts of a TIS evidence session folder, in record order."""
    receipts = []
    for record in sorted(path for path in session.iterdir() if RECORD_NAME.match(path.name)):
        data = record.read_bytes()
        if not data.startswith(RECORD_PREFIX) or not data.endswith(b"\n"):
            raise ValueError(f"{record.name} is not a TIS diagnostic record")
        receipts.append(json.loads(data[len(RECORD_PREFIX) : -1].decode("utf-8")))
    return receipts


def source_state(state):
    """`<id> enabled=<e> selected=<s>` of one recorded source, or None when absent."""
    if state is None:
        return None
    identity = state["id"]
    name = identity["value"] if identity["state"] == "present" else identity["state"]

    def flag(field):
        value = state[field]
        return str(value["value"]).lower() if value["state"] == "present" else value["state"]

    return f"{name} enabled={flag('enabled')} selected={flag('selected')}"


def case_events(receipts, case):
    """The events of every receipt for test method `case`, in record order, or None.

    A case that selects several sources publishes one receipt per selection.
    """
    matching = [
        receipt
        for receipt in receipts
        if receipt["test"]["state"] == "present" and method(receipt["test"]["value"]) == case
    ]
    if not matching:
        return None
    return [event for receipt in matching for event in receipt["events"]]


def present(state, field):
    """The value of one recorded field, or None when it was not read."""
    if state is None or state.get(field, {}).get("state") != "present":
        return None
    return state[field]["value"]


def stale_current(events):
    """The first selecting call the system applied but the process did not see, or None.

    After the call, the source it asked for reads enabled and selected, while the
    process's current source is another one.
    """
    if not events:
        return None
    start = events[0]["uptime"]
    for event in events:
        role = SELECTING_CALLS.get(event["phase"])
        if role is None or event.get("status") != 0:
            continue
        wanted, current = event.get(role), event.get("current")
        if (
            present(wanted, "enabled") is True
            and present(wanted, "selected") is True
            and present(current, "id") is not None
            and present(current, "id") != present(wanted, "id")
        ):
            system = event.get("systemLayout")
            system_id = system["value"] if system and system.get("state") == "present" else None
            if system_id is not None and system_id == present(current, "id"):
                located = "system"
            elif system_id is not None and system_id == present(wanted, "id"):
                located = "process"
            else:
                located = None
            return {
                "phase": event["phase"],
                "offset_ms": round((event["uptime"] - start) * 1000),
                "wanted": source_state(wanted),
                "current": source_state(current),
                "system_layout": system_id,
                "located": located,
            }
    return None


def selection_timeline(events):
    """The selection calls of a case's events; offsets count from its first event."""
    if events is None:
        return None
    if not events:
        return []
    start = events[0]["uptime"]
    return [
        {
            "phase": event["phase"],
            "offset_ms": round((event["uptime"] - start) * 1000),
            "status": event.get("status"),
            "target": source_state(event.get("target")),
            "original": source_state(event.get("original")),
            "current": source_state(event.get("current")),
        }
        for event in events
        if not TIMELINE_SKIPPED.match(event["phase"])
    ]


def timeline_text(timeline):
    """One annotation sentence per timeline, short enough for a job log line."""
    steps = []
    for event in timeline:
        status = "" if event["status"] is None else f" status={event['status']}"
        target = "" if event["target"] is None else f" target={event['target']};"
        restored = event["phase"].startswith("restore.") and event["original"] is not None
        original = f" original={event['original']};" if restored else ""
        steps.append(
            f"{event['phase']} +{event['offset_ms']}ms{status}{target}{original} current={event['current']}"
        )
    return " | ".join(steps)


def evaluate(transcript, snapshot="", receipts=None):
    """Classify one cohort transcript; see the module docstring for the states."""
    case = None
    unanswered = []
    refusals = []
    lines = transcript.replace("\r\n", "\n").splitlines()
    for line in lines:
        started = CASE_STARTED.match(line)
        if started:
            case = method(started.group(1))
            continue
        message = UNANSWERED.search(line)
        if message:
            unanswered.append({"case": case, "status": int(message.group(1)), "line": line})
            continue
        if any(refusal in line for refusal in REFUSALS):
            refusals.append({"case": case, "line": line})
    events = None
    if refusals and receipts is not None:
        events = case_events(receipts, refusals[0]["case"])
    stale = stale_current(events)
    if not refusals:
        state = "no_fixture_refusal"
    elif stale is not None:
        state = STALE_STATES[stale["located"]]
    # Whole lines: a refusal can repeat the start of an earlier, longer line.
    elif unanswered and lines.index(unanswered[0]["line"]) < lines.index(refusals[0]["line"]):
        state = "tsm_uiserver_unanswered"
    else:
        state = "fixture_refusal_unclassified"
    return {
        "schema": 1,
        "state": state,
        "unanswered_count": len(unanswered),
        "first_unanswered": unanswered[0] if unanswered else None,
        "refusal_count": len(refusals),
        "first_refusal": refusals[0] if refusals else None,
        "agent": agent_phases(snapshot),
        "tis_session": "absent" if receipts is None else "read",
        "tis_record_count": None if receipts is None else len(receipts),
        "selection_timeline": selection_timeline(events),
        "stale_current": stale,
    }


def annotation(receipt):
    """The GitHub error line of a refused cohort, or None when nothing was refused."""
    if receipt["state"] == "no_fixture_refusal":
        return None
    line = state_annotation(receipt)
    timeline = receipt["selection_timeline"]
    if receipt["tis_session"] == "read":
        if timeline is None:
            line += (
                f" The TIS session's {receipt['tis_record_count']} records hold none for "
                f"{receipt['first_refusal']['case']}."
            )
        else:
            line += " Selection timeline: " + timeline_text(timeline)
    return line


def state_annotation(receipt):
    """The state sentence of a refused cohort's annotation."""
    refusal = receipt["first_refusal"]
    if receipt["state"] in STALE_STATES.values():
        stale = receipt["stale_current"]
        where = {
            "system_current_layout_stale": (
                "and the system's current layout (com.apple.HIToolbox) stayed "
                f"{stale['system_layout']} too: the selected list moved, the current layout did not."
            ),
            "process_current_source_stale": (
                f"while the system's current layout is {stale['system_layout']}: "
                "only the test process's view is stale."
            ),
            "current_source_stale_unlocated": (
                "and these records do not hold the system's current layout, "
                "so whether only this process is stale is not known."
            ),
        }[receipt["state"]]
        return (
            f"::error::Native keyboard-source refusal: {receipt['state']}. "
            f"In {refusal['case']}, {stale['phase']} (+{stale['offset_ms']}ms) left "
            f"{stale['wanted']} while the current source stayed {stale['current']}, {where}"
        )
    if receipt["state"] == "tsm_uiserver_unanswered":
        first = receipt["first_unanswered"]
        return (
            "::error::Native keyboard-source refusal: tsm_uiserver_unanswered. "
            f"com.apple.tsm.uiserver (TextInputMenuAgent) did not answer (status {first['status']}, "
            f"{receipt['unanswered_count']} messages, first in {first['case']}) before the "
            f"selection in {refusal['case']} was refused. An unanswered server alone does not "
            "refuse a selection and passing cohorts print it too, so this names the runner "
            "state, not a proven cause."
        )
    return (
        "::error::Native keyboard-source refusal: fixture_refusal_unclassified. "
        f"{refusal['case']} was refused without an unanswered com.apple.tsm.uiserver message."
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--agents", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    parser.add_argument("--tis-session", type=Path)
    args = parser.parse_args(argv)
    snapshot = args.agents.read_text(encoding="utf-8", errors="replace")
    receipts = None if args.tis_session is None else tis_receipts(args.tis_session)
    receipt = evaluate(args.log.read_text(encoding="utf-8", errors="replace"), snapshot, receipts)
    with args.receipt.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(receipt, stream, sort_keys=True)
        stream.write("\n")
    line = annotation(receipt)
    if line is not None:
        print(line)
    print(f"text-input refusal receipt: state={receipt['state']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
