; unit/layouts/layout_manager/test_composer_source_reports_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Source Report Tests (Windows)
; DESCRIPTION:
; What the page and the log are told while a source is installed or emulated,
; and how the elevated registration and removal of its DLL report themselves.
; The fake machine is that of the source host tests; nothing is elevated.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; One source message against a fake machine; returns the log of its calls.
_LCM_Source(Dir, Action, Payload, Options := 0, Overrides := 0, Machine := 0) {
	Log := []
	Deps := _LCS_Deps(Dir, Log, Machine ? Machine : _KBR_Machine(), Options)
	if Overrides is Map
		for Key, Value in Overrides
			Deps[Key] := Value
	AssertTrue(LayoutComposer_Handle(Action, Payload, Deps))
	return Log
}

_LCM_Without(Field) {
	Payload := _LCS_Payload()
	Payload.Delete(Field)
	return Payload
}

; The fake machine's registry ports, recording every key that is read.
_LCM_SpiedRegistry(Machine, Keys) {
	Ports := Machine.Ports.Clone()
	Read := Ports["reg_read"]
	Ports["reg_read"] := (Key, Name) => (Keys.Push(Key), Read.Call(Key, Name))
	return Ports
}

_LCM_Native() => LayoutComposer_CheckNative(_LCS_Payload(), TOML_ParseDocument(_LCS_Source()))





; ======================================
; ======================================
; ======= 2/ Installing a source =======
; ======================================
; ======================================

_LCM_InstallFields(Dir) {
	Log := _LCM_Source(Dir, "composer_save", _LCM_Without("use"))
	AssertFalse(InStr(_LCH_Calls(Log), "activate"), "a save that asks nothing switches no keyboard")
	AssertFalse(InStr(_LCH_Calls(Log), "after"), "a layout that is not emulated reloads nothing")
	AssertEqual("|", _LCM_Said(Log))
	Pending := _LCH_Pushed(Log, "composerResult")["pending"]
	AssertEqual("false", _LCS_Bool(Pending), "the result is final")
	Log := _LCM_Source(Dir, "composer_save", _LCS_Payload(), Map("selected", "composed"))
	AssertEqual("|", _LCM_Said(Log), "a reload that worked reports nothing")
	Refused := _LCS_Payload(), Refused["emulation"] := "{}"
	Log := _LCM_Source(Dir, "composer_save", Refused)
	AssertEqual("0/invalid/0", _LCB_Outcome(Log), "the table is checked before an installation")
	AssertEqual("", _LCH_Calls(Log))
}
Test("layout composer behavior: an installed source reloads only when emulated and checks its table",
	() => _LCB_InTempDir(_LCM_InstallFields))

_LCM_PendingSource(Dir) {
	Pending := {Done: 0}
	After := Map("after", (Id, Action, OnDone) => (Pending.Done := OnDone, 1))
	for Action in ["composer_save", "composer_emulate"] {
		Log := _LCM_Source(Dir, Action, _LCS_Payload(), Map("selected", "composed"), After)
		AssertEqual(0, _LCH_Pushed(Log, "composerResult"), Action . ": a started reload is not yet an outcome")
		Pending.Done.Call(true)
		AssertEqual("1//1", _LCB_Outcome(Log), Action)
	}
}
Test("layout composer behavior: an emulated source waits for its reload before it reports",
	() => _LCB_InTempDir(_LCM_PendingSource))

_LCM_UnreadableRecord(Dir) {
	Record := LayoutRegistry_LocalDir(Dir) . LayoutRegistry_Settings()["installed_file"]
	_LCB_Write(Record, "{broken")
	for Sample in [["composer_save", "The layout source could not be stored: "],
			["composer_emulate", "The layout source to emulate could not be stored: "]] {
		Action := Sample[1], Log := []
		Logged := _LCM_Logged(() => Log.Push(_LCM_Source(Dir, Action, _LCS_Payload())*))
		AssertEqual("0/write_failed/0", _LCB_Outcome(Log), Action . ": an error without a code is a write failure")
		_LCM_AssertLine(Logged, "ERROR", Sample[2])
	}
}
Test("layout composer behavior: a source stored beside an unreadable record reports a write failure",
	() => _LCB_InTempDir(_LCM_UnreadableRecord))

_LCM_InstallSteps(Dir) {
	Send(Overrides := 0, Payload := 0, Options := 0) => _LCM_Logged(
		() => _LCM_Source(Dir, "composer_save", Payload ? Payload : _LCS_Payload(), Options, Overrides))
	_LCM_AssertLine(Send(), "START", "Installing the layout source as a Windows keyboard layout…")
	Refused := _LCS_Payload(), Refused["dll_name"] := "kbdother"
	_LCM_AssertLine(Send(, Refused), "ERROR", "The layout source was refused: ")
	Logged := Send(Map("after", (*) => _LCB_Raise("busy")), , Map("selected", "composed"))
	_LCM_AssertLine(Logged, "ERROR", "Reloading the composed layout failed: busy")
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), "{}")
	Logged := Send(Map("delete", (Path) => false))
	_LCM_AssertLine(Logged, "ERROR", "The replaced composition " . LayoutComposer_DeclarationPath(Dir) . " could not be deleted.")
}
Test("layout composer behavior: each step of a source installation is logged",
	() => _LCB_InTempDir(_LCM_InstallSteps))

