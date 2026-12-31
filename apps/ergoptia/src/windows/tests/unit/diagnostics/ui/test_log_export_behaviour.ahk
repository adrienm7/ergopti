; tests/unit/diagnostics/ui/test_log_export_behaviour.ahk

; ==============================================================================
; MODULE: Log Export Edge Behaviour Tests (Windows)
; DESCRIPTION:
; The branches of « Export the logs (zip) » the main suite does not reach: the
; file adapter, the Desktop fallback, a tar that writes nothing, the refused
; clipboard and Explorer, and the boundaries of the selection, the scrub and the
; progress line of a Debug test. An export that fails must leave nothing behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LXB_Today(LogsDir, Text := "2026-11-25 10:00:00:000 [INFO] [x] one`n") {
	Name := AppDirsLogUnifiedPrefix() . "2026-11-25" . AppDirsLogExtension()
	FileAppend(Text, LogsDir . Name, "UTF-8")
	return Name
}

; Runs Body(State, LogsDir, DefaultDir, Destination) in an isolated logger.
_LXB_Export(Body) {
	_LEX_Isolated(_LXB_ExportScope.Bind(Body))
}

_LXB_ExportScope(Body) {
	State := { Temp: _LEX_Folder("temp") }
	LogsDir := _LEX_Folder("logs"), DefaultDir := _LEX_Folder("default"), Destination := _LEX_Folder("downloads")
	try
		Body.Call(State, LogsDir, DefaultDir, Destination)
	finally {
		for Dir in [State.Temp, LogsDir, DefaultDir, Destination]
			try DirDelete(Dir, true)
	}
}

_LXB_AssertNothingLeft(State, Destination) {
	loop files, Destination . "*"
		AssertTrue(false, "no partial or final archive is left: " . A_LoopFileName)
	loop files, State.Temp . "*", "D"
		AssertTrue(false, "the staging folder is removed: " . A_LoopFileName)
}





; ===================================
; ===================================
; ======= 2/ The File Adapter =======
; ===================================
; ===================================

