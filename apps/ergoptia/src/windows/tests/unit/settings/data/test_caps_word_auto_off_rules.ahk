; tests/unit/settings/data/test_caps_word_auto_off_rules.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Rule Tests
; DESCRIPTION:
; What the pure rule answers apart from its listeners: why a stored setting is
; refused, when a delay has passed, which key, action, text or new contact ends
; CapsWord, and that a caller's mistake is refused by an error that names it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




global _TCWR_KINDS := ["navigation", "shortcut", "tap_action", "other_key", "deletion"]

; The stored settings, one of them replaced. On names the key kinds switched on.
_TCWR_Values(Name := "", Value := "", On*) {
	Kinds := Map()
	for Kind in _TCWR_KINDS
		Kinds[Kind] := 0
	for Kind in On
		Kinds[Kind] := 1
	Values := Map("idle_timeout_seconds", 5, "terminators", ["space", "enter"],
		"pointer", Map("left", 1, "motion", 0), "key_kinds", Kinds)
	if Name != ""
		Values[Name] := Value
	return Values
}

_TCWR_Policy(On*) {
	Policy := CapsWordAutoOffCompile(_TCWR_Values("", "", On*), ["left", "motion"], &Reason)
	Assert(Policy is Map, "the settings compile: " . Reason)
	return Policy
}

_TCWR_Without(Source, Name) {
	Copy := Source.Clone()
	Copy.Delete(Name)
	return Copy
}

_TCWR_With(Source, Name, Value) {
	Copy := Source.Clone()
	Copy[Name] := Value
	return Copy
}

_TCWR_RefusedSettings() {
	Good := _TCWR_Values(), Kinds := Good["key_kinds"], Pointer := Good["pointer"], Declared := ["left", "motion"]
	Rows := [
		["invalid_settings", "settings", Declared],
		["invalid_pointer_kinds", Good, "left"], ["invalid_pointer_kinds", Good, []],
		["invalid_pointer_kinds", Good, ["left", 5]], ["invalid_pointer_kinds", Good, ["left", ""]],
		["invalid_pointer_kinds", Good, ["left", "left"]],
		["invalid_idle_timeout", _TCWR_Without(Good, "idle_timeout_seconds"), Declared],
		["invalid_idle_timeout", _TCWR_Values("idle_timeout_seconds", -1), Declared],
		["invalid_idle_timeout", _TCWR_Values("idle_timeout_seconds", 0.0004997), Declared],
		["invalid_terminators", _TCWR_Without(Good, "terminators"), Declared],
		["invalid_terminators", _TCWR_Values("terminators", "space"), Declared],
		["unknown_terminator", _TCWR_Values("terminators", ["space", "nowhere"]), Declared],
		["unknown_terminator", _TCWR_Values("terminators", [5]), Declared],
		["duplicate_terminator", _TCWR_Values("terminators", ["space", "space"]), Declared],
		["invalid_pointer", _TCWR_Without(Good, "pointer"), Declared],
		["invalid_pointer", _TCWR_Values("pointer", _TCWR_Without(Pointer, "motion")), Declared],
		["invalid_pointer", _TCWR_Values("pointer", _TCWR_With(Pointer, "motion", 2)), Declared],
		["invalid_pointer", _TCWR_Values("pointer", _TCWR_With(Pointer, "motion", "1")), Declared],
		["unknown_pointer_kind", _TCWR_Values("pointer", _TCWR_With(Pointer, "nose", 1)), Declared],
		["invalid_key_kinds", _TCWR_Without(Good, "key_kinds"), Declared],
		["invalid_key_kinds", _TCWR_Values("key_kinds", _TCWR_Without(Kinds, "deletion")), Declared],
		["invalid_key_kinds", _TCWR_Values("key_kinds", _TCWR_With(Kinds, "deletion", "1")), Declared],
		["unknown_key_kind", _TCWR_Values("key_kinds", _TCWR_With(Kinds, "nose", 1)), Declared],
	]
	for Row in Rows {
		Reason := "kept from before"
		AssertEqual("", CapsWordAutoOffCompile(Row[2], Row[3], &Reason), "row " . A_Index . " is refused")
		AssertEqual(Row[1], Reason, "row " . A_Index)
	}
	Reason := "kept from before"
	AssertTrue(CapsWordAutoOffCompile(Good, Declared, &Reason) is Map)
	AssertEqual("", Reason, "accepted settings have no reason")
}
Test("capsword rules: a refused setting says which one and why", _TCWR_RefusedSettings)

