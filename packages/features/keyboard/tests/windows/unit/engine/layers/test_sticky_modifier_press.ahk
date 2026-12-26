; packages/features/keyboard/tests/windows/unit/engine/layers/test_sticky_modifier_press.ahk

; ==============================================================================
; MODULE: Sticky Modifier Press Tests
; DESCRIPTION:
; A sticky action adds its modifiers to the next key, once, and lets go of
; everything whatever ends the wait. The capture, the AltGr owner and the sender
; are recorded in a child process (fixtures/platform_child_sticky_modifier.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/platform_child.ahk

global _SMP_CAPTURE := "capture L0 T2", _SMP_START := "start sticky-modifier 1 on any key 1"

_SMP_Expect(Scenario, Presses*) {
	Lines := []
	for Press in Presses
		Lines.Push(Press*)
	PlatformChildExpect("sticky_modifier.ahk", Scenario, Lines*)
}

_SMP_NextKeyTakesTheModifier() {
	global _SMP_CAPTURE, _SMP_START
	Pressed := [_SMP_CAPTURE, _SMP_START, "wait", "stop 7", "press F6 Ctrl"]
	_SMP_Expect("plain", [Pressed*], ["answer 1"], [Pressed*], ["answer 0"], ["answer 0"])
}
Test("sticky modifier: the next key is pressed with it, a refused press says so, a pause captures nothing",
	_SMP_NextKeyTakesTheModifier)

_SMP_NothingIsPressedWithoutAKey() {
	global _SMP_CAPTURE, _SMP_START
	Waited := [_SMP_CAPTURE, _SMP_START, "wait", "stop 7", "answer 0"]
	_SMP_Expect("refusals", [_SMP_CAPTURE, _SMP_START, "answer 0"], Waited, Waited, Waited)
}
Test("sticky modifier: a refused capture, a time limit, an unsettled stop or a pause press nothing",
	_SMP_NothingIsPressedWithoutAKey)

_SMP_CapturedModifiersFollow() {
	global _SMP_CAPTURE, _SMP_START
	Presses := []
	for Keys in ["Ctrl", "Ctrl Shift", "Shift Alt Win Ctrl", "Ctrl Alt Shift Win"]
		Presses.Push([_SMP_CAPTURE, _SMP_START, "wait", "stop 7", "press F6 " . Keys, "answer 1"])
	_SMP_Expect("captured", Presses*)
}
Test("sticky modifier: a modifier held with the key goes with it, each one once", _SMP_CapturedModifiersFollow)

_SMP_LayoutsOwnAltGr() {
	global _SMP_CAPTURE, _SMP_START
	Presses := []
	for Keys in ["Ctrl", "Ctrl AltGr", "AltGr", "Ctrl AltGr", "AltGr Ctrl"]
		Presses.Push([_SMP_CAPTURE, "own AltGr SC138 vk15", _SMP_START, "wait", "settle 7", "stop 7",
			"release AltGr", "replay SC138 vk15", "press F6 " . Keys, "answer 1"])
	_SMP_Expect("altgr", Presses*)
}
Test("sticky modifier: a released AltGr of the layout is added once, unless the action holds it", _SMP_LayoutsOwnAltGr)

_SMP_LayoutsOwnAltGrIsReleased() {
	global _SMP_CAPTURE, _SMP_START
	Own := "own AltGr SC138 vk15"
	_SMP_Expect("altgr_refusals", [_SMP_CAPTURE, Own, "answer 0"],
		[_SMP_CAPTURE, Own, _SMP_START, "release AltGr", "answer 0"],
		[_SMP_CAPTURE, Own, _SMP_START, "wait", "stop 7", "release AltGr", "answer 0"],
		[_SMP_CAPTURE, Own, _SMP_START, "wait", "settle 7", "stop 7", "release AltGr", "answer 0"],
		[_SMP_CAPTURE, Own, _SMP_START, "wait", "settle 7", "stop 7", "release AltGr", "replay SC138 vk15", "answer 0"])
}
Test("sticky modifier: every refusal releases the layout's AltGr and presses nothing", _SMP_LayoutsOwnAltGrIsReleased)

_SMP_UnknownModifier() {
	Refused := ""
	try
		StickyModifierNames("sticky_fn")
	catch ValueError as Err
		Refused := Err.What . ": " . Err.Message . " " . Err.Extra
	AssertEqual("StickyModifierNames: Unknown sticky modifier. sticky_fn", Refused)
}
Test("sticky modifier: an unknown modifier is refused with the action's id", _SMP_UnknownModifier)
