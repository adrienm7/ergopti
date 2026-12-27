; packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_window.ahk

; ==============================================================================
; MODULE: « My keyboard » window
; DESCRIPTION:
; What the window does with the page: it opens over the pause, sends what the
; engines hold, and opens the editor of the setting the user clicked. The web view
; and the pickers are stood in for; the settings come from the engines' memory.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Shared fixtures =======
; ==================================
; ==================================

; Runs Body with these globals, then puts every one back, unset ones included.
_KMW_With(Values, Body, *) {
	Saved := Map()
	for Name in Values
		Saved[Name] := _KMW_Current(Name)
	try {
		for Name, Value in Values
			_KMW_Assign(Name, Value)
		return Body.Call()
	} finally {
		for Name, Value in Saved
			_KMW_Assign(Name, Value*)
	}
}

; The value of a global by its name, in a list, empty when it is unset.
_KMW_Current(Name) {
	global
	return IsSetRef(&%Name%) ? [%Name%] : []
}

; Sets one global by its name, or unsets it.
_KMW_Assign(Name, Value?) {
	global
	%Name% := IsSet(Value) ? Value : unset
}

; Runs Body while each function of Pairs, [Fn, Replacement], is stood in for.
_KMW_Instead(Pairs, Body) {
	Run := Body
	for Pair in Pairs
		Run := _TKE_Instead.Bind(Pair[1], Pair[2], Run)
	return Run.Call()
}

; Records a call as « name(arguments) » and answers « name ».
_KMW_Spy(Calls, Name, This, Args*) {
	Text := ""
	for Arg in Args
		Text .= (A_Index > 1 ? "|" : "") . (IsObject(Arg) ? Type(Arg) : Arg)
	Calls.Push(Name . "(" . Text . ")")
	return Name
}

; Like _KMW_Spy, for a function that answers another one to run.
_KMW_SpyMaker(Calls, Name, This, Args*) {
	_KMW_Spy(Calls, Name, This, Args*)
	return () => Name . " opened"
}

_KMW_Name(Id) {
	for KeyDef in TapHoldKeyDefs()
		if KeyDef["id"] == Id
			return t(KeyDef["i18n"])
	return "(no key " . Id . ")"
}





; =============================
; =============================
; ======= 2/ The window =======
; =============================
; =============================

_KMW_Opening() {
	Asked := []
	Open := (Answer) => _KMW_OpenedWith(Asked, Answer)
	AssertEqual(1, Open({}), "a window that opened")
	AssertEqual(0, Open(0), "a window that did not")
	Opts := Asked[1][2]
	AssertEqual(WindowApp.KEYBOARD_MAP, Asked[1][1])
	AssertEqual(t("keyboard_map.window_title"), Opts["Title"])
	AssertEqual(1, Opts["RunsWhilePaused"], "what is set is worth reading while paused")
	AssertTrue(HasMethod(Opts["OnReady"], "Call") && HasMethod(Opts["OnMessage"], "Call"))
}

_KMW_OpenedWith(Asked, Answer) {
	Real := Object.Prototype.GetOwnPropDesc.Call(WebViewHost, "TryOpen")
	Object.Prototype.DefineProp.Call(WebViewHost, "TryOpen", {Call: (This, Id, Opts) => (Asked.Push([Id, Opts]), Answer)})
	try return KeyboardMap_Open()
	finally Object.Prototype.DefineProp.Call(WebViewHost, "TryOpen", Real)
}
Test("keyboard map window: it opens with its title, the pause included", _KMW_Opening)

_KMW_PageMessages() {
	Calls := []
	Host := {Eval: _KMW_Spy.Bind(Calls, "eval"), Close: _KMW_Spy.Bind(Calls, "close")}
	_KeyboardMap_OnMessage(Host, Map("action", "refresh"))
	AssertContains(Calls[1], "eval(if(window.receiveKeyboardMap)window.receiveKeyboardMap({" . Chr(34))
	Sent := SubStr(Calls[1], StrLen("eval(if(window.receiveKeyboardMap)window.receiveKeyboardMap(") + 1, -2)
	AssertEqual("windows", JsonParse(Sent)["os"], "the page receives a whole snapshot")
	AssertEqual("))", SubStr(Calls[1], -2))
	_KeyboardMap_OnMessage(Host, Map("action", "close"))
	AssertEqual("close()", Calls[2])
	_KMW_Instead([[ShowActionPicker, _KMW_Spy.Bind(Calls, "picker")]], () => _KeyboardMap_OnMessage(Host,
		Map("action", "edit", "ref", Map("family", "tap_key", "id", "number_row_left"))))
	AssertContains(Calls[3], "picker(", "the editor of the clicked setting opens")
}
Test("keyboard map window: the page is sent the snapshot, an editor or nothing",
	_KMAP_WithSettings.Bind(_KMW_PageMessages))

