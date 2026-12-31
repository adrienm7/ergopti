; shortcuts/engine/tap_keys.ahk

; ==============================================================================
; MODULE: Number-Row Tap Key Hotkeys
; DESCRIPTION:
; The hotkeys of the three number-row tap keys; their logic, their
; assignments and their labels are keyboard/engine/tap_keys.ahk.
;
; FEATURES & RATIONALE:
; 1. Created before those of layouts/engine/layout.ahk. AutoHotkey fires the
;    earliest-created eligible #HotIf variant of a hotkey, and the digit-row
;    emulation declares SC029, SC00C and SC00D too: created later, a tap key
;    would never win over it. A #HotIf that answers false hands the key to the
;    emulation, or to the OS.
; 2. No * and no ~: SC029:: fires only with no modifier held, which is exactly
;    "a plain tap" (Shift, Ctrl, Alt, Win and AltGr, which is Ctrl+Alt, all fall
;    through), and it swallows the key. The predicate separately excludes a
;    held Kana AltGr, whose ordinary virtual key AHK does not count as a modifier.
; ==============================================================================

#Requires AutoHotkey v2.0

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
TapKeysHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapKeyShouldFire("number_row_left"))
	Keys.Create("SC029", (ThisHotkey) => TapKeyFire("number_row_left"))
	Keys := CreatedHotkeys((ThisHotkey) => TapKeyShouldFire("number_row_right_1"))
	Keys.Create("SC00C", (ThisHotkey) => TapKeyFire("number_row_right_1"))
	Keys := CreatedHotkeys((ThisHotkey) => TapKeyShouldFire("number_row_right_2"))
	Keys.Create("SC00D", (ThisHotkey) => TapKeyFire("number_row_right_2"))
}
