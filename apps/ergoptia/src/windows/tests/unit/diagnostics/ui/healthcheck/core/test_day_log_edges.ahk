; tests/unit/diagnostics/ui/healthcheck/core/test_day_log_edges.ahk

; ==============================================================================
; MODULE: Day Log Edge Tests
; DESCRIPTION:
; The refusals of the day log by their whole message, the lines it leaves in the
; log for each outcome and the size of the blocks it redacts.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

_HCDE_Refusals() {
	AssertEqual("day_log: the limits must be the parsed day_log.json.", _LXO_Message(DayLog_CheckLimits.Bind("x")))
	for Key in ["max_bytes", "preview_head_lines", "preview_tail_lines", "preview_line_max_chars"] {
		Limits := _HCDL_Limits()
		Limits[Key] := 0
		AssertEqual("day_log: " . Key . " must be a positive integer.", _LXO_Message(_HCDL_Collect.Bind("a", Limits)))
	}
	AssertEqual("day_log: the file size is unknown.", _LXO_Message(_HCDL_Collect.Bind("a", _HCDL_Limits(), -1)))
	AssertEqual("day_log: the log text is missing.", _LXO_Message(_HCDL_Collect.Bind(0, _HCDL_Limits())))
}
Test("day log: a refused argument is named, the limits first (day-log-refusals)", _HCDE_Refusals)

_HCDE_Grown() {
	Grown := _HCDL_Collect("abcdefghij", _HCDL_Limits(10), 10)
	AssertEqual(false, Grown["ok"])
	AssertEqual(10, Grown["cap_bytes"])
	Empty := _HCDL_Collect("`n", _HCDL_Limits())
	AssertEqual("1 0 0", Empty["ok"] . " " . Empty["lines"] . " " . Empty["bytes"], "a log of one empty line")
	Private := Chr(0xE000)
	AssertEqual(Private . Chr(0x2026), _DayLog_Cut(Private . "a", 1), "a private character is one character")
}
Test("day log: a text grown past the cap is refused with both sizes (day-log-grown)", _HCDE_Grown)

_HCDE_Blocks() {
	Raw := "", Sizes := []
	loop 600
		Raw .= "line`n"
	Redact := (Self, Text, *) => (Sizes.Push(StrSplit(Text, "`n").Length), Text)
	_LXO_With(Redact_Apply, Redact, _HCDL_Collect.Bind(Raw, _HCDL_Limits(100000)))
	AssertEqual("256|256|88|", _CWL_Join(Sizes), "a call of the redactor costs as much for one line as for a block")
}
Test("day log: a day is redacted 256 lines a call (day-log-block-size)", _HCDE_Blocks)

_HCDE_Fresh() {
	PlatformChildExpect("day_log.ahk", "fresh", "0")
}
Test("day log: nothing is retained before the first collection (day-log-fresh)", _HCDE_Fresh)

_HCDE_Said() {
	Config := Map("day_log", _HCDL_Limits(10), "redaction", HealthCheck_Config()["redaction"])
	Snapshot := Map("driver", "windows"), Caps := []
	Say(Answer) {
		global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
		LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
		_LXO_With(_DayLog_ReadToday, (Self, Cap) => (Caps.Push(Cap), Answer),
			HealthCheck_DayLogPrepare.Bind(Snapshot, Config, _HCDL_Context()))
		return RegExReplace(_ENR_Logged(), "m)^.*?\[(\w+)\] \[HealthCheckDayLog\] ", "$1 ")
	}
	Begin := "START Collecting today's log for the report…`n"
	AssertEqual(Begin . "WARNING Today's log does not exist yet; nothing to attach.`n", Say(Map("found", false)))
	AssertEqual(10, Caps[1], "the file is read up to the cap")
	AssertEqual(Begin . "WARNING Today's log delivery did not settle; no stale attachment was retained.`n",
		Say(Map("found", false, "reason", "failed")))
	AssertEqual(Begin . "WARNING Today's log is not attachable: too_large (11 of 10 bytes).`n",
		Say(Map("found", true, "size", 11, "text", "")))
	AssertEqual(Begin . "SUCCESS Today's log is ready: 1 lines, 2 bytes.`n",
		Say(Map("found", true, "size", 2, "text", "a`n")))
	HealthCheck_DayLogDiscard(Snapshot)
}
Test("day log: each outcome is logged with its numbers (day-log-said)", _LEX_Isolated.Bind(_HCDE_Said))

_HCDE_Unflushed() {
	Answer := _LXO_With(LoggerFlushForRead, (*) => false, _DayLog_ReadToday.Bind(100))
	AssertEqual(false, Answer["found"])
	AssertEqual("failed", Answer["reason"])
	AssertEqual(0, Answer["size"])
	AssertEqual("", Answer["text"])
	AssertEqual(4, Answer.Count)
}
Test("day log: a log whose lines are still in memory is not read (day-log-unflushed)", _HCDE_Unflushed)
