; tests/unit/diagnostics/ui/test_log_export.ahk

; ==============================================================================
; MODULE: Log Export Tests (Windows)
; DESCRIPTION:
; « Export the logs (zip) » in the Debug menu (maintainer decision,
; 2026-11-25): testers sent dozens of log files, with their typed text in them.
;
; ROOT CAUSE ENCODED:
; 1. The AutoHotkey port selects, names and scrubs exactly as the shared
;    vectors (_shared/tests/corpus/logger/log_export_vectors.json) say, which
;    the macOS and Linux suites replay through the shared Lua engine.
; 2. The action archives only scrubbed copies, lands one archive in the
;    Downloads folder, copies its path, reveals it and tells the user; an empty
;    folder and a refused tar are told too, and no partial archive or staging
;    folder is left behind.
; 3. The Debug menu draws the row right after « Open logs folder », which closes
;    the Logs section (maintainer order of 2026-12-19).
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================
; ===============================
; ======= 1/ Helpers ============
; ===============================
; ===============================

_LEX_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\logger\log_export_vectors.json", "UTF-8"))
}

; A fresh folder under A_Temp, with its trailing backslash.
_LEX_Folder(Name) {
	Dir := A_Temp . "\ergopti_log_export_" . Name . "_" . DllCall("Kernel32\GetCurrentProcessId", "UInt")
		. "_" . A_TickCount . "\"
	DirCreate(Dir)
	return Dir
}

; Runs Body with the logger, the health check counters and the error dialog
; policy restored afterwards: the failure cases log an ERROR on purpose.
; The export reads the logs only after LoggerFlushForRead, which refuses while
; any line is still owed to a sink. The suite's shared logger has no errors
; sink (test_logger.ahk), so any WARNING or ERROR queued for it stays owed
; and made every export refuse before it looked at a file. Each case starts
; from an empty logger writing to sinks of its own, as the log openers do.
_LEX_Isolated(Body) {
	global _HealthCheckWarnCount, _HealthCheckLastError, _HealthCheckErrCount, _ED_Policy
	global _LOGGER_REPEAT_ENABLED, _LOGGER_TEST_SINK, LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH
	SavedLogger := _TLOG_CaptureLoggerState()
	Repeat := _LOGGER_REPEAT_ENABLED, Sink := _LOGGER_TEST_SINK
	SavedOptional := Map()
	for Name in ["_HealthCheckWarnCount", "_HealthCheckLastError", "_HealthCheckErrCount", "_ED_Policy"]
		SavedOptional[Name] := { Present: IsSet(%Name%), Value: IsSet(%Name%) ? %Name% : 0 }
	Sinks := _LEX_Folder("sinks")
	try {
		_ResetLogger()
		_LOGGER_REPEAT_ENABLED := false, _LOGGER_TEST_SINK := 0
		LOGGER_LOG_PATH := Sinks . "main.log", LOGGER_ERRORS_LOG_PATH := Sinks . "errors.log"
		_LoggerRefreshFastFlags()
		AssertTrue(LoggerFlushForRead(), "the isolated logger owes nothing to a sink")
		_ED_Policy := 0
		Body.Call()
	} finally {
		_TLOG_RestoreLoggerState(SavedLogger)
		_LOGGER_REPEAT_ENABLED := Repeat, _LOGGER_TEST_SINK := Sink
		_LoggerRefreshFastFlags()
		for Name, Saved in SavedOptional
			%Name% := Saved.Present ? Saved.Value : unset
		try DirDelete(Sinks, true)
	}
}

; Records every call of a seam and answers with Result.
_LEX_Recorder(Calls, Result, Args*) {
	Calls.Push(Args)
	return Result
}

; The tar seam: checks the staged copies, then writes the archive tar would.
_LEX_FakeTar(State, ExitCode, Command) {
	State.Commands.Push(Command)
	AssertTrue(RegExMatch(Command, '-C "([^"]+)"', &Staging), "the command names its staging folder")
	State.Staging := Staging[1]
	Staged := ""
	loop files, Staging[1] . "\*", "FR"
		Staged .= FileRead(A_LoopFileFullPath, "UTF-8")
	State.Staged := Staged
	AssertTrue(RegExMatch(Command, '-f "([^"]+)"', &Zip), "the command names its archive")
	FileAppend("PK fake archive", Zip[1], "UTF-8-RAW")
	return ExitCode
}

