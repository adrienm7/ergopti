; tests/unit/keyboard/engine/tap_hold/test_menu_taphold_commands.ahk

; ==============================================================================
; MODULE: What a click in the tap-hold menu does (Windows)
; DESCRIPTION:
; Each command writes one thing, then the change is followed live; a write that
; is refused follows nothing, so the menu never shows what the file does not
; hold. The pickers open on what is set now and write what was picked.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Writes and follow =======
; ====================================
; ====================================

; Runs Command with Writer answering 1 then 0, then from a thread that holds
; Critical, and pins what was written and followed.
; @param Written {String} The writer's call, as _THME_Record notes it.
; @param Followed {String} The follow-up's call.
; @param Unsaved {String} What the user is told was not saved.
_THME_AssertWritesThenFollows(Seams, Command, Writer, Written, Followed, Unsaved) {
	global _THME_Unsaved
	Calls := []
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	_THME_Record(Seams, Writer, Calls, "write", 1)
	AssertEqual("followed", Command.Call(), "the follow-up answers the click")
	AssertEqual(Written . "; " . Followed, _THME_Joined(Calls))
	Calls.Length := 0
	AssertEqual("followed", _THME_Held(Command))
	AssertEqual(Written . "; " . Followed, _THME_Joined(Calls), "no file is written while critical")
	Calls.Length := 0
	_THME_Record(Seams, Writer, Calls, "write", false)
	AssertEqual(0, _THME_Unsaved.Length, "a written change says nothing")
	AssertEqual(false, Command.Call())
	AssertEqual("the tap-hold " . Unsaved, _THME_Joined(_THME_Unsaved), "a refused write is told")
	AssertEqual(Written, _THME_Joined(Calls), "a refused write follows nothing")
}

_THME_DisableKeyBody(Seams, Lines, TargetPath) {
	_THME_AssertWritesThenFollows(Seams, _TH_MakeDisableFn("tab"), WriteTapHoldNative,
		"write(tab)", "follow(key_disable, tab)", "clear of key 'tab'")
	_THMG_AssertLogged(Lines, "INFO|TapHoldMenu|Menu disable action requested for key 'tab' (pid=" . DriverPid . ").")
}
Test("tap-hold menu: « nothing » empties the key, then follows", () => _THME_In(_THME_DisableKeyBody))

_THME_DisableAllBody(Seams, Lines, TargetPath) {
	_THME_AssertWritesThenFollows(Seams, _TH_DisableAll, _TH_WriteTapHoldDisabled, "write()", "follow(disable_all, )", "clear")
	_THMG_AssertLogged(Lines, "INFO|TapHoldMenu|Disabling all tap-hold mappings (script='" . A_ScriptName
		. "', pid=" . DriverPid . ").")
}
Test("tap-hold menu: « clear all » empties every key, then follows", () => _THME_In(_THME_DisableAllBody))

_THME_ApplyTapBody(Seams, Lines, TargetPath) {
	global TapHold
	Asked := []
	_THME_Record(Seams, GestureEnsureActionParameter, Asked, "ask", true)
	_THME_AssertWritesThenFollows(Seams, _TH_ApplyTap.Bind("caps_lock", "copy"), WriteTapHoldTap,
		"write(caps_lock, copy)", "follow(tap_set, caps_lock)", "tap of key 'caps_lock'")
	AssertEqual("ask(" . GestureBindingId("tap_hold", "caps_lock") . ", copy)", Asked[1], "the action's parameter first")
	Applied := "INFO|TapHoldMenu|ApplyTap key='{1}' current='{2}' -> '{3}' (pid=" . DriverPid . ")."
	_THMG_AssertLogged(Lines, Format(Applied, "caps_lock", "escape", "copy"))
	_TH_ApplyTap("tab", "")
	_THMG_AssertLogged(Lines, Format(Applied, "tab", "<native>", "<native>"))
	TapHold := unset
	_TH_ApplyTap("tab", "copy")
	_THMG_AssertLogged(Lines, Format(Applied, "tab", "<not_ready>", "copy"))
	TapHold := _THGT_FreshState()
	Written := []
	_THME_Record(Seams, WriteTapHoldTap, Written, "write")
	_THME_Record(Seams, GestureEnsureActionParameter, Asked, "ask", false)
	AssertEqual(false, _TH_ApplyTap("caps_lock", "copy"), "a parameter the user cancels stops the choice")
	AssertEqual(0, Written.Length)
}
Test("tap-hold menu: a picked tap asks its parameter, is written, then followed", () => _THME_In(_THME_ApplyTapBody))

