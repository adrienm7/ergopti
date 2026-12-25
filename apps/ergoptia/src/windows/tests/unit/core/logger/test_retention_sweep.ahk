; tests/unit/core/logger/test_retention_sweep.ahk

; ==============================================================================
; MODULE: Log Retention Sweep Tests
; DESCRIPTION:
; Which file names the retention sweep deletes, at both sides of the window, and
; what it reports about the retired topical files.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

_LgSw_Window() {
	for Row in [["20261210", 14, false], ["20261209", 14, true], ["20261224", 0, false], ["20261223", 0, true],
		["20261225", 0, false], ["20251224", 365, false], ["20251223", 365, true]]
		for Time in ["000000", "235959"]
			AssertEqual(Row[2 + 1], _LoggerDatedLogExpired(Row[1], "20261224" . Time, Row[2]), Row[1] . " at " . Time)
}
Test("log retention: a day is compared as a calendar day", _LgSw_Window)

_LgSw_Names(Probe) {
	Folder := _LgQs_Folder()
	Daily := AppDirsLogUnifiedPrefix(), Former := AppDirsRetiredLogPrefixes()[2]
	Day(Offset) => FormatTime(DateAdd(A_Now, Offset, "Days"), "yyyy-MM-dd")
	Kept := [Daily . Day(0) . ".log", Daily . Day(-3) . ".log", Daily . "errors_" . Day(-3) . ".log",
		Daily . "2020-01-01.txt", Daily . "x2020-01-01.log", Daily . "2020-01-01 copy.log", Daily . "2020-1-01.log",
		"other_2020-01-01.log", Former . "notes.log", Former . "x2020-01-01.log", "bootstrap.log"]
	Swept := [Daily . Day(-5) . ".log", Daily . "errors_" . Day(-5) . ".log", Daily . "2020-01-01.log",
		Former . Day(0) . ".log", Former . "errors_" . Day(0) . ".log", Former . "menu.log"]
	try {
		for Names in [Kept, Swept]
			for Name in Names
				FileAppend("x", Folder . Name, "UTF-8-RAW")
		_LoggerPurgeOldLogs(Folder, 3)
		for Name in Kept
			AssertTrue(FileExist(Folder . Name) != "", Name . " is kept")
		for Name in Swept
			AssertEqual("", FileExist(Folder . Name), Name . " is swept")
		_LogIso_Lines(["[INFO] [Logger] Deleted 1 retired topical log file(s): every line is in the daily log."], Probe.Lines, "the report")
		_LoggerPurgeOldLogs(Folder . "absent\", 3)
		AssertEqual(1, Probe.Lines.Length, "a folder that does not exist has nothing to sweep")
	} finally
		DirDelete(Folder, true)
}
Test("log retention: only exact daily names past the window are swept", () => _LogIso_Run(_LgSw_Names))

_LgSw_Topical(Probe) {
	Deleted := [], Former := AppDirsRetiredLogPrefixes()[2]
	Attributes := Map("L:\" . Former . "gestures.log", "A", "L:\" . Former . "ollama.log", "D", "L:\" . Former . "llm.log", "AL",
		"L:\" . Former . "hotstrings.log", "A", "L:\" . Former . "menu.log", "N")
	Delete(Path) {
		if InStr(Path, "hotstrings")
			throw Error("locked")
		Deleted.Push(Path)
	}
	AssertEqual(2, _LoggerDeleteRetiredTopicalLogs("L:\", (Path) => Attributes.Get(Path, ""), Delete))
	AssertEqual("L:\" . Former . "gestures.log|L:\" . Former . "menu.log|", _LgQs_Join(Deleted))
	_LogIso_Lines(["[WARNING] [Logger] Retired topical log " . Former . "ollama.log is not a regular file — it is kept.",
		"[WARNING] [Logger] Retired topical log " . Former . "llm.log is not a regular file — it is kept.",
		"[WARNING] [Logger] Retired topical log " . Former . "hotstrings.log could not be deleted (locked) — the next sweep retries.",
		"[INFO] [Logger] Deleted 2 retired topical log file(s): every line is in the daily log."], Probe.Lines, "each file has its own line")
	AssertEqual(0, _LoggerDeleteRetiredTopicalLogs("L:\", (Path) => "", Delete))
	AssertEqual(4, Probe.Lines.Length, "nothing deleted, nothing said")
}
Test("log retention: a retired topical file is deleted only when it is a regular file", () => _LogIso_Run(_LgSw_Topical))
