; tests/unit/keyboard/engine/keys/test_static_hotkeys_behaviour.ahk

; ==============================================================================
; MODULE: The Hotkeys Written Beside Functions
; DESCRIPTION:
; Touchpad gestures, tap keys, CapsWord and the AI suggestions each write a few
; hotkeys in a larger module. Each one is pressed: what it runs when its owner
; takes it, and that the key stays the system's otherwise.
; ==============================================================================

#Requires AutoHotkey v2.0

_SHB_Expect(Symbol, Cases) => KeyFileExpect(Symbol, Cases, "key_world_static_hotkeys.ahk", KeyFileOnlyHotkeys)

; The tutorial names these chords to the user, who gives them to Windows.
_SHB_Gestures() {
	Cases := []
	for Slot, Label in GestureShortcutLabels() {
		Chord := StrReplace(StrReplace(StrReplace(Label, "ctrl+", "^"), "win+", "#"), "shift+", "+")
		Cases.Push([Slot, "", Chord, "gesture(" . Slot . ")"])
	}
	AssertEqual(GestureSlotIds().Length, Cases.Length, "each gesture has a chord")
	Cases.Push(["the function key alone", "", "F1", "native"])
	_SHB_Expect("GestureDispatch", Cases)
}

_SHB_TapKeys() {
	Cases := []
	for Id, Code in Map("number_row_left", "SC029", "number_row_right_1", "SC00C", "number_row_right_2", "SC00D")
		Cases.Push([Id, "tap_key=" . Id, Code, "fire(" . Id . ")"],
			[Id . " under Shift", "tap_key=" . Id, "+" . Code, "native"],
			[Id . " without an action", "", Code, "native"])
	_SHB_Expect("ToggleCapsWord/tap_keys.ahk", Cases)
}

_SHB_CapsWord() => _SHB_Expect("ToggleCapsWord", [
	["Space ends it", "ends=space", "SC039", "end_caps_word(Space)"],
	["Enter ends it", "ends=enter", "SC01C", "end_caps_word(Enter)"],
	["Space does not end it", "ends=enter", "SC039", "native"],
	["Enter does not end it", "ends=space", "SC01C", "native"],
	["CapsWord off", "ends=space,enter", "caps_word_off,SC039,SC01C", "off native native"]
])

_SHB_Suggestions() {
	Cases := []
	for Key, Code in Map("Up", "SC148", "Down", "SC150", "Left", "SC14B", "Right", "SC14D")
		Cases.Push([Key, "arrows=" . Key, Code, "cycle(" . Key . ")"],
			[Key . " under Ctrl", "arrows=" . Key, "^" . Code, "cycle(" . Key . ")"],
			[Key . " without suggestions", "", Code, "native"])
	for Side, Chord in Map("LShift", "<+SC00F", "RShift", ">+SC00F")
		Cases.Push([Side . " and Tab", "sides=" . Side, Chord, "cycle(" . Side . ")"],
			[Side . " and Tab without suggestions", "", Chord, "native"])
	_SHB_Expect("LLM_Menu_NavCycleChord", Cases)
}

Test("gestures: each chord the tutorial names runs its gesture (static-hotkeys)", _SHB_Gestures)
Test("tap keys: each key left or right of the digits runs its own action (static-hotkeys)", _SHB_TapKeys)
Test("CapsWord: Space and Enter end it only when chosen, and only while it is on (static-hotkeys)", _SHB_CapsWord)
Test("AI suggestions: the arrows and both Shift+Tab move the marker they own (static-hotkeys)", _SHB_Suggestions)