_KMW_RefusedMessage() {
	Counts := []
	Snapshot := (This) => (Counts.Push(1), Map("rows", []))
	Log := _TKE_Log(() => _KMW_Instead([[KeyboardMap_Snapshot, Snapshot]],
		() => Counts.Push(KeyboardMap_HandleMessage(Map("action", "edit", "ref", "layer"), Map()))))
	AssertContains(Log, "Refused a keyboard map message", "a refusal is written down")
	AssertEqual(1, Counts.Length, "a reference that is no reference costs no snapshot")
	AssertEqual(0, Counts[1])
}
Test("keyboard map window: a message of another shape is refused at once", _KMW_RefusedMessage)





; ==============================
; ==============================
; ======= 3/ The editors =======
; ==============================
; ==============================

_KMW_EditorsOfEachFamily() {
	global KEYBOARD_MAP_EDITORS
	Calls := []
	Spies := []
	for Name, Fn in Map("toggle", GestureToggleOrFocusUI, "sequences", ShortcutSequencesEditor_Open,
		"script", ScriptShortcutOpenPicker, "shortcut", ShowKeyboardShortcutPicker, "tap_key", TapKeyOpenPicker,
		"gesture", GestureSlotOpenPicker, "pair", KeyCombinationOpenPicker)
		Spies.Push([Fn, _KMW_Spy.Bind(Calls, Name)])
	Spies.Push([TapKeyDisplayName, (This, Id) => "name of " . Id])
	Edit(Family, Ref := "") {
		_KMW_Instead(Spies, () => KEYBOARD_MAP_EDITORS[Family].Call(Ref))
		return Calls[Calls.Length]
	}
	AssertEqual("toggle(studio_nav)", Edit("layer"))
	AssertEqual("sequences()", Edit("sequences"))
	AssertEqual("script(script_altgr_enter)", Edit("script", Map("slot", "script_altgr_enter")))
	AssertEqual("shortcut(primary_g)", Edit("shortcut", Map("slot", "primary_g")))
	AssertEqual("tap_key(number_row_left|name of number_row_left)", Edit("tap_key", Map("id", "number_row_left")))
	AssertEqual("gesture(tap_3)", Edit("gesture", Map("slot", "tap_3")))
	AssertEqual("pair(caps_lock_then_space|" . _KMW_Name("caps_lock") . " + " . _KMW_Name("space") . "|hold)",
		Edit("pair", Map("first", "caps_lock", "second", "space", "slot", "hold")))
}
Test("keyboard map window: each setting opens its own editor", _KMW_EditorsOfEachFamily)

_KMW_TapHoldEditors() {
	Calls := []
	Spies := [[_TH_MakeDancePickerFn, _KMW_SpyMaker.Bind(Calls, "dance")], [_TH_MakeHoldPickerFn, _KMW_SpyMaker.Bind(Calls, "hold")],
		[_TH_MakeTapPickerFn, _KMW_SpyMaker.Bind(Calls, "tap")]]
	Taps := TapDanceTapFields(), Holds := TapDanceHoldFields(), Key := "caps_lock|" . _KMW_Name("caps_lock")
	Wanted := [["tap", "tap(" . Key . "|)", "tap opened"], ["hold", "hold(" . Key . ")", "hold opened"],
		[Taps[1], "dance(" . Key . "|" . Taps[1] . "|0)", "dance opened"],
		[Holds[1], "dance(" . Key . "|" . Holds[1] . "|1)", "dance opened"],
		[Holds[Holds.Length], "dance(" . Key . "|" . Holds[Holds.Length] . "|1)", "dance opened"]]
	for Index, Row in Wanted {
		Opened := _KMW_Instead(Spies, _KeyboardMap_EditTapHold.Bind(Map("key", "caps_lock", "slot", Row[1])))
		AssertEqual(Row[2], Calls[Index], Row[1])
		AssertEqual(Row[3], Opened, Row[1] . ": the picker is opened")
	}
	AssertEqual("pair", _KMW_Instead([[KeyCombinationOpenPicker, _KMW_Spy.Bind(Calls, "pair")]],
		_KeyboardMap_EditPair.Bind(Map("first", "caps_lock", "second", "space", "slot", "tap"))))
	Failure := 0
	try _KeyboardMap_EditTapHold(Map("key", "no_such_key", "slot", "tap"))
	catch ValueError as Err
		Failure := Err
	AssertTrue(Failure is ValueError, "a key nobody knows opens nothing")
	AssertEqual("The key catalogue has no such key.", Failure.Message)
	AssertEqual("no_such_key", Failure.Extra)
	AssertEqual("_KeyboardMap_KeyLabel", Failure.What, "the error names the lookup")
}
Test("keyboard map window: a tap-hold key opens the picker of the slot clicked", _KMW_TapHoldEditors)
