# tools/diagnostics/hs274/stream/hs274_stream.py
"""Validate complete stream frames and compare them with independent native capture."""

import json
import uuid
from pathlib import Path

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "baseline"))

from hs274_capture import decimal, integer, unique_object, validate_cookie
from hs274_baseline_frames import BaselineFrames


def read_stream(output, partial=False, *, historical_baseline=False):
    """During observation, inspect only complete lines; final reads reject truncation."""
    if type(historical_baseline) is not bool:
        raise ValueError("Invalid historical replay mode")
    if partial:
        output = output[: output.rfind("\n") + 1]
        if not output:
            return None
    if not output or not output.endswith("\n"):
        raise ValueError("Missing or truncated stream receipt")
    frames = [json.loads(line, object_pairs_hook=unique_object) for line in output.splitlines()]
    opened = frames[0]
    fields = {"version", "kind", "coverage", "incarnation", "lease"}
    expected_open = fields | (
        {"baseline"} if isinstance(opened, dict) and "baseline" in opened else set()
    )
    if (
        not isinstance(opened, dict)
        or set(opened) != expected_open
        or opened.get("kind") != "opened"
    ):
        raise ValueError("Missing stream handshake")
    if (
        type(opened["version"]) is not int
        or opened["version"] != 1
        or opened["coverage"] != "fixture_only"
    ):
        raise ValueError("Unexpected stream protocol or coverage")
    incarnation = opened["incarnation"]
    if not isinstance(incarnation, str):
        raise ValueError("Invalid producer incarnation")
    identifier = uuid.UUID(incarnation)
    if not identifier.int or str(identifier) != incarnation:
        raise ValueError("Noncanonical producer incarnation")
    decimal(opened["lease"], minimum=1)
    # Historical native receipts predate baseline transfer. Decoding them is
    # evidence replay, never admission of that producer to the live consumer.
    if "baseline" not in opened and not historical_baseline:
        raise ValueError("Current stream requires a version-2 baseline")
    baseline = (
        BaselineFrames(opened["baseline"], historical_replay=historical_baseline)
        if "baseline" in opened
        else None
    )
    records = []
    for frame in frames[1:]:
        if (
            not isinstance(frame, dict)
            or not fields <= set(frame)
            or not isinstance(frame.get("kind"), str)
        ):
            raise ValueError("Invalid stream frame")
        for field in fields - {"kind"}:
            if type(frame[field]) is not type(opened[field]) or frame[field] != opened[field]:
                raise ValueError("Stream session identity changed")
        if frame.get("kind") in {"baseline", "baseline_ready"}:
            if baseline is None:
                raise ValueError("Unannounced stream baseline")
            baseline.accept(frame, fields)
            continue
        if baseline is not None and not baseline.complete:
            raise ValueError("Raw input preceded baseline completion")
        if set(frame) != fields | {"records"} or frame.get("kind") != "batch":
            raise ValueError("Unexpected stream frame or lost coverage")
        if not isinstance(frame["records"], list) or not frame["records"]:
            raise ValueError("Empty or invalid published batch")
        for row in frame["records"]:
            expected = {
                "sequence",
                "device",
                "timestamp",
                "value",
                "has_page",
                "has_usage",
                "page",
                "usage",
                "has_cookie",
                "cookie",
            }
            if not isinstance(row, dict) or set(row) != expected:
                raise ValueError("Invalid stream record fields")
            decoded = dict(row)
            for field in ("sequence", "device", "timestamp"):
                decoded[field] = decimal(row[field], minimum=0 if field == "timestamp" else 1)
            decoded["value"] = decimal(row["value"], -(1 << 63), (1 << 63) - 1)
            for field in ("page", "usage"):
                integer(row[field], field, -(1 << 31), (1 << 31) - 1)
            validate_cookie(row)
            for field in ("has_page", "has_usage"):
                if type(row[field]) is not bool:
                    raise ValueError("Invalid stream usage presence flag")
            if decoded["sequence"] != len(records) + 1:
                raise ValueError("Stream sequence is missing, duplicated or reordered")
            records.append(decoded)
    result = {"opened": opened, "records": records}
    if baseline is not None:
        result["baseline"] = baseline.result()
    return result