_TCWR_CompiledPolicy() {
	Policy := _TCWR_Policy("shortcut")
	AssertEqual(5000, Policy["idle_ms"])
	AssertEqual(2, Policy["keys"].Count)
	AssertTrue(Policy["chars"].Has(" ") && !Policy["chars"].Has("`t"), "the characters of the checked delimiters")
	AssertEqual("1,0", Policy["pointer"]["left"] . "," . Policy["pointer"]["motion"])
	AssertEqual("1,0", Policy["key_kinds"]["shortcut"] . "," . Policy["key_kinds"]["deletion"])
	for Row in [[0, 0], [0.0005, 1], [0.3, 300], [3600, 3600000]]
		AssertEqual(Row[2], CapsWordAutoOffIdleDelayMs(CapsWordAutoOffCompile(
			_TCWR_Values("idle_timeout_seconds", Row[1]), ["left", "motion"])), Row[1] . " s")
	for Validate, Bad in Map(CapsWordAutoOffValidateIdleTimeout, "x", CapsWordAutoOffValidateTerminators, "x") {
		Reason := "kept"
		AssertFalse(Validate(Bad, &Reason))
		AssertTrue(Reason != "" && Reason != "kept", "the refusal is named")
	}
	for Validate, Good in Map(CapsWordAutoOffValidateIdleTimeout, 5, CapsWordAutoOffValidateTerminators, []) {
		Reason := "kept"
		AssertTrue(Validate(Good, &Reason))
		AssertEqual("", Reason, "an accepted value has no reason")
	}
}
Test("capsword rules: accepted settings become the policy they name", _TCWR_CompiledPolicy)

_TCWR_Delay() {
	Policy := _TCWR_Policy()
	AssertFalse(CapsWordAutoOffIdleExpired(Policy, 100, 5099))
	AssertTrue(CapsWordAutoOffIdleExpired(Policy, 100, 5100), "the delay itself is enough")
	AssertTrue(CapsWordAutoOffIdleExpired(Policy, 100.5, 5100.5))
	Never := CapsWordAutoOffCompile(_TCWR_Values("idle_timeout_seconds", 0), ["left", "motion"])
	AssertFalse(CapsWordAutoOffIdleExpired(Never, 0, 999999), "zero never ends it")
	Shortest := CapsWordAutoOffCompile(_TCWR_Values("idle_timeout_seconds", 0.001), ["left", "motion"])
	AssertTrue(CapsWordAutoOffIdleExpired(Shortest, 0, 1), "one millisecond is a delay")
	for Pair in [["1", 2], [1, "2"], [Map(), 2]]
		AssertRefused("ValueError", "CapsWord auto-off: IdleExpired needs two clock readings",
			CapsWordAutoOffIdleExpired.Bind(Policy, Pair[1], Pair[2]))
}
Test("capsword rules: the delay ends it once it has passed, zero never", _TCWR_Delay)

_TCWR_TextAndPointer() {
	Policy := _TCWR_Policy()
	for Row in [[" ", true], ["a", false], ["ab c", true], ["abc", false], ["", false], [5, false], [Map(), false], ["`t", false]]
		AssertEqual(Row[2], CapsWordAutoOffEndsOnText(Policy, Row[1]), "text " . A_Index)
	Dots := CapsWordAutoOffCompile(_TCWR_Values("terminators", ["period"]), ["left", "motion"])
	AssertTrue(CapsWordAutoOffEndsOnText(Dots, "1.5"))
	AssertFalse(CapsWordAutoOffEndsOnText(Dots, 1.5), "a number is no typed text")
	AssertTrue(CapsWordAutoOffEndsOnPointer(Policy, "left"))
	AssertFalse(CapsWordAutoOffEndsOnPointer(Policy, "motion"))
	AssertTrue(CapsWordAutoOffEndsOnKey(Policy, "space"))
	AssertFalse(CapsWordAutoOffEndsOnKey(Policy, "tab"))
	AssertFalse(CapsWordAutoOffIsTerminatorKey(5))
	for Kind in ["wheel", 5]
		AssertRefused("ValueError", "CapsWord auto-off: undeclared pointer kind " . Kind,
			CapsWordAutoOffEndsOnPointer.Bind(Policy, Kind))
	AssertRefused("ValueError", "CapsWord auto-off: unknown delimiter key nowhere",
		CapsWordAutoOffEndsOnKey.Bind(Policy, "nowhere"))
}
Test("capsword rules: a checked delimiter ends it anywhere in a typed text", _TCWR_TextAndPointer)

