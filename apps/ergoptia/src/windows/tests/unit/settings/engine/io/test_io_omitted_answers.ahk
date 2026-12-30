; tests/unit/settings/engine/io/test_io_omitted_answers.ahk

; ==============================================================================
; MODULE: What configuration I/O does with what its caller leaves out
; DESCRIPTION:
; The answers of a call that omits its optional parts, what the holder of a
; file says of itself, the Critical state a callback leaves behind, and what a
; script without the AI runtime or without translations is told.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ====================================
; ====================================
; ======= 1/ Omitted arguments =======
; ====================================
; ====================================

_TIOO_PlanPart() {
	AssertEqual(0, _ConfigPlanGet(Map(), "absent"))
	AssertEqual(0, _ConfigPlanGet({}, "absent"))
}
Test("io omitted: a plan part nobody gave is 0", _TIOO_PlanPart)

; Only the callbacks every commit has: no rollback, cleanup, recovery handle or
; admission is asked for, and the commit gives its lease back.
_TIOO_BareCommit() {
	global _TIOC_Notices
	Path := _TIOC_File()
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-omitted")
	try {
		Log := _TIFW_Logged(() => AssertEqual(1,
			_ConfigCommitOwned(Token, Path, _TIOC_Rows("bare"), "the case", 0, _TIOC_Notify, 0, 0, 0)))
		AssertFalse(InStr(Log, "Could not persist"), Log)
		AssertEqual(0, _TIOC_Notices.Length)
		AssertContains(FileRead(Path, "UTF-8"), 'b = "bare"')
		_TIOC_AssertFree(Path)
	} finally {
		_ConfigWriteLeaseRelease(Token)
		FileDelete(Path)
	}
}
Test("io omitted: a commit without optional parts writes and frees its file", _TIOO_BareCommit)





; ======================================
; ======================================
; ======= 2/ The holder's thread =======
; ======================================
; ======================================

_TIOO_HolderIsNamed(World) {
	Kind := ""
	World.write := (Path, *) => (Kind := _ConfigWriteLeaseCurrent(Path).kind, 1)
	AssertEqual(1, _TISD_Attempt(World))
	AssertEqual("full", Kind, "the file's holder says what it does")
}
Test("io omitted: the writer of a full save finds the file held by a full save",
	_TISD_With.Bind(_TIOO_HolderIsNamed))

; Body's Critical state afterwards; the case itself ends as it began.
_TIOO_CriticalAfter(Body) {
	Before := A_IsCritical
	try {
		Body.Call()
		return A_IsCritical
	} finally Critical(Before)
}

; A callback that runs in the caller's own thread owns that thread's state: the
; sections around it give back the state they found, not an older one.
_TIOO_CallbackState(World) {
	AssertEqual(0, A_IsCritical)
	Seen := 0
	World.write := (*) => (Seen := A_IsCritical, 1)
	After := _TIOO_CriticalAfter(() => AssertEqual(1, _TISD_Attempt(World, (*) => Critical("On"))))
	AssertTrue(Seen > 0, "the writer runs in the state the callback left")
	AssertTrue(After > 0, "and so does the caller")
	AssertEqual(2, _ConfigFullSaveRequest(true, World.path))
	Broken(*) {
		Critical("On")
		throw Error("no timer left")
	}
	After := _TIOO_CriticalAfter(() => AssertEqual(0, _ConfigArmFullSaveRetry(-100, Broken)))
	AssertTrue(After > 0, "a timer that fails keeps the state it left too")
	AssertEqual(0, A_IsCritical)
}
Test("io omitted: a callback's Critical state is left to the caller", _TISD_With.Bind(_TIOO_CallbackState))





; ==================================
; ==================================
; ======= 3/ What is missing =======
; ==================================
; ==================================

_TIOO_WithoutAi() => PlatformChildExpect("config_io_without_ai.ahk", "collect",
	"Error: The LLM persistence collector is unavailable")
Test("io omitted: AI settings without the AI runtime are refused by name", _TIOO_WithoutAi)

; Without any translation, only the two texts of this notice are missed: the
; name of the cleanup row belongs to another failure.
_TIOO_UntranslatedNotice() {
	global _I18nMissWarned
	Saved := _I18nMissWarned
	_I18nMissWarned := Map()
	try Log := _TICA_Watch(I18nLookup, (*) => { answer: "" },
		() => _TIFW_Logged(() => ConfigReportPersistenceFailure("the case", (*) => 1)))
	finally _I18nMissWarned := Saved
	for Key in ["dialog.bulk_toggle.save_failed", "paths_editor.save_failed_title"]
		AssertContains(Log, "No translation for '" . Key . "'")
	AssertFalse(InStr(Log, "menu.global.clean_unused_keys"), Log)
}
Test("io omitted: a notice asks only for its own texts", _TIOO_UntranslatedNotice)