_LEX_Seams(State, LogsDir, DefaultDir, Destination, ExitCode := 0) {
	State.Commands := [], State.Clipboard := [], State.Reveal := [], State.Notify := []
	State.Staging := "", State.Staged := ""
	return Map(
		"run_wait", _LEX_FakeTar.Bind(State, ExitCode),
		"clipboard", _LEX_Recorder.Bind(State.Clipboard, true),
		"reveal", _LEX_Recorder.Bind(State.Reveal, true),
		"notify", _LEX_Recorder.Bind(State.Notify, 1),
		"downloads", () => Destination,
		"now", () => "20261125103000",
		"logs_dir", LogsDir,
		"default_dir", DefaultDir,
		"temp_dir", State.Temp)
}




; ==========================================
; ==========================================
; ======= 2/ Test implementations ==========
; ==========================================
; ==========================================

_LEX_SelectionVectors() {
	Corpus := _LEX_Corpus()
	Replayed := 0
	for Vector in Corpus["selection"] {
		if Vector["platform"] != "ahk"
			continue
		Replayed += 1
		Selected := LogExport_Select(Map("platform", "ahk", "today", Vector["today"], "days", Vector["days"],
			"logs", Vector["logs"], "default", Vector["default"], "crash_reports", Vector["crash_reports"]))
		AssertEqual(Vector["expected"].Length, Selected.Length, Vector["name"] . ": count")
		for Index, Expected in Vector["expected"] {
			for Field in ["folder", "name", "archive"]
				AssertEqual(Expected[Field], Selected[Index][Field], Vector["name"] . " #" . Index . " " . Field)
		}
	}
	AssertTrue(Replayed >= 1, "the corpus holds a Windows selection vector")
	AssertEqual(0, LogExport_Select(Map("today", "2026-11-25", "logs", AppDirsRetiredTopicalLogs(),
		"default", [], "crash_reports", [])).Length, "a retired topical file is never archived")
}

_LEX_ArchiveNameVector() {
	Vector := _LEX_Corpus()["archive_name"]
	Stamp := Vector["stamp"]
	Compact := Format("{:04}{:02}{:02}{:02}{:02}{:02}", Stamp["year"], Stamp["month"], Stamp["day"],
		Stamp["hour"], Stamp["min"], Stamp["sec"])
	AssertEqual(Vector["expected"], LogExport_ArchiveName(Compact))
}

_LEX_ScrubVectors() {
	Corpus := _LEX_Corpus()
	AssertTrue(Corpus["scrub"].Length >= 10, "the corpus holds its scrub vectors")
	for Vector in Corpus["scrub"] {
		Input := Chr(0xFEFF)
		for Line in Vector["input"]
			Input .= Line . "`r`n"
		Expected := ""
		for Line in Vector["expected"]
			Expected .= Line . "`n"
		Output := LogExport_ScrubText(Input)
		AssertEqual(Expected, Output, Vector["name"])
		for Secret in Vector["secrets"]
			AssertEqual(0, InStr(Output, Secret, true), Vector["name"] . " keeps " . Secret)
	}
}

_LEX_RefusesMalformedInput() {
	AssertThrows(() => LogExport_WindowDates("25/11/2026", 3))
	AssertThrows(() => LogExport_WindowDates("2026-11-25", 0))
	AssertThrows(() => LogExport_Select(Map("platform", "hs", "today", "2026-11-25")))
	AssertThrows(() => LogExport_ArchiveName("2026-11-25"))
	AssertEqual(3, LogExport_WindowDates("2027-01-01", 3).Length)
	AssertEqual("2026-12-30", LogExport_WindowDates("2027-01-01", 3)[3], "the window crosses a year boundary")
}

