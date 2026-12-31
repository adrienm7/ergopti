# tools/diagnostics/hs274/baseline/hs274_capture.py
"""Validate the finite owned HID capture independently of Quartz output."""

import json

MARKER = "HS274_RAW_CAPTURE "


def unique_object(pairs):
    """Do not let a duplicate JSON field hide a conflicting native value."""
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate native capture field: " + key)
        result[key] = value
    return result


def integer(value, name, minimum=0, maximum=(1 << 64) - 1):
    """Reject coercion and values outside the producer's native representation."""
    if type(value) is not int or not minimum <= value <= maximum:
        raise ValueError(f"Invalid capture integer: {name}")
    return value


def decimal(value, minimum=0, maximum=(1 << 64) - 1):
    """Require exact canonical decimal strings, without numeric coercion."""
    if not isinstance(value, str) or not value or not value.isascii():
        raise ValueError("Expected an ASCII decimal string")
    if len(value) > len(str(minimum)) + len(str(maximum)):
        raise ValueError("Stream decimal is too long")
    parsed = int(value)
    if str(parsed) != value:
        raise ValueError("Noncanonical stream decimal")
    return integer(parsed, "stream decimal", minimum, maximum)


def read_capture(output, device):
    """Validate every raw record and retain decoded keyboard rows with timestamps."""
    integer(device, "expected device", minimum=1)
    lines = [line for line in output.splitlines(keepends=True) if line.startswith(MARKER)]
    if len(lines) != 1 or not lines[0].endswith("\n"):
        raise ValueError("Expected one complete native capture receipt")
    capture = json.loads(lines[0][len(MARKER) :], object_pairs_hook=unique_object)
    if not isinstance(capture, dict) or capture.get("coverage") != "fixture_only":
        raise ValueError("Unexpected physical capture coverage")
    records = capture.get("records")
    if not isinstance(records, list) or not records:
        raise ValueError("Native physical capture is empty")
    if integer(capture.get("seen"), "seen") != len(records):
        raise ValueError("Native physical capture lost records")
    for field in ("overflow", "contention"):
        if integer(capture.get(field), field) != 0:
            raise ValueError("Native physical capture reported " + field)
    keyboard = []
    for sequence, row in enumerate(records, 1):
        if not isinstance(row, dict):
            raise ValueError("Invalid native capture record")
        if integer(row.get("sequence"), "sequence", minimum=1) != sequence:
            raise ValueError("Native physical capture sequence gap")
        if integer(row.get("device"), "device", minimum=1) != device:
            raise ValueError("Native physical capture contains another device")
        integer(row.get("timestamp"), "timestamp")
        integer(row.get("value"), "value", -(1 << 63), (1 << 63) - 1)
        if "has_cookie" in row or "cookie" in row:
            validate_cookie(row)
        for field in ("page", "usage"):
            integer(row.get(field), field, -(1 << 31), (1 << 31) - 1)
        for field in ("has_page", "has_usage"):
            if type(row.get(field)) is not bool:
                raise ValueError("Invalid native usage presence flag")
        if row["has_page"] and row["page"] == 7:
            if row["has_usage"] and row["usage"] == -1:
                # Native auxiliary elements accompany decoded key edges. Keep
                # their original values in the receipt, without another credit.
                continue
            if row["has_usage"] and row["usage"] in (1, 2, 3):
                if row["value"] != 0:
                    raise ValueError("Native capture contains an active HID keyboard error")
                continue
            keyboard.append(row)
    return capture, keyboard


def validate_cookie(row):
    """Keep a missing historical identity distinct from a native cookie, including zero."""
    if type(row.get("has_cookie")) is not bool:
        raise ValueError("Invalid native cookie presence flag")
    cookie = integer(row.get("cookie"), "cookie", maximum=(1 << 32) - 1)
    if not row["has_cookie"] and cookie != 0:
        raise ValueError("Absent native cookie has a value")


def validate_capture(output, device):
    """Require the original Escape/Space scenario after shared loss validation."""
    capture, rows = read_capture(output, device)
    keyboard = [(row["usage"] if row["has_usage"] else None, row["value"]) for row in rows]
    if keyboard != [(41, 1), (41, 0), (44, 1), (44, 0)]:
        raise ValueError(f"Unexpected physical Escape/Space transitions: {keyboard}")
    return capture
