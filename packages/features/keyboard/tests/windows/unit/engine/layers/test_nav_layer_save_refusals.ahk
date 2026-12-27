; packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_save_refusals.ahk

; ==============================================================================
; MODULE: Navigation Layer Save Refusal Tests
; DESCRIPTION:
; A save of the navigation layer that cannot finish leaves the user's file as it
; was, leaves nothing beside it and says why, in its answer and in the log: a
; pause, another writer, a locked file, a wrong text. Then which key the layout
; editor shows as the one that opens the layer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk
#Include %A_ScriptDir%/support/log_capture.ahk
#Include %A_ScriptDir%/support/platform_child.ahk





; ================================
; ================================
; ======= 1/ Refused saves =======
; ================================
; ================================

global _NSR_GOOD := "[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = 'nothing'`n"

; The platforms of the loader context, calling back as the validation reads them.
class _NSR_Watched extends Array {
	Watch := 0
	__Enum(Count) {
		if IsObject(this.Watch)
			this.Watch.Call()
		return super.__Enum(Count)
	}
}

; Runs Body(Dir, Ctx, Path) with a folder holding a layer file "old".
_NSR_With(Body) {
	Dir := A_Temp . "\ergopti_nav_refusal_" . ProcessExist() . "_" . A_TickCount
	DirCreate(Dir)
	Sections := TestLayerSections()
	Sections["_meta"]["platforms"] := _NSR_Watched("windows", "macos", "linux")
	try {
		FileAppend("old", Dir . "\my-layers.toml", "UTF-8-RAW")
		Body.Call(Dir, KeymapLayers_NewContext(TestLayerRegistry(), Sections), Dir . "\my-layers.toml")
	} finally {
		Suspend(false), Critical("Off")
		DirDelete(Dir, true)
	}
}

; Checks an answer that refused one save, and that the file is untouched.
_NSR_ExpectRefused(Result, Path, Detail, Message) {
	AssertFalse(Result["saved"], Message)
	AssertEqual(Path, Result["path"], Message)
	AssertEqual(1, Result["errors"].Length, Message)
	Err := Result["errors"][1]
	AssertEqual(6, Err.Count)
	AssertEqual("write_failed||||: " . Detail, KeymapLayers_ErrorSignature(Err) . ": " . Err["detail"], Message)
	if (Path != "") {
		AssertEqual("old", FileRead(Path, "UTF-8-RAW"), Message . ": the file is as it was")
		AssertEqual("", FileExist(Path . ".tmp"), Message . ": nothing is left beside it")
	}
}

_NSR_EachRefusalSaysWhy() {
	Body(Dir, Ctx, Path) {
		global _NSR_GOOD
		Suspend(true)
		Paused := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		Suspend(false)
		_NSR_ExpectRefused(Paused, Path, "the driver is suspended", "a paused driver")
		Lease := _ConfigWriteLeaseTryAcquire(Path, "another")
		AssertTrue(IsObject(Lease))
		try
			_NSR_ExpectRefused(NavLayerSave_Save(_NSR_GOOD, Ctx, Dir), Path,
				"another configuration transaction owns publication", "another writer")
		finally
			_ConfigWriteLeaseRelease(Lease)
		Ctx["platforms"].Watch := () => Suspend(true)
		Overtaken := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		Ctx["platforms"].Watch := 0
		Suspend(false)
		_NSR_ExpectRefused(Overtaken, Path, "the configuration write is no longer admitted", "a pause during the check")
		Lock := FileOpen(Path, "r -wd")
		try
			Locked := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		finally
			Lock.Close()
		_NSR_ExpectRefused(Locked, Path, "'" . Path . "' could not be replaced", "a file another program holds")
		FileAppend("stale", Path . ".tmp")
		Lock := FileOpen(Path . ".tmp", "r -w")
		try
			Unwritable := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		finally
			Lock.Close()
		_NSR_ExpectRefused(Unwritable, Path, "'" . Path . ".tmp' could not be written", "a staging file that cannot be written")
		Saved := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		AssertTrue(Saved["saved"], "and the next save goes through")
		AssertEqual(0, Saved["errors"].Length)
		AssertEqual(Path, Saved["path"])
		AssertEqual(_NSR_GOOD, FileRead(Path, "UTF-8-RAW"))
		AssertEqual("", FileExist(Path . ".tmp"))
	}
	_NSR_With(Body)
}
Test("navigation layer save: each refusal says why and leaves the file as it was", _NSR_EachRefusalSaysWhy)

_NSR_SavesOutsideCritical() {
	Body(Dir, Ctx, Path) {
		global _NSR_GOOD
		Seen := []
		Watch() {
			for Key, Token in _ConfigWriteLeaseOwners()
				Seen.Push(Token.kind . " " . (A_IsCritical ? "critical" : "interruptible"))
		}
		Ctx["platforms"].Watch := Watch
		Critical(30)
		Result := NavLayerSave_Save(_NSR_GOOD, Ctx, Dir)
		Restored := A_IsCritical
		Critical("Off")
		AssertTrue(Result["saved"])
		AssertEqual(30, Restored, "the caller's critical section is given back")
		AssertTrue(Seen.Length > 0)
		for Entry in Seen
			AssertEqual("nav-layer-save interruptible", Entry, "the check of a whole file never holds the keyboard")
	}
	_NSR_With(Body)
}
Test("navigation layer save: the check holds the file's write lease, not the keyboard", _NSR_SavesOutsideCritical)

