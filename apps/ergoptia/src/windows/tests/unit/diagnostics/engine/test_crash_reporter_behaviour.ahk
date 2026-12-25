; tests/unit/diagnostics/engine/test_crash_reporter_behaviour.ahk

; ==============================================================================
; MODULE: Crash Reporter Behaviour (Windows)
; DESCRIPTION:
; Report names and retention, processor facts, the written document, saving in
; a throwaway logs folder and the notices raised.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Names and Retention =======
; ======================================
; ======================================

_CRB_Stem() {
	AssertEqual("2026-01-02T03-04-05Z", _CrashReport_Stem("2026-01-02T03:04:05Z"))
	for Bad in ["2026-01-02T03:04:05", "2026-01-02 03:04:05Z", "x2026-01-02T03:04:05Z", "2026-01-02T03:04:05Zx", ""]
		AssertThrows(_CrashReport_Stem.Bind(Bad), "refused: " . Bad)
	AssertEqual("s.json", _CrashReport_FileName("s"))
	AssertEqual("s-2.json", _CrashReport_FileName("s", 2))
}
Test("crash report: the file name is the portable timestamp", _CRB_Stem)

_CRB_ParseName() {
	Stem := "2026-01-02T03-04-05Z"
	Plain := _CrashReport_ParseName(Stem . ".json")
	AssertEqual(Stem, Plain["stem"])
	AssertEqual(1, Plain["attempt"])
	AssertEqual(2, _CrashReport_ParseName(Stem . "-2.json")["attempt"])
	AssertEqual(10, _CrashReport_ParseName(Stem . "-10.json")["attempt"])
	for Bad in [Stem . "-1.json", Stem . "-0.json", Stem . "-a.json", Stem . ".json.bak", "x" . Stem . ".json",
			Stem . ".txt", "notes.json"]
		AssertEqual(0, _CrashReport_ParseName(Bad), Bad)
}
Test("crash report: only report names are recognised", _CRB_ParseName)

_CRB_Expired() {
	Old := "2026-01-01T00-00-00Z.json", New := "2026-01-02T00-00-00Z.json"
	Second := "2026-01-01T00-00-00Z-2.json", Tenth := "2026-01-01T00-00-00Z-10.json"
	Names := [New, Tenth, "stray.json", Old, Second]
	AssertEqual(0, CrashReport_ExpiredNames(Names, 4).Length, "exactly at the limit nothing expires")
	One := CrashReport_ExpiredNames(Names, 3)
	AssertEqual(1, One.Length)
	AssertEqual(Old, One[1])
	Three := CrashReport_ExpiredNames(Names, 1)
	AssertEqual(3, Three.Length)
	AssertEqual(Old, Three[1])
	AssertEqual(Second, Three[2])
	AssertEqual(Tenth, Three[3], "attempt ten is newer than attempt two")
	Many := []
	Loop 21
		Many.Push(Format("2026-01-01T00-00-{:02}Z.json", A_Index))
	Default := CrashReport_ExpiredNames(Many)
	AssertEqual(1, Default.Length, "twenty reports are kept")
	AssertEqual("2026-01-01T00-00-01Z.json", Default[1])
}
Test("crash report: the oldest reports past the cap expire", _CRB_Expired)





; ========================
; ========================
; ======= 2/ Facts =======
; ========================
; ========================

_CRB_Processors() {
	Info := _CrashReport_ProcessorInfo([{Name: "  CPU one ", NumberOfLogicalProcessors: 4},
		{Name: "CPU two", NumberOfLogicalProcessors: 1}])
	AssertEqual("CPU one", Info["name"])
	AssertEqual(5, Info["cores"], "every socket counts")
	AssertThrows(_CrashReport_ProcessorInfo.Bind([]))
	for Cores in [0, -1, "4"]
		AssertThrows(_CrashReport_ProcessorInfo.Bind([{Name: "c", NumberOfLogicalProcessors: Cores}]), "cores " . Cores)
}
Test("crash report: logical processors are summed over sockets", _CRB_Processors)