; Keys and actions answer by one kind each; every other kind stays off.
_TCWR_KeysAndActionsFollowTheirKind() {
	Keys := Map("deletion", ["backspace", "delete"],
		"navigation", ["up", "down", "left", "right", "home", "end", "page_up", "page_down"], "other_key", ["escape", "f5"])
	Actions := Map("deletion", ["backspace", "ctrl_backspace", "opt_backspace", "cmd_backspace", "delete", "ctrl_delete",
			"opt_delete_fwd", "cmd_delete_fwd", "delete_line_end"],
		"navigation", ["arrow_up", "arrow_down", "arrow_left", "arrow_right", "home", "end", "page_up", "page_down"],
		"other_key", ["escape"], "tap_action", ["copy", "open_app"])
	for Kind in _TCWR_KINDS {
		Policy := _TCWR_Policy(Kind)
		for Of, Names in Keys {
			for Name in Names
				AssertEqual(Of == Kind, CapsWordAutoOffEndsOnKeystroke(Policy, Name, []), Kind . " / key " . Name)
		}
		for Of, Names in Actions {
			for Name in Names
				AssertEqual(Of == Kind, CapsWordAutoOffEndsOnAction(Policy, Name), Kind . " / action " . Name)
		}
		for Name in ["shift", "ctrl", "alt", "meta", "altgr", "caps_lock"]
			AssertFalse(CapsWordAutoOffEndsOnKeystroke(Policy, Name, ["ctrl"]), Kind . " / waiting " . Name)
		for Name in ["none", "one_shot_shift", "send_text", "caps_word", "capsword", "caps_lock", "toggle_capslock",
				"sticky_ctrl"]
			AssertFalse(CapsWordAutoOffEndsOnAction(Policy, Name), Kind . " / continuing " . Name)
	}
	Policy := _TCWR_Policy()
	AssertEqual("1,0", CapsWordAutoOffEndsOnKeystroke(Policy, "enter", []) . ","
		. CapsWordAutoOffEndsOnKeystroke(Policy, "tab", []), "a bare delimiter key follows its own box")
	AssertEqual("1,0", CapsWordAutoOffEndsOnAction(Policy, "enter") . "," . CapsWordAutoOffEndsOnAction(Policy, "tab"))
}
Test("capsword rules: a key or an action ends it by its own kind alone", _TCWR_KeysAndActionsFollowTheirKind)

_TCWR_Modifiers() {
	Shortcuts := _TCWR_Policy("shortcut"), Others := _TCWR_Policy("navigation", "deletion", "other_key", "tap_action")
	for Name in ["ctrl", "alt", "meta"] {
		AssertTrue(CapsWordAutoOffEndsOnChord(Shortcuts, ["shift", Name]), Name)
		AssertFalse(CapsWordAutoOffEndsOnChord(Others, [Name]), Name)
		AssertTrue(CapsWordAutoOffEndsOnKeystroke(Shortcuts, "left", [Name]), "a shortcut before a navigation")
		AssertFalse(CapsWordAutoOffEndsOnKeystroke(Others, "enter", [Name]), "a shortcut before a delimiter")
		AssertTrue(CapsWordAutoOffEndsOnKeystroke(Others, "delete", [Name]), "a deletion before a shortcut")
	}
	for Mods in [[], ["shift"], ["altgr"], ["shift", "altgr"]]
		AssertFalse(CapsWordAutoOffEndsOnChord(Shortcuts, Mods), "they only choose the character")
	for Row in [["ValueError", "unknown modifier hyper", ["hyper"]], ["ValueError", "unknown modifier 5", [5]],
			["ValueError", "unknown modifier Map", [Map()]], ["TypeError", "the held modifiers are required", "ctrl"]]
		AssertRefused(Row[1], "CapsWord auto-off: " . Row[2], CapsWordAutoOffEndsOnChord.Bind(Shortcuts, Row[3]))
	for Name in ["", 5] {
		AssertRefused("ValueError", "CapsWord auto-off: a named key is required",
			CapsWordAutoOffEndsOnKeystroke.Bind(Shortcuts, Name, []))
		AssertRefused("ValueError", "CapsWord auto-off: a catalogue action is required",
			CapsWordAutoOffEndsOnAction.Bind(Shortcuts, Name))
	}
}
Test("capsword rules: Ctrl, Alt and Win make a shortcut, Shift and AltGr a character", _TCWR_Modifiers)

