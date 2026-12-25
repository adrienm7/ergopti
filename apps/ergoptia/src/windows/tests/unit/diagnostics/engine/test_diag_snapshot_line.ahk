; tests/unit/diagnostics/engine/test_diag_snapshot_line.ahk

; ==============================================================================
; MODULE: Diagnostic Snapshot Line
; DESCRIPTION:
; The environment line a log starts with: which facts it names, how a home
; folder is hidden, which switches are counted and what a folder outside any
; repository reports.
; ==============================================================================

#Requires AutoHotkey v2.0

_DSL_Early() {
	Line := DiagSnapshot_EarlyLine()
	AssertContains(Line, "Boot environment (pid=")
	AssertContains(Line, " compiled=" . (A_IsCompiled ? "true" : "false") . " ")
	for Name in ["version", "commit", "os", "os_version", "arch", "runtime", "elevated", "keyboard_layout",
			"monitors", "dpi", "config_dir"]
		Assert(RegExMatch(Line, ' ' . Name . '=(\S+|"[^"]*")'), "the line names " . Name)
	AssertContains(Line, "arch=" . DiagSnapshot_NativeArchitecture())
}
Test("diagnostic snapshot: the boot line names the machine (diag-snapshot-early)", _DSL_Early)

_DSL_Collect() {
	global LOGGER_MIN_LEVEL
	Values := DiagSnapshot_Collect(12)
	AssertEqual(12, Values["boot_ms"])
	AssertEqual(Updater_CurrentVersion(), Values["version"])
	Assert(RegExMatch(Values["keyboard_layout"], "^0x[0-9A-F]{8}$"), "the layout is a full handle")
	AssertEqual(LOGGER_MIN_LEVEL, Values[ConfigLeaf.LOG_LEVEL])
	AssertEqual("win32", Values["display"])
	AssertEqual(MonitorGetCount(), Values["monitors"])
}
Test("diagnostic snapshot: the collected values (diag-snapshot-values)", _DSL_Collect)

_DSL_Home() {
	Home := "C:\Users\Someone"
	AssertEqual("~\a\b", DiagSnapshot_RedactHome(Home . "\a\b", Home . "\"))
	AssertEqual("~/a", DiagSnapshot_RedactHome(Home . "/a", Home))
	AssertEqual("~", DiagSnapshot_RedactHome(Home, Home))
	AssertEqual(Home . "2\a", DiagSnapshot_RedactHome(Home . "2\a", Home), "another user's folder stays")
	AssertEqual("D:\x", DiagSnapshot_RedactHome("D:\x", Home))
	AssertEqual("D:\x", DiagSnapshot_RedactHome("D:\x", ""))
	AssertEqual("", DiagSnapshot_RedactHome("", Home))
}
Test("diagnostic snapshot: a home folder is hidden, a neighbour is not (diag-snapshot-home)", _DSL_Home)

_DSL_Count() {
	Counts := DiagSnapshot_CountFeatures(Map("a", 1, "b", 0, "c", "text", "d", 7,
		"nested", Map("e", 1, "deeper", Map("f", 1, "g", 0))))
	AssertEqual(3, Counts["enabled"])
	AssertEqual(5, Counts["total"])
}
Test("diagnostic snapshot: switches are counted through every branch (diag-snapshot-count)", _DSL_Count)

_DSL_NoRepository() {
	Root := A_Temp . "\dsl-norepo-" . A_TickCount
	DirCreate(Root . "\a\b")
	try AssertEqual("", DiagSnapshot_GitCommit(Root . "\a\b"), "a folder outside a repository has no commit")
	finally DirDelete(Root, true)
}
Test("diagnostic snapshot: no repository, no commit (diag-snapshot-nocommit)", _DSL_NoRepository)

_DSL_Identity() {
	Identity := DiagSnapshot_CollectionIdentity()
	AssertEqual("resident_driver", Identity["evidence_origin"])
	AssertEqual(1, Identity["redaction_verified"])
	Owner := Identity["input_owner"]
	Assert(Owner["mutex_handle_retained"] = 0 || Owner["mutex_handle_retained"] = 1)
	global _DriverMutexHandle
	Had := IsSet(_DriverMutexHandle), Saved := Had ? _DriverMutexHandle : 0
	try {
		_DriverMutexHandle := 0
		AssertEqual(0, DiagSnapshot_CollectionIdentity()["input_owner"]["mutex_handle_retained"])
		_DriverMutexHandle := 77
		AssertEqual(1, DiagSnapshot_CollectionIdentity()["input_owner"]["mutex_handle_retained"])
	} finally _DriverMutexHandle := Had ? Saved : unset
}
Test("diagnostic snapshot: the collection identity states whether the input lock is held (diag-snapshot-identity)",
	_DSL_Identity)
