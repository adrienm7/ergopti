; tests/unit/settings/engine/migration/rules/test_migrate_chord_moves.ahk

; ==============================================================================
; MODULE: Config Migration Chord Moves
; DESCRIPTION:
; A shortcut stored as a chord table becomes a slot of the action map. The
; user's shortcut survives only when the shared catalogue names it exactly, so
; each unknown, repeated or occupied part must leave the old value where it is.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Catalogue =======
; ============================
; ============================

; A small catalogue with an alias of each kind the shipped one uses.
_MCM_Catalogue() {
	Modifier := (Id, Alias) => Map("id", Id, "hammerspoon", Alias)
	Group := (Prefix, Modifiers*) => Map("prefix", Prefix, "modifiers", Modifiers)
	return Map(
		"platforms", Map("macos", Map(
			"modifiers", [Modifier("cmd", "command"), Modifier("option", "alt"), Modifier("ctrl", "control")],
			; The last group repeats a modifier: a chord with an unknown or a repeated
			; one would fall into it if it were not refused first.
			"shortcut_groups", [Group("cmd_", "cmd"), Group("cmd_option_", "cmd", "option"),
				Group("ctrl_option_", "ctrl", "option"), Group("twice_", "cmd", "cmd")])),
		"keys", [Map("id", "a"), Map("id", "comma", "chord_key", ","), Map("id", "enter", "macos_key", "return")])
}

_MCM_Chord(Key, Modifiers*) {
	return Map("mods", Modifiers, "key", Key)
}

_MCM_Slots() {
	Slot(Value) => _ConfigMigrateChordActionSlot(Value, _MCM_Catalogue(), "macos")
	OtherCase := Map()
	OtherCase.CaseSense := "Off"
	OtherCase["Mods"] := ["cmd"], OtherCase["key"] := "a"
	for Row in [
		["cmd_a", _MCM_Chord("a", "cmd")],
		["cmd_a", _MCM_Chord("A", "Command")],
		["cmd_option_comma", _MCM_Chord(",", "alt", "cmd")],
		["cmd_option_comma", _MCM_Chord("comma", "command", "option")],
		["ctrl_option_enter", _MCM_Chord("Return", "option", "control")],
		["cmd_enter", _MCM_Chord("enter", "cmd")],
		["", _MCM_Chord("z", "cmd")],
		["", _MCM_Chord("a", "option")],
		["", _MCM_Chord("a")],
		["", _MCM_Chord("a", "hyper")],
		["", _MCM_Chord("a", "cmd", "hyper")],
		["", _MCM_Chord("a", "cmd", "command")],
		["", _MCM_Chord("a", ["cmd"])],
		["", 5],
		["", "cmd a"],
		["", Map("mods", ["cmd"])],
		["", Map("mods", ["cmd"], "other", "a")],
		["", Map("key", "a", "other", "cmd")],
		["", Map("mods", "cmd", "key", "a")],
		["", Map("mods", ["cmd"], "key", 5)],
		["", Map("mods", ["cmd"], "key", "a", "label", "x")],
		["", OtherCase]
	]
		AssertEqual(Row[1], Slot(Row[2]), "chord row " . A_Index)
}
Test("config migrate chord: only an exact known chord names a slot (config-migrate-chord-slot)", _MCM_Slots)





; ==========================
; ==========================
; ======= 2/ Handoff =======
; ==========================
; ==========================

_MCM_Context() {
	return Map("modifier_chords", _MCM_Catalogue(),
		"assignable_actions", Map("run", true, "none", true, "other", true, "retired", false))
}

