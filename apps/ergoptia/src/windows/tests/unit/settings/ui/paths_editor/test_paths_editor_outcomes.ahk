; tests/unit/settings/ui/paths_editor/test_paths_editor_outcomes.ahk

; ==============================================================================
; MODULE: Folders Editor Save Outcome Tests
; DESCRIPTION:
; Who keeps the configuration lease after each answer of a save, a reload and a
; rollback, and the words written in the log and thrown for each refusal.
;
; FEATURES & RATIONALE:
; 1. The transaction's own calls answer what their contract allows; the folders
;    and the dialogs are those of test_paths_editor_save.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Runs Body(World) in a private folder. World.released counts the leases given
; back; World.lines holds the log.
_POC_With(Body) {
	_PES_World((Root, Seen) => _POC_Isolated(Root, Seen, Body))
}
_POC_Isolated(Root, Seen, Body) {
	World := { root: Root, seen: Seen, lines: [], released: [], seams: _TXM_Seams(), bundle: { name: "lease" } }
	try {
		World.seams.Logs(World.lines)
		World.seams.Stub(ConfigTransitionAcquireLifecycleBundle, (*) => _POC_Ok("bundle_acquired", "bundle", World.bundle))
		World.seams.Stub(_ConfigWriteTerminalRelease, (Bundle) => World.released.Push(Bundle))
		Body.Call(World)
	} finally World.seams.Restore()
}

_POC_Ok(Kind, Fields*) => Map("status", "ok", "kind", Kind, Fields*)
_POC_Failed(Kind, Fields*) => Map("status", "fatal", "kind", Kind, "detail", "by the test", Fields*)

_POC_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "no error"
}





; ======================================
; ======================================
; ======= 2/ Who keeps the lease =======
; ======================================
; ======================================

