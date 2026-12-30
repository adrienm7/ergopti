; tests/unit/diagnostics/engine/test_log_export_rules.ahk

; ==============================================================================
; MODULE: Log Export Rule Tests (Windows)
; DESCRIPTION:
; What the exported archive keeps of a line that held typed text, which files
; enter it and in which order, and what the engine refuses outright.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Scrub =======
; ========================
; ========================

_LXR_RecordStarts() {
	Withheld := LogExportData()["withheld"]
	Held := "2026-01-01 10:00:00 Auto-expand: a"
	Kept := "2026-01-01 10:00:00 Auto-expand: " . Withheld . "`n"
	for Body in ["==== four signs only", "x ===== banner after text", "see 2026-01-01 10:00:00", "2026-01-01 secret",
			" 2026-01-01 10:00:00 indented", "26-01-01 10:00:00 short year"]
		AssertEqual(Kept, LogExport_ScrubText(Held . "`n" . Body), "still part of the withheld record: " . Body)
	for Next in ["===== banner", "2026-01-02 11:12:13 next record"]
		AssertEqual(Kept . Next . "`n", LogExport_ScrubText(Held . "`n" . Next), "a new record is kept: " . Next)
}
Test("log export: only a timestamp or a full banner ends a withheld record (log-export-record-start)",
	_LXR_RecordStarts)

; The cut is looked for after the marker: a marker ending with the cut's text
; must not count as its own cut.
_LXR_CutAfterMarker() {
	Withheld := LogExportData()["withheld"]
	for Row in [["x Opening the selected path C:\Users\me\a.txt", "x Opening the selected path "],
			["x Handed the selected link https://example.invalid/p", "x Handed the selected link "],
			["x DBG calling TooltipShow: n=2 first=secret", "x DBG calling TooltipShow: n=2 first="],
			["x inject(): bc=3 text=secret words", "x inject(): bc=3 text="],
			["x PROMPT (12c) -> secret -> more", "x PROMPT (12c) -> "],
			["x STREAM chunk (4c): secret): tail", "x STREAM chunk (4c): "],
			["x Opening the selected secret", "x Opening the selected "]] {
		Hidden := false
		AssertEqual(Row[2] . Withheld, LogExport_ScrubLine(Row[1], &Hidden), Row[1])
		AssertTrue(Hidden, Row[1])
	}
}
Test("log export: a line is cut at the first cut after its marker (log-export-cut)", _LXR_CutAfterMarker)

_LXR_LineFlag() {
	Hidden := true
	AssertEqual("plain line", LogExport_ScrubLine("plain line", &Hidden))
	AssertFalse(Hidden, "a kept line clears the flag of the one before")
	AssertEqual("", LogExport_ScrubLine(""))
	AssertEqual("model " . Chr(0xAB) . LogExportData()["withheld"],
		LogExport_ScrubLine("model " . Chr(0xAB) . " secret " . Chr(0xBB) . " said"))
}
Test("log export: a kept line is untouched and a quoted payload is withheld (log-export-flag)", _LXR_LineFlag)

_LXR_SeveralMarkers() {
	Withheld := LogExportData()["withheld"]
	; A crash report keeps its whole log tail on one line, records joined by \n
	Tail := '  "log_tail": "KEEP: keystroke p\nKEEP: keystroke w\nAuto-expand: ab -> cd"'
	AssertEqual('  "log_tail": "KEEP: keystroke ' . Withheld, LogExport_ScrubLine(Tail),
		"nothing after the first typed text survives, whichever rule names it")
	AssertEqual("x Raw (3c): " . Withheld, LogExport_ScrubLine("x Raw (3c): abc Auto-expand: y"))
}
Test("log export: a line with several markers is cut at its first one (log-export-several)", _LXR_SeveralMarkers)

_LXR_TextShape() {
	AssertEqual("a`nb`n", LogExport_ScrubText("a`r`nb"), "line endings become LF, the last line gets one")
	AssertEqual("a`n`nb`n", LogExport_ScrubText("a`n`nb`n"), "an inner empty line is kept")
	AssertEqual("a`n", LogExport_ScrubText(Chr(0xFEFF) . "a`n"), "the byte order mark is dropped")
	AssertEqual("a" . Chr(0xFEFF) . "`n", LogExport_ScrubText("a" . Chr(0xFEFF)), "only a leading mark is one")
	AssertThrows(() => LogExport_ScrubText(Map()))
}
Test("log export: the staged copy has LF endings and no byte order mark (log-export-shape)", _LXR_TextShape)





