; packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_state_ports.ahk

; ==============================================================================
; MODULE: CapsWord State Port Tests
; DESCRIPTION:
; What test_capsword_state.ahk leaves open: which effects CapsWord runs when the
; caller replaces none, a held click released only on the side that is held, and
; the state line the log keeps for a report. Nothing here writes the real LED.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/log_capture.ahk

; Runs Body with the three states the LED line reports, then puts them back.
_CWSP_WithStates(CapsWord, Layer, Hardware, Body) {
	global CapsWordEnabled, LayerEnabled, _HardwareCapsLockOn
	Saved := [CapsWordEnabled, LayerEnabled, _HardwareCapsLockOn]
	try {
		CapsWordEnabled := CapsWord, LayerEnabled := Layer, _HardwareCapsLockOn := Hardware
		return Body.Call()
	} finally {
		CapsWordEnabled := Saved[1], LayerEnabled := Saved[2], _HardwareCapsLockOn := Saved[3]
	}
}

; Every effect as a port that notes its own name, with the given clicks held.
_CWSP_Ports(Log, LeftHeld := false, RightHeld := false) {
	return Map("disarm", () => Log.Push("disarm"), "set_led", (State) => Log.Push("led " . State),
		"nav_indicator", (Active) => 0, "left_held", () => LeftHeld, "right_held", () => RightHeld,
		"release_left", () => Log.Push("release left"), "release_right", () => Log.Push("release right"))
}

_CWSP_EveryEffectHasARealOwner() {
	for Name in ["arm", "disarm", "set_led", "nav_indicator", "left_held", "right_held", "release_left", "release_right"] {
		AssertTrue(HasMethod(_CapsWordPort("", Name), "Call"), "'" . Name . "' runs a real effect when nobody replaces it")
		AssertTrue(HasMethod(_CapsWordPort(Map("other", 0), Name), "Call"), "'" . Name . "' too beside another replacement")
	}
	AssertTrue(_CapsWordPort("", "arm") == CapsWordAutoOffArm, "arming goes to the auto-off listeners")
	AssertTrue(_CapsWordPort("", "disarm") == CapsWordAutoOffDisarm, "and disarming too")
	Refused := ""
	try
		_CapsWordPort("", "beep")
	catch ValueError as Err
		Refused := Err.Message
	AssertEqual("CapsWord has no port 'beep'.", Refused, "a misspelled effect is refused by name")
}
Test("capsword state: every effect CapsWord runs has a real owner, a misspelled one is refused",
	_CWSP_EveryEffectHasARealOwner)

_CWSP_OnlyTheHeldClickIsReleased() {
	Cases := [[true, false, "release left|disarm|led Off"], [false, true, "release right|disarm|led Off"],
		[false, false, "disarm|led Off"], [true, true, "release left|release right|disarm|led Off"]]
	for Row in Cases {
		for Kind in ["left_click", "right_click"] {
			Log := []
			Ports := _CWSP_Ports(Log, Row[1], Row[2])
			_CWSP_WithStates(true, false, false, CapsWordHandleAutoOff.Bind("test", Kind, Ports))
			Done := ""
			for Entry in Log
				Done .= (A_Index == 1 ? "" : "|") . Entry
			AssertEqual(Row[3], Done, Kind . " with left held=" . Row[1] . ", right held=" . Row[2])
		}
	}
}
Test("capsword state: a click releases only the gesture click that is held", _CWSP_OnlyTheHeldClickIsReleased)

_CWSP_TheLogNamesEachState() {
	Cases := [[false, false, false, "led=off, capsword=off, nav_layer=off, hardware_caps_lock=off"],
		[true, false, false, "led=on, capsword=on, nav_layer=off, hardware_caps_lock=off"],
		[false, true, false, "led=off, capsword=off, nav_layer=on, hardware_caps_lock=off"],
		[false, false, true, "led=on, capsword=off, nav_layer=off, hardware_caps_lock=on"]]
	for Row in Cases {
		Sync := CapsWordSyncLed.Bind(_CWSP_Ports([]))
		Lines := TestCaptureLog(_CWSP_WithStates.Bind(Row[1], Row[2], Row[3], Sync))
		AssertEqual(1, Lines.Length, "one line per change")
		AssertEqual("[DEBUG] [CapsLockState] LED synchronized: " . Row[4] . ".", Lines[1])
	}
}
Test("capsword state: the debug log names the LED and each state behind it", _CWSP_TheLogNamesEachState)

_CWSP_DebugOffCostsNothing() {
	global _LOGGER_VOLUME
	Before := _LOGGER_VOLUME["dropped"]
	Lines := TestCaptureLog(() => CapsWordSyncLed(_CWSP_Ports([])), false)
	AssertEqual(0, Lines.Length, "nothing is written while DEBUG is off")
	AssertEqual(Before, _LOGGER_VOLUME["dropped"], "and the line is not even built, on a path a keystroke waits for")
}
Test("capsword state: with DEBUG off the LED line is never built", _CWSP_DebugOffCostsNothing)