_CRB_SysInfoReusesHardware() {
	Info := _CrashReport_SysInfo(Map("cpu", "Reused CPU", "cpu_cores", 64))
	AssertEqual("Reused CPU", Info["cpu_name"])
	AssertEqual(64, Info["cpu_cores"])
	AssertEqual("", _CrashReport_SysInfo(Map("cpu", "c"))["cpu_cores"])
	AssertEqual(A_AhkVersion, Info["ahk_version"])
	AssertEqual(A_ScreenWidth . "x" . A_ScreenHeight, Info["screen_res"])
	AssertEqual(Round(A_ScreenDPI / 96 * 100), Info["dpi_scale"])
	AssertEqual(A_PtrSize = 8 ? "64-bit" : "32-bit", Info["ahk_bitness"])
}
Test("crash report: the processor of the diagnostics snapshot is reused", _CRB_SysInfoReusesHardware)

_CRB_Timestamp() {
	Before := FormatTime(A_NowUTC, "yyyy-MM-ddTHH")
	Stamp := _CrashReport_IsoTimestamp()
	After := FormatTime(A_NowUTC, "yyyy-MM-ddTHH")
	AssertTrue(RegExMatch(Stamp, "^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$") > 0, Stamp)
	Hour := SubStr(Stamp, 1, 13)
	AssertTrue(Hour == Before || Hour == After, "UTC, not local time: " . Stamp)
}
Test("crash report: the timestamp is UTC", _CRB_Timestamp)





; ================================
; ================================
; ======= 3/ Serialisation =======
; ================================
; ================================

_CRB_Json() {
	Report := Map("version", "9", "error_type", "E", "stack_trace", 'a"b`nc', "uptime_sec", 12,
		"_transport_script_dir", "S", "_transport_reports_dir", "R", "unknown_key", "x")
	Text := _CrashReport_ToJson(Report)
	Parsed := JsonParse(Text)
	AssertEqual("9", Parsed["version"])
	AssertEqual("unknown", Parsed["driver"])
	AssertEqual("0", Parsed["session_errors"])
	AssertEqual("", Parsed["log_tail"])
	AssertEqual('a"b`nc', Parsed["stack_trace"])
	AssertEqual("12", Parsed["uptime_sec"])
	AssertEqual("E", Parsed["error_type"])
	AssertEqual(23, Parsed.Count, "22 shared fields and the one driver field the report holds")
	AssertEqual(1, InStr(Text, '{`n  "version": "9",`n  "driver": "unknown",`n  "timestamp": ""'), Text)
	AssertTrue(InStr(Text, '"log_tail"') < InStr(Text, '"error_type"'), "driver fields follow the shared ones")
	AssertEqual("`n}", SubStr(Text, -2))
	Worker := JsonParse(_CrashReport_ToWorkerJson(Report))
	AssertEqual("S", Worker["_transport_script_dir"])
	AssertEqual("R", Worker["_transport_reports_dir"])
	AssertEqual(25, Worker.Count)
	AssertEqual(38, _CrashReport_CanonicalFields().Length, "22 shared and 16 driver fields")
}
Test("crash report: the document writes defaults, then only the known driver fields", _CRB_Json)

_CRB_Joins() {
	AssertEqual("", _CrashReport_JoinArr([]))
	AssertEqual("a, b", _CrashReport_JoinArr(["a", "b"]))
	AssertEqual("a`nb", _CrashReport_JoinNewlines(["a", "b"]))
	AssertEqual("a,`nb", _CrashReport_JoinParts(["a", "b"]))
}
Test("crash report: list separators", _CRB_Joins)





; ========================
; ========================
; ======= 4/ Files =======
; ========================
; ========================