_LXB_Adapter() {
	Root := _LEX_Folder("adapter")
	try {
		Before := A_TickCount
		Path := LogExportFiles_StagingPath("C:\tmp\")
		Pattern := "^C:\\tmp\\[a-z]+-log-export-" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "-(\d+)$"
		AssertTrue(RegExMatch(Path, Pattern, &Parts) > 0, "the name is unique to this process: " . Path)
		Tick := Integer(Parts[1])
		AssertTrue(Tick >= Before && Tick <= A_TickCount, "and to this moment")

		FileAppend("secret é", Root . "source.log", "UTF-8")
		LogExportFiles_StageScrubbed(Root . "source.log", Root . "staged.log", (Text) => "[" . Text . "]")
		AssertEqual("[secret é]", FileRead(Root . "staged.log", "UTF-8"), "the scrub receives the decoded log")
		Raw := FileRead(Root . "staged.log", "RAW")
		AssertEqual(0x5B, NumGet(Raw, 0, "UChar"), "the staged copy carries no byte order mark")

		FileAppend("new", Root . "a.partial", "UTF-8-RAW")
		LogExportFiles_Publish(Root . "a.partial", Root . "a.zip")
		AssertEqual("new", FileRead(Root . "a.zip"))
		AssertEqual("", FileExist(Root . "a.partial"), "publishing is a rename")
		FileAppend("other", Root . "b.partial", "UTF-8-RAW")
		AssertThrows(() => LogExportFiles_Publish(Root . "b.partial", Root . "a.zip"))
		AssertEqual("new", FileRead(Root . "a.zip"), "an existing archive is never replaced")

		LogExportFiles_Remove(Root . "b.partial")
		AssertEqual("", FileExist(Root . "b.partial"))
	} finally DirDelete(Root, true)
}
Test("log export files: staging, publishing and removal behave as the export needs (log-export-adapter)",
	_LXB_Adapter)

_LXB_RegularFiles() {
	Root := _LEX_Folder("regular")
	try {
		FileAppend("x", Root . "one.log")
		DirCreate(Root . "folder.log")
		Names := _LogExport_RegularFiles(Root)
		AssertEqual(1, Names.Length, "folders are not files")
		AssertEqual("one.log", Names[1])
		AssertEqual(0, _LogExport_RegularFiles(Root . "absent\").Length)
	} finally DirDelete(Root, true)
}
Test("log export: only the files of a folder are listed (log-export-listing)", _LXB_RegularFiles)

_LXB_Destination() {
	_LEX_Isolated(_LXB_DestinationBody)
}
_LXB_DestinationBody() {
	Root := _LEX_Folder("destination")
	try {
		AssertEqual(RTrim(Root, "\"), _LogExport_Destination(() => Root), "the trailing backslash is removed")
		Desktop := RTrim(A_Desktop, "\/")
		AssertTrue(DirExist(Desktop) != "", "the fallback needs a Desktop")
		AssertEqual(Desktop, _LogExport_Destination(() => Root . "absent"), "a missing Downloads falls back")
		AssertEqual(Desktop, _LogExport_Destination(() => ""), "an empty answer falls back")
		AssertEqual(Desktop, _LogExport_Destination(_LXB_RefuseFolder), "a refusing resolver falls back")
	} finally DirDelete(Root, true)
}
_LXB_RefuseFolder() {
	throw Error("no known folder")
}
Test("log export: the archive goes to Downloads, else to the Desktop (log-export-destination)", _LXB_Destination)

_LXB_Notify() {
	_LEX_Isolated(_LXB_NotifyBody)
}
_LXB_NotifyBody() {
	Calls := []
	AssertTrue(_LogExport_Notify(_LEX_Recorder.Bind(Calls, 1), "log_export.done_title", "log_export.done", "success",
		"C:\a.zip"))
	AssertEqual(StrReplace(t("log_export.done"), "%s", "C:\a.zip"), Calls[1][1])
	AssertEqual(t("log_export.done_title"), Calls[1][2]["title"])
	AssertEqual("success", Calls[1][2]["level"])
	AssertFalse(_LogExport_Notify(_LEX_Recorder.Bind(Calls, 0), "log_export.done_title", "log_export.empty", "info"),
		"an undelivered notice is reported")
	AssertEqual(t("log_export.empty"), Calls[2][1])
}
Test("log export: the notice carries the path and reports its delivery (log-export-notify)", _LXB_Notify)





; =============================
; =============================
; ======= 3/ The Action =======
; =============================
; =============================

; A tar that succeeds without writing what the export expects.
_LXB_SilentTar(State, Content, Command) {
	State.Commands.Push(Command)
	if Content != 0 {
		RegExMatch(Command, '-f "([^"]+)"', &Zip)
		FileAppend(Content, Zip[1], "UTF-8-RAW")
	}
	return 0
}

_LXB_NoArchive(Content, State, LogsDir, DefaultDir, Destination) {
	_LXB_Today(LogsDir)
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Seams["run_wait"] := _LXB_SilentTar.Bind(State, Content)
	AssertFalse(LogExport_Command(Seams), "a tar that wrote no archive is a failure")
	AssertEqual(1, State.Commands.Length)
	AssertEqual(t("log_export.failed"), State.Notify[1][1])
	AssertEqual(0, State.Clipboard.Length)
	_LXB_AssertNothingLeft(State, Destination)
}
_LXB_MissingArchive() {
	_LXB_Export(_LXB_NoArchive.Bind(0))
}
_LXB_EmptyArchive() {
	_LXB_Export(_LXB_NoArchive.Bind(""))
}
Test("log export: a tar exit 0 without an archive is refused (log-export-missing-archive)", _LXB_MissingArchive)
Test("log export: an empty archive is refused and removed (log-export-empty-archive)", _LXB_EmptyArchive)

_LXB_PartialRemovedBody(State, LogsDir, DefaultDir, Destination) {
	_LXB_Today(LogsDir)
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"), 2)
	AssertFalse(LogExport_Command(Seams))
	AssertContains(State.Commands[1], ".zip.partial", "tar writes beside the final name")
	_LXB_AssertNothingLeft(State, Destination)
}
_LXB_PartialRemoved() {
	_LXB_Export(_LXB_PartialRemovedBody)
}
Test("log export: the partial archive of a failed tar is removed (log-export-partial)", _LXB_PartialRemoved)

_LXB_RefusedHandOverBody(State, LogsDir, DefaultDir, Destination) {
	_LXB_Today(LogsDir)
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Seams["clipboard"] := _LEX_Recorder.Bind(State.Clipboard, false)
	Seams["reveal"] := _LEX_Recorder.Bind(State.Reveal, false)
	AssertTrue(LogExport_Command(Seams), "the archive exists whatever the clipboard says")
	AssertEqual(1, State.Reveal.Length, "a refused clipboard does not stop the reveal")
	AssertEqual(1, State.Notify.Length, "and the user is still told")
	AssertEqual(t("log_export.done_title"), State.Notify[1][2]["title"])
}
_LXB_RefusedHandOver() {
	_LXB_Export(_LXB_RefusedHandOverBody)
}
Test("log export: a refused clipboard or Explorer still tells the user (log-export-handover)", _LXB_RefusedHandOver)

_LXB_EachSourceStagedBody(State, LogsDir, DefaultDir, Destination) {
	Today := _LXB_Today(LogsDir, "LOGS-FOLDER`n")
	FileAppend("DEFAULT-FOLDER`n", DefaultDir . AppDirsLogBootstrapName(), "UTF-8")
	DirCreate(LogsDir . AppDirsCrashReportsDir())
	FileAppend("CRASH-FOLDER`n", LogsDir . AppDirsCrashReportsDir() . "\c.json", "UTF-8")
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Staged := Map()
	Seams["run_wait"] := _LXB_Snapshot.Bind(State, Staged)
	AssertTrue(LogExport_Command(Seams))
	AssertEqual("LOGS-FOLDER`n", Staged[Today])
	AssertEqual("DEFAULT-FOLDER`n", Staged[AppDirsLogBootstrapName()])
	AssertEqual("CRASH-FOLDER`n", Staged[AppDirsCrashReportsDir() . "\c.json"])
	AssertEqual(3, Staged.Count)
}
; Records the staged tree by relative name, then writes the archive.
_LXB_Snapshot(State, Staged, Command) {
	RegExMatch(Command, '-C "([^"]+)"', &Staging)
	; The path as the pattern spells it: the full one is long where %TEMP% is a short name.
	loop files, Staging[1] . "\*", "FR"
		Staged[SubStr(A_LoopFilePath, StrLen(Staging[1]) + 2)] := FileRead(A_LoopFilePath, "UTF-8")
	RegExMatch(Command, '-f "([^"]+)"', &Zip)
	FileAppend("PK", Zip[1], "UTF-8-RAW")
	return 0
}
_LXB_EachSourceStaged() {
	_LXB_Export(_LXB_EachSourceStagedBody)
}
Test("log export: each entry is staged from its own folder (log-export-sources)", _LXB_EachSourceStaged)





; ======================================
; ======================================
; ======= 4/ Selection And Scrub =======
; ======================================
; ======================================

_LXB_WindowDates() {
	One := LogExport_WindowDates("2026-03-01", 1)
	AssertEqual(1, One.Length)
	AssertEqual("2026-03-01", One[1])
	Three := LogExport_WindowDates("2026-03-01", 3)
	AssertEqual("2026-02-28", Three[2])
	AssertEqual("2026-02-27", Three[3])
	for Today in ["2026-02-30", "2026-13-01", 20260101, "2026-1-01", "2026-01-01 "]
		AssertThrows(LogExport_WindowDates.Bind(Today, 1), String(Today))
	for Days in [0, -1, 1.5, "3"]
		AssertThrows(LogExport_WindowDates.Bind("2026-03-01", Days), String(Days))
}
Test("log export: the window counts today and refuses a date that does not exist (log-export-window)",
	_LXB_WindowDates)

_LXB_Selection() {
	Log := (Prefix, Date) => Prefix . Date . AppDirsLogExtension()
	Names := []
	for Date in ["2026-11-25", "2026-11-23", "2026-11-22"] {
		Names.Push(Log(AppDirsLogUnifiedPrefix(), Date))
		Names.Push(Log(AppDirsLogErrorsPrefix(), Date))
	}
	Crash := ["b.json", "a.json", ".json", ".hidden.json", "a.txt", "x/y.json", "x\y.json", "json"]
	Selected := LogExport_Select(Map("today", "2026-11-25", "logs", Names, "crash_reports", Crash))
	Archives := Map()
	for Entry in Selected
		Archives[Entry["archive"]] := Entry["folder"]
	AssertEqual(6, Selected.Length, "three default days of two logs, minus the fourth day, plus two reports")
	AssertTrue(Archives.Has(Log(AppDirsLogUnifiedPrefix(), "2026-11-23")), "the third day is inside")
	AssertTrue(Archives.Has(Log(AppDirsLogErrorsPrefix(), "2026-11-23")))
	AssertFalse(Archives.Has(Log(AppDirsLogUnifiedPrefix(), "2026-11-22")), "the fourth day is outside")
	AssertEqual("crash_reports", Archives[AppDirsCrashReportsDir() . "/a.json"])
	AssertTrue(Archives.Has(AppDirsCrashReportsDir() . "/b.json"))
	for Index, Entry in Selected {
		if Index > 1
			AssertTrue(StrCompare(Selected[Index - 1]["archive"], Entry["archive"], true) < 0, "sorted by archive name")
	}
	AssertThrows(() => LogExport_Select("2026-11-25"))
}
Test("log export: the selection takes the default days and only plain json reports (log-export-selection)",
	_LXB_Selection)

_LXB_ScrubLine() {
	Withheld := LogExportData()["withheld"]
	Line := "2026-01-01 x Raw (12c): secret"
	AssertEqual("2026-01-01 x Raw (12c): " . Withheld, LogExport_ScrubLine(Line, &Hidden), "the cut is kept")
	AssertTrue(Hidden)
	AssertEqual("x Raw (" . Withheld, LogExport_ScrubLine("x Raw (secret without cut", &Hidden),
		"without its cut, only the marker is kept")
	AssertEqual("x Auto-expand: " . Withheld, LogExport_ScrubLine("x Auto-expand: abc", &Hidden))
	AssertEqual("x auto-expand: abc", LogExport_ScrubLine("x auto-expand: abc", &Hidden), "markers are case-sensitive")
	AssertFalse(Hidden)
}
Test("log export: a rule keeps its marker and cut and withholds the rest (log-export-scrub-line)", _LXB_ScrubLine)

_LXB_ScrubText() {
	Withheld := LogExportData()["withheld"]
	Stamp := "2026-01-01 10:00:00"
	Text := Stamp . " Auto-expand: a`nmore secret`n`nstill secret`n===== banner`nkept`n" . Stamp . " Auto-expand: b`ntail"
		. "`n" . Stamp . " fine`n`nblank kept"
	Expected := Stamp . " Auto-expand: " . Withheld . "`n===== banner`nkept`n" . Stamp . " Auto-expand: " . Withheld
		. "`n" . Stamp . " fine`n`nblank kept`n"
	AssertEqual(Expected, LogExport_ScrubText(Text), "continuations of a withheld record are dropped")
	AssertEqual("a`n`n", LogExport_ScrubText("a`n`n"), "only the final line break is not a line")
	AssertThrows(() => LogExport_ScrubText(5))
}
Test("log export: a withheld record drops its continuation lines only (log-export-scrub-text)", _LXB_ScrubText)





; ================================
; ================================
; ======= 5/ Test Progress =======
; ================================
; ================================

_LXB_Progress() {
	Plan := TestProgress_EvenPlan(10, 4)
	AssertEqual(4, Plan.Length)
	for Index, Expected in [3, 3, 2, 2]
		AssertEqual(Expected, Plan[Index])
	AssertEqual(0, TestProgress_EvenPlan(0, 1)[1])
	AssertThrows(() => TestProgress_EvenPlan(-1, 1))
	AssertThrows(() => TestProgress_EvenPlan(1.5, 1))
	AssertThrows(() => TestProgress_EvenPlan(10, 0))

	Steps := [2000, 3000]
	AssertEqual(5000, TestProgress_RemainingMs(Steps, 0, 0))
	AssertEqual(3000, TestProgress_RemainingMs(Steps, 0, 9000), "an overrun holds its share at zero")
	AssertEqual(2500, TestProgress_RemainingMs(Steps, 1, 500))
	AssertEqual(0, TestProgress_RemainingMs(Steps, 2, 0))
	AssertEqual(0, TestProgress_SecondsLeft(Steps, 2, 0))
	AssertEqual(1, TestProgress_SecondsLeft(Steps, 1, 3000), "never 0 s while a step remains")
	AssertEqual(2, TestProgress_SecondsLeft(Steps, 1, 1999), "rounded up")
	for Refused in [[[1000, -1], 0, 0], [[1000, "x"], 0, 0], [Steps, -1, 0], [Steps, 0.5, 0], [Steps, 0, -1], ["x", 0, 0]]
		AssertThrows(TestProgress_RemainingMs.Bind(Refused[1], Refused[2], Refused[3]))
}
Test("test progress: plans add up, never go negative and refuse bad input (test-progress-boundaries)", _LXB_Progress)

_LXB_ShortcutBoundary() {
	Counts := Map("n", 0)
	Start := () => Counts["n"] += 1
	Now := _TRS_FreshPress()
	AssertTrue(_ReportShortcut_Start(Now, 700, Start))
	AssertFalse(_ReportShortcut_Start(Now + 699, 700, Start), "still a repetition one millisecond early")
	AssertTrue(_ReportShortcut_Start(Now + 700, 700, Start), "a new press at the repeat delay")
	AssertFalse(_ReportShortcut_Start(Now + 1399, 700, Start), "the delay counts from the last report started")
	AssertTrue(_ReportShortcut_Start(Now + 1400, 700, Start))
	AssertEqual(3, Counts["n"])
}
Test("report shortcut: the repeat delay is exact and counts from the last report (report-shortcut-boundary)",
	_LXB_ShortcutBoundary)

_LXB_FolderBlocked() {
	_LEX_Isolated(_LXB_FolderBlockedBody)
}
_LXB_FolderBlockedBody() {
	global _LogsDir
	Saved := _LogsDir
	Root := _LEX_Folder("openers")
	Launched := []
	try {
		FileAppend("a file where the folder should be", Root . "blocked", "UTF-8")
		_LogsDir := Root . "blocked\logs\"
		AssertFalse(LogOpeners_OpenFolder((Command) => Launched.Push(Command)), "an uncreatable folder is refused")
		AssertEqual(0, Launched.Length, "Explorer is never handed a missing folder")
	} finally {
		_LogsDir := Saved
		DirDelete(Root, true)
	}
}
Test("log openers: a logs folder that cannot be created opens nothing (log-openers-blocked)", _LXB_FolderBlocked)

_LEXB_Links() {
	AssertTrue(_LogExport_IsRegular("A"))
	AssertFalse(_LogExport_IsRegular("AL"), "a link leads out of the logs folder")
	Root := _LEX_Folder("links"), Asked := []
	try {
		FileAppend("x", Root . "a.log")
		Names := _LXO_With(_LogExport_IsRegular, (Self, Attributes) => (Asked.Push(Attributes), false),
			_LogExport_RegularFiles.Bind(Root))
		AssertEqual(0, Names.Length, "no link is collected")
		AssertContains(Asked[1], "A")
	} finally DirDelete(Root, true)
}
Test("log export: a link among the logs is left out (log-export-links)", _LEXB_Links)
