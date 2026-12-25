; tests/unit/diagnostics/ui/test_log_export_failures.ahk

; ==============================================================================
; MODULE: Log Export Failure Tests (Windows)
; DESCRIPTION:
; What the tar command refuses, what the user is told when the logs cannot be
; read, what stays logged when a leftover cannot be removed, and the folders
; the export reads when none is given.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Command And Notices =======
; ======================================
; ======================================

_LEXF_Refusals() {
	for Row in [["", "C:\s", ["a"]], ["C:\o.zip", "", ["a"]], ["C:\o.zip\", "C:\s", ["a"]],
			["C:\o.zip", 'C:\s"x', ["a"]], ["C:\o.zip", "C:\s", [""]], ["C:\o.zip", "C:\s", ['a"b']],
			["C:\o.zip", "C:\s", ["/etc/a"]], ["C:\o.zip", "C:\s", ["a..b"]], ["C:\o.zip", "C:\s", ["ok", ".."]]]
		AssertThrows(LogExport_BuildTarCommand.Bind(Row[1], Row[2], Row[3]),
			Row[1] . " | " . Row[2] . " | " . Row[3][1])
	AssertContains(LogExport_BuildTarCommand("C:\o.zip", "C:\s", [".hidden", "a/b"]), ' ".hidden" "a/b"')
}
Test("log export: an argument that cannot be quoted is refused (log-export-quoting)", _LEXF_Refusals)

_LEXF_FlushRefusedBody() {
	Calls := []
	AssertFalse(_LogExport_FlushRefused(_LEX_Recorder.Bind(Calls, 1)), "an unreadable log is a failed export")
	AssertEqual(1, Calls.Length, "the user is told")
	AssertEqual(t("log_export.failed"), Calls[1][1])
	AssertEqual(t("log_export.failed_title"), Calls[1][2]["title"])
	AssertEqual("error", Calls[1][2]["level"])
	AssertContains(_LEXF_Logged(), "today's log could not be flushed before it is read")
}
Test("log export: a log that cannot be flushed is told as an error (log-export-flush-refused)", _LEX_Isolated.Bind(_LEXF_FlushRefusedBody))

_LEXF_Logged() {
	Text := ""
	for _, Line in LoggerRingBufferSnapshot()
		Text .= Line . "`n"
	return Text
}

_LEXF_NoticeTextBody() {
	Calls := []
	_LogExport_Notify(_LEX_Recorder.Bind(Calls, 1), "log_export.done_title", "log_export.done", "success")
	AssertEqual(t("log_export.done"), Calls[1][1], "without a path the message is left as translated")
	AssertFalse(InStr(_LEXF_Logged(), "notification was not delivered"))
	_LogExport_Notify(_LEX_Recorder.Bind(Calls, 0), "log_export.done_title", "log_export.done", "success")
	AssertContains(_LEXF_Logged(), "The log_export.done notification was not delivered.")
}
Test("log export: an undelivered notice is logged by its key (log-export-notify-log)", _LEX_Isolated.Bind(_LEXF_NoticeTextBody))





; ============================
; ============================
; ======= 2/ Leftovers =======
; ============================
; ============================

; Writes the partial archive, holds it (or a staged copy) open against deletion
; as a scanner does, and answers with ExitCode.
_LEXF_HoldingTar(State, Held, ExitCode, Command) {
	RegExMatch(Command, '-C "([^"]+)"', &Staging)
	State.Staging := Staging[1]
	RegExMatch(Command, '-f "([^"]+)"', &Zip)
	State.Partial := Zip[1]
	FileAppend("PK", Zip[1], "UTF-8-RAW")
	Target := Held == "partial" ? Zip[1] : ""
	if Held == "staged" {
		loop files, Staging[1] . "\*", "FR"
			Target := A_LoopFileFullPath
	}
	State.Handle := FileOpen(Target, "r -d")
	return ExitCode
}

_LEXF_Held(Held, ExitCode, Body) {
	_LEXF_Run(_LEXF_HeldScope.Bind(Held, ExitCode, Body))
}

; Runs Body in an isolated logger with one log to export.
_LEXF_Run(Body) {
	_LEX_Isolated(_LEXF_Scope.Bind(Body))
}
_LEXF_Scope(Body) {
	State := { Temp: _LEX_Folder("temp"), Handle: 0, Staging: "", Partial: "" }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		FileAppend("2026-11-25 10:00:00:000 [INFO] [x] one`n",
			LogsDir . AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension(), "UTF-8")
		Body.Call(State, LogsDir, DefaultDir, Destination)
	} finally {
		if State.Handle
			State.Handle.Close()
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LEXF_HeldScope(Held, ExitCode, Body, State, LogsDir, DefaultDir, Destination) {
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Seams["run_wait"] := _LEXF_HoldingTar.Bind(State, Held, ExitCode)
	Body.Call(State, Seams)
}

_LEXF_PartialStaysBody(State, Seams) {
	AssertFalse(LogExport_Command(Seams), "the export still fails")
	AssertContains(_LEXF_Logged(), "The partial archive '" . State.Partial . "' could not be removed:")
	AssertEqual(t("log_export.failed"), State.Notify[1][1], "and the user is still told")
}
Test("log export: a partial archive that cannot be removed is logged (log-export-partial-held)", _LEXF_Held.Bind("partial", 3, _LEXF_PartialStaysBody))

_LEXF_StagingStaysBody(State, Seams) {
	AssertTrue(LogExport_Command(Seams), "a leftover staging folder does not fail a finished export")
	AssertContains(_LEXF_Logged(), "The staging folder '" . State.Staging . "' could not be removed:")
	AssertEqual(t("log_export.done_title"), State.Notify[1][2]["title"])
}
Test("log export: a staging folder that cannot be removed is logged (log-export-staging-held)", _LEXF_Held.Bind("staged", 0, _LEXF_StagingStaysBody))

_LEXF_Outcomes(Refused, State, LogsDir, DefaultDir, Destination) {
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	if Refused {
		Seams["clipboard"] := _LEX_Recorder.Bind(State.Clipboard, false)
		Seams["reveal"] := _LEX_Recorder.Bind(State.Reveal, false)
	}
	AssertTrue(LogExport_Command(Seams))
	Final := RTrim(Destination, "\") . "\" . LogExport_ArchiveName("20261125103000")
	Logged := _LEXF_Logged()
	AssertContains(Logged, "Exported 1 file(s) to '" . Final . "'.")
	AssertEqual(Refused, InStr(Logged, "The archive path could not be copied to the clipboard.") > 0)
	AssertEqual(Refused, InStr(Logged, "Explorer could not select the archive '" . Final . "'.") > 0)
}
Test("log export: a refused hand-over is logged (log-export-handover-log)",
	_LEXF_Run.Bind(_LEXF_Outcomes.Bind(true)))
Test("log export: an accepted hand-over logs no refusal (log-export-handover-log)",
	_LEXF_Run.Bind(_LEXF_Outcomes.Bind(false)))





; ==================================
; ==================================
; ======= 3/ Default Folders =======
; ==================================
; ==================================

_LEXF_DefaultFoldersBody(State, LogsDir, DefaultDir, Destination) {
	global _LogsDir
	Saved := _LogsDir
	try {
		_LogsDir := LogsDir
		Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
		Seams.Delete("logs_dir")
		Seams.Delete("temp_dir")
		Seams.Delete("now")
		Name := AppDirsLogUnifiedPrefix() . FormatTime(A_Now, "yyyy-MM-dd") . AppDirsLogExtension()
		FileAppend("today`n", LogsDir . Name, "UTF-8")
		AssertTrue(LogExport_Command(Seams))
		AssertContains(State.Commands[1], '"' . Name . '"', "the logger's folder and today are read")
		AssertContains(State.Staging, A_Temp . "\", "the copies are staged in the temporary folder")
		AssertContains(State.Clipboard[1][1], LogExportData()["name_prefix"] . FormatTime(A_Now, "yyyy-MM-dd_"))
	} finally _LogsDir := Saved
}
Test("log export: without folders or clock given, the driver's own are used (log-export-defaults)",
	_LEXF_Run.Bind(_LEXF_DefaultFoldersBody))
