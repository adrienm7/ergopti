; tests/unit/keyboard/engine/tap_hold/test_roll_keys_hotkeys.ahk

; ==============================================================================
; MODULE: The hotkeys that hold keys back while a typing key is undecided
; DESCRIPTION:
; The suite never includes roll_keys.ahk, which would hook its keyboard. A child
; script does (fixtures/platform_child_roll_keys.ahk), with hotkeys of its own
; created later, as the layout emulation's are, and keys are struck through it.
; ==============================================================================

#Requires AutoHotkey v2.0

_THRO_UndecidedKeysWait() {
	Lines := []
	for Name in ["SC010", "SC035", "SC056", "SC001", "SC039", "SC153"]
		Lines.Push("roll " . Name, "roll +" . Name)
	PlatformChildExpect("roll_keys.ahk", "undecided", Lines*)
}
Test("tap-hold roll hotkeys: letters, Escape, Space and Delete wait before any later hotkey sees them", _THRO_UndecidedKeysWait)

_THRO_CtrlLettersWaitAlone() {
	PlatformChildExpect("roll_keys.ahk", "ctrl", "roll ^SC010", "roll ^+SC010", "later *SC039", "later *SC039")
}
Test("tap-hold roll hotkeys: a Ctrl shortcut waits, Ctrl+Space is itself at once (macro-ctrl-shift-v)", _THRO_CtrlLettersWaitAlone)

_THRO_RollStandsDown() {
	PlatformChildExpect("roll_keys.ahk", "stands_down",
		"later *SC010", "later *SC039",
		"later *SC010", "later *SC039",
		"roll SC010", "later *SC039")
}
Test("tap-hold roll hotkeys: nothing waits once decided or under the layer, nor Space under the Kana AltGr", _THRO_RollStandsDown)