_LEX_TarCommandIsAbsoluteAndQuoted() {
	Command := LogExport_BuildTarCommand("C:\Out\logs.zip.partial", "C:\Stage", ["a.log", "crash_reports/b.json"])
	AssertEqual('"' . A_WinDir . '\System32\tar.exe" -c --format zip -f "C:\Out\logs.zip.partial" -C "C:\Stage"'
		. ' "a.log" "crash_reports/b.json"', Command)
	AssertThrows(() => LogExport_BuildTarCommand('C:\O"ut.zip', "C:\Stage", ["a.log"]))
	AssertThrows(() => LogExport_BuildTarCommand("C:\Out.zip", "C:\Stage\", ["a.log"]))
	AssertThrows(() => LogExport_BuildTarCommand("C:\Out.zip", "C:\Stage", ["../a.log"]))
	AssertThrows(() => LogExport_BuildTarCommand("C:\Out.zip", "C:\Stage", []))
}

_LEX_ExportsOneScrubbedArchive() {
	_LEX_Isolated(_LEX_ExportsOneScrubbedArchiveBody)
}

_LEX_ExportsOneScrubbedArchiveBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		Today := AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension()
		FileAppend("2026-11-25 10:00:00:000 [DEBUG] [Hotstring] Auto-expand: 'adr' → 'secret street'.`r`n",
			LogsDir . Today, "UTF-8")
		FileAppend("kept elsewhere`n", LogsDir . AppDirsRetiredTopicalLogs()[1], "UTF-8")
		FileAppend("before the logger`n", DefaultDir . AppDirsLogBootstrapName(), "UTF-8")
		DirCreate(LogsDir . AppDirsCrashReportsDir())
		FileAppend("{}`n", LogsDir . AppDirsCrashReportsDir() . "\crash.json", "UTF-8")
		Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))

		AssertTrue(LogExport_Command(Seams), "the export succeeds")

		Final := RTrim(Destination, "\") . "\" . LogExport_ArchiveName("20261125103000")
		AssertTrue(FileExist(Final) != "", "the archive lands in the Downloads folder")
		AssertEqual("", FileExist(Final . ".partial"), "no partial archive is left")
		AssertEqual(1, State.Commands.Length, "tar runs once")
		for Name in [Today, AppDirsLogBootstrapName(), AppDirsCrashReportsDir() . "/crash.json"]
			AssertTrue(InStr(State.Commands[1], '"' . Name . '"') > 0, "the archive holds " . Name)
		AssertEqual(0, InStr(State.Commands[1], AppDirsRetiredTopicalLogs()[1]), "a retired file is not archived")
		AssertEqual(0, InStr(State.Staged, "secret street"), "the staged copies hold no typed text")
		AssertTrue(InStr(State.Staged, "<text withheld>") > 0, "the expansion is withheld, not dropped")
		AssertEqual("", FileExist(RTrim(State.Staging, "\")), "the staging folder is removed")
		AssertEqual(Final, State.Clipboard[1][1], "the path is on the clipboard")
		AssertEqual(Final, State.Reveal[1][1], "Explorer selects the archive")
		AssertEqual(1, State.Notify.Length)
		AssertTrue(InStr(State.Notify[1][1], Final) > 0, "the notice names the path")
		AssertEqual(t("log_export.done_title"), State.Notify[1][2]["title"])
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LEX_CrashReportRedacted() {
	_LEX_Isolated(_LEX_CrashReportRedactedBody)
}

_LEX_CrashReportRedactedBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		DirCreate(LogsDir . AppDirsCrashReportsDir())
		FileAppend('{`n  "config_dir": "C:\\Users\\Zoeline\\cfg",`n  "active_title": "notes of zoeline@host.org - \"draft\"",`n'
			. '  "error_msg": "mail to zoeline@host.org - \"draft\"",`n'
			. '  "driver": "autohotkey"`n}`n', LogsDir . AppDirsCrashReportsDir() . "\crash.json", "UTF-8")
		Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
		Seams["redaction_context"] := () => Map("home", "C:\Users\Zoeline", "user", "Zoeline", "case_insensitive", true)

		AssertTrue(LogExport_Command(Seams), "the export succeeds")

		Report := JsonParse(State.Staged)
		AssertEqual("~\cfg", Report["config_dir"], "the home folder does not leave")
		AssertEqual("", Report["active_title"], "a title an older report holds does not leave")
		AssertEqual('mail to <email> - "draft"', Report["error_msg"], "nor does an address")
		AssertEqual("autohotkey", Report["driver"], "the report stays a readable document")
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}
Test("log export: a crash report is redacted before it is archived (log-export-crash-redacted)", _LEX_CrashReportRedacted)

_LEX_DailyLogRedacted() {
	_LEX_Isolated(_LEX_DailyLogRedactedBody)
}

; The logger does not know the configuration folder, so the names a user chose
; under it are still in the lines it wrote.
_LEX_DailyLogRedactedBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		FileAppend("2026-11-25 10:00:00:000 [INFO] [Hotstrings] Loaded D:\cfg\hotstrings\MyClinic\a.toml (2 entries)`n",
			LogsDir . AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension(), "UTF-8")
		Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
		Seams["redaction_context"] := () => Map("home", "C:\Users\Zoeline", "user", "Zoeline",
			"config_dir", "D:\cfg", "case_insensitive", true)

		AssertTrue(LogExport_Command(Seams), "the export succeeds")

		AssertContains(State.Staged, "[INFO] [Hotstrings] Loaded <config>\hotstrings\<name>\<name> (2 entries)")
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}
Test("log export: a daily log is redacted before it is archived (log-export-log-redacted)", _LEX_DailyLogRedacted)

_LEX_TellsAnEmptyFolder() {
	_LEX_Isolated(_LEX_TellsAnEmptyFolderBody)
}

_LEX_TellsAnEmptyFolderBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		AssertTrue(LogExport_Command(_LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))),
			"an empty folder is an answer")
		AssertEqual(0, State.Commands.Length, "no archive is built")
		AssertEqual(1, State.Notify.Length)
		AssertEqual(t("log_export.empty"), State.Notify[1][1])
		loop files, Destination . "*"
			AssertTrue(false, "nothing is written to the destination: " . A_LoopFileName)
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