_NSR_TextLimits() {
	Ctx := TestLayerContext(), Most := TimingsGet("limits", "layer_file_bytes")
	Fill := (Bytes) => "#" . Chr(0xE9) . Format("{:-" . (Bytes - 3) . "}", "")
	AssertEqual(0, NavLayerSave_Validate(Fill(Most), Ctx).Length, "a file of exactly the limit is taken")
	Over := NavLayerSave_Validate(Fill(Most + 1), Ctx)
	AssertEqual("the layer file is " . (Most + 1) . " bytes, more than " . Most, Over[1]["detail"], "sizes are UTF-8 bytes")
	NoText := NavLayerSave_Validate(42, Ctx)
	AssertEqual("invalid_payload||||: the save carries no layer file text",
		KeymapLayers_ErrorSignature(NoText[1]) . ": " . NoText[1]["detail"])
	Errors := NavLayerSave_ErrorsOnEveryOs("[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = 'fly'`nKeyB = 'maximize'`n", Ctx)
	AssertEqual(2, Errors.Length, "an error every system finds is told once")
}
Test("navigation layer save: a text over the limit or no text at all is refused with its size", _NSR_TextLimits)





; =================================
; =================================
; ======= 2/ Save and apply =======
; =================================
; =================================

; Saves Text in a folder that is both shared and configuration, and answers the
; result with the log, where the folder reads DIR.
_NSR_Apply(Text, ApplyFn, Prepare := 0) {
	Dir := A_Temp . "\ergopti_nav_apply_" . ProcessExist() . "_" . A_TickCount
	DirCreate(Dir)
	Out := {Result: 0, Lines: []}
	try {
		TestLayerWriteShared(Dir)
		if IsObject(Prepare)
			Prepare.Call(Dir)
		Out.Lines := TestCaptureLog(() => Out.Result := NavLayerSave_SaveAndApply(Text, Dir, Dir, ApplyFn))
		for Index, Line in Out.Lines
			Out.Lines[Index] := StrReplace(Line, Dir, "DIR")
	} finally {
		Suspend(false), Critical("Off")
		DirDelete(Dir, true)
	}
	return Out
}

_NSR_ApplyAnswers() {
	Good := "[_meta]`nschema_version = 1`n[layers.nav.windows]`nKeyZ = 'a'`n", Calls := []
	Accept() {
		Calls.Push(A_IsCritical)
		return "yes"
	}
	Critical(30)
	Applied := _NSR_Apply(Good, Accept)
	AssertTrue(Applied.Result["saved"])
	AssertEqual(1, Applied.Result["applied"], "an accepted reload is a plain yes")
	AssertEqual(2, Applied.Lines.Length)
	AssertContains(Applied.Lines[1], "Saving the navigation layer")
	AssertContains(Applied.Lines[2], "Navigation layer saved to 'DIR\mine.toml'; reloading to apply it.")
	Refused := _NSR_Apply(Good, (*) => false)
	AssertEqual(0, Refused.Result["applied"])
	AssertEqual("[ERROR] [NavLayerSave] The saved navigation layer is not applied: the reload was refused.", Refused.Lines[3])
	Wrong := _NSR_Apply("[_meta]`nschema_version = 1`n[layers.nav.all]`nKeyQ = 'a'`n", Accept)
	AssertFalse(Wrong.Result["saved"])
	AssertEqual("[WARNING] [NavLayerSave] Refused: unknown_key (nav.all.KeyQ) " . Chr(0x2014)
		. " 'KeyQ' is not in the physical-key registry.", Wrong.Lines[2])
	AssertEqual("[ERROR] [NavLayerSave] The navigation layer was not saved to 'DIR\mine.toml'.", Wrong.Lines[3])
	AssertEqual(1, Calls.Length, "only the saved layer was applied")
	AssertEqual(0, Calls[1], "outside the caller's critical section")
}
Test("navigation layer save: applied, refused and wrong saves each say so in the log", _NSR_ApplyAnswers)

_NSR_ApplyGivesCriticalBack() {
	Critical(30)
	Result := NavLayerSave_SaveAndApply("x", A_Temp . "\no_such_shared_folder", A_Temp, (*) => true)
	Restored := A_IsCritical
	Critical("Off")
	AssertEqual(30, Restored, "the caller's critical section is given back")
	AssertFalse(Result["saved"])
}
Test("navigation layer save: the caller's critical section is given back", _NSR_ApplyGivesCriticalBack)