def validate_successor(previous, opened, *, historical_baseline=False):
    """Require the next lease in one producer, with its own sampled baseline."""
    for envelope in (previous, opened):
        read_stream(json.dumps(envelope) + "\n", historical_baseline=historical_baseline)
        if "baseline" not in envelope:
            raise ValueError("Successor capture requires a sampled baseline")
    stable = {field: value for field, value in previous.items() if field != "baseline"}
    stable["lease"] = str(decimal(previous["lease"], minimum=1) + 1)
    if {field: value for field, value in opened.items() if field != "baseline"} != stable:
        raise ValueError("Successor capture changed producer identity or skipped a lease")
    if decimal(opened["baseline"]["boundary"]) <= decimal(previous["baseline"]["boundary"]):
        raise ValueError("Successor capture did not advance its acquisition boundary")


def fixture_records(records, device):
    """Project validated global records into the reference's per-device sequence."""
    selected = []
    for row in records:
        if row["device"] == device:
            selected.append(dict(row, sequence=len(selected) + 1))
    return selected


def validate_stream(output, capture, *, historical_baseline=False):
    """Compare the exact fixture subsequence while retaining all validated input."""
    stream = read_stream(output, historical_baseline=historical_baseline)
    reference = capture["records"]
    devices = {row["device"] for row in reference}
    if len(devices) != 1:
        raise ValueError("Independent capture must identify one nonempty fixture")
    if fixture_records(stream["records"], next(iter(devices))) != reference:
        raise ValueError("Stream differs from independent native capture")
    return stream


def fixture_drain(device, *, held=False):
    """Require the complete recorded fixture shape, including trailing auxiliaries."""
    filename = "hs274-native-cookie-held.json" if held else "hs274-native-capture.json"
    reference = json.loads(
        (Path(__file__).resolve().parents[2] / "fixtures" / filename).read_text(encoding="utf-8")
    )
    if held:
        reference = reference["capture"]
    expected = [
        {
            key: value
            for key, value in row.items()
            if key not in ("timestamp", "device", "has_cookie", "cookie")
        }
        for row in reference["records"]
    ]
    if not expected:
        raise ValueError("Missing native fixture drain reference")

    def complete(stream):
        rows = fixture_records(stream["records"], device)
        if len(rows) > len(expected):
            raise ValueError("Native fixture emitted additional records before drain")
        for index, row in enumerate(rows):
            # Drain checks event shape; validate_stream separately compares every
            # cookie with the independent receipt from this exact native run.
            actual = {
                key: value
                for key, value in row.items()
                if key not in ("timestamp", "device", "has_cookie", "cookie")
            }
            if row["device"] != device or actual != expected[index]:
                raise ValueError("Native fixture stream differs from its drain reference")
        return len(rows) == len(expected)

    return complete


def validate_interruption(output, expected_opened, *, historical_baseline=False):
    """Require one explicit terminal loss for the new idle observation lease."""
    lines = output.splitlines(keepends=True)
    if len(lines) < 2 or any(not line.endswith("\n") for line in lines):
        raise ValueError("Missing or unexpected interruption frames")
    prefix = read_stream("".join(lines[:-1]), historical_baseline=historical_baseline)
    if prefix["records"] or ("baseline" in prefix and not prefix["baseline"]["complete"]):
        raise ValueError("Interruption did not follow a completed idle baseline")
    opened = prefix["opened"]
    if opened != expected_opened:
        raise ValueError("Interruption belongs to another capture session")
    terminal = json.loads(lines[-1], object_pairs_hook=unique_object)
    expected = dict(opened, kind="lost", reason="interrupted")
    expected.pop("baseline", None)
    if (
        not isinstance(terminal, dict)
        or set(terminal) != set(expected)
        or any(
            type(terminal[key]) is not type(value) or terminal[key] != value
            for key, value in expected.items()
        )
    ):
        raise ValueError("Capture did not report the expected monitor interruption")
    return {"opened": opened, "terminal": terminal}