; Runs Body with the logger's folder and the notifier redirected.
_CRB_InLogs(Body) {
	global _LogsDir, _NotifierDisplaySink
	SavedLogs := _LogsDir
	SavedSink := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	Root := A_Temp . "\diag_crb_" . A_TickCount . "_" . Random(1000, 999999)
	Notices := []
	try {
		DirCreate(Root)
		_LogsDir := Root . "\"
		NotifierSetDisplaySink((Message, Title, Flag) => (Notices.Push({Message: Message, Flag: Flag}), 1))
		Body.Call(Root, Notices)
	} finally {
		_LogsDir := SavedLogs
		NotifierSetDisplaySink(SavedSink)
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

_CRB_Prune(Root, Notices) {
	Dir := Root . "\crash_reports\"
	AssertEqual(Root . "\crash_reports", CrashReport_Dir())
	DirCreate(Dir)
	Loop 22
		FileAppend("{}", Dir . Format("2026-01-01T00-00-{:02}Z.json", A_Index))
	FileAppend("{}", Dir . "keep-me.json")
	AssertEqual(2, CrashReport_PruneReports())
	AssertFalse(FileExist(Dir . "2026-01-01T00-00-01Z.json"))
	AssertFalse(FileExist(Dir . "2026-01-01T00-00-02Z.json"))
	AssertTrue(FileExist(Dir . "2026-01-01T00-00-03Z.json") != "")
	AssertTrue(FileExist(Dir . "keep-me.json") != "", "a user's file is never deleted")
	AssertEqual(0, CrashReport_PruneReports())
}
Test("crash report: pruning deletes only the oldest reports", _CRB_InLogs.Bind(_CRB_Prune))

_CRB_Capture(Written, Path, Content) {
	Written.Push({Path: Path, Content: Content})
	FileAppend(Content, Path, "UTF-8-RAW")
	return true
}

_CRB_Save(Root, Notices) {
	Written := []
	Writer := _CRB_Capture.Bind(Written)
	Report := Map("timestamp", "2026-01-02T03:04:05Z", "error_msg", "m")
	Base := Root . "\crash_reports\2026-01-02T03-04-05Z"
	AssertEqual(Base . ".json", CrashReport_Save(Report, Writer))
	AssertEqual(Base . "-2.json", CrashReport_Save(Report, Writer), "an existing report is never reused")
	AssertEqual(Base . "-3.json", CrashReport_Save(Report, Writer))
	AssertEqual("m", JsonParse(Written[1].Content)["error_msg"])
	AssertEqual("", CrashReport_Save(Report, (Path, Content) => _CRB_Raise()))
	AssertEqual(0, _CrashReport_ReservedPaths().Count, "every reservation is released, failed writes included")
}

_CRB_Raise() {
	throw Error("disk full")
}
Test("crash report: each save takes the next free name", _CRB_InLogs.Bind(_CRB_Save))

_CRB_Prompt(Root, Notices) {
	global _LogsDir
	AssertTrue(CrashReport_PromptUser(Map("timestamp", "2026-01-02T03:04:05Z")))
	Saved := Root . "\crash_reports\2026-01-02T03-04-05Z.json"
	AssertTrue(FileExist(Saved) != "")
	AssertEqual(1, Notices.Length)
	AssertEqual(Saved, Notices[1].Message)
	; A logs folder that is a file cannot hold reports
	FileAppend("x", Root . "\blocked")
	_LogsDir := Root . "\blocked\"
	AssertFalse(CrashReport_PromptUser(Map("timestamp", "2026-01-02T03:04:05Z")))
	AssertEqual(2, Notices.Length)
	AssertEqual(t("crash.report.save_failed"), Notices[2].Message)
	AssertTrue(Notices[1].Flag != Notices[2].Flag, "a failure is announced as a warning")
}
Test("crash report: the user is told the saved path or the failure", _CRB_InLogs.Bind(_CRB_Prompt))

_CRB_Build() {
	global _HealthCheckStartMs, _ConfigDir
	SavedStart := _HealthCheckStartMs
	try {
		_HealthCheckStartMs := A_TickCount - 60500
		Err := TypeError("behaviour build marker")
		Err.Extra := "x9", Err.What := "Fn9", Err.File := "C:\f9.ahk", Err.Line := 9, Err.Stack := "stack9"
		Report := CrashReport_Build(Err)
		for Key, Value in Map("driver", "autohotkey", "error_type", "TypeError", "error_msg", "behaviour build marker",
				"error_extra", "x9", "error_what", "Fn9", "error_file", "C:\f9.ahk", "error_line", "9",
				"stack_trace", "stack9", "stuck_modifiers", "none", "script_dir", A_ScriptDir, "config_dir", _ConfigDir)
			AssertEqual(Value, Report[Key], Key)
		AssertTrue(Report["uptime_sec"] >= 60 && Report["uptime_sec"] <= 120, Report["uptime_sec"])
		AssertTrue(IsInteger(Report["session_errors"]), "the session counters come from the healthcheck")
		AssertContains(Report["log_tail"], "Building crash report")
	} finally {
		_HealthCheckStartMs := SavedStart
	}
}
Test("crash report: a built report holds the fault and the session state", _CRB_Build)