; A store failure names the storing step, which is what the crash report shows.
_LCM_StoreOrigins(Dir) {
	Deps := _LCS_Deps(Dir, [], _KBR_Machine())
	Store() => _LCM_What(() => _LayoutComposer_StoreSource(Deps, _LCS_Payload()))
	Write := Deps["write_text"] := _LayoutComposer_WriteText
	Deps["delete"] := FSDelete, Deps["uninstall"] := (*) => Map("ok", false)
	Deps["write_text"] := (*) => _LCB_Raise("disk full")
	AssertEqual("_LayoutComposer_StoreSource", Store(), "a refused write")
	Deps["write_text"] := Write
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), "{}")
	Deps["delete"] := (Path) => false
	AssertEqual("_LayoutComposer_StoreSource", Store(), "a file that stays")
	Deps["delete"] := FSDelete
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), _LCH_Deps(Dir, []))
	AssertEqual("_LayoutComposer_StoreSource", Store(), "a composition that stays installed")
}
Test("layout composer behavior: a failed store is attributed to the storing step",
	() => _LCB_InTempDir(_LCM_StoreOrigins))





; =====================================
; =====================================
; ======= 3/ Emulating a source =======
; =====================================
; =====================================

_LCM_EmulateOutcomes(Dir) {
	Log := _LCM_Source(Dir, "composer_emulate", _LCM_Without("emulation"))
	AssertEqual("1//1", _LCB_Outcome(Log), "a source may come without its table")
	AssertEqual("|", _LCM_Said(Log))
	Refused := _LCS_Payload(), Refused["emulation"] := "{}"
	Log := _LCM_Source(Dir, "composer_emulate", Refused)
	AssertEqual("0/invalid/0", _LCB_Outcome(Log))
	AssertEqual("", _LCH_Calls(Log), "a refused table selects nothing")
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), _LCH_Deps(Dir, []))
	Busy := Map("uninstall", (*) => Map("ok", false, "code", "busy", "detail", "still running"))
	Log := _LCM_Source(Dir, "composer_emulate", _LCS_Payload(), , Busy)
	AssertEqual("0/busy/0", _LCB_Outcome(Log), "the uninstaller's own code")
}
Test("layout composer behavior: an emulation refuses or fails with the failure's own code",
	() => _LCB_InTempDir(_LCM_EmulateOutcomes))

_LCM_EmulateSteps(Dir) {
	Send(Overrides := 0, Payload := 0, Options := 0) => _LCM_Logged(
		() => _LCM_Source(Dir, "composer_emulate", Payload ? Payload : _LCS_Payload(), Options, Overrides))
	Logged := Send()
	_LCM_AssertLine(Logged, "START", "Storing the layout source for the emulation…")
	_LCM_AssertLine(Logged, "SUCCESS", "Emulating the layout source.")
	Refused := _LCS_Payload(), Refused["source"] := "[layout"
	_LCM_AssertLine(Send(, Refused), "ERROR", "The layout source to emulate was refused: ")
	Logged := Send(Map("emulate_settled", (*) => _LCB_Raise("locked")))
	_LCM_AssertLine(Logged, "ERROR", "Selecting the emulated layout failed: locked")
	AssertFalse(InStr(Logged, "Emulating the layout source."), "a refused selection is no success")
	Logged := Send(Map("after", (*) => _LCB_Raise("busy")), , Map("selected", "composed"))
	_LCM_AssertLine(Logged, "ERROR", "Reloading the emulation failed: busy")
}
Test("layout composer behavior: each step of an emulation is logged",
	() => _LCB_InTempDir(_LCM_EmulateSteps))





; ============================================
; ============================================
; ======= 4/ The elevated registration =======
; ============================================
; ============================================

_LCM_NothingToRemove(Dir) {
	Machine := _KBR_Machine(), Keys := []
	Spied := Map("registry", _LCM_SpiedRegistry(Machine, Keys))
	Unnamed := KbdRegister_UninstallKey("")
	_LCM_Source(Dir, "composer_save", _LCS_Payload(), , Spied, Machine)
	for Key in Keys
		AssertFalse(Key == Unnamed, "a first installation has no previous DLL to look up")
	Keys.Length := 0
	FileDelete(_LCS_Composer(Dir, "source_file"))
	_LCM_Source(Dir, "composer_remove", Map(), , Spied, Machine)
	for Key in Keys
		AssertFalse(Key == Unnamed, "a removal without a source has no DLL to look up")
}
Test("layout composer behavior: without a stored source no DLL is looked up on the machine",
	() => _LCB_InTempDir(_LCM_NothingToRemove))

