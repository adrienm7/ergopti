; tests/unit/diagnostics/engine/reports/test_nul_text.ahk

; ==============================================================================
; MODULE: NUL In Diagnostics Text Tests (Windows)
; DESCRIPTION:
; AutoHotkey's InStr, StrReplace and StrSplit stop at a NUL character. A log cut
; by a power loss can hold some, and so can an error's message: neither may hide
; what follows it from the redaction, nor drop it from an exported log.
; ==============================================================================

#Requires AutoHotkey v2.0

_NUL_Rules() {
	global _SharedDir
	return JsonParse(FSReadStrict(_SharedDir . "\diagnostics\data\redaction.json"))
}
_NUL_Context() {
	return Map("home", "C:\Users\nulowner", "user", "nulowner", "case_insensitive", true)
}

_NUL_Redacted() {
	Nul := Chr(0), Passes := Redact_Prepare(_NUL_Rules(), _NUL_Context())
	Plain := "at C:\Users\nulowner\a.txt by nulowner"
	AssertFalse(InStr(Redact_ApplyPrepared(Plain, Passes), "nulowner"), "the rules hold without a NUL")
	AssertEqual("x " . Redact_ApplyPrepared(Plain, Passes), Redact_ApplyPrepared("x" . Nul . Plain, Passes),
		"what follows a NUL is redacted like the rest")
	AssertEqual("  ", Redact_ApplyPrepared(Nul . Nul, Passes))
}
Test("redact: a NUL hides nothing from the rules (redact-nul)", _NUL_Redacted)

_NUL_CrashReport() {
	Nul := Chr(0), Passes := Redact_Prepare(_NUL_Rules(), _NUL_Context())
	Written := _CrashReport_ToWorkerJson(Map("error_msg", "bad" . Nul . "C:\Users\nulowner\a.txt"))
	Exported := LogExport_RedactJson(Written, Passes)
	AssertFalse(InStr(Exported, "nulowner"), "an escaped NUL")
	AssertContains(Exported, '"error_msg": "bad ')
	Exported := LogExport_RedactJson(Nul . Written, Passes)
	AssertFalse(RegExMatch(Exported, "nulowner") > 0, "a raw NUL before the document")
	AssertContains(Exported, '"error_msg": "bad ')
}
Test("log export: a crash report's text is redacted past a NUL (log-export-nul-report)", _NUL_CrashReport)

_NUL_Log() {
	Nul := Chr(0)
	Line := "2026-12-29 10:00:00 [INFO] resumed"
	AssertEqual("   " . Line . "`n" . Line . "`n",
		LogExport_ScrubText(Nul . Nul . Nul . Line . "`r`n" . Line . "`r`n"), "the lines after a power cut are kept")
	AssertEqual(" a`n", LogExport_ScrubText(Nul . "a`n"))
}
Test("log export: the lines after a NUL are exported (log-export-nul-lines)", _NUL_Log)

_NUL_RecentErrors() {
	Line := "2026-12-29 10:00:00:000 [ERROR] [X] ", Nul := Chr(0)
	Path := A_Temp . "\nul-errors-" . A_TickCount . "-" . Random(1000, 9999) . ".log"
	try {
		FileAppend(Line . "one`r`n" . Nul . Nul . Nul . "`r`n" . Line . "two`r`n", Path, "UTF-8-RAW")
		Tail := _HealthCheck_ReadTail(Path, 1000)
		Entries := _HealthCheck_ParseErrorsTail(Tail["chunk"], Tail["at_file_start"], 10)
	} finally FileDelete(Path)
	AssertEqual(2, Entries.Length, "an error logged after a power cut is still shown")
	AssertEqual(Line . "one`n   ", Entries[1])
	AssertEqual(Line . "two", Entries[2])
	Refused := _LXO_With(FSReadRange, (*) => Map("ok", false), () => _LXO_Message(_HealthCheck_ReadTail.Bind(A_ScriptFullPath, 9)))
	AssertEqual("The end of " . A_ScriptFullPath . " could not be read.", Refused)
}
Test("recent errors: the errors after a NUL are shown (recent-errors-nul)", _NUL_RecentErrors)

_NUL_DayLog() {
	global _SharedDir
	Limits := JsonParse(FSReadStrict(_SharedDir . "\diagnostics\data\day_log.json"))
	Line := "2026-12-29 10:00:00 [INFO] resumed"
	Raw := Line . "`r`n" . Chr(0) . Chr(0) . "`r`n" . Line . "`r`n"
	Result := DayLog_Collect(Raw, StrLen(Raw), _NUL_Rules(), _NUL_Context(), Limits)
	AssertEqual(Line . "`n  `n" . Line . "`n", Result["text"])
	AssertEqual(3, Result["lines"])
}
Test("day log: the lines after a NUL are attached (day-log-nul)", _NUL_DayLog)