; ======================================
; ======================================
; ======= 2/ Selection And Names =======
; ======================================
; ======================================

_LXR_ExactNames() {
	Unified := AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension()
	Bootstrap := AppDirsLogBootstrapName()
	None := LogExport_Select(Map("today", "2026-11-25", "logs", [StrUpper(Unified), Unified . ".bak", Bootstrap],
		"default", [Unified, StrUpper(Bootstrap)], "crash_reports", ["A.JSON", "b.json.tmp", "x.jsonl"]))
	AssertEqual(0, None.Length, "names are matched exactly, each in its own folder")
	Empty := LogExport_Select(Map("today", "2026-11-25"))
	AssertEqual(0, Empty.Length, "absent folders list nothing")
}
Test("log export: only the exact name in its own folder is archived (log-export-exact-names)", _LXR_ExactNames)

_LXR_ByteOrder() {
	Selected := LogExport_Select(Map("today", "2026-11-25", "default", [AppDirsLogBootstrapName()],
		"crash_reports", ["b.json", "C.json", "a.json", "B.json"]))
	Dir := AppDirsCrashReportsDir() . "/"
	Order := ""
	for Entry in Selected
		if Entry["folder"] == "crash_reports"
			Order .= Entry["name"] . " "
	AssertEqual("B.json C.json a.json b.json ", Order, "capitals sort first, as on macOS and Linux")
	AssertEqual(5, Selected.Length)
	for Entry in Selected
		if Entry["name"] == "a.json"
			AssertEqual(Dir . "a.json", Entry["archive"])
}
Test("log export: the entries are sorted by byte order (log-export-order)", _LXR_ByteOrder)

_LXR_Days() {
	Names := []
	for Date in ["2026-11-25", "2026-11-24"]
		Names.Push(AppDirsLogUnifiedPrefix() . Date . AppDirsLogExtension())
	One := LogExport_Select(Map("today", "2026-11-25", "days", 1, "logs", Names))
	AssertEqual(1, One.Length, "an explicit window replaces the default one")
	AssertEqual(Names[1], One[1]["name"])
	AssertThrows(() => LogExport_Select(Map("logs", Names)), "a listing without its day is refused")
	AssertThrows(() => LogExport_Select(Map("today", "2026-11-25", "platform", "linux")))
}
Test("log export: the window size can be given and the day cannot be left out (log-export-days)", _LXR_Days)

_LXR_Stamps() {
	AssertEqual(LogExportData()["name_prefix"] . "2026-01-02_03-04-05" . LogExportData()["extension"],
		LogExport_ArchiveName("20260102030405"))
	for Stamp in ["2026010203040", "202601020304050", "2026010203040x", " 20260102030405", 20260102030405, ""]
		AssertThrows(LogExport_ArchiveName.Bind(Stamp), "refused stamp: " . Stamp)
}
Test("log export: the archive name needs a fourteen digit text stamp (log-export-stamp)", _LXR_Stamps)

; A PC that stops while writing leaves a report whose last string never closes:
; nothing can decode it, so it is withheld.
_LXR_CutReport() {
	Passes := Redact_Prepare(HealthCheck_Config()["redaction"],
		Map("home", "C:\Users\Zoeline", "user", "Zoeline", "case_insensitive", true))
	Withheld := LogExportData()["withheld"]
	Head := '{`n  "driver": "autohotkey",`n  "log_tail": '
	AssertEqual(Head . '"' . Withheld, LogExport_RedactJson(Head . '"C:\\Users\\Zoeline said \"hi\" and', Passes))
	AssertEqual(Head . '"' . Withheld, LogExport_RedactJson(Head . '"', Passes), "the quote alone")
	AssertEqual('{"a": "<user>"}', LogExport_RedactJson('{"a": "Zoeline"}', Passes), "a whole report stays whole")
}
Test("log export: a report cut inside a string is withheld from there (log-export-cut-report)", _LXR_CutReport)