_LCM_NativeRemovalFails(Dir) {
	Machine := _KBR_Machine()
	_LCM_Source(Dir, "composer_save", _LCS_Payload(), , , Machine)
	Log := _LCM_Source(Dir, "composer_remove", Map(), Map("elevate", (*) => 3), , Machine)
	AssertEqual("0/uninstall_failed/0", _LCB_Outcome(Log))
	AssertEqual("the elevated helper exited with 3 and no result", _LCB_Detail(Log))
	AssertTrue(FileExist(_LCS_Composer(Dir, "source_file")), "a layout still installed keeps its source")
}
Test("layout composer behavior: a removal stops when the keyboard layout cannot be uninstalled",
	() => _LCB_InTempDir(_LCM_NativeRemovalFails))

_LCM_Foreign(Dir) {
	Deps := _LCS_Deps(Dir, [], _KBR_Machine())
	Native := _LCM_Native()
	Native["dll"] := "kbdother"
	Result := 0
	Logged := _LCM_Logged(() => Result := LayoutComposer_InstallDll(Deps, Native))
	AssertEqual("foreign_layout", Result["code"])
	AssertEqual("the keyboard layout a001040c already uses kbdother.dll", Result["detail"])
	AssertEqual("", Result["klid"])
	_LCM_AssertLine(Logged, "ERROR", "The keyboard layout a001040c already uses kbdother.dll and is not ")
}
Test("layout composer behavior: a DLL name another layout uses is refused by name",
	() => _LCB_InTempDir(_LCM_Foreign))

_LCM_InstallDllOutcomes(Dir) {
	Machine := _KBR_Machine(), Log := []
	Deps := _LCS_Deps(Dir, Log, Machine)
	Result := 0
	Install(Ports) => _LCM_Logged(() => Result := LayoutComposer_InstallDll(Ports, _LCM_Native()))
	Full := Deps.Clone(), Full["write_bytes"] := (*) => _LCB_Raise("stage full")
	Logged := Install(Full)
	AssertEqual("write_failed|stage full|", Result["code"] . "|" . Result["detail"] . "|" . Result["klid"])
	_LCM_AssertLine(Logged, "ERROR", "The keyboard layout images could not be staged: stage full")
	Failing := _LCS_Deps(Dir, [], Machine, Map("elevate", (*) => 3))
	_LCM_AssertLine(Install(Failing), "ERROR",
		"The keyboard layout was not installed (install_failed): the elevated helper exited with 3 and no result")
	Logged := Install(Deps)
	_LCM_AssertLine(Logged, "INFO", "Asking Windows for the administrator right to install the keyboard layout…")
	_LCM_AssertLine(Logged, "SUCCESS", "Installed the keyboard layout " . Result["klid"] . " (kbdsrcfx.dll).")
	Denied := _LCS_Deps(Dir, [], Machine, Map("elevate", (*) => _LCB_Raise("denied")))
	_LCM_AssertLine(Install(Denied), "WARNING", "The administrator prompt was refused: denied")
}
Test("layout composer behavior: each outcome of a DLL installation is returned and logged",
	() => _LCB_InTempDir(_LCM_InstallDllOutcomes))

_LCM_UninstallDllOutcomes(Dir) {
	Machine := _KBR_Machine(), Log := []
	Deps := _LCS_Deps(Dir, Log, Machine)
	LayoutComposer_InstallDll(Deps, _LCM_Native())
	Result := 0
	Remove(Ports) => _LCM_Logged(() => Result := LayoutComposer_UninstallDll(Ports, "kbdsrcfx"))
	_LCB_Write(Dir . "blocked", "x")
	Blocked := Deps.Clone(), Blocked["staging_root"] := Dir . "blocked\"
	Remove(Blocked)
	AssertTrue(Result.Has("detail") && Result["detail"] != "", "a staging folder that cannot be created says why")
	Failing := _LCS_Deps(Dir, Log, Machine, Map("elevate", (*) => 3))
	Log.Length := 0
	_LCM_AssertLine(Remove(Failing), "ERROR", "The keyboard layout kbdsrcfx.dll was not uninstalled (uninstall_failed): ")
	AssertContains(_LCH_Calls(Log), Dir . "stage\kbdsrcfx", "the helper answers in the folder of that DLL")
	Logged := Remove(Deps)
	_LCM_AssertLine(Logged, "INFO", "Asking Windows for the administrator right to uninstall the keyboard layout…")
	_LCM_AssertLine(Logged, "SUCCESS", "Uninstalled the keyboard layout ")
	AssertFalse(InStr(Logged, "was not uninstalled"), "a removal that worked is no error")
}
Test("layout composer behavior: each outcome of a DLL removal is returned and logged",
	() => _LCB_InTempDir(_LCM_UninstallDllOutcomes))
