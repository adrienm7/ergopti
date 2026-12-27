; tests/unit/keyboard/engine/keys/test_key_tap_dance.ahk

; ==============================================================================
; MODULE: The Keys Of A Tap Dance, As They Are Pressed
; DESCRIPTION:
; Each key a dance is set on reports its own press and release, under a held
; modifier too, and a key without one stays itself. Setups and traces:
; fixtures/keyboard/key_file_world.ahk and key_world_dance.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KTD_Keys() {
	Cases := []
	for Id, Code in Map("escape", "SC001", "tab", "SC00F", "caps_lock", "SC03A", "left_shift", "SC02A", "left_ctrl", "SC01D",
		"win", "SC15B", "left_alt", "SC038", "space", "SC039", "right_ctrl", "SC11D", "context_menu", "SC15D",
		"right_shift", "SC036", "enter", "SC01C", "backspace", "SC00E", "delete", "SC153") {
		Trace := "dance_down(" . Id . ") dance_up(" . Id . ")"
		Cases.Push([Id . " without a dance", "", Code . "," . Code . " up", "native native"],
			[Id . " with a dance", "dance=" . Id, Code . "," . Code . " up", Trace],
			[Id . " with a dance under Ctrl", "dance=" . Id, "^" . Code . "," . Code . " up", Trace])
	}
	for Id, Code in Map("left_shift", "SC02A", "left_ctrl", "SC01D", "right_ctrl", "SC11D", "right_shift", "SC036")
		Cases.Push([Id . " that holds itself", "dance=" . Id . "~", Code . "," . Code . " up",
			"~ dance_down(" . Id . ") ~ dance_up(" . Id . ")"])
	KeyFileExpect("HomeRowKeysCreate/tap_dance_keys.ahk", Cases, "key_world_dance.ahk")
}
Test("tap dance: each key reports its own presses and releases (keyboard-windows)", _KTD_Keys)

_KTD_Navigation() {
	Cases := []
	for Code in ["SC147", "SC148", "SC149", "SC14B", "SC14D", "SC14F", "SC150", "SC151", "SC152"]
		Cases.Push([Code . " during a dance", "on=waiting", Code, "other(*" . Code . ")"],
			[Code . " on its own", "", Code, "native"],
			[Code . " during a dance with the layer on", "on=waiting,layer", Code, "native"])
	KeyFileExpect("HomeRowKeysCreate/tap_dance_keys.ahk", Cases, "key_world_dance.ahk")
}
Test("tap dance: a navigation key struck in a dance waits for it (keyboard-windows)", _KTD_Navigation)
