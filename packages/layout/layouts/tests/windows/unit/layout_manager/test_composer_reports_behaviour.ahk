; unit/layouts/layout_manager/test_composer_reports_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Report Tests (Windows)
; DESCRIPTION:
; What the page and the log are told while a composition is saved or removed:
; the empty fields of a success, a reload still in flight and each logged step.
; The helpers are those of test_composer_behaviour.ahk and
; test_composer_reads_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; "code|detail" of the last result the page received.
_LCM_Said(Log) {
	Result := _LCH_Pushed(Log, "composerResult")
	return Result["code"] . "|" . Result["detail"]
}

; One composition message over the scratch folder; returns the log of its calls.
_LCM_Send(Dir, Action, Payload, Selected := "", Overrides := 0) {
	Log := []
	Deps := _LCH_Deps(Dir, Log, Selected)
	if Overrides is Map
		for Key, Value in Overrides
			Deps[Key] := Value
	AssertTrue(LayoutComposer_Handle(Action, Payload, Deps))
	return Log
}

_LCM_Installs(*) => Map("install_local", (Entry, LocalDir, Text, OnDone) => OnDone.Call(true))





; =========================
; =========================
; ======= 2/ Saving =======
; =========================
; =========================

_LCM_SaveFields(Dir) {
	Payload := _LCB_CompositionPayload(1)
	AssertEqual("|", _LCM_Said(_LCM_Send(Dir, "composer_save", _LCB_CompositionPayload())), "a plain save")
	AssertEqual("|", _LCM_Said(_LCM_Send(Dir, "composer_save", Payload)), "a committed selection")
	AssertEqual("|", _LCM_Said(_LCM_Send(Dir, "composer_save", Payload, "composed")), "a reload")
	Silent := Map("select_settled", (Id, OnDone) => OnDone.Call(false))
	AssertEqual("use_failed|", _LCM_Said(_LCM_Send(Dir, "composer_save", Payload, "", Silent)))
	Bare := Map("install_local", (Entry, LocalDir, Text, OnDone) => OnDone.Call(false))
	AssertEqual("|", _LCM_Said(_LCM_Send(Dir, "composer_save", Payload, "", Bare)), "an installer saying nothing")
}
Test("layout composer behavior: a save result carries no code or detail that nothing reported",
	() => _LCB_InTempDir(_LCM_SaveFields))

_LCM_UseFlag(Dir) {
	Payload := _LCB_CompositionPayload()
	Payload.Delete("use")
	AssertEqual("", _LCH_Calls(_LCM_Send(Dir, "composer_save", Payload)), "a save that asks nothing selects nothing")
	AssertEqual("", _LCH_Calls(_LCM_Send(Dir, "composer_save", _LCB_CompositionPayload(2))), "2 is not a yes")
}
Test("layout composer behavior: only an explicit yes selects the saved composition",
	() => _LCB_InTempDir(_LCM_UseFlag))

_LCM_PendingReload(Dir) {
	Pending := {Done: 0}
	After := Map("after", (Id, Action, OnDone) => (Pending.Done := OnDone, 1))
	Log := _LCM_Send(Dir, "composer_save", _LCB_CompositionPayload(), "composed", After)
	AssertEqual(0, _LCH_Pushed(Log, "composerResult"), "a started reload is not yet an outcome")
	Pending.Done.Call(true)
	AssertEqual("1//1", _LCB_Outcome(Log))
	Log := _LCM_Send(Dir, "composer_remove", Map(), "composed", After)
	AssertEqual(0, _LCH_Pushed(Log, "composerResult"), "nor is the reload of a removal")
	Logged := _LCM_Logged(() => Pending.Done.Call(true))
	AssertEqual("1//0", _LCB_Outcome(Log))
	AssertEqual("|", _LCM_Said(Log))
	_LCM_AssertLine(Logged, "SUCCESS", "Removed the composed layout.")
}
Test("layout composer behavior: a reload that started publishes nothing before it settles",
	() => _LCB_InTempDir(_LCM_PendingReload))

