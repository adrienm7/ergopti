; tests/unit/diagnostics/engine/test_log_export_refusals.ahk

; ==============================================================================
; MODULE: Log Export Refusal And Boundary Tests (Windows)
; DESCRIPTION:
; Who refuses a listing, a window, a stamp or a text and why, and the two places
; where a cut and a second marker touch: typed text must not pass between them.
; ==============================================================================

#Requires AutoHotkey v2.0

; Compares what a refusal names: the function called, the message and the value.
_LXF_Refused(Fn, Kind, What, Message, Extra) {
	try Fn.Call()
	catch as Err {
		AssertEqual(Kind, Type(Err), Message)
		AssertEqual(What, Err.What, Message)
		AssertEqual(Message, Err.Message)
		AssertEqual(Extra, Err.Extra, Message)
		return
	}
	throw Error("nothing was refused: " . Message)
}

_LXF_Refusals() {
	Window := "LogExport_WindowDates"
	_LXF_Refused(() => LogExport_WindowDates("2026-1-1", 1), "ValueError", Window,
		"LogExport_WindowDates: today must be yyyy-MM-dd.", "2026-1-1")
	_LXF_Refused(() => LogExport_WindowDates(20260101, 1), "ValueError", Window,
		"LogExport_WindowDates: today must be yyyy-MM-dd.", "Integer")
	_LXF_Refused(() => LogExport_WindowDates("2026-01-01", 0), "ValueError", Window,
		"LogExport_WindowDates: days must be a positive whole number.", "0")
	_LXF_Refused(() => LogExport_WindowDates("2026-02-30", 1), "ValueError", Window,
		"LogExport_WindowDates: today is not a calendar date.", "2026-02-30")
	_LXF_Refused(() => LogExport_Select([]), "TypeError", "LogExport_Select",
		"LogExport_Select: the listing must be a Map.", "Array")
	_LXF_Refused(() => LogExport_Select(Map("platform", "linux")), "ValueError", "LogExport_Select",
		"LogExport_Select: the Windows port selects for ahk only.", "linux")
	_LXF_Refused(() => LogExport_ArchiveName("2026"), "ValueError", "LogExport_ArchiveName",
		"LogExport_ArchiveName: the stamp must be YYYYMMDDHH24MISS.", "2026")
	_LXF_Refused(() => LogExport_ScrubText(Map()), "TypeError", "LogExport_ScrubText",
		"LogExport_ScrubText: text must be a string.", "Map")
}
Test("log export: a refusal names its function, its reason and the value (log-export-refusal-facts)", _LXF_Refusals)

_LXF_Touching() {
	Withheld := LogExportData()["withheld"]
	for Row in [["KEEP: keystroke p", "KEEP: keystroke ", "a marker opening the line"],
			["inject(): bc=text=secret", "inject(): bc=text=", "a cut right after its marker"],
			["DBG calling TooltipShow: FIRST=1 first=secret", "DBG calling TooltipShow: FIRST=1 first=",
				"a cut is found with its case"],
			["PROMPT (Auto-expand: secret -> more", "PROMPT (", "a second marker right after the first"]]
		AssertEqual(Row[2] . Withheld, LogExport_ScrubLine(Row[1]), Row[3])
}
Test("log export: markers and cuts that touch let no typed text through (log-export-touching)", _LXF_Touching)

_LXF_Empty() {
	AssertEqual("", LogExport_ScrubText(""), "an empty log stays empty")
}
Test("log export: an empty log is staged empty (log-export-empty-text)", _LXF_Empty)
