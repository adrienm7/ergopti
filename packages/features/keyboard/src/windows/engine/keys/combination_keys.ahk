; keyboard/engine/keys/combination_keys.ahk

; ==============================================================================
; MODULE: Tap-Holds — The Second Key Of A Key Combination
; DESCRIPTION:
; The hotkeys of « Combinaisons de touches »: every tap-hold key, each
; eligible only while a pair that ends on it is being pressed
; (KeyCombinationOwnsHotkey, in keyboard/engine/keys/combinations.ahk, which holds the
; logic and the rationale; kept apart so the test suites include that logic
; without hooking the keyboard).
;
; FEATURES & RATIONALE:
; 1. Created before those of every key file, of a rolled typing key and of the
;    navigation layer (the entry script's order): the earliest-created eligible
;    variant of a hotkey fires, so a pair wins over the second key's own
;    tap-hold, the layout emulation and the layer, and only while its first key is held.
; 2. One criterion and one handler for every key: both read the key from the
;    name of the hotkey AutoHotkey is asking about (A_ThisHotkey), its scan
;    code.
; 3. A typing key (Escape, Tab, Space, Enter, Backspace, Delete) is declared
;    bare, under any modifier (*) and under every chord of Ctrl, Alt, Shift
;    and Win: an exact chord beats the wildcard, and the first key of a pair
;    often holds a modifier.
; 4. A modifier key is declared bare and under any modifier: every hotkey the
;    driver binds on those keys is one of the two.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ The pair hotkeys =======
; ===================================
; ===================================

; Whether the pair hotkeys below exist: KeyCombinationSyncHotkeys
; switches them, by the criterion text, only where they do.
KeyCombinationHotkeysDeclared(Now := false) {
	static Declared := false
	return Declared := Declared || Now
}

; Cold until Features is published after Bundle_Init: no pair exists before it,
; and a key pressed during the extraction must not reach the chord owners.
_CombinationKeysOnThePairHotkeys(ThisHotkey) {
	KeyCombinationFireHotkey()
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
CombinationKeysHotkeys() {
	Keys := CreatedHotkeys(KeyCombinationTakesHotkey)
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC001", "SC001", "^SC001", "!SC001", "^!SC001", "+SC001", "^+SC001", "!+SC001", "^!+SC001", "#SC001",
		"^#SC001", "!#SC001", "^!#SC001", "+#SC001", "^+#SC001", "!+#SC001", "^!+#SC001", "*SC00F", "SC00F",
		"^SC00F", "!SC00F", "^!SC00F", "+SC00F", "^+SC00F", "!+SC00F", "^!+SC00F", "#SC00F", "^#SC00F", "!#SC00F",
		"^!#SC00F", "+#SC00F", "^+#SC00F", "!+#SC00F", "^!+#SC00F", "*SC039", "SC039", "^SC039", "!SC039", "^!SC039",
		"+SC039", "^+SC039", "!+SC039", "^!+SC039", "#SC039", "^#SC039", "!#SC039", "^!#SC039", "+#SC039",
		"^+#SC039", "!+#SC039", "^!+#SC039", "*SC01C", "SC01C", "^SC01C", "!SC01C", "^!SC01C", "+SC01C", "^+SC01C",
		"!+SC01C", "^!+SC01C", "#SC01C", "^#SC01C", "!#SC01C", "^!#SC01C", "+#SC01C", "^+#SC01C", "!+#SC01C",
		"^!+#SC01C", "*SC00E", "SC00E", "^SC00E", "!SC00E", "^!SC00E", "+SC00E", "^+SC00E", "!+SC00E", "^!+SC00E",
		"#SC00E", "^#SC00E", "!#SC00E", "^!#SC00E", "+#SC00E", "^+#SC00E", "!+#SC00E", "^!+#SC00E", "*SC153",
		"SC153", "^SC153", "!SC153", "^!SC153", "+SC153", "^+SC153", "!+SC153", "^!+SC153", "#SC153", "^#SC153",
		"!#SC153", "^!#SC153", "+#SC153", "^+#SC153", "!+#SC153", "^!+#SC153", "*SC03A", "SC03A", "*SC02A", "SC02A",
		"*SC01D", "SC01D", "*SC15B", "SC15B", "*SC038", "SC038", "*SC138", "SC138", "*SC11D", "SC11D", "*SC036",
		"SC036"
	]
		Keys.Create(Name, _CombinationKeysOnThePairHotkeys)
	; A custom combination outranks standalone SC138 variants. Keep these after
	; the ordinary pair block (whose exact catalogue coverage remains unchanged)
	; and before altgr.ahk's custom variants through remap.ahk's include order.
	; The ~ prefix preserves real LCtrl's own key-down owner. A native AltGr pair
	; also passes RAlt through; its effect owner sends only additional members.
	Keys := CreatedHotkeys((ThisHotkey) => not LayerEnabled and KeyCombinationOwnsAltGrSuffix(false))
	Keys.Create("~SC01D & SC138", (ThisHotkey) => KeyCombinationFireAltGrSuffix(false))
	Keys := CreatedHotkeys((ThisHotkey) => not LayerEnabled and KeyCombinationOwnsAltGrSuffix(true))
	Keys.Create("~SC01D & ~SC138", (ThisHotkey) => KeyCombinationFireAltGrSuffix(true))
	KeyCombinationHotkeysDeclared(true)
	KeyCombinationSyncHotkeys()
}
