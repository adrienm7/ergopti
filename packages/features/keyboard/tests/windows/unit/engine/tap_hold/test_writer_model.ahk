; tests/unit/keyboard/engine/tap_hold/test_writer_model.ahk

; ==============================================================================
; MODULE: Tap-Hold Candidate Model
; DESCRIPTION:
; What each command makes of a key, and which lines of tap_hold.toml follow:
; the candidate a builder edits, the rows its difference gives, and the
; macOS hold a new hold replaces in the shared file.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Builders =======
; ===========================
; ===========================

_THWR_CandidateEntries(Target) {
	for Label, Row in Map("no candidate", [5, "tab"], "a key id that is no text", [Map("keys", Map()), 5],
			"an empty key id", [Map("keys", Map()), ""], "keys that are no table", [Map("keys", 5), "tab"],
			"a key that is no table", [Map("keys", Map("tab", 5)), "tab"])
		_THWR_Strict(Label, 0, _TH_CandidateEntry(Row[1], Row[2], &Entry))
	Candidate := Map()
	_THWR_Strict("a model without keys", 1, _TH_CandidateEntry(Candidate, "tab", &Entry))
	Entry["tap_action"] := "copy"
	AssertEqual("copy", Candidate["keys"]["tab"]["tap_action"], "the entry is the candidate's own")
	_THWR_Strict("a key already there", 1, _TH_CandidateEntry(Candidate, "tab", &Again))
	Assert(Entry == Again, "an existing entry is not replaced")
}
Test("tap-hold model: a candidate gives one entry per key and refuses a malformed one",
	() => _THWR_In(_THWR_CandidateEntries))

_THWR_BuilderRefusals(Target) {
	Builders := Map(
		"tap", _TH_BuildTapCandidate.Bind("tab", "copy"),
		"tap dance", _TH_BuildTapDanceCandidate.Bind("tab", "tap_action_2", "copy"),
		"delay", _TH_BuildDurationCandidate.Bind("tab", 0.2),
		"hold", _TH_BuildHoldCandidate.Bind("tab", "modifier", "ctrl"),
		"native", _TH_BuildNativeCandidate.Bind("tab"))
	for Name, Build in Builders {
		_THWR_Strict(Name . " on malformed keys", 0, Build.Call(Map("keys", 5)))
		_THWR_Strict(Name . " on a malformed key", 0, Build.Call(Map("keys", Map("tab", 5))))
		_THWR_Strict(Name . " on an empty model", 1, Build.Call(Map()))
	}
	for Name, Build in Map("global delay", _TH_BuildGlobalDurationCandidate.Bind(0.2),
			"delay reset", _TH_BuildDurationResetCandidate.Bind("tab"), "disable all", _TH_BuildDisabledCandidate) {
		_THWR_Strict(Name . " on no model", 0, Build.Call(5))
		_THWR_Strict(Name . " on an empty model", 1, Build.Call(Map()))
	}
	_THWR_Strict("an unknown kind of hold", 0, _TH_BuildHoldCandidate("tab", "chord", "x", Map()))
}
Test("tap-hold model: no builder edits a malformed model, and each accepts an empty one",
	() => _THWR_In(_THWR_BuilderRefusals))

_THWR_DelayReset(Target) {
	Leaf := ConfigLeaf.TIME_ACTIVATION_SECONDS
	Reset := (Keys) => _TH_BuildDurationResetCandidate("tab", Map("keys", Keys))
	_THWR_Strict("keys that are no table have no delay", 1, Reset.Call(5))
	_THWR_Strict("a key that is no table", 0, Reset.Call(Map("tab", 5)))
	Keys := Map("tab", Map("tap_action", "copy", Leaf, 0.4), "space", Map(Leaf, 0.5))
	loop 2 {
		_THWR_Strict("reset " . A_Index, 1, Reset.Call(Keys))
		Assert(!Keys["tab"].Has(Leaf), "the key follows the global delay")
		AssertEqual("copy", Keys["tab"]["tap_action"], "its tap stays")
	}
	AssertEqual(0.5, Keys["space"][Leaf], "another key keeps its delay")
	Keys := Map("tab", Map(Leaf, 0.4))
	_THWR_Strict("a key with only a delay", 1, Reset.Call(Keys))
	Assert(!Keys.Has("tab"), "no empty key is left in the file")
}
Test("tap-hold model: resetting a delay removes only that delay, and the key when nothing is left",
	() => _THWR_In(_THWR_DelayReset))