_NSR_ApplyWithoutVocabulary() {
	Broken := _NSR_Apply("x", (*) => true, (Dir) => FileDelete(Dir . "\layouts\data\layer_actions.toml"))
	AssertFalse(Broken.Result["saved"])
	Err := Broken.Result["errors"][1]
	AssertEqual("write_failed", Err["code"])
	AssertContains(Err["detail"], "The layer vocabulary is missing at '")
	AssertEqual(2, Broken.Lines.Length)
	AssertContains(Broken.Lines[2], "[ERROR] [NavLayerSave] The navigation layer was not saved: The layer vocabulary is missing at 'DIR")
}
Test("navigation layer save: a damaged installation is a refusal, not a crash", _NSR_ApplyWithoutVocabulary)

_NSR_ApplyWhilePaused() {
	Paused := _NSR_Apply("x", (*) => true, (*) => Suspend(true))
	_NSR_ExpectRefused(Paused.Result, "", "the driver is suspended", "a paused driver")
	AssertEqual(0, Paused.Lines.Length, "a save that never began logs no start")
	; The pause comes while the start is being logged.
	Lines := []
	PauseOnStart(Line) {
		Lines.Push(SubStr(Line, InStr(Line, "[")))
		if (Lines.Length == 1)
			Suspend(true)
	}
	Late := 0
	Body() {
		global _LOGGER_TEST_SINK := PauseOnStart
		Late := NavLayerSave_SaveAndApply("x", A_Temp . "\no_such_shared_folder", A_Temp, (*) => true)
	}
	try
		TestCaptureLog(Body)
	finally
		Suspend(false)
	_NSR_ExpectRefused(Late, "", "the driver is suspended", "a pause that came with the start")
	AssertEqual(2, Lines.Length)
	AssertEqual("[ERROR] [NavLayerSave] The navigation layer was not saved: the driver is suspended.", Lines[2])
}
Test("navigation layer save: a paused driver saves nothing and says so", _NSR_ApplyWhilePaused)





; ===============================================
; ===============================================
; ======= 3/ The key that opens the layer =======
; ===============================================
; ===============================================

_NSR_EveryTapHoldKeyHasItsCode() {
	Codes := Map("escape", "Escape", "tab", "Tab", "caps_lock", "CapsLock", "left_shift", "ShiftLeft", "left_ctrl", "ControlLeft",
		"win", "MetaLeft", "left_alt", "AltLeft", "space", "Space", "alt_gr", "AltRight", "right_ctrl", "ControlRight",
		"right_shift", "ShiftRight", "enter", "Enter", "backspace", "Backspace", "delete", "Delete", "context_menu", "ContextMenu")
	for Id, Code in Codes {
		Found := NavLayerSave_LayerKeys(Map("keys", Map(Id, Map("hold_layer", "nav"))))
		AssertEqual(1, Found.Length, Id . " can open the layer")
		AssertEqual(Code, Found[1], Id)
	}
}
Test("navigation layer save: every key that can open the layer has its place on the keyboard", _NSR_EveryTapHoldKeyHasItsCode)

_NSR_BeforeTheTapHoldsAreRead() {
	PlatformChildExpect("nav_layer.ahk", "layer_keys", "tap-holds Map 0", "keys 0", "tap-holds Map 2", "Space", "Tab")
}
Test("navigation layer save: no key opens the layer before the tap-holds are read", _NSR_BeforeTheTapHoldsAreRead)

_NSR_StudioShowsTheFirstKey() {
	global _SharedDir, _ConfigDir, TapHold
	Saved := [_SharedDir, _ConfigDir, TapHold], State := MasterGateState(), Initialized := State["initialized"]
	Dir := A_Temp . "\ergopti_nav_studio_" . ProcessExist() . "_" . A_TickCount
	DirCreate(Dir)
	try {
		State["initialized"] := false
		TestLayerWriteShared(Dir)
		_SharedDir := Dir, _ConfigDir := Dir, TapHold := Map("keys", Map())
		FileAppend("mine", Dir . "\mine.toml", "UTF-8-RAW")
		AssertEqual("", NavLayerSave_StudioNav()["hold"], "no key opens the layer")
		TapHold := Map("keys", Map("tab", Map("hold_layer", "nav"), "space", Map("hold_layer", "nav")))
		Nav := NavLayerSave_StudioNav()
		AssertEqual("Space", Nav["hold"], "of two keys, the first is shown")
		AssertEqual("mine", Nav["text"])
		Lock := FileOpen(Dir . "\mine.toml", "rw -rwd")
		try
			Refused := TestLayerThrown(NavLayerSave_StudioNav)
		finally
			Lock.Close()
		AssertEqual("Error at NavLayerSave_StudioNav: '" . Dir . "\mine.toml' is unreadable: the source cannot be read", Refused,
			"a file that is there but locked is never shown as the recommended one")
	} finally {
		State["initialized"] := Initialized
		_SharedDir := Saved[1], _ConfigDir := Saved[2], TapHold := Saved[3]
		DirDelete(Dir, true)
	}
}
Test("navigation layer save: the Studio shows the key that opens the layer, and never hides a locked file", _NSR_StudioShowsTheFirstKey)
