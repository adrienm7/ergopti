; packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_auto_off_answers.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Answer Tests
; DESCRIPTION:
; What the auto-off says and names: the key that ended CapsWord, the modifiers it
; sees held, each setting it could not read, each change it refuses, and the
; state line of an activation. No test here waits or touches a real key.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk
#Include %A_ScriptDir%/support/log_capture.ahk





; =======================
; =======================
; ======= 1/ Keys =======
; =======================
; =======================

; What the log says when Key, as the driver sends it, ends CapsWord; "" when it does not.
_CWAA_SentKey(Payload, Mods := []) {
	return _CWAA_Ended(() => _CWAO_Holding(Mods, () => CapsWordAutoOffObserveKeystroke(Payload)))
}

; What the log says when a pressed virtual key ends CapsWord, "" when it does not.
_CWAA_PressedKey(Vk, Mods := [], Sc := 0) {
	return _CWAA_Ended(() => _CWAO_Holding(Mods, () => HookDispatcher.Dispatch(HookDispatcherConst.EVT_KB_DOWN, 0, Vk, Sc)))
}

_CWAA_Join(List) {
	Out := ""
	for Item in List
		Out .= (A_Index == 1 ? "" : ",") . Item
	return Out
}

; Runs Act on a CapsWord that every kind of key ends, with a delay set.
_CWAA_Ended(Act) {
	Keys := Map()
	for Kind in CapsWordAutoOffKeyKindNames()
		Keys[Kind] := 1
	try {
		_CWAO_ArmWith(["tab", "space", "enter"], Map(), 3600, Keys)
		Lines := TestCaptureLog(Act)
	} finally
		_CWAO_Reset()
	for Line in Lines {
		if RegExMatch(Line, "^\[INFO\] \[CapsWord\] CapsWord switched off automatically \((.*)\)\.$", &Found)
			return Found[1]
	}
	return ""
}