_THWR_HoldsReplaceEachOther(Target) {
	Held(Before, Build) {
		Entry := Map("tap_action", "copy", "enabled", false)
		for Field, Value in Before
			Entry[Field] := Value
		Candidate := Map("keys", Map("tab", Entry))
		_THWR_Strict("the hold", 1, Build.Call(Candidate))
		Assert(!Entry.Has("enabled"), "a key given a hold is on again")
		return (Entry.Has("hold_modifier") ? "<" . Entry["hold_modifier"] . ">" : "-")
			. (Entry.Has("hold_layer") ? "<" . Entry["hold_layer"] . ">" : "-") . Entry["tap_action"]
	}
	for Before in [Map(), Map("hold_modifier", "shift"), Map("hold_layer", "nav")] {
		AssertEqual("<alt>-copy", Held(Before, _TH_BuildHoldCandidate.Bind("tab", "modifier", "alt")))
		AssertEqual("-<nav>copy", Held(Before, _TH_BuildHoldCandidate.Bind("tab", "layer", "nav")))
		; An empty hold stays written, or the shipped one would come back.
		AssertEqual("<>-copy", Held(Before, _TH_BuildHoldCandidate.Bind("tab", "none", "")))
		AssertEqual("<>-", Held(Before, _TH_BuildNativeCandidate.Bind("tab")), "a native key does nothing at all")
	}
	Entry := Map("enabled", false)
	_THWR_Strict("a tap", 1, _TH_BuildTapCandidate("tab", "enter", Map("keys", Map("tab", Entry))))
	Assert(!Entry.Has("enabled") && Entry["tap_action"] == "enter", "a key given a tap is on again")
}
Test("tap-hold model: a modifier, a layer and no hold replace each other and switch the key on",
	() => _THWR_In(_THWR_HoldsReplaceEachOther))





; ============================
; ============================
; ======= 2/ File rows =======
; ============================
; ============================

_THWR_RowText(Row) {
	if Row.HasOwnProp("Delete")
		return Row.Section . "|" . Row.Key . "|-"
	Value := Row.Value
	return Row.Section . "|" . Row.Key . "|" . (Value is TOML_Bool ? "bool " . Value.Value : Type(Value) . " " . Value)
}
_THWR_RowTexts(Rows) {
	Lines := []
	for Row in Rows
		Lines.Push(_THWR_RowText(Row))
	return _THWR_Lines(Lines)
}

_THWR_RowsFollowTheDifference(Target) {
	Leaf := ConfigLeaf.TIME_ACTIVATION_SECONDS
	Before := Map("inherit_defaults", true, Leaf, 0.3, "keys",
		Map("tab", Map("tap_action", "copy", "hold_modifier", "alt", "enabled", true), "space", Map("tap_action", "copy")))
	AssertEqual("", _THWR_RowTexts(_TH_MutationRows(Before, _TH_CloneData(Before), &Drops)), "no difference, no row")
	AssertEqual(0, Drops.Length)
	After := Map("inherit_defaults", false, "keys",
		Map("tab", Map("tap_action", "paste", "enabled", false, "future_note", "text"), "caps_lock", Map("hold_layer", "nav")))
	Rows := _TH_MutationRows(Before, After, &Drops)
	AssertEqual("tap_hold|inherit_defaults|bool 0`ntap_hold|" . Leaf . "|-`n"
		. "tap_hold.keys.caps_lock|hold_layer|String nav`n"
		. "tap_hold.keys.tab|enabled|bool 0`ntap_hold.keys.tab|future_note|String text`n"
		. "tap_hold.keys.tab|tap_action|String paste`ntap_hold.keys.tab|hold_modifier|-", _THWR_RowTexts(Rows),
		"each changed leaf is one row, a switch written as a Boolean")
	AssertEqual("tap_hold.keys.space", _THWR_Lines(Drops), "a key that leaves the model goes as one table")
	AssertEqual("tap_hold|inherit_defaults|bool 1", _THWR_RowTexts(_TH_MutationRows(Map(), Map("inherit_defaults", true), &Drops)),
		"a model without keys is compared too")
}
Test("tap-hold model: the file receives one typed row for each leaf that changed",
	() => _THWR_In(_THWR_RowsFollowTheDifference))