; A flush writes outside Critical, so a timer can queue a line while it
; writes: after a native menu that blocked every timer for half a minute, the
; export clicked in it refused with "today's log could not be flushed before
; it is read" (maintainer's report, 2026-12-12).
_LEX_LinesQueuedDuringTheFlush() {
	_LEX_Isolated(_LEX_LinesQueuedDuringTheFlushBody)
}

_LEX_LinesQueuedDuringTheFlushBody() {
	global LOGGER_LOG_PATH
	Line := "2026-12-12 16:00:30:170 [DEBUG] [Timer] queued while the flush wrote"
	State := { Calls: 0 }
	Interrupted(Force) {
		global _LOGGER_PENDING
		State.Calls += 1
		Done := _LoggerFlush(Force)
		if State.Calls == 1
			_LOGGER_PENDING.Push(Line)
		return Done
	}
	AssertTrue(LoggerFlushForRead(Interrupted), "a line queued during the flush is drained, not refused")
	AssertEqual(2, State.Calls, "one successor flush drains it")
	AssertContains(FileRead(LOGGER_LOG_PATH, "UTF-8"), Line, "the file read holds the queued line")
	Refused(Force) {
		_LoggerFlush(Force)
		return false
	}
	AssertFalse(LoggerFlushForRead(Refused), "a refused flush still refuses the read")
}

