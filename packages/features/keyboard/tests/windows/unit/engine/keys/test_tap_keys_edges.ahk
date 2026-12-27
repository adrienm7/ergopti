; packages/features/keyboard/tests/windows/unit/engine/keys/test_tap_keys_edges.ahk

; ==============================================================================
; MODULE: Number-row tap keys, assignments and edge cases
; DESCRIPTION:
; A tap key takes the action the user picks and keeps its own scan code and
; binding; a stored value nobody knows, a gate or a key that types nothing
; printable never swallows a key nor shows an unreadable name. The picker, the
; settings writer and the OS layout are stood in for: the suite has none.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Assignments =======
; ==============================
; ==============================

; Runs Body with these assignments, then puts the live ones back.
_TKE_With(Assignments, Body) {
	global TapKeyAssignments
	Saved := TapKeyAssignments
	TapKeyAssignments := Assignments
	try return Body.Call()
	finally TapKeyAssignments := Saved
}

; Runs Body while Replacement stands for Fn.
_TKE_Instead(Fn, Replacement, Body) {
	Had := Object.Prototype.HasOwnProp.Call(Fn, "Call")
	Saved := Had ? Object.Prototype.GetOwnPropDesc.Call(Fn, "Call") : 0
	Object.Prototype.DefineProp.Call(Fn, "Call", {Call: Replacement})
	try return Body.Call()
	finally {
		if Had
			Object.Prototype.DefineProp.Call(Fn, "Call", Saved)
		else
			Object.Prototype.DeleteProp.Call(Fn, "Call")
	}
}

; What the log says while Body runs.
_TKE_Log(Body) {
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	Said := {Text: ""}
	LoggerSetTestSink((Line) => Said.Text .= Line . "`n")
	try Body.Call()
	finally LoggerClearTestSink()
	return Said.Text
}

_TKE_ReadingSaysWhatEachKeyDoes() {
	Read := (Stored) => _TKE_Log(() => _TKE_With(Map(), () => TapKeysReadConfig(Map("shortcuts.tap_keys", Stored))))
	Log := Read(Map("number_row_right_1", "send_text", "number_row_right_2", "none"))
	AssertContains(Log, "Tap keys read: number_row_left=none, number_row_right_1=send_text, number_row_right_2=none.")
	AssertFalse(InStr(Log, "unknown action"), "an absent key and « none » are no mistake")
	AssertContains(Read(Map("number_row_left", "no_such_action")), "'number_row_left' holds unknown action 'no_such_action'",
		"a typo is reported")
	AssertEqual("none", TapKeysReadAssignments(Map("shortcuts.tap_keys", Map("number_row_left", "")))["number_row_left"],
		"an emptied value leaves the key alone")
}
Test("tap keys: reading the settings says what each key does", _TKE_ReadingSaysWhatEachKeyDoes)

_TKE_DefaultsComeFromTheManifest() {
	global _MANIFEST_PATH_INDEX
	Path := "shortcuts.tap_keys.number_row_left"
	Entry := ManifestFindEntryByPath(Path)
	AssertTrue(Entry is Map, "the manifest declares the key")
	Default := Entry["default"], Message := ""
	try {
		Entry["default"] := "caps_word"
		AssertEqual("caps_word", TapKeysReadAssignments(Map())["number_row_left"], "an absent key follows the manifest")
		_MANIFEST_PATH_INDEX.Delete(Path)
		try TapKeysReadAssignments(Map())
		catch Error as Err
			Message := Err.Message
	} finally {
		Entry["default"] := Default
		_MANIFEST_PATH_INDEX[Path] := Entry
	}
	AssertEqual("The manifest declares no " . Path . ".", Message, "a key nobody declares is no silent default")
}
Test("tap keys: an absent key follows the manifest", _TKE_DefaultsComeFromTheManifest)

; The writer that stands for the settings file: it records the request and answers.
_TKE_Writer(Asked, Answer, This, &Target, Scope, Section, Slot, Action, *) {
	Asked.Push(Scope . " " . Section . " " . Slot . " " . Action)
	if Answer
		Target := Map(Slot, Action)
	return Answer
}