_CWAA_EveryKeyHasItsName() {
	Names := Map("Backspace", "backspace", "Delete", "delete", "Up", "up", "Down", "down", "Left", "left", "Right", "right",
		"Home", "home", "End", "end", "PgUp", "page_up", "PgDn", "page_down", "Escape", "escape", "Insert", "insert",
		"AppsKey", "context_menu", "PrintScreen", "print_screen", "Pause", "pause", "NumLock", "num_lock", "ScrollLock", "scroll_lock")
	loop 24
		Names["F" . A_Index] := "f" . A_Index
	for Key, Name in Names {
		AssertEqual("sent key " . Name, _CWAA_SentKey("{" . Key . "}"), Key . " sent")
		AssertEqual("key " . Name, _CWAA_PressedKey(GetKeyVK(Key)), Key . " pressed")
	}
	AssertEqual("", _CWAA_PressedKey(0x14, ["ctrl"]), "Caps Lock has its own owner, whatever is held with it")
	try {
		_CWAO_ArmWith([])
		_CapsWordAutoOff_OnKeyDown(CapsWordAutoOff.Generation, 0, 0x14, 0)
		AssertTrue(CapsWordAutoOff.Armed is Map, "and its key is judged without an error")
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: every key that types nothing ends CapsWord under its own name", _CWAA_EveryKeyHasItsName)

_CWAA_KeysThatAreNoKeystroke() {
	for Vk in [0x10, 0x11, 0x12, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C, 0xE7, 0xE8]
		AssertEqual("", _CWAA_PressedKey(Vk, ["ctrl"]), Format("VK {:#x} waits for the key it is held with", Vk))
	AssertEqual("", _CWAA_PressedKey(0xDF, ["ctrl"], KS_AltGrScanCode()), "the AltGr key too, whatever its virtual key")
	AssertEqual("key vk41 in a shortcut", _CWAA_PressedKey(0x41, ["ctrl"]))
	AssertEqual("", _CWAA_PressedKey(0x20), "a pressed Space is judged by the character it types")
}
Test("capsword auto-off: a modifier, injected text and the menu mask end nothing", _CWAA_KeysThatAreNoKeystroke)

_CWAA_SentKeystrokes() {
	Rows := [["{Left 3}", "sent key left"], ["{Space}", "sent key vk20"], ["{Tab}", "sent key vk9"], ["{Enter}", "sent key vkd"],
		["{Shift Down}", ""], ["x", ""], ["{F13}{Backspace}", "sent key backspace"], ["{Left}{F5}", "sent key left"],
		["^{Space}", "sent key vk20"], ["{Blind}{Up}", "sent key up"], ["{Blind}", ""],
		["{F13}{Delete}", "sent key delete"], ["{Backspace}{Delete}", "sent key backspace"]]
	for Row in Rows
		AssertEqual(Row[2], _CWAA_SentKey(Row[1]), Row[1])
	AssertEqual("", _CWAA_SentKey("{Blind}", ["ctrl"]), "no key is no shortcut")
}
Test("capsword auto-off: of several keys sent at once, the one that deletes names them, else the first", _CWAA_SentKeystrokes)

; Which modifier prefix is a shortcut: each one alone, sent before a letter key.
_CWAA_SentPrefixes() {
	Shortcut := (Payload, Mods := []) => _CWAA_WithKeys(Map("shortcut", 1), () => _CWAO_Holding(Mods,
		() => CapsWordAutoOffObserveKeystroke(Payload)))
	for Prefix, Ends in Map("^", 1, "!", 1, "#", 1, "+", 0, "", 0, "<^>!", 0, "+^", 1)
		AssertEqual(Ends, Shortcut.Call(Prefix . "{vk41}"), "prefix '" . Prefix . "'")
	AssertEqual(1, Shortcut.Call("{Blind}{vk41}", ["ctrl"]), "a blind key keeps the held modifiers")
	AssertEqual(0, Shortcut.Call("{vk41}", ["ctrl"]), "a bare one is sent without them")
	AssertEqual(0, Shortcut.Call("{vk41}{Blind}", ["ctrl"]), "blind counts only in front")
}
; Whether Act ends a CapsWord only the given kinds of key end.
_CWAA_WithKeys(On, Act) {
	global CapsWordEnabled
	Keys := Map()
	for Kind in CapsWordAutoOffKeyKindNames()
		Keys[Kind] := On.Get(Kind, 0)
	try {
		_CWAO_ArmWith([], Map(), 0, Keys)
		Act.Call()
		return CapsWordEnabled ? 0 : 1
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: Ctrl, Alt or Win before a sent key makes it a shortcut, Shift and AltGr do not", _CWAA_SentPrefixes)

_CWAA_HeldModifiers() {
	global _TapHoldModifierIsHeld
	Standard := [[["LShift"], "shift"], [["RShift"], "shift"], [["LCtrl"], "ctrl"], [["RCtrl"], "ctrl"], [["LAlt"], "alt"],
		[["LWin"], "meta"], [["RWin"], "meta"], [[], ""]]
	French := [[["RAlt"], "altgr"], [["RAlt", "LCtrl"], "altgr"], [["RAlt", "RCtrl"], "ctrl altgr"], [["RAlt", "LAlt"], "alt altgr"],
		[["LShift", "LCtrl", "LAlt", "LWin"], "shift ctrl alt meta"]]
	American := [[["RAlt"], "alt"], [["RAlt", "LCtrl"], "ctrl alt"]]
	Kana := [[["SC138"], "altgr"], [["SC138", "LCtrl"], "ctrl altgr"], [["RAlt"], ""]]
	Saved := _TapHoldModifierIsHeld
	for Family in [[false, true, French], [false, false, American], [true, false, Kana]] {
		Layout := _TestSetAltGrFamily(Family[1], Family[2])
		try {
			for Rows in [Standard, Family[3]] {
				for Row in Rows {
					_TapHoldModifierIsHeld := _CWAA_IsHeld.Bind(Row[1])
					Found := ""
					for Name in CapsWordAutoOff.ModsFn.Call()
						Found .= (A_Index == 1 ? "" : " ") . Name
					AssertEqual(Row[2], Found, "layout " . Family[1] . Family[2] . " holding " . _CWAA_Join(Row[1]))
				}
			}
		} finally
			_TapHoldModifierIsHeld := Saved, _TestRestoreAltGrFamily(Layout)
	}
}
_CWAA_IsHeld(Held, Name) {
	for Key in Held {
		if (Key == Name)
			return true
	}
	return false
}
Test("capsword auto-off: AltGr is one modifier on every layout, right Alt is Alt only without one", _CWAA_HeldModifiers)

_CWAA_TapKeys() {
	global CapsWordEnabled
	Ends := (On, KeyId, Action := "", Mods := []) => _CWAA_WithTap(On, KeyId, Action, Mods)
	AssertEqual(1, Ends(Map("deletion", 1), "backspace"), "a key without action is judged as itself")
	AssertEqual(0, Ends(Map(), "backspace"))
	for KeyId in ["left_shift", "right_ctrl", "left_alt", "win", "alt_gr", "right_shift"]
		AssertEqual(0, Ends(Map("shortcut", 1, "other_key", 1), KeyId), KeyId . " alone is a modifier")
	AssertEqual(1, Ends(Map("deletion", 1), "left_shift", "backspace"), "a configured action decides")
	try {
		_CWAO_ArmWith(["space"], Map(), 0, Map("deletion", 1))
		AssertTrue(CapsWordAutoOffEndsOnNativeKey("space"), "control: a checked Space ends it")
		_CWAO_ClearFlag()
		AssertFalse(CapsWordAutoOffEndsOnTap("backspace", ""), "nothing ends when CapsWord is off")
		AssertFalse(CapsWordAutoOffEndsOnNativeKey("space"))
		CapsWordAutoOffDisarm()
		CapsWordEnabled := true
		AssertFalse(CapsWordAutoOffEndsOnTap("backspace", ""), "nor before its listeners are armed")
	} finally
		_CWAO_Reset()
}
_CWAA_WithTap(On, KeyId, Action, Mods) {
	Keys := Map()
	for Kind in CapsWordAutoOffKeyKindNames()
		Keys[Kind] := On.Get(Kind, 0)
	try {
		_CWAO_ArmWith([], Map(), 0, Keys)
		return _CWAO_Holding(Mods, () => CapsWordAutoOffEndsOnTap(KeyId, Action)) ? 1 : 0
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: a tapped key is judged by its action, or as itself", _CWAA_TapKeys)





; ====================================
; ====================================
; ======= 2/ What the log says =======
; ====================================
; ====================================

_CWAA_ActivationIsLogged() {
	try {
		Lines := TestCaptureLog(() => (_CWAO_ArmWith(["space"], Map("middle_click", 1), 7), _CWAO_Char(" ")))
		Own := []
		for Line in Lines {
			if InStr(Line, "[CapsWord]")
				Own.Push(Line)
		}
		AssertEqual(3, Own.Length)
		AssertEqual("[DEBUG] [CapsWord] Auto-off armed: 3 subscription(s), delay=7000 ms, motion poll=off, touch=off.", Own[1])
		AssertEqual("[DEBUG] [CapsWord] Auto-off disarmed.", Own[2])
		AssertEqual("[INFO] [CapsWord] CapsWord switched off automatically (delimiter U+0020).", Own[3])
	} finally
		_CWAO_Reset()
}
Test("capsword auto-off: an activation and what ended it are in the log", _CWAA_ActivationIsLogged)

_CWAA_ReasonsAreLogged() {
	Rows := [[() => CapsWordAutoOffObserveOutput("a b"), "a delimiter in 3 sent character(s)"],
		[() => CapsWordAutoOffRunShortcut(() => 0), "keyboard shortcut"],
		[() => CapsWordAutoOffRunAction("backspace", () => 0), "action backspace"],
		[() => CapsWordAutoOffNativeKey("Enter", (*) => 0, (*) => 0), "native Enter"]]
	for Row in Rows
		AssertEqual(Row[2], _CWAA_Ended(Row[1]))
	AssertEqual("", _CWAA_Ended(() => CapsWordAutoOffObserveOutput(5)), "no text, no delimiter")
	AssertEqual("pointer middle_click", _CWAA_Ended(() => _CapsWordAutoOff_OnPointer(CapsWordAutoOff.Generation, "middle_click")))
	AssertEqual("no keystroke for 3600000 ms", _CWAA_Ended(() => _CapsWordAutoOff_OnIdle(CapsWordAutoOff.Generation)))
	AssertEqual("pointer pointer_motion", _CWAA_Ended(() => _CapsWordAutoOff_OnMotionPoll(CapsWordAutoOff.Generation)))
	AssertEqual("", _CWAA_Ended(() => _CapsWordAutoOffRunJudged(() => CapsWordAutoOffObserveKeystroke("{F5}"))),
		"a key an action already judged sends is not judged again")
	AssertEqual("U+0020 U+00E9", _CapsWordAutoOffDescribe(" " . Chr(0xE9)))
	AssertEqual(7, CapsWordAutoOffRunAction("copy", () => 7), "the action's own answer comes back")
	AssertEqual(8, CapsWordAutoOffRunShortcut(() => 8))
	AssertEqual(0, CapsWordAutoOff.Judged, "and later keys are judged again")
}
Test("capsword auto-off: each way of ending names itself", _CWAA_ReasonsAreLogged)





; ===========================
; ===========================
; ======= 3/ Settings =======
; ===========================
; ===========================

; Reads a configuration and returns its log, with the settings put back.
_CWAA_Read(Cache) {
	Saved := [CapsWordAutoOff.Configured, CapsWordAutoOff.Values]
	try {
		Lines := TestCaptureLog(() => CapsWordAutoOffReadConfig(Cache))
		return {Lines: Lines, Values: CapsWordAutoOffValues()}
	} finally
		CapsWordAutoOff.Configured := Saved[1], CapsWordAutoOff.Values := Saved[2]
}

_CWAA_EachWrongSettingIsNamed() {
	Read := _CWAA_Read(Map(
		"shortcuts.caps_word", Map("idle_timeout_seconds", "soon", "terminators", ["hyphen", [], "comma", "comma", "space"]),
		"shortcuts.caps_word.pointer", Map("middle_click", 0, "left_click", "yes", "right_click", []),
		"shortcuts.caps_word.keys", Map("deletion", 1, "navigation", 2)))
	Dash := " " . Chr(0x2014) . " "
	Expected := [
		"[WARNING] [CapsWord] shortcuts.caps_word.idle_timeout_seconds 'soon' is not a supported native inactivity delay" . Dash . "using 10 s.",
		"[WARNING] [CapsWord] shortcuts.caps_word.terminators names 'hyphen', which is no delimiter" . Dash . "ignored.",
		"[WARNING] [CapsWord] shortcuts.caps_word.terminators names 'Array', which is no delimiter" . Dash . "ignored.",
		"[WARNING] [CapsWord] shortcuts.caps_word.terminators names 'comma' twice" . Dash . "kept once.",
		"[WARNING] [CapsWord] shortcuts.caps_word.pointer.left_click 'yes' is not true or false" . Dash . "using its default.",
		"[WARNING] [CapsWord] shortcuts.caps_word.pointer.right_click 'Array' is not true or false" . Dash . "using its default.",
		"[WARNING] [CapsWord] shortcuts.caps_word.keys.navigation '2' is not true or false" . Dash . "using its default.",
		"[INFO] [CapsWord] Auto-off settings read: delay=10000 ms, delimiters=[comma,space], "
			. "keys=[deletion=on,navigation=on,other_key=on,shortcut=on,tap_action=on], "
			. "pointer=[gesture=on,left_click=on,middle_click=off,other_buttons=on,pointer_motion=on,right_click=on]."]
	for Line in Expected
		AssertEqual(Line, A_Index <= Read.Lines.Length ? Read.Lines[A_Index] : "nothing", "line " . A_Index)
	AssertEqual(Expected.Length, Read.Lines.Length)
	AssertEqual("comma,space", _CWAA_Join(Read.Values["terminators"]))
	AssertEqual(10, Read.Values["idle_timeout_seconds"])
	AssertEqual(1, Read.Values["key_kinds"]["deletion"])
	AssertEqual(0, Read.Values["pointer"]["middle_click"])
}
Test("capsword auto-off: each setting that cannot be read is named and gets its default", _CWAA_EachWrongSettingIsNamed)

_CWAA_WrongKindsOfSetting() {
	Dash := " " . Chr(0x2014) . " "
	Read := _CWAA_Read(Map("shortcuts.caps_word", Map("idle_timeout_seconds", [], "terminators", "space")))
	AssertEqual("[WARNING] [CapsWord] shortcuts.caps_word.idle_timeout_seconds 'Array' is not a supported native inactivity delay"
		. Dash . "using 10 s.", Read.Lines[1])
	AssertEqual("[WARNING] [CapsWord] shortcuts.caps_word.terminators is not a list of delimiter keys" . Dash
		. "using the default.", Read.Lines[2])
	AssertEqual(3, Read.Lines.Length)
	Default := ManifestDefaultFor("shortcuts.caps_word.terminators")
	AssertEqual(_CWAA_Join(Default), _CWAA_Join(Read.Values["terminators"]))
	Plain := _CWAA_Read(Map())
	AssertEqual(1, Plain.Lines.Length, "the defaults warn of nothing")
	Plain.Values["terminators"].Push("changed")
	AssertEqual(_CWAA_Join(Default), _CWAA_Join(ManifestDefaultFor("shortcuts.caps_word.terminators")), "a reader gets its own copy")
	Never := _CWAA_Read(Map("shortcuts.caps_word", Map("idle_timeout_seconds", 0)))
	AssertContains(Never.Lines[1], "delay=0 ms", "zero is never")
}
Test("capsword auto-off: a setting of the wrong kind reads as the default, zero is never", _CWAA_WrongKindsOfSetting)

_CWAA_RefusedChanges() {
	Store := (Path, Value) => CapsWordAutoOffStore.Bind("shortcuts.caps_word." . Path, Value, A_Temp . "\never-written.toml")
	Rows := [
		[Store("pointer.surprise", 1), "ValueError at _CapsWordAutoOffPrepareStore: No CapsWord setting 'shortcuts.caps_word.pointer.surprise' on this platform."],
		[Store("keys.surprise", 1), "ValueError at _CapsWordAutoOffPrepareStore: No CapsWord setting 'shortcuts.caps_word.keys.surprise' on this platform."],
		[Store("colour", 1), "ValueError at _CapsWordAutoOffPrepareStore: No CapsWord auto-off setting at 'shortcuts.caps_word.colour'."],
		[Store("idle_timeout_seconds", "soon"),
			"ValueError at _CapsWordAutoOffPrepareStore: CapsWord auto-off: 'shortcuts.caps_word.idle_timeout_seconds' refused (invalid_idle_timeout)."],
		[CapsWordAutoOffArm.Bind(5), "TypeError at CapsWordAutoOffArm: CapsWordAutoOffArm needs the function that ends CapsWord."],
		[_CapsWordAutoOffDeclaredKinds.Bind("shortcuts.no_such_section"),
			"Error at _CapsWordAutoOffDeclaredKinds: The manifest declares no [shortcuts.no_such_section] kind."]]
	for Row in Rows
		AssertEqual(Row[2], TestLayerThrown(Row[1]), "row " . A_Index)
	Values := CapsWordAutoOffReadValues(Map()), Values["idle_timeout_seconds"] := -1
	AssertEqual("Error at _CapsWordAutoOffCompileValues: CapsWord auto-off settings refused after validation: invalid_idle_timeout",
		TestLayerThrown(_CapsWordAutoOffCompileValues.Bind(Values)))
}
Test("capsword auto-off: a change that means nothing is refused with its path", _CWAA_RefusedChanges)
