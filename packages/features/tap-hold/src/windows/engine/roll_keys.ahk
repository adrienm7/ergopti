; tap_hold/engine/roll_keys.ahk

; ==============================================================================
; MODULE: Tap-Holds — The Keys Struck While A Typing Key Is Undecided
; DESCRIPTION:
; The hotkeys that make a key wait while a typing key is neither a tap
; nor a hold yet (roll.ahk holds the logic and the rationale). They
; are eligible only during that wait, and are created before every key file's
; own hotkeys and before the emulation: the earliest-created eligible
; variant of a hotkey fires. Like every hotkey of a tap-hold key, they stand
; down while another key holds the navigation layer: the layer owns its keys.
;
; FEATURES & RATIONALE:
; 1. A character key is declared bare, under any modifier (*), under Shift
;    alone, under Ctrl and under Ctrl+Shift: an exact chord beats the wildcard,
;    and the emulation declares its Shift layer and its shortcut chords
;    (LAYOUT_REMAP_CHORD_PREFIXES) by exact chord. Without the Ctrl chords a
;    keyboard macro's Ctrl+V struck under Space held as Shift was pasted at
;    once, before the Space was decided, and never under its Shift
;    (macro-ctrl-shift-v). The Alt chords stay the emulation's at once.
; 2. Escape, Backspace, Tab, Enter, Space and Delete are declared bare and
;    under Shift only, and not under the Kana AltGr: under a held modifier
;    they are the key itself on every driver (Ctrl+Tab, Alt+Tab), at once.
; 3. The modifier keys are not here: a modifier struck during the wait types
;    nothing, and the keys after it find their own hotkeys.
; 4. Neither are the arrows and the other navigation keys: they wait for a tap
;    dance only (keyboard/adapters/tap_dance_keys.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The character keys =======
; =====================================
; =====================================

_RollKeysOnTheCharacterKeys(ThisHotkey) {
	TapHoldRollOtherKey(ThisHotkey)
}





; =============================================================
; =============================================================
; ======= 2/ The keys that stay native under a modifier =======
; =============================================================
; =============================================================

_RollKeysOnTheKeysThatStayNativeUnderAModifier(ThisHotkey) {
	TapHoldRollOtherKey(ThisHotkey)
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
RollKeysHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldRollUndecided() and not LayerEnabled)
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC002", "SC002", "+SC002", "^SC002", "^+SC002", "*SC003", "SC003", "+SC003", "^SC003", "^+SC003", "*SC004",
		"SC004", "+SC004", "^SC004", "^+SC004", "*SC005", "SC005", "+SC005", "^SC005", "^+SC005", "*SC006", "SC006",
		"+SC006", "^SC006", "^+SC006", "*SC007", "SC007", "+SC007", "^SC007", "^+SC007", "*SC008", "SC008", "+SC008",
		"^SC008", "^+SC008", "*SC009", "SC009", "+SC009", "^SC009", "^+SC009", "*SC00A", "SC00A", "+SC00A", "^SC00A",
		"^+SC00A", "*SC00B", "SC00B", "+SC00B", "^SC00B", "^+SC00B", "*SC00C", "SC00C", "+SC00C", "^SC00C",
		"^+SC00C", "*SC00D", "SC00D", "+SC00D", "^SC00D", "^+SC00D", "*SC010", "SC010", "+SC010", "^SC010",
		"^+SC010", "*SC011", "SC011", "+SC011", "^SC011", "^+SC011", "*SC012", "SC012", "+SC012", "^SC012",
		"^+SC012", "*SC013", "SC013", "+SC013", "^SC013", "^+SC013", "*SC014", "SC014", "+SC014", "^SC014",
		"^+SC014", "*SC015", "SC015", "+SC015", "^SC015", "^+SC015", "*SC016", "SC016", "+SC016", "^SC016",
		"^+SC016", "*SC017", "SC017", "+SC017", "^SC017", "^+SC017", "*SC018", "SC018", "+SC018", "^SC018",
		"^+SC018", "*SC019", "SC019", "+SC019", "^SC019", "^+SC019", "*SC01A", "SC01A", "+SC01A", "^SC01A",
		"^+SC01A", "*SC01B", "SC01B", "+SC01B", "^SC01B", "^+SC01B", "*SC01E", "SC01E", "+SC01E", "^SC01E",
		"^+SC01E", "*SC01F", "SC01F", "+SC01F", "^SC01F", "^+SC01F", "*SC020", "SC020", "+SC020", "^SC020",
		"^+SC020", "*SC021", "SC021", "+SC021", "^SC021", "^+SC021", "*SC022", "SC022", "+SC022", "^SC022",
		"^+SC022", "*SC023", "SC023", "+SC023", "^SC023", "^+SC023", "*SC024", "SC024", "+SC024", "^SC024",
		"^+SC024", "*SC025", "SC025", "+SC025", "^SC025", "^+SC025", "*SC026", "SC026", "+SC026", "^SC026",
		"^+SC026", "*SC027", "SC027", "+SC027", "^SC027", "^+SC027", "*SC028", "SC028", "+SC028", "^SC028",
		"^+SC028", "*SC029", "SC029", "+SC029", "^SC029", "^+SC029", "*SC02B", "SC02B", "+SC02B", "^SC02B",
		"^+SC02B", "*SC02C", "SC02C", "+SC02C", "^SC02C", "^+SC02C", "*SC02D", "SC02D", "+SC02D", "^SC02D",
		"^+SC02D", "*SC02E", "SC02E", "+SC02E", "^SC02E", "^+SC02E", "*SC02F", "SC02F", "+SC02F", "^SC02F",
		"^+SC02F", "*SC030", "SC030", "+SC030", "^SC030", "^+SC030", "*SC031", "SC031", "+SC031", "^SC031",
		"^+SC031", "*SC032", "SC032", "+SC032", "^SC032", "^+SC032", "*SC033", "SC033", "+SC033", "^SC033",
		"^+SC033", "*SC034", "SC034", "+SC034", "^SC034", "^+SC034", "*SC035", "SC035", "+SC035", "^SC035",
		"^+SC035", "*SC056", "SC056", "+SC056", "^SC056", "^+SC056"
	]
		Keys.Create(Name, _RollKeysOnTheCharacterKeys)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldRollUndecided() and not LayerEnabled and not TapHoldKanaAltGrHeld())
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"SC001", "+SC001", "SC00E", "+SC00E", "SC00F", "+SC00F", "SC01C", "+SC01C", "SC039", "+SC039", "SC153",
		"+SC153"
	]
		Keys.Create(Name, _RollKeysOnTheKeysThatStayNativeUnderAModifier)
}