; The model after the handoff of [shortcuts] toggle to the slots of [keys].
_MCM_Moved(Model, Pairs*) {
	Op := Map("op", "move_chord_action", "section", "shortcuts", "key", "toggle", "to_section", "keys",
		"action", "run", "conditional_key", "ctrl_option_a", "disabled_action", "none", "platform", "macos")
	loop Pairs.Length // 2
		Op[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	return _CMM_Apply(Model, Op, _MCM_Context())
}

_MCM_Handoffs() {
	Chord := () => _MCM_Chord("a", "cmd")
	Off := () => TOML_Bool(false)
	; [the model left, the model given]
	for Row in [
		["{keys={cmd_a='run',ctrl_option_a='none'}}", Map("shortcuts", Map("toggle", Chord()))],
		["{keys={cmd_a='run',ctrl_option_a='none'},shortcuts={keep=1}}",
			Map("shortcuts", Map("toggle", Chord(), "keep", 1))],
		["{keys={cmd_a='run',ctrl_option_a='none'},shortcuts={keep=1}}",
			Map("shortcuts", Map("keep", 1), "shortcuts.toggle", Chord())],
		["{keys={cmd_a='run',ctrl_option_a='none'}}", Map("shortcuts.toggle", Chord())],
		["{keys={ctrl_option_a='none'}}", Map("shortcuts", Map("toggle", Off()))],
		["{keys={='kept',ctrl_option_a='none'}}", Map("shortcuts", Map("toggle", Off()), "keys", Map("", "kept"))],
		["{keys={cmd_a='other',ctrl_option_a='other'}}",
			Map("shortcuts", Map("toggle", Chord()), "keys", Map("cmd_a", "other", "ctrl_option_a", "other"))]
	]
		AssertEqual(Row[1], _MCM_Moved(Row[2]), "handoff row " . A_Index)
}
Test("config migrate chord: a known chord moves to its slot once (config-migrate-chord-handoff)", _MCM_Handoffs)

_MCM_KeptInPlace() {
	Chord := () => _MCM_Chord("a", "cmd")
	Given(Source, Destination := 0, Section := "keys") {
		Model := Map("shortcuts", Map("toggle", Source))
		if Destination is Map
			Model[Section] := Destination
		return Model
	}
	for Model in [Map(), Map("shortcuts", Map("keep", 1)), Map("shortcuts.toggle.sub", Map("x", 1)),
		Map("shortcuts.toggle", Chord(), "shortcuts.toggle.sub", Map("x", 1)),
		Given(TOML_Bool(true)), Given("cmd a"), Given(_MCM_Chord("z", "cmd")), Given(_MCM_Chord("a", "ctrl", "alt")),
		Given(Chord(), Map("ctrl_option_a", "future")), Given(Chord(), Map("ctrl_option_a", "retired")),
		Given(Chord(), Map("cmd_a", "future")), Given(Chord(), Map("cmd_a", 5)),
		Given(TOML_Bool(false), Map("ctrl_option_a", "future")),
		Given(Chord(), Map("x", 1), "keys.cmd_a"), Given(TOML_Bool(false), Map("x", 1), "keys.ctrl_option_a")] {
		Before := _CMM_Text(Model)
		AssertEqual(Before, _MCM_Moved(Model), "kept row " . A_Index)
	}
}
Test("config migrate chord: an unknown or occupied chord keeps the old value (config-migrate-chord-kept)",
	_MCM_KeptInPlace)

_MCM_MissingContext() {
	Missing := "config_migrate: missing chord action context"
	Unknown := "config_migrate: migration action is absent from the action catalogue"
	Without(Field, Owner := 0) {
		Context := _MCM_Context()
		(Owner ? Context[Owner] : Context).Delete(Field)
		return Context
	}
	Said(Context) {
		Model := Map("shortcuts", Map("toggle", TOML_Bool(false)))
		try _ConfigMigrateMoveChordAction(Model, Map("section", "shortcuts", "key", "toggle", "to_section", "keys",
			"action", "run", "conditional_key", "c", "disabled_action", "none", "platform", "macos"), Context)
		catch as Err {
			AssertEqual("{shortcuts={toggle=false}}", _CMM_Text(Model), "a refusal moves nothing")
			return Err.Message
		}
		return "moved"
	}
	OtherPlatform := _MCM_Context()
	OtherPlatform["modifier_chords"]["platforms"] := Map("windows", Map())
	for Row in [["moved", _MCM_Context()], [Missing, 0], [Missing, Map()], [Missing, Without("modifier_chords")],
		[Missing, Without("assignable_actions")], [Missing, Without("keys", "modifier_chords")],
		[Missing, Without("platforms", "modifier_chords")], [Missing, OtherPlatform],
		[Unknown, Without("run", "assignable_actions")], [Unknown, Without("none", "assignable_actions")]]
		AssertEqual(Row[1], Said(Row[2]), "context row " . A_Index)
}
Test("config migrate chord: an incomplete catalogue refuses before anything moves (config-migrate-chord-missing)",
	_MCM_MissingContext)
