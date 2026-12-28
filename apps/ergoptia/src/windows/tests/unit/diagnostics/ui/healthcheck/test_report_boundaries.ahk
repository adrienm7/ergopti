; tests/unit/diagnostics/ui/healthcheck/test_report_boundaries.ahk

; ==============================================================================
; MODULE: Diagnostics Report Boundaries Tests
; DESCRIPTION:
; Small promises of the report actions: a saved report that cannot be written
; says so, a saved file is opened by its quoted path, a preview line counts
; characters at the lowest surrogate, a dropped day log releases its snapshot,
; an accepted copy keeps its text and a silent HID device has no name. Nothing is started and no file leaves
; the temporary folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk

_HCRB_SaveRefused() {
	Dir := A_Temp . "\hc-report-bounds-" . A_ScriptHwnd
	Message := ""
	try {
		try _HCReport_Save(Dir, "a.md", "x", (*) => 0)
		catch as Err
			Message := Err.Message
		AssertEqual("The complete diagnostics attachment could not be written.", Message)
	} finally DirDelete(Dir, true)
}
Test("diagnostics report: a refused attachment write is named (healthcheck-report-bounds)", _HCRB_SaveRefused)

; A path with spaces must reach the shell as one argument.
_HCRB_Open() {
	Started := []
	_HCPW_WithStubs([[_HCReport_Start, (Line) => (Started.Push(Line), true)]],
		() => (_HCReport_Open(A_ScriptFullPath), _HCReport_Open(A_ScriptDir)))
	AssertEqual('"' . A_ScriptFullPath . '"', Started[1], "a file opens with its default program")
	AssertEqual(ShellRunner_SystemProgramCommand("explorer.exe", '"' . A_ScriptDir . '"'), Started[2],
		"a folder opens in Explorer")
}
Test("diagnostics report: a file and a folder are opened by their quoted path (healthcheck-report-bounds)",
	_HCRB_Open)

_HCRB_Surrogates() {
	; U+10400 is D801 DC00: its second unit is the first low surrogate
	Letter := Chr(0x10400)
	AssertEqual(Letter . Letter, _DayLog_Cut(Letter . Letter, 2))
	AssertEqual(Letter . Chr(0x2026), _DayLog_Cut(Letter . Letter, 1))
	; U+103FF is D800 DFFF, the last low surrogate
	Last := Chr(0x103FF)
	AssertEqual(Last . Last, _DayLog_Cut(Last . Last, 2))
}
Test("day log: a preview counts every supplementary character once (healthcheck-report-bounds)", _HCRB_Surrogates)

_HCRB_Discard() {
	Snapshot := Map("day_log_attachment", Map("included", true))
	State := _DayLog_State()
	SavedSnapshot := State["snapshot"], SavedResult := State["result"]
	try {
		State["snapshot"] := Snapshot, State["result"] := Map("text", "private")
		HealthCheck_DayLogDiscard(Snapshot)
		AssertEqual(0, State["result"], "the redacted log text is released")
		AssertEqual(0, State["snapshot"], "with the snapshot it was prepared for")
		AssertFalse(Snapshot.Has("day_log_attachment"))
	} finally State["snapshot"] := SavedSnapshot, State["result"] := SavedResult
}
Test("day log: dropping it releases the text and its snapshot (healthcheck-report-bounds)", _HCRB_Discard)

; A log whose delivery did not settle is stale: nothing of it is read.
_HCRB_Unsettled() {
	Read := 0
	_HCPW_WithStubs([[LoggerFlushForRead, (*) => false], [FSReadStrict, (*) => ++Read]], Run)
	Run() {
		Got := _DayLog_ReadToday(1000000)
		AssertEqual(0, Got["found"])
		AssertEqual("failed", Got["reason"])
	}
	AssertEqual(0, Read)
}
Test("day log: an unsettled log is not attached (healthcheck-report-bounds)", _HCRB_Unsettled)

_HCRB_UnknownSize() {
	Message := ""
	try DayLog_Collect("a", -1, Map(), Map(), Map("max_bytes", 1, "preview_head_lines", 1,
		"preview_tail_lines", 1, "preview_line_max_chars", 1))
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("day_log: the file size is unknown.", Message)
}
Test("day log: an unknown file size is named (healthcheck-report-bounds)", _HCRB_UnknownSize)

_HCRB_Copy() {
	Config := HealthCheck_Config()
	Accepted := HealthCheck_ValidateAction(Map("action", "copy", "text", "shared text"),
		Map("schema", Config["schema"], "templates", Config["templates"], "driver", "windows"))
	AssertEqual("shared text", Accepted["action"]["text"], "what the page asked to copy reaches the clipboard")
}
Test("diagnostics page: an accepted copy keeps its text (healthcheck-report-bounds)", _HCRB_Copy)

_HCRB_NotADevice() {
	AssertEqual("", _HealthCheck_HidProductName(A_ScriptFullPath), "what answers no product string has no name")
	AssertEqual("", _HealthCheck_HidProductName(A_ScriptDir . "\absent-device"))
}
Test("diagnostics devices: a device that does not answer has no product name (healthcheck-report-bounds)",
	_HCRB_NotADevice)
