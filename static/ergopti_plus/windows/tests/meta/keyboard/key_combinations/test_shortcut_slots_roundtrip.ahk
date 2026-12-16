; tests/meta/keyboard/key_combinations/test_shortcut_slots_roundtrip.ahk

; ==============================================================================
; MODULE: Keyboard Shortcut Slot Round-Trip
; DESCRIPTION:
; A keyboard shortcut the user adds must survive the reload that saves it.
;
; SetKeyboardShortcutAction persists the chosen slot to config.toml and then
; calls Reload. ReadKeyboardShortcutsConfig iterated only the fifteen shipped
; KEYBOARD_SHORTCUT_DEFAULTS, while the slot picker offers every modifier chord
; in GESTURE_ACTIONS — on the order of six hundred. So a slot like meta_b was
; written to disk and then never read back: absent from
; KeyboardShortcutAssignments, no hotkey registered by the boot loop, and gone
; from the menu, which builds from the same Map.
;
; The value stayed in config.toml, so nothing looked lost. The addition simply
; appeared not to have taken.
;
; FEATURES & RATIONALE:
; 1. Encodes the ROOT CAUSE — the read must cover PERSISTED slots, not just the
;    shipped ones — rather than naming meta_b or any particular chord.
; (The clear-path twin this file once pinned is gone, and so is the global
; « tout désactiver » row whose bulk flip it guarded.)
;
; SCOPE: the real reader, over a persisted section holding a slot the
; shipped defaults do not name.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ The read covers persisted slots =======
; ==================================================
; ==================================================

_KSSR_ReadCoversPersistedSlots() {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, _IniCache, GESTURE_ACTIONS
	OldAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	OldCache := IsSet(_IniCache) ? _IniCache : unset
	OldActions := GESTURE_ACTIONS
	try {
		GESTURE_ACTIONS := GESTURE_ACTIONS.Clone()
		GESTURE_ACTIONS["copy"] := { Fn: (*) => 0 }
		GESTURE_ACTIONS["paste"] := { Fn: (*) => 0 }
		KEYBOARD_SHORTCUT_DEFAULTS := Map("meta_d", "paste", "meta_e", "paste")
		KeyboardShortcutAssignments := Map()
		; meta_b is a slot the user added; meta_d overrides a shipped default and
		; meta_e is left to its shipped action.
		_IniCache := Map(ConfigKey.SHORTCUTS_KEYBOARD, Map("meta_b", "copy", "meta_d", "copy"))
		ReadKeyboardShortcutsConfig()
		AssertEqual("copy", KeyboardShortcutAssignments.Get("meta_b", ""),
			"a slot the user added must be read back — reading only KEYBOARD_SHORTCUT_DEFAULTS silently drops it on the very reload that was meant to save it")
		AssertEqual("copy", KeyboardShortcutAssignments.Get("meta_d", ""),
			"a persisted value must override its shipped default")
		AssertEqual("paste", KeyboardShortcutAssignments.Get("meta_e", ""),
			"the shipped defaults must still seed a slot the user never touched")
	} finally {
		KeyboardShortcutAssignments := IsSet(OldAssignments) ? OldAssignments : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(OldDefaults) ? OldDefaults : unset
		_IniCache := IsSet(OldCache) ? OldCache : unset
		GESTURE_ACTIONS := OldActions
	}
}
Test("meta shortcuts: the keyboard read covers persisted slots, not just defaults",
	_KSSR_ReadCoversPersistedSlots)