_THME_ApplyDanceBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	_THME_Record(Seams, WriteTapDanceSlot, Calls, "write", 1)
	AssertEqual("followed", _TH_ApplyDanceSlot("tab", "tap_action_2", "copy"))
	AssertEqual("followed", _TH_ApplyDanceSlot("tab", "tap_action_2", "none"))
	AssertEqual("write(tab, tap_action_2, copy); follow(tap_set, tab); write(tab, tap_action_2, ); follow(tap_set, tab)",
		_THME_Joined(Calls), "« none » empties the slot")
	Calls.Length := 0
	_THME_Record(Seams, WriteTapDanceSlot, Calls, "write", false)
	AssertEqual(false, _TH_ApplyDanceSlot("tab", "tap_action_2", "copy"))
	AssertEqual("write(tab, tap_action_2, copy)", _THME_Joined(Calls), "a refused slot follows nothing")
	AssertEqual("the tap-hold tap dance of key 'tab'", _THME_Joined(_THME_Unsaved), "and is told")
}
Test("tap-hold menu: a dance slot is filled, emptied or refused", () => _THME_In(_THME_ApplyDanceBody))

; The file the clicks above really write, on a private folder.
_THME_RealWritesBody(Seams, Lines, TargetPath) {
	global TapHold
	SplitPath(TargetPath, , &Directory)
	DirCreate(Directory)
	try {
		Followed := []
		_THME_Record(Seams, _TH_FollowTapHoldMenu, Followed, "follow")
		AssertEqual(1, _TH_ApplyDanceSlot("caps_lock", "tap_action_2", "copy"))
		AssertEqual("copy", LoadTapHoldToml(TargetPath)["keys"]["caps_lock"]["tap_action_2"])
		AssertEqual(1, _TH_MakeDisableFn("caps_lock").Call("name", 1, "menu"))
		AssertEqual("", TapHoldTapAction(TapHold, "caps_lock"), "the key is live as the system's own")
		AssertEqual(1, _TH_DisableAll("name", 1, "menu"))
		AssertEqual(0, LoadTapHoldToml(TargetPath)["keys"].Count, "nothing is left in the file")
		AssertEqual(3, Followed.Length)
	} finally {
		_TOML_InvalidateParseCache(TargetPath)
		DirDelete(Directory, true)
	}
}
Test("tap-hold menu: the clicks write the user's file", () => _THME_In(_THME_RealWritesBody))





; ==============================
; ==============================
; ======= 2/ The pickers =======
; ==============================
; ==============================

; Opens a picker and hands back what the shared window received.
_THME_Opened(Seams, Open) {
	Seen := []
	Seams.Stub(ShowActionPicker, (Args*) => (Seen.Push(Args), 1))
	Open.Call("name", 1, "menu")
	AssertEqual(1, Seen.Length, "one picker opens")
	return Seen[1]
}

_THME_TapPickerBody(Seams, Lines, TargetPath) {
	global TapHold
	Applied := []
	_THME_Record(Seams, _TH_ApplyTap, Applied, "apply")
	Opening := "DEBUG|TapHoldMenu|Opening tap picker for '{1}' (current='{2}')."
	for Row in [["caps_lock", "escape", "escape"], ["tab", "", "<native>"]] {
		Args := _THME_Opened(Seams, _TH_MakeTapPickerFn(Row[1], "Its name", ""))
		AssertEqual(_THME_Text("tap_hold.picker.title_prefix") . "Its name", Args[1])
		AssertEqual(Row[2], Args[2], "the window opens on the tap in force")
		AssertEqual(true, Args[4], "the key's own tap can be picked")
		AssertEqual(GestureBindingId("tap_hold", Row[1]), Args[5])
		Args[3].Call("copy")
		AssertEqual("apply(" . Row[1] . ", copy)", Applied[-1])
		_THMG_AssertLogged(Lines, Format(Opening, Row[1], Row[3]))
	}
	TapHold := unset
	AssertEqual("", _THME_Opened(Seams, _TH_MakeTapPickerFn("tab", "Tab", ""))[2], "nothing is loaded yet")
	TapHold := _THGT_FreshState()
}
Test("tap-hold menu: the tap picker opens on the tap in force", () => _THME_In(_THME_TapPickerBody))

_THME_DancePickerBody(Seams, Lines, TargetPath) {
	global TapHold
	TapHold := Map("keys", Map("caps_lock", Map("tap_action_2", "copy", "tap_action_3", 3)))
	Applied := []
	_THME_Record(Seams, _TH_ApplyDanceSlot, Applied, "apply")
	for Row in [["caps_lock", "tap_action_2", "copy"], ["caps_lock", "tap_action_3", ""],
			["caps_lock", "tap_action_4", ""], ["tab", "tap_action_2", ""]] {
		Args := _THME_Opened(Seams, _TH_MakeDancePickerFn(Row[1], "Its name", Row[2], false))
		AssertEqual(_THME_Text("tap_hold.picker.title_prefix") . "Its name", Args[1])
		AssertEqual(Row[3], Args[2], "the window opens on the slot in force: " . Row[1] . "." . Row[2])
		AssertEqual(true, Args[4])
		AssertEqual(GestureBindingId("tap_hold", Row[1]), Args[5])
		Args[3].Call("paste")
		AssertEqual("apply(" . Row[1] . ", " . Row[2] . ", paste)", Applied[-1])
	}
	TapHold := unset
	AssertEqual("", _THME_Opened(Seams, _TH_MakeDancePickerFn("tab", "Tab", "tap_action_2", false))[2])
	TapHold := _THGT_FreshState()
}
Test("tap-hold menu: a dance picker opens on the slot in force", () => _THME_In(_THME_DancePickerBody))

