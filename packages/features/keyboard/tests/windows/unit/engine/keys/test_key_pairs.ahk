; tests/unit/keyboard/engine/keys/test_key_pairs.ahk

; ==============================================================================
; MODULE: The Second Key Of A Combination, As It Is Pressed
; DESCRIPTION:
; Every tap-hold key goes to the pair being pressed, under every chord for a
; typing key, and to nobody otherwise. Setups and traces:
; fixtures/keyboard/key_file_world.ahk and key_world_pair.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KPA_Pairs() {
	Cases := [["before the settings are read", "on=pair", "SC001", "native"],
		["once they are", "on=pair", "boot,SC001", "boot pair"]]
	for Code in ["SC001", "SC00F", "SC039", "SC01C", "SC00E", "SC153"] {
		Cases.Push(["no pair is pressed", "", Code, "native"])
		for Chord in ["", "^", "!", "^!", "+", "^+", "!+", "^!+", "#", "^#", "!#", "^!#", "+#", "^+#", "!+#", "^!+#"]
			Cases.Push(["typing key « " . Chord . Code . " »", "on=pair", Chord . Code, "pair"])
	}
	for Code in ["SC03A", "SC02A", "SC01D", "SC15B", "SC038", "SC138", "SC11D", "SC036"]
		Cases.Push(["no pair is pressed", "", Code, "native"],
			["modifier key " . Code, "on=pair", Code, "pair"], ["held modifier and " . Code, "on=pair", "+" . Code, "pair"])
	KeyFileExpect("KeyCombinationHotkeysDeclared", Cases, "key_world_pair.ahk")
}
Test("key combinations: a pair takes its second key under every chord, and only then (keyboard-windows)", _KPA_Pairs)

; The Left Ctrl a layout's AltGr brings always reaches the system, and a native
; AltGr reaches it too.
_KPA_AltGr() => KeyFileExpect("KeyCombinationHotkeysDeclared", [
	["no pair on AltGr", "", "SC01D & SC138", "native"],
	["a pair on AltGr", "on=suffix", "SC01D & SC138", "~& suffix"],
	["a pair on a native AltGr", "on=native_suffix", "SC01D & SC138", "~&~ native_suffix"],
	["a pair on AltGr with the layer on", "on=suffix,layer", "SC01D & SC138", "native"],
	["a pair on a native AltGr with the layer on", "on=native_suffix,layer", "SC01D & SC138", "native"]
], "key_world_pair.ahk")
Test("key combinations: a pair on AltGr keeps what the system must see (keyboard-windows)", _KPA_AltGr)
