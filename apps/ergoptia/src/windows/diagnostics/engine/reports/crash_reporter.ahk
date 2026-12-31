; diagnostics/engine/reports/crash_reporter.ahk

; ==============================================================================
; MODULE: Crash Reporter
; DESCRIPTION:
; What a crash report of the AutoHotkey driver holds, how it is handed to the
; process that writes it, and which older reports are deleted. The error net
; fills it (error_net.ahk) and an isolated worker saves it (crash_report_worker.ahk).
; No network calls are ever made.
;
; FEATURES & RATIONALE:
; 1. Nothing is collected about the user: keystrokes, file contents, network
;    names and the account name are never included, not even hashed.
; 2. No confirmation: the old opt-in prompt added friction with zero privacy
;    benefit — the report is local-only. The user is told the path of the
;    saved file.
; 3. Full detail locally: the error, its stack, the log tail and the window
;    context are kept whole, since a report stripped of them cannot be
;    triaged. The file never leaves the machine by itself; whatever is copied,
;    saved for GitHub or sent is redacted at that boundary (Redact_Apply in the
;    error and diagnostics windows).
; 4. Logs-scoped directory: reports live in <logs>\crash_reports\
;    (LoggerCrashReportsDir), beside the daily log that explains them, and
;    follow a LogsDirPath override.
; 5. One document with macOS and Linux: the fields, their order and defaults, the
;    file name and the cap of _shared/diagnostics/engine/reports/crash_report.lua, replayed from
;    _shared/tests/corpus/diagnostics/crash_report_vectors.json. What only this
;    driver knows (the AHK error object's parts, the hardware, the held modifiers)
;    follows the shared fields, so a reader never branches on the driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

; The number of reports kept in the crash folder, newest first.
; Single source of the value: _shared/diagnostics/engine/reports/crash_report.lua MAX_REPORTS, pinned by
; the shared vectors.
global CRASH_REPORT_MAX_REPORTS := 20

; The fields of a report, in the order they are written, with their defaults: what
; a driver that cannot know a field records. The same table as FIELDS in
; _shared/diagnostics/engine/reports/crash_report.lua, pinned by the shared vectors.
global CRASH_REPORT_FIELDS := [
	["version", "unknown"], ["driver", "unknown"], ["timestamp", ""], ["module", ""],
	["error_msg", ""], ["stack_trace", ""], ["os_version", "unknown"], ["hs_version", "unknown"],
	["screen_res", "unknown"], ["locale", "unknown"], ["config_dir", ""], ["script_dir", ""],
	["git_hash", "unknown"], ["commit_source", "unknown"], ["active_app", ""], ["active_title", ""],
	["uptime_sec", "0"], ["adapters_ok", ""], ["adapters_failed", ""], ["session_warnings", "0"],
	["session_errors", "0"], ["log_tail", ""],
]

; What only this driver records, written after the shared fields when known.
global CRASH_REPORT_WINDOWS_FIELDS := [
	"error_type", "error_extra", "error_what", "error_file", "error_line",
	"os_build", "os_arch", "ahk_bitness",
	"cpu_name", "cpu_cores", "ram_total_gb", "ram_free_gb",
	"dpi", "dpi_scale", "stuck_modifiers", "keystats_initialized",
]





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

; The crash folder resolved by the logger, exposed to the diagnostics page.
; @return {String} Absolute path without a trailing separator.
CrashReport_Dir() {
	return RTrim(LoggerCrashReportsDir(), "\/")
}

; Deletes the oldest reports past the cap. Only files carrying the report name are
; ever selected, so a stray file the user put in the folder is never deleted.
; @return {Integer} The number of reports deleted.
CrashReport_PruneReports() {
	Dir := LoggerCrashReportsDir()
	Names := []
	Loop Files Dir . "*.json", "F"
		Names.Push(A_LoopFileName)
	Deleted := 0
	for _, Name in CrashReport_ExpiredNames(Names) {
		try {
			FileDelete(Dir . Name)
			Deleted += 1
		} catch as DeleteErr {
			try LoggerError("CrashReporter", "Old crash report '{1}' could not be deleted: {2}.", Name, DeleteErr.Message)
		}
	}
	if Deleted
		try LoggerInfo("CrashReporter", "Deleted {1} old crash report(s) past the cap.", Deleted)
	return Deleted
}

; The reports to delete so that at most Limit remain, oldest first.
; @param Names {Array} File names found in the crash folder.
; @param Limit {Integer} Reports to keep.
; @return {Array} Names to delete, oldest first.
CrashReport_ExpiredNames(Names, Limit := CRASH_REPORT_MAX_REPORTS) {
	Keys := ""
	Count := 0
	for _, Name in Names {
		Parsed := _CrashReport_ParseName(Name)
		if !Parsed
			continue
		; Fixed-width keys: a suffix must sort numerically after its plain name.
		Keys .= Parsed["stem"] . Format("{:010}", Parsed["attempt"]) . "|" . Name . "`n"
		Count += 1
	}
	Expired := []
	for _, Line in StrSplit(Sort(RTrim(Keys, "`n")), "`n") {
		if (A_Index > Count - Limit)
			break
		Expired.Push(SubStr(Line, InStr(Line, "|") + 1))
	}
	return Expired
}





; ==========================
; ==========================
; ======= 3/ Helpers =======
; ==========================
; ==========================

; Splits a file name into its stem and attempt.
; @param Name {String} File name without directory.
; @return {Map|Integer} { stem, attempt }, 0 when the name is not a report name.
_CrashReport_ParseName(Name) {
	if !RegExMatch(Name, "D)^(\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}Z)(?:-([0-9]+))?\.json$", &Match)
		return 0
	if (Match[2] == "")
		return Map("stem", Match[1], "attempt", 1)
	return Integer(Match[2]) >= 2 ? Map("stem", Match[1], "attempt", Integer(Match[2])) : 0
}

; Returns an ISO-8601 UTC timestamp string.
; @return {String} Timestamp in the form "YYYY-MM-DDTHH:MM:SSZ".
_CrashReport_IsoTimestamp() {
	; A_NowUTC gives UTC time; FormatTime with no first arg gives local time.
	; The trailing 'Z' must be a UTC value, not local time relabelled as UTC.
	return FormatTime(A_NowUTC, "yyyy-MM-ddTHH:mm:ss") . "Z"
}

; Serializes a report as the shared document: every shared field, its default when
; unknown, then this driver's own fields when known.
; The isolated worker needs two raw paths to perform its local git probe and
; choose the destination directory. They live in pagefile-backed IPC only and
; are removed by both worker implementations before the canonical artifact is
; written; the report fields travel whole, as the local report keeps them.
; @param Report {Map}
; @return {String} Pretty JSON object, no trailing newline.
_CrashReport_ToWorkerJson(Report) {
	Parts := []
	; Native string replacement stops at embedded NUL. The canonical encoder
	; preserves the complete stored text.
	for _, Field in CRASH_REPORT_FIELDS {
		Val := Report.Has(Field[1]) ? String(Report[Field[1]]) : Field[2]
		Parts.Push("  " . JsonStringLiteral(Field[1]) . ": " . JsonStringLiteral(Val))
	}
	for _, Names in [CRASH_REPORT_WINDOWS_FIELDS, ["_transport_script_dir", "_transport_reports_dir"]] {
		for _, Key in Names {
			if Report.Has(Key)
				Parts.Push("  " . JsonStringLiteral(Key) . ": " . JsonStringLiteral(String(Report[Key])))
		}
	}
	return "{`n" . _CrashReport_JoinParts(Parts) . "`n}"
}

; Joins an array of strings with ",`n" separators.
; @param Parts {Array}
; @return {String}
_CrashReport_JoinParts(Parts) {
	Result := ""
	for Idx, Item in Parts
		Result .= (Idx > 1 ? ",`n" : "") . Item
	return Result
}

; Joins an array of strings with ", " separator for inline display.
; @param Arr {Array}
; @return {String}
_CrashReport_JoinArr(Arr) {
	Result := ""
	for Idx, Item in Arr
		Result .= (Idx > 1 ? ", " : "") . Item
	return Result
}

; Joins an array of strings with newline separators for the log_tail field.
; @param Lines {Array}
; @return {String}
_CrashReport_JoinNewlines(Lines) {
	Result := ""
	for Idx, Item in Lines
		Result .= (Idx > 1 ? "`n" : "") . Item
	return Result
}
