; keyboard/adapters/home_row_keys.ahk

; ==============================================================================
; MODULE: Home Row Modifiers — The Hotkeys
; DESCRIPTION:
; Declares the hotkeys of the home row modifiers at the input level that keeps their
; own replay from them. tap_hold/engine/home_row_input.ahk holds the logic; kept
; apart so the test suites include it without hooking the keyboard.
;
; FEATURES & RATIONALE:
; 1. AutoHotkey fires the earliest-created eligible variant, and a key struck while
;    a letter waits must wait behind it whatever else it does. The typing keys of
;    the tap-holds are static (_generated/home_row_hotkeys.ahk), included before
;    their own hotkeys; the others are created at boot before the layout emulation
;    creates its own, and only when the home row is on.
; 2. Off, no letter has a hotkey here and the boot creates none.
; 3. Turned on after the boot, the letters would come after the emulation's:
;    HomeRowKeysNeedReload says so, and the setting then takes a reload.
; ==============================================================================

#Requires AutoHotkey v2.0

; A hotkey fires for input of a send level above its own input level: at 4, a
; hand's key and not the replay, sent at TAPHOLD_ROLL_REPLAY_SEND_LEVEL.
#InputLevel 4
#Include %A_LineFile%\..\..\..\_generated\home_row_hotkeys.ahk
#InputLevel 2

; Whether the letters have their hotkeys, created once for the life of the driver.
_HomeRowKeysCreated(Now := false) {
	static Created := false
	if Now
		Created := true
	return Created
}

; Creates the letters' hotkeys when the home row is on. The boot calls it in the
; window where creating many is cheap (core/lifecycle/engine/boot_hotkey_window.ahk),
; before any other hotkey of a letter.
HomeRowKeysCreate() {
	if _HomeRowKeysCreated() || !HomeRowIsOn()
		return
	HotIf(HomeRowTakes)
	try {
		for Code in HomeRowDynamicKeys() {
			for Chord in HomeRowHotkeyChords()
				Hotkey(Chord . "$" . Code, HomeRowKey, "I4")
			Hotkey("*$" . Code . " up", HomeRowKey, "I4")
		}
	} finally HotIf()
	_HomeRowKeysCreated(true)
}

; Whether the home row was turned on since a boot that left it off.
HomeRowKeysNeedReload() => HomeRowIsOn() && !_HomeRowKeysCreated()