_TCWR_PolicyIsRequired() {
	Policy := _TCWR_Policy()
	Broken := ["policy"]
	for Part in ["keys", "chars", "pointer", "key_kinds"]
		Broken.Push(_TCWR_Without(Policy, Part))
	Calls := [[CapsWordAutoOffEndsOnText, " "], [CapsWordAutoOffEndsOnKey, "space"], [CapsWordAutoOffEndsOnChord, []],
		[CapsWordAutoOffEndsOnKeystroke, "f5", []], [CapsWordAutoOffEndsOnAction, "copy"],
		[CapsWordAutoOffEndsOnPointer, "left"], [CapsWordAutoOffIdleDelayMs], [CapsWordAutoOffIdleExpired, 0, 0]]
	for Given in Broken {
		for Row in Calls {
			Args := Row.Clone()
			Ask := Args.RemoveAt(1)
			AssertRefused("ValueError", "CapsWord auto-off: a compiled policy is required", Ask.Bind(Given, Args*))
		}
	}
}
Test("capsword rules: no question is answered without a compiled policy", _TCWR_PolicyIsRequired)

_TCWR_Contact(Id, Palm := 0) => Map("id", Id, "palm", Palm)

_TCWR_NewContacts() {
	Watch := CapsWordContactWatch(1000, 200)
	AssertFalse(Watch.Observe("pad", [_TCWR_Contact(1)], 1199), "already resting there")
	AssertFalse(Watch.Observe("pad", [_TCWR_Contact(1)], 1500), "the same finger, moving")
	AssertTrue(Watch.Observe("pad", [_TCWR_Contact(1), _TCWR_Contact(2)], 1500), "a second finger lands")
	AssertFalse(Watch.Observe("pad", [_TCWR_Contact(2, 1)], 1600), "a palm is no touch")
	AssertTrue(Watch.Observe("pad", [_TCWR_Contact(2)], 1700), "it lifted, then landed")
	AssertTrue(Watch.Observe("other pad", [_TCWR_Contact(2)], 1700), "each device counts its own")
	AssertFalse(Watch.Observe("pad", [], 1800))
	AssertTrue(CapsWordContactWatch(1000, 200).Observe("pad", [_TCWR_Contact(1)], 1200), "the delay itself is enough")
	AssertTrue(CapsWordContactWatch(0, 0).Observe("pad", [_TCWR_Contact(1)], 0), "no delay at all")
	for Row in [["x", 1], [1, "x"], [1, -1]]
		AssertRefused("ValueError", "CapsWord auto-off: a contact watch needs its clock and its delay",
			((Clock, Delay) => CapsWordContactWatch(Clock, Delay)).Bind(Row[1], Row[2]))
}
Test("capsword rules: only a finger that lands after the activation ends it", _TCWR_NewContacts)

_TCWR_MenuRows() {
	Rows := CapsWordAutoOffTerminatorRows()
	Separators := 0, Keys := []
	for Row in Rows {
		if Row.Has("separator") {
			AssertEqual(1, Row["separator"], "a separator row says so")
			Separators += 1
			continue
		}
		Assert(Row["key"] != "" && Row["label_key"] != "", "a delimiter row has its key and its label")
		AssertTrue(CapsWordAutoOffIsTerminatorKey(Row["key"]), Row["key"])
		Keys.Push(Row["key"])
	}
	Assert(Separators > 0 && Keys.Length > 0, "the rows and their separators are drawn")
	for Entry in Terminators().all() {
		if Entry.Get("type", "") == "separator"
			AssertFalse(CapsWordAutoOffIsTerminatorKey(Entry["key"]), "a separator is no delimiter")
	}
}
Test("capsword rules: the menu lists every delimiter and draws the separators", _TCWR_MenuRows)