_THME_HoldPickerBody(Seams, Lines, TargetPath) {
	global _ConfigDir
	Args := _THME_Opened(Seams, _TH_MakeHoldPickerFn("caps_lock", "Its name"))
	AssertEqual(_THME_Text("tap_hold.picker.hold_title_prefix") . "Its name", Args[1])
	AssertEqual("ctrl", Args[2], "the window opens on the hold in force")
	AssertEqual(false, Args[4], "a hold has its own « none »")
	AssertEqual("", Args[5], "a hold takes no action parameter")
	_THMG_AssertLogged(Lines, "DEBUG|TapHoldMenu|Opening hold picker for 'caps_lock' (current='ctrl').")
	Calls := []
	_THME_Record(Seams, TapHoldSetHold, Calls, "hold")
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	Expected := "hold(caps_lock, Map, " . _ConfigDir . ")"
	AssertEqual(1, Args[3].Call("shift"), "the window closes on a written hold")
	AssertEqual("followed", Args[6]["after_close"].Call("shift"))
	AssertEqual(Expected . "; follow(hold_set, caps_lock)", _THME_Joined(Calls))
	_THMG_AssertLogged(Lines, "INFO|TapHoldMenu|Hold picker selection for 'caps_lock': kind='modifier', id='shift' (pid="
		. DriverPid . ").")
	Calls.Length := 0
	AssertEqual(1, _THME_Held(Args[3].Bind("shift")))
	AssertEqual(Expected, _THME_Joined(Calls), "no file is written while critical")
	for Pick in ["no_such_hold", 3] {
		AssertEqual(false, Args[3].Call(Pick), "the window stays open")
		_THMG_AssertLogged(Lines, "ERROR|TapHoldMenu|The hold of 'caps_lock' does not offer the picked action '"
			. (Pick is String ? Pick : "Integer") . "'.")
	}
	AssertEqual(1, Calls.Length, "an unknown pick writes nothing")
}
Test("tap-hold menu: the hold picker opens on the hold in force and writes the pick", () => _THME_In(_THME_HoldPickerBody))

; A command built without its key, or without the stand-ins of a test, runs the
; real owners on no key: it cannot touch another one.
_THME_UnboundBody(Seams, Lines, TargetPath) {
	Calls := []
	for Row in [
		[_TH_DisableFnObj, WriteTapHoldNative, "()"], [_TH_DelayPickerFnObj, _TH_PromptKeyDelay, "(, 0, 0, 0)"],
		[_TH_GlobalDelayFnObj, _TH_PromptGlobalDelay, "(0, 0, 0)"], [_TH_DelayResetFnObj, _TH_ResetKeyDelay, "(, 0, 0)"],
		[_TH_HoldPickerFnObj, _TH_OpenHoldPicker, "(, )"],
	] {
		_THME_Record(Seams, Row[2], Calls, "", 0)
		Row[1].Call().Call()
		AssertEqual(Row[3], Calls[-1], Row[1].Prototype.__Class)
	}
	for Class_ in [_TH_TapPickerFnObj, _TH_DancePickerFnObj] {
		Args := _THME_Opened(Seams, ObjBindMethod(Class_.Call(), "Call"))
		AssertEqual(_THME_Text("tap_hold.picker.title_prefix"), Args[1], Class_.Prototype.__Class)
		AssertEqual("", Args[2])
		AssertEqual(GestureBindingId("tap_hold", ""), Args[5])
	}
	Applied := []
	_THME_Record(Seams, _TH_ApplyDanceSlot, Applied, "apply")
	Args[3].Call("copy")
	AssertEqual("apply(, , copy)", _THME_Joined(Applied))
}
Test("tap-hold menu: a command without a key names none", () => _THME_In(_THME_UnboundBody))

_THME_DelayCommandsBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, _TH_PromptKeyDelay, Calls, "key", "asked")
	_THME_Record(Seams, _TH_ResetKeyDelay, Calls, "reset", "reset")
	_THME_Record(Seams, _TH_PromptGlobalDelay, Calls, "global", "global")
	AssertEqual("asked", _TH_MakeDelayPickerFn("tab").Call("name", 1, "menu"))
	AssertEqual("reset", _TH_MakeDelayResetFn("tab").Call("name", 1, "menu"))
	AssertEqual("global", _TH_MakeGlobalDelayFn().Call("name", 1, "menu"))
	_TH_MakeDelayPickerFn("tab", "a", "b", "c").Call()
	_TH_MakeDelayResetFn("tab", "b", "c").Call()
	_TH_MakeGlobalDelayFn("a", "b", "c").Call()
	AssertEqual("key(tab, 0, 0, 0); reset(tab, 0, 0); global(0, 0, 0); key(tab, a, b, c); reset(tab, b, c); global(a, b, c)",
		_THME_Joined(Calls))
}
Test("tap-hold menu: a delay row asks for its own key", () => _THME_In(_THME_DelayCommandsBody))
