; tests/unit/diagnostics/engine/test_crash_reporter_behaviour.ahk

; ==============================================================================
; MODULE: Crash Reporter Behaviour (Windows)
; DESCRIPTION:
; Report names and retention, the timestamp, the written document and pruning in
; a throwaway logs folder.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Names and Retention =======
; ======================================
; ======================================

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
	Text := _CrashReport_ToWorkerJson(Report)
	Parsed := JsonParse(Text)
	AssertEqual("9", Parsed["version"])
	AssertEqual("unknown", Parsed["driver"])
	AssertEqual("0", Parsed["session_errors"])
	AssertEqual("", Parsed["log_tail"])
	AssertEqual('a"b`nc', Parsed["stack_trace"])
	AssertEqual("12", Parsed["uptime_sec"])
	AssertEqual("E", Parsed["error_type"])
	AssertEqual(25, Parsed.Count, "22 shared fields, the one driver field the report holds and the two paths of the worker")
	AssertEqual(1, InStr(Text, '{`n  "version": "9",`n  "driver": "unknown",`n  "timestamp": ""'), Text)
	AssertTrue(InStr(Text, '"log_tail"') < InStr(Text, '"error_type"'), "driver fields follow the shared ones")
	AssertEqual("`n}", SubStr(Text, -2))
	AssertEqual("S", Parsed["_transport_script_dir"])
	AssertEqual("R", Parsed["_transport_reports_dir"])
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
