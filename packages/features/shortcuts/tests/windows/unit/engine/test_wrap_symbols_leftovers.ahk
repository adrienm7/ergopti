; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_leftovers.ahk

; ==============================================================================
; MODULE: Wrap-symbol leftovers
; DESCRIPTION:
; A driver killed in the middle of a save leaves its staging file, a copy of the
; user's symbols, beside the settings: the next save removes it, and never touches
; the file of a driver that still runs. Also holds the last look at the live state
; before it is written. Runs in the private world of test_wrap_symbols_catalogue.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Staging files =======
; ================================
; ================================

; Leaves beside the settings the staging file this save writes, as the driver of
; another window would have left it Age seconds ago. Kept: the name it leaves.
_WSL_LeaveStage(Kept, Window, Age, Stage, Text) {
	Kept.Path := StrReplace(Stage, "." . A_ScriptHwnd . "-", "." . Window . "-")
	_WSW_Write(Kept.Path, Text)
	FileSetTime(DateAdd(A_Now, -Age, "Seconds"), Kept.Path, "M")
	return FSWriteDurable(Stage, Text)
}

_WSL_NextSaveCleans(World) {
	Window := Gui(), Gone := Window.Hwnd
	Window.Destroy()
	Old := 2 * StaleTempAgeMs() // 1000
	for NextWriter in [0, FSWriteDurable] {
		Way := NextWriter is Func ? "given writer" : "held stage"
		for Row in [["a killed driver", Gone, Old, false], ["a killed driver, just now", Gone, 0, true],
			["a driver that runs", DllCall("GetDesktopWindow", "Ptr"), Old, true]] {
			Kept := {Path: ""}
			AssertEqual(1, WrapSymbols_Toggle("(", _WSL_LeaveStage.Bind(Kept, Row[2], Row[3])), Row[1])
			AssertTrue(Kept.Path != "" && FileExist(Kept.Path), Row[1] . ": its staging file is there")
			AssertEqual(1, WrapSymbols_Toggle("(", NextWriter), Way)
			AssertEqual(Row[4], FileExist(Kept.Path) != "", Way . ", the staging file of " . Row[1])
			if Row[4]
				FileDelete(Kept.Path)
		}
	}
	AssertEqual("", _WSW_Stages(World))
	AssertEqual("[:1 | ab", _WSM_State(), "the symbols are those of the settings")
}
Test("wrap symbols leftovers: the next save removes the staging file of a killed driver",
	_WSW_Run.Bind(_WSL_NextSaveCleans, _WSM_SETTINGS))





; =================================
; =================================
; ======= 2/ The live state =======
; =================================
; =================================

; Saves the live state, which Damage replaces while the settings file is compared.
_WSL_SaveDamaged(World, Damage) {
	global _WS_Disabled, _WS_Custom
	Disabled := _WS_Disabled, Custom := _WS_Custom
	Save := () => _WS_Save(unset, unset, unset, _ConfigWriteLeaseCurrent(World.Path), World.Path,
		_WS_StateEpoch, 0, 0, 0, 0, _WS_CurrentSourceReceipt(World.Path))
	try return _WSV_Instead(_FSSourceIsUnchanged, (*) => (Damage.Call(), true), Save)
	finally _WS_Disabled := Disabled, _WS_Custom := Custom
}

_WSL_DamagedWhileRead(World, Save) {
	Choices() {
		global _WS_Disabled := "damaged"
	}
	Pairs() {
		global _WS_Custom := "damaged"
	}
	for Name, Damage in Map("choices", Choices, "pairs", Pairs)
		_WSW_Refuses(World, _WSL_SaveDamaged.Bind(World, Damage), "malformed live wrap-symbol state", Name)
}
Test("wrap symbols leftovers: a live state damaged while the file is read is not written",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSL_DamagedWhileRead), _WSM_SETTINGS))