_THWR_ForeignHoldGoes(Target) {
	Source := '[tap_hold.keys.tab]`nhold_action = "cmd"`n[tap_hold.keys.space]`ntap_action = "copy"`n'
		. '[tap_hold.keys]`nbroken = 5`n'
	Added(Content, Given*) {
		Rows := Given.Clone()
		_TH_DropForeignHolds(Content, Rows)
		Rows.RemoveAt(1, Given.Length)
		return _THWR_RowTexts(Rows)
	}
	Row := (Key, KeyId := "tab") => { Section: "tap_hold.keys." . KeyId, Key: Key, Value: "x" }
	Gone := "tap_hold.keys.tab|hold_action|-"
	AssertEqual(Gone, Added(Source, Row("hold_modifier")), "a modifier replaces the macOS hold")
	AssertEqual(Gone, Added(Source, Row("hold_layer")), "the layer replaces it too")
	AssertEqual(Gone, Added(Source, Row("hold_modifier"), Row("hold_layer")), "it is removed once")
	AssertEqual("", Added(Source, Row("tap_action")), "a new tap leaves the macOS hold")
	AssertEqual("", Added(Source, Row("hold_modifier", "space")), "a key without one has nothing to remove")
	AssertEqual("", Added(Source, Row("hold_modifier", "caps_lock")), "nor does a key the file does not name")
	AssertEqual("", Added(Source, Row("hold_modifier", "broken")), "nor a key that is no table")
	; The same length of prefix, under another namespace.
	AssertEqual("", Added(Source, { Section: "mod_combo.keys.tab", Key: "hold_modifier", Value: "x" }),
		"a row of another table is not a key's hold")
	for Content in ["", "[tap_hold]`nkeys = 5`n", "tap_hold = 5`n"]
		AssertEqual("", Added(Content, Row("hold_modifier")), "a file without keys has nothing to remove")
}
Test("tap-hold model: a hold chosen here removes the macOS-only hold of that key and nothing else",
	() => _THWR_In(_THWR_ForeignHoldGoes))

_THWR_MutationNeedsItsSource(Target) {
	global _SharedDir
	Defaults := _SharedDir . "\tap_hold\data\defaults.toml"
	Data := _THWR_State()
	Source := _TH_CaptureDurationSource(Target)
	Assert(_TH_BuildMutationContent(Source, Data, Defaults, Target, Data) is Map)
	; What becomes live is what the written file says, without a leftover of the edit.
	Text := _THWR_Stamp() . '[tap_hold.keys.tab]`ntap_action = "copy"`n', Path := Target . ".present"
	Assert(FSWriteDurable(Path, Text))
	Live := Map("keys", Map("tab", Map("tap_action", "paste")), "layers", Map())
	Assert(_TH_BuildMutationContent(_TH_CaptureDurationSource(Path), Map("keys", Map("tab", Map("tap_action", "copy"))),
		Defaults, Path, Live) is Map)
	AssertEqual("paste", Live["keys"]["tab"]["tap_action"])
	Assert(!Live.Has("layers"), "a field the file does not hold is not live")
	Assert(FSWriteDurable(Target, "# appeared`n"))
	_THWR_Strict("the file appeared", 0, _TH_BuildMutationContent(Source, Data, Defaults, Target, Data))
}
Test("tap-hold model: an image is not built from a file that changed since it was read",
	() => _THWR_In(_THWR_MutationNeedsItsSource))

; An older file is read as it is written; only its new bytes are migrated.
_THWR_OldFileIsReadQuietly(Target) {
	Assert(FSWriteDurable(Target, '[tap_hold]`ninherit_defaults = true`n[tap_hold.keys.tab]`ntap_action = "copy"`n'
		. 'time_activation_seconds = 0.2`nhold_action = "cmd"`n'))
	Lines := []
	Hear := (Self, Tag, Text, Values*) => Lines.Push(Tag . ": " . Format(Text, Values*))
	Result := _THWR_Doors([[LoggerError, Hear]], () => WriteTapHoldHold("tab", Map("kind", "modifier", "id", "alt")))
	AssertEqual("", _THWR_Lines(Lines), "an older file is no error")
	AssertEqual(1, Result)
	Written := TOML_ParseDocument(FSReadUtf8Exact(Target))
	AssertEqual(TapHoldMigrationRegistry()["current"], Written["_meta"]["schema_version"])
	Key := Written["tap_hold"]["keys"]["tab"]
	AssertEqual("alt", Key["hold_modifier"])
	AssertEqual("copy", Key["tap_action"])
	Assert(!Key.Has("hold_action"), "every driver now holds what the user chose")
}
Test("tap-hold model: a change to an older file migrates it without a word",
	() => _THWR_In(_THWR_OldFileIsReadQuietly))

_THWR_SameValues(Target) {
	Yes := TOML_Bool(true), No := TOML_Bool(false)
	for Row in [[1, Yes, TOML_Bool(true)], [1, No, TOML_Bool(false)], [0, Yes, No], [0, Yes, 1], [0, 1, Yes],
			[1, "a", "a"], [0, "a", "A"], [0, "1", 1], [0, 1, 1.0], [1, 0.5, 0.5]]
		_THWR_Strict("pair " . A_Index, Row[1], _TH_SameValue(Row[2], Row[3]))
}
Test("tap-hold model: two settings are the same only with the same type and value",
	() => _THWR_In(_THWR_SameValues))
