; tests/fixtures/keyboard/key_world_home_row.ahk

; ==============================================================================
; MODULE: What Creates The Hotkeys Of The Home Row
; DESCRIPTION:
; Added to key_file_world.ahk for home_row_keys.ahk: the Hotkey command of a
; child script that hooks nothing. A hotkey it is given can be pressed like a
; static one.
;
; SETUP: on=home            the home row is on
; PRESSES: « create » is the boot, « reload? » the question the setting asks.
; ==============================================================================

#Requires AutoHotkey v2.0

global KeyCriterion := KeyFileAlways

KeyFileVariant("create", KeyFileAlways, KeyCreate)
KeyFileVariant("reload?", KeyFileAlways, (*) => KeyNote(HomeRowKeysNeedReload() ? "reload" : "no_reload"))
KeyCreate(*) {
	Before := KeyFileVariants.Length
	HomeRowKeysCreate()
	Count := KeyFileVariants.Length - Before
	All := HomeRowDynamicKeys().Length * (HomeRowHotkeyChords().Length + 1)
	KeyNote("created(" . (Count == 0 ? "none" : Count == All ? "all" : Count) . ")")
	if (KeyCriterion != KeyFileAlways)
		KeyTrace("criterion_left")
}

HotIf(Criterion := KeyFileAlways) {
	global KeyCriterion := Criterion
}
; At any other input level the letters would hear their own replay.
Hotkey(Name, Action, Options := "") {
	if (Options != "I4")
		throw Error("a home row hotkey above the replay is wanted, not <" . Options . ">")
	KeyFileVariant(Name, KeyCriterion, Action)
}

HomeRowIsOn() => KeyListed("on", "home")
HomeRowTakes(HotkeyName) => KeyListed("on", "home")
HomeRowKey(HotkeyName) => KeyNote("home(" . HotkeyName . ")")
