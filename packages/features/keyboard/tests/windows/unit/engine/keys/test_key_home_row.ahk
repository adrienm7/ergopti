; tests/unit/keyboard/engine/keys/test_key_home_row.ahk

; ==============================================================================
; MODULE: The Hotkeys Of The Home Row
; DESCRIPTION:
; Created once, at the boot, and only when the home row is on; turned on later
; it asks for a reload. Setups and traces: fixtures/keyboard/key_file_world.ahk
; and key_world_home_row.ahk. The cases of a test follow one another in one run
; of the driver.
; ==============================================================================

#Requires AutoHotkey v2.0

_KHR_Boot() {
	Cases := [
		["the boot with the home row off", "", "create,reload?", "created(none) no_reload"],
		["turned on since", "on=home", "reload?", "reload"],
		["a letter before its hotkeys", "on=home", "SC021", "native"],
		["the boot with the home row on", "on=home", "create,reload?", "created(all) no_reload"],
		["the boot again", "on=home", "create", "created(none)"],
		["turned off since", "", "reload?", "no_reload"],
		["a letter with the home row off", "", "SC021,SC021 up", "native native"],
		["its release", "on=home", "SC021 up", "home(*$SC021 up)"]]
	for Chord in ["", "+", "^", "^+", "!", "!+", "#", "#+"]
		Cases.Push(["a letter under « " . Chord . " »", "on=home", Chord . "SC021", "home(" . Chord . "$SC021)"])
	Cases.Push(["a letter under any other chord", "on=home", "^!SC021", "home(*$SC021)"])
	KeyFileExpect("HomeRowKeysNeedReload", Cases, "key_world_home_row.ahk")
}
Test("home row: its hotkeys are created once, only when it is on, or a reload is asked (keyboard-windows)", _KHR_Boot)

; The typing keys of the tap-holds wait behind a letter too, from the start.
_KHR_TypingKeys() => KeyFileExpect("HomeRowKeysNeedReload", [
	["Escape", "on=home", "SC001,SC001 up", "home($SC001) home(*$SC001 up)"],
	["Escape with the home row off", "", "SC001", "native"]
], "key_world_home_row.ahk")
Test("home row: a typing key has its hotkeys before the boot creates the others (keyboard-windows)", _KHR_TypingKeys)