; An unfinished transaction keeps every configuration writer out: only its own
; explicit 1 says so.
_POC_RefusedCommit(Retained, Released, World) {
	Answer := _POC_Failed("locator_busy")
	if Retained !== "absent"
		Answer["barrier_retained"] := Retained
	World.seams.Stub(ConfigTransitionCommitOwned, (*) => Answer)
	AssertEqual(false, _PathsFile_Write(World.root . "\moved\", ""))
	AssertEqual(Released ? 1 : 0, World.released.Length)
	if Released
		AssertEqual(World.bundle, World.released[1])
	_PES_AssertRefusal(World.seen)
	AssertEqual("ERROR|PathsEditor|Configuration transition failed (fatal/locator_busy): by the test", World.lines[1])
	AssertEqual(1, World.lines.Length, "a refused save never announces a reload")
}
for _POC_Row in [["absent", true], [1, false], [0, true], ["1", true]]
	Test("paths outcome: a refused save whose retained barrier is « " . _POC_Row[1] . " » (" . Type(_POC_Row[1]) . ")",
		_POC_With.Bind(_POC_RefusedCommit.Bind(_POC_Row*)))

_POC_Reload(Answer, RollbackKeeps, Expected, Released, World) {
	Given := []
	World.seams.Stub(ConfigTransitionCommitOwned, (*) => _POC_Ok("committed_new"))
	World.seams.Stub(ReloadPreservingSuspend, (Words*) => (Given.Push(Words), Answer))
	World.seams.Stub(_PathsFile_RollbackRefusedReload, (Bundle) => (Given.Push(Bundle), RollbackKeeps))
	AssertEqual(Expected, _PathsFile_Write(World.root . "\moved\", ""))
	AssertEqual(Released ? 1 : 0, World.released.Length)
	AssertEqual("INFO|PathsEditor|Applying new config directory and reloading…", World.lines[1])
	AssertEqual(0, Given[1][1])
	AssertEqual(World.bundle, Given[1][2], "the reload borrows the lease")
	AssertEqual(Expected ? 1 : 2, Given.Length, "only a refused reload is undone")
	if !Expected
		AssertEqual(World.bundle, Given[2])
	; A reload refused after its launch settles the same way.
	Before := Given.Length
	Given[1][3].Call("the successor died")
	AssertEqual(Before + 1, Given.Length)
	AssertEqual((Released ? 1 : 0) + (RollbackKeeps ? 0 : 1), World.released.Length)
}
for _POC_Row in [
	[1, false, true, false],
	[0, false, false, true],
	[0, true, false, false],
	["1", false, false, true],
	[2, false, false, true]
]
	Test("paths outcome: a reload answered « " . _POC_Row[1] . " » (" . Type(_POC_Row[1]) . "), its rollback "
		. (_POC_Row[2] ? "unfinished" : "done"), _POC_With.Bind(_POC_Reload.Bind(_POC_Row*)))

_POC_Rollback(World) {
	Answers := [_POC_Ok("recovered_old"), _POC_Ok("absent"), _POC_Failed("locator_lost"), _POC_Ok("committed_new")]
	Retained := []
	World.seams.Stub(ConfigTransitionRollbackOwned, (*) => Answers.RemoveAt(1))
	World.seams.Stub(ConfigTransitionRetainBarrier, (Bundle) => (Retained.Push(Bundle), Retained.Length == 1))
	AssertEqual(false, _PathsFile_RollbackRefusedReload(World.bundle), "the former folder is back")
	AssertEqual(false, _PathsFile_RollbackRefusedReload(World.bundle), "there was nothing to undo")
	AssertTrue(World.seen.Length == 0 && World.lines.Length == 0 && Retained.Length == 0)
	AssertEqual(true, _PathsFile_RollbackRefusedReload(World.bundle), "the barrier's own answer")
	AssertEqual(World.bundle, Retained[1])
	_PES_AssertRefusal(World.seen)
	AssertEqual("ERROR|PathsEditorRollback|Configuration transition failed (fatal/locator_lost): by the test", World.lines[1])
	AssertEqual(false, _PathsFile_RollbackRefusedReload(World.bundle))
	AssertEqual(2, World.seen.Length)
}
Test("paths outcome: a rollback that fails is told and keeps the barrier", _POC_With.Bind(_POC_Rollback))





; ========================
; ========================
; ======= 3/ Words =======
; ========================
; ========================

_POC_Words(World) {
	Key := AppDirsLogsOverrideKey()
	Relative := Key . " must be an absolute folder, not 'logs\mine'"
	AssertEqual(Relative, _POC_Message(() => _PathsEdWeb_LogsOverride("logs\mine")))
	AssertEqual(false, _PathsEdWeb_Save(World.root . "\moved", "logs\mine"))
	AssertEqual("ERROR|PathsEditor|Refused the logs folder: " . Relative . ".", World.lines[1])
	File := World.root . "\a_file"
	FileAppend("x", File)
	Message := _POC_Message(() => _PathsEdWeb_PrepareLogsFolder(File . "\logs"))
	Head := "the logs folder '" . File . "\logs' cannot be created ("
	AssertEqual(Head, SubStr(Message, 1, StrLen(Head)))
	AssertTrue(StrLen(Message) > StrLen(Head) + 1 && SubStr(Message, -1) == ")", "the system's reason follows: " . Message)
	World.lines.Length := 0
	AssertEqual(false, _PathsFile_Write("relative\", ""))
	AssertEqual("ERROR|PathsEditor|Refused an invalid or relative configuration directory.", World.lines[1])
	AssertEqual(0, World.released.Length, "no lease was taken")
}
Test("paths outcome: each refusal says what is wrong", _POC_With.Bind(_POC_Words))

; The default logs folder is written as no choice, whatever the case it is typed in.
_POC_DefaultLogs(World) {
	global _DefaultLogsDir
	AssertEqual("", _PathsEdWeb_LogsOverride(StrUpper(_DefaultLogsDir)))
	Wanted := World.root . "\Chosen\" . AppDirsFolderName() . "\"
	AssertEqual(Wanted, _PathsEdWeb_LogsOverride(World.root . "\Chosen"))
}
Test("paths outcome: the default logs folder is no choice", _POC_With.Bind(_POC_DefaultLogs))