; (log-export-interrupted-flush) The export clicked as the tray menu closed
; interrupted the watchdog thread while its ERROR line was being flushed:
; AutoHotkey threads stack, so that flush could only finish once the export
; returned, and the export refused at once with « today's log could not be
; flushed before it is read » (maintainer's log, 2026-12-21 15:32:42). It is
; served again from its own timer thread, after the owner finished.
_LEX_ExportWaitsForAnInterruptedFlush() {
	_LEX_Isolated(_LEX_ExportWaitsForAnInterruptedFlushBody)
}

_LEX_ExportWaitsForAnInterruptedFlushBody() {
	global _LOGGER_FLUSH_ACTIVE
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		FileAppend("2026-11-25 10:00:00:000 [INFO] [x] one`n",
			LogsDir . AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension(), "UTF-8")
		Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
		Retries := []
		Seams["flush_ports"] := Map("schedule", (Fn, DelayMs) => Retries.Push({ Fn: Fn, DelayMs: DelayMs }))
		; The interrupted owner: the watchdog's ERROR flush, still writing.
		_LOGGER_FLUSH_ACTIVE := true
		try Started := LogExport_Command(Seams)
		finally _LOGGER_FLUSH_ACTIVE := false
		AssertTrue(Started, "an export behind an interrupted flush is scheduled again, not refused")
		AssertEqual(1, Retries.Length, "one retry is scheduled")
		AssertEqual(TimingsGet("logger", "flush_for_read_retry_ms"), Retries[1].DelayMs,
			"the retry waits the registry delay")
		AssertEqual(0, State.Commands.Length, "nothing is archived before the owner finished")
		AssertEqual(0, State.Notify.Length, "no failure is told for a scheduled retry")
		AssertTrue(Retries[1].Fn.Call(), "the retry exports once the owner finished")
		AssertEqual(1, Retries.Length, "the owner finished: no further retry")
		AssertEqual(1, State.Commands.Length, "tar runs once")
		AssertEqual(t("log_export.done_title"), State.Notify[1][2]["title"], "the success is told")
		; An owner that never finishes is refused after the registry's attempts.
		Retries.Length := 0
		Notified := State.Notify.Length
		Seams["now"] := () => "20261125103100"
		Result := ""
		_LOGGER_FLUSH_ACTIVE := true
		try {
			AssertTrue(LogExport_Command(Seams), "the first attempt is scheduled again")
			Attempts := 1
			while Retries.Length {
				Retry := Retries.RemoveAt(1)
				Result := Retry.Fn.Call()
				Attempts += 1
			}
		} finally _LOGGER_FLUSH_ACTIVE := false
		AssertEqual(TimingsGet("logger", "flush_for_read_attempts"), Attempts, "every attempt was made, then no more")
		AssertFalse(Result, "the last attempt refuses")
		AssertEqual(Notified + 1, State.Notify.Length, "the refusal is told once")
		AssertEqual(t("log_export.failed"), State.Notify[State.Notify.Length][1])
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LEX_RefusedTarLeavesNothing() {
	_LEX_Isolated(_LEX_RefusedTarLeavesNothingBody)
}

_LEX_RefusedTarLeavesNothingBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		FileAppend("2026-11-25 10:00:00:000 [INFO] [x] one`n",
			LogsDir . AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension(), "UTF-8")
		AssertFalse(LogExport_Command(_LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"), 1)),
			"a refused tar is a failure")
		AssertEqual(1, State.Commands.Length, "tar ran before it refused")
		loop files, Destination . "*"
			AssertTrue(false, "no partial or final archive is left: " . A_LoopFileName)
		AssertEqual("", FileExist(RTrim(State.Staging, "\")), "the staging folder is removed")
		AssertEqual(0, State.Clipboard.Length, "nothing is copied")
		AssertEqual(0, State.Reveal.Length, "nothing is revealed")
		AssertEqual(1, State.Notify.Length)
		AssertEqual(t("log_export.failed"), State.Notify[1][1])
		AssertEqual(t("log_export.failed_title"), State.Notify[1][2]["title"])
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LEX_ExistingArchiveIsNotReplaced() {
	_LEX_Isolated(_LEX_ExistingArchiveIsNotReplacedBody)
}

_LEX_ExistingArchiveIsNotReplacedBody() {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try {
		FileAppend("2026-11-25 10:00:00:000 [INFO] [x] one`n",
			LogsDir . AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension(), "UTF-8")
		Final := Destination . LogExport_ArchiveName("20261125103000")
		FileAppend("the user's file", Final, "UTF-8-RAW")
		AssertFalse(LogExport_Command(_LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))))
		AssertEqual("the user's file", FileRead(Final, "UTF-8"), "an existing file is never replaced")
		AssertEqual(0, State.Commands.Length, "tar never runs over an existing name")
		AssertEqual(t("log_export.failed"), State.Notify[1][1])
	} finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LEX_DebugRowFollowsTheLogsFolder() {
	Built := _MI_BuildDebuggingMenu()
	try {
		Folder := _MLG_RowStarting(Built, "menu.debug.open_logs")
		Export := _MLG_RowStarting(Built, "menu.debug.export_logs")
		AssertTrue(Folder >= 0, "the logs folder row is drawn")
		AssertEqual(Folder + 1, Export, "« Export the logs (zip) » follows « Open logs folder »")
	} finally _CTC_ReleaseMenu(Built)
	Fallback := _DriverFuncBody("_MM_DebugFallback")
	; The source scan reads each generated constant as the literal it stands for.
	Assert(InStr(Fallback, '"' . MenuCommand.EXPORT_LOGS . '"') > 0, "the fallback order lists the export row")
}





; =====================================
; =====================================
; ======= 3/ Test registrations =======
; =====================================
; =====================================

Test("log export: the Windows port replays the shared selection vectors (log-export-selection)",
	_LEX_SelectionVectors)
Test("log export: the archive is named after the export instant (log-export-archive-name)",
	_LEX_ArchiveNameVector)
Test("log export: every scrub vector loses its typed text (log-export-scrub)", _LEX_ScrubVectors)
Test("log export: malformed dates, platforms and stamps are refused", _LEX_RefusesMalformedInput)
Test("log export: tar starts by its absolute path with quoted arguments", _LEX_TarCommandIsAbsoluteAndQuoted)
Test("log export: one scrubbed archive lands in Downloads, revealed and copied", _LEX_ExportsOneScrubbedArchive)
Test("log export: an empty logs folder is told, never silent", _LEX_TellsAnEmptyFolder)
Test("log export: a refused tar leaves no archive and is told", _LEX_RefusedTarLeavesNothing)
Test("log export: lines queued while the log flushes do not refuse the export (log-export-flush-read)",
	_LEX_LinesQueuedDuringTheFlush)
Test("log export: an export that interrupted another thread's flush runs after it (log-export-interrupted-flush)",
	_LEX_ExportWaitsForAnInterruptedFlush)
Test("log export: an existing archive name is never replaced", _LEX_ExistingArchiveIsNotReplaced)
Test("log export: the Debug row follows the logs folder row", _LEX_DebugRowFollowsTheLogsFolder)