_TKE_AssigningAnAction() {
	Asked := []
	Assign := (Answer, Rebuilt) => _TKE_Log(() => _TKE_With(Map(), () => _TKE_Instead(GestureAssignConfiguredAction,
		_TKE_Writer.Bind(Asked, Answer), () => Asked.Push(SetTapKeyAction("number_row_left", "caps_word", (*) => Rebuilt)))))
	Log := Assign(true, 1)
	AssertEqual("tap_key " . ConfigKey.SHORTCUTS_TAP_KEYS . " number_row_left caps_word", Asked[1], "written under its own key")
	AssertEqual(1, Asked[2], "accepted")
	AssertContains(Log, "'number_row_left' runs 'caps_word' from now on")
	AssertContains(Assign(true, 0), "[TapKeys] The setting changed live, but the tray rebuild was refused")
	AssertEqual("", Assign(false, 1), "a refused write announces nothing")
	AssertEqual(0, Asked[6], "and is reported to the caller")
	Message := ""
	try SetTapKeyAction("no_such_key", "caps_word", (*) => 1)
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("Unknown tap key 'no_such_key'.", Message)
}
Test("tap keys: an assigned action is written under its key and announced", _TKE_AssigningAnAction)

_TKE_ScanCodeOwner() {
	Owners := () => TapKeyAssignedToScan(0x29) . "," . TapKeyAssignedToScan(0x0C) . "," . TapKeyAssignedToScan(0x0D)
	AssertEqual("number_row_left,,number_row_right_2", _TKE_With(Map("number_row_left", "caps_word",
		"number_row_right_1", "none", "number_row_right_2", "send_text"), Owners), "each assigned key owns its scan code")
	AssertEqual(",,", _TKE_With(Map("number_row_right_1", "no_such_action"), Owners), "an unknown action owns none")
	AssertEqual("", _TKE_With(Map("number_row_left", "caps_word"), () => TapKeyAssignedToScan(0x02)), "nor another key")
}
Test("tap keys: a scan code belongs to the key assigned to it", _TKE_ScanCodeOwner)

_TKE_PickerOfAKey() {
	Seen := []
	Picker := (This, Args*) => (Seen.Push(Args), "opened")
	Open := () => _TKE_Instead(ShowActionPicker, Picker, () => TapKeyOpenPicker("number_row_left", "²"))
	AssertEqual("opened", _TKE_With(Map("number_row_left", "caps_word"), Open))
	_TKE_With(Map(), Open)
	Args := Seen[1]
	AssertEqual("²", Args[1], "the title names the key")
	AssertEqual("caps_word", Args[2], "the assignment of now is selected")
	AssertEqual(0, Args[4], "no « native » row")
	AssertEqual("tap_key__number_row_left", Args[5], "its parameters are its own")
	AssertEqual("none", Seen[2][2], "an unassigned key selects « none »")
	Asked := []
	_TKE_With(Map(), () => _TKE_Instead(GestureAssignConfiguredAction, _TKE_Writer.Bind(Asked, false), () => Args[3]("send_text")))
	AssertContains(Asked[1], "number_row_left send_text", "the choice is assigned to that key")
}
Test("tap keys: the picker opens on the key's own assignment", _TKE_PickerOfAKey)





; =================================
; =================================
; ======= 2/ Gates and taps =======
; =================================
; =================================

_TKE_StateNotReady() {
	global TapKeyAssignments, GESTURE_ACTIONS, CategoryEnabled
	Fires := () => _TKE_With(Map("number_row_left", "caps_word"), () => TapKeyShouldFire("number_row_left"))
	Actions := GESTURE_ACTIONS, Categories := CategoryEnabled, Assignments := TapKeyAssignments
	try {
		GESTURE_ACTIONS := unset
		AssertEqual(0, Fires(), "no action is known yet")
		GESTURE_ACTIONS := Actions, TapKeyAssignments := unset
		AssertEqual(0, TapKeyShouldFire("number_row_left"), "no assignment is known yet")
		TapKeyAssignments := Assignments
		for Ready in [Map(), Map("Shortcuts", true), "damaged"] {
			CategoryEnabled := Ready
			AssertTrue(Fires(), "a category that is not switched off lets the key fire")
		}
		CategoryEnabled := unset
		AssertTrue(Fires(), "so does a state the boot has not set")
	} finally GESTURE_ACTIONS := Actions, CategoryEnabled := Categories, TapKeyAssignments := Assignments
}
Test("tap keys: a key fires only once the actions and assignments are known", _TKE_StateNotReady)