_LCM_SaveSteps(Dir) {
	Send(Overrides, Selected := "", Payload := 0) => _LCM_Logged(
		() => _LCM_Send(Dir, "composer_save", Payload ? Payload : _LCB_CompositionPayload(1), Selected, Overrides))
	Logged := Send(_LCM_Installs())
	_LCM_AssertLine(Logged, "START", "Saving the composed layout…")
	_LCM_AssertLine(Logged, "SUCCESS", "Saved the composed layout.")
	Refused := Map("declaration", "{", "keylayout", "x")
	_LCM_AssertLine(Send(0, , Refused), "ERROR", "The composition was refused: The composition is not valid JSON.")
	_LCM_AssertLine(Send(Map("write_text", (*) => _LCB_Raise("disk full"))), "ERROR",
		"The composition could not be stored: disk full")
	_LCB_Write(Dir . "blocked", "x")
	_LCM_AssertLine(Send(Map("local_dir", Dir . "blocked\layouts\")), "ERROR", "The layouts folder could not be created: ")
	Failing := Map("install_local", (Entry, LocalDir, Text, OnDone) => OnDone.Call(false, "record_failed", "no record"))
	_LCM_AssertLine(Send(Failing), "ERROR", "The composed layout was not installed (record_failed): no record")
	Locked := _LCM_Installs()
	Locked["select_settled"] := (*) => _LCB_Raise("locked")
	_LCM_AssertLine(Send(Locked), "ERROR", "Selecting the composed layout failed: locked")
	Stuck := _LCM_Installs()
	Stuck["after"] := (*) => _LCB_Raise("busy")
	_LCM_AssertLine(Send(Stuck, "composed"), "ERROR", "Reloading the composed layout failed: busy")
}
Test("layout composer behavior: each step of a composition save is logged",
	() => _LCB_InTempDir(_LCM_SaveSteps))

_LCM_RefusedMessages(Dir) {
	Both := _LCB_CompositionPayload(), Both["source"] := _LCS_Source()
	Table := _LCB_CompositionPayload(), Table["emulation"] := "{}"
	for Sample in [["composer_save", Both, "Refused a composer save without exactly one of a declaration or a source, and its layout."],
			["composer_save", Table, "Refused a composer save whose emulation table is not text beside a source."],
			["composer_emulate", _LCB_CompositionPayload(), "Refused a layout emulation without its source."]] {
		Action := Sample[1], Payload := Sample[2]
		Logged := _LCM_Logged(() => LayoutComposer_Handle(Action, Payload, _LCH_Deps(Dir, [])))
		_LCM_AssertLine(Logged, "WARNING", Sample[3])
	}
}
Test("layout composer behavior: each refused composer message is logged",
	() => _LCB_InTempDir(_LCM_RefusedMessages))





; ===========================
; ===========================
; ======= 3/ Removing =======
; ===========================
; ===========================

_LCM_RemoveFields(Dir) {
	_LCM_Send(Dir, "composer_save", _LCB_CompositionPayload())
	Bare := Map("uninstall", (*) => Map("ok", false))
	Log := _LCM_Send(Dir, "composer_remove", Map(), "", Bare)
	AssertEqual("0//0", _LCB_Outcome(Log))
	AssertEqual("|", _LCM_Said(Log), "an uninstall saying nothing")
}
Test("layout composer behavior: an uninstall that names no failure is reported as it is",
	() => _LCB_InTempDir(_LCM_RemoveFields))

_LCM_RemoveSteps(Dir) {
	Send(Selected, Overrides := 0) => _LCM_Logged(() => _LCM_Send(Dir, "composer_remove", Map(), Selected, Overrides))
	Logged := Send("")
	_LCM_AssertLine(Logged, "START", "Removing the composed layout…")
	_LCM_AssertLine(Logged, "SUCCESS", "Removed the composed layout.")
	Logged := Send("composed")
	_LCM_AssertLine(Logged, "SUCCESS", "Removed the composed layout.")
	AssertFalse(InStr(Logged, "could not reload"), "a reload that worked is no error")
	Logged := Send("composed", Map("after", (*) => _LCB_Raise("busy")))
	_LCM_AssertLine(Logged, "ERROR", "Reloading after the removal failed: busy")
	_LCM_AssertLine(Logged, "ERROR", "The driver could not reload after the removal.")
	AssertFalse(InStr(Logged, "Removed the composed layout."), "a refused reload is no success")
}
Test("layout composer behavior: a removal logs its start and how its reload ended",
	() => _LCB_InTempDir(_LCM_RemoveSteps))
