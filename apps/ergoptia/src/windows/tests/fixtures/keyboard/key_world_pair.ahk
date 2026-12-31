; tests/fixtures/keyboard/key_world_pair.ahk

; ==============================================================================
; MODULE: The Owner Of The Key Combinations
; DESCRIPTION:
; Added to key_file_world.ahk for the hotkeys of combination_keys.ahk.
;
; SETUP: on=pair            a pair that ends on the key is being pressed
;        on=suffix          a pair on AltGr takes it; native_suffix: a native AltGr
; PRESSES: « boot » publishes the settings, which stay so for the next cases.
; ==============================================================================

#Requires AutoHotkey v2.0

KeyFileVariant("boot", KeyFileAlways, KeyBoot)
KeyBoot(*) {
	global Features := Map()
	KeyNote("boot")
}

KeyCombinationOwnsHotkey() => KeyListed("on", "pair")
KeyCombinationFireHotkey() => KeyNote(KeyCombinationHotkeysDeclared() ? "pair" : "undeclared_pair")
KeyCombinationOwnsAltGrSuffix(Native) => KeyListed("on", Native ? "native_suffix" : "suffix")
KeyCombinationFireAltGrSuffix(Native) => KeyNote(Native ? "native_suffix" : "suffix")
KeyCombinationSyncHotkeys() => 0
KeyCombinationTakesHotkey(*) => IsSet(Features) && KeyCombinationOwnsHotkey()