_TKE_TapOfAnUnassignedKey() {
	Log := _TKE_Log(() => _TKE_With(Map(), () => TapKeyFire("number_row_right_2")))
	AssertContains(Log, "Tap key 'number_row_right_2' fired → 'none'", "a released key ends the tap at once")
}
Test("tap keys: a tap on a key nobody holds returns by itself", _TKE_TapOfAnUnassignedKey)





; ============================
; ============================
; ======= 3/ Key names =======
; ============================
; ============================

; One key of an OS layout: its layout handle, virtual key, text and count.
_TKE_Probe(Hkl, Vk, Text, Count := 1) => {Hkl: () => Hkl, ScToVk: (*) => Vk, ToUnicode: (*) => {Count: Count, Text: Text}}

_TKE_Emulation(Edge, Base, Body) {
	return _TKE_Instead(NumberRowEdgeText, (This, Sc, Shift, *) => Shift ? "shifted" : Edge,
		() => _TKE_Instead(NumberRowEmulatedBase, (This, Sc) => Base, Body))
}

_TKE_WhatAKeyTypes() {
	Rows := [["no layout", _TKE_Probe(0, 1, "x"), ""], ["no virtual key", _TKE_Probe(1, 0, "x"), ""],
		["the smallest handles", _TKE_Probe(1, 1, "x"), "x"], ["nothing", _TKE_Probe(1, 1, ""), ""],
		["a space", _TKE_Probe(1, 1, " "), ""], ["a space and a letter", _TKE_Probe(1, 1, " x"), " x"],
		["escape", _TKE_Probe(1, 1, Chr(0x1B)), ""], ["delete", _TKE_Probe(1, 1, Chr(0x7F)), ""],
		["the last control character", _TKE_Probe(1, 1, Chr(0x9F)), ""], ["a tilde", _TKE_Probe(1, 1, "~"), "~"],
		["a non-breaking space", _TKE_Probe(1, 1, Chr(0xA0)), Chr(0xA0)], ["text that is not counted", _TKE_Probe(1, 1, "x", 0), "x"]]
	for Row in Rows {
		Typed := _TKE_Emulation("", "", TapKeyCharacter.Bind("number_row_left", Row[2]))
		AssertEqual(Row[3], Typed["text"], Row[1])
		AssertEqual(0, Typed["dead"], Row[1] . ": no dead key")
	}
	AssertTrue(_TKE_Emulation("", "", TapKeyCharacter.Bind("number_row_left", _TKE_Probe(1, 1, "^", -1)))["dead"])
}
Test("tap keys: only a printable character names a key", _TKE_WhatAKeyTypes)

_TKE_EmulationComesFirst() {
	global _TapKeyOsProbe, Features
	Saved := _TapKeyOsProbe, SavedFeatures := Features
	Typed := () => TapKeyCharacter("number_row_left")
	try {
		_TapKeyOsProbe := _TKE_Probe(1, 1, "²")
		AssertEqual("²", _TKE_Emulation("", "", Typed)["text"], "the system's layout by default")
		Emulated := _TKE_Emulation("", "$", Typed)
		AssertEqual("$", Emulated["text"], "the emulated layout before it")
		AssertEqual(0, Emulated["dead"])
		AssertEqual("#", _TKE_Emulation("#", "$", Typed)["text"], "the reordered edge keys before both")
		for Missing in ["damaged", Map()] {
			Features := Missing
			AssertEqual("²", _TKE_Emulation("#", "$", Typed)["text"], "no emulation without its settings")
		}
		Features := unset
		AssertEqual("²", _TKE_Emulation("#", "$", Typed)["text"], "nor before they are read")
	} finally _TapKeyOsProbe := Saved, Features := SavedFeatures
}
Test("tap keys: a key is named by the layout that types it", _TKE_EmulationComesFirst)
