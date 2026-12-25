; tests/unit/settings/engine/migration/test_migrate_op_rules.ahk

; ==============================================================================
; MODULE: Config Migration Op Rules Tests
; DESCRIPTION:
; A registry op the driver would apply wrongly must be refused while the
; registry is read, never while a user's file is being migrated. Each rule is
; exercised one defect at a time, against an accepted sibling, and the refusal
; names what is wrong.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Case table =========
; ===============================
; ===============================

_CMO_Map(Pairs*) {
	Out := Map()
	loop Pairs.Length // 2
		Out[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	return Out
}

; A copy of Base with the named fields replaced, "-" removing a field.
_CMO_With(Base, Pairs*) {
	Out := Base.Clone()
	loop Pairs.Length // 2 {
		Field := Pairs[A_Index * 2 - 1], Value := Pairs[A_Index * 2]
		if (Value is String) && Value == "-"
			Out.Delete(Field)
		else
			Out[Field] := Value
	}
	return Out
}

_CMO_Refused(Op, Fragment) {
	try _ConfigMigrateValidateOp(Op, "step 'v1_to_v2' op 1")
	catch as Err {
		Assert(InStr(Err.Message, "step 'v1_to_v2' op 1: ", true) == 1, "the refusal names the step: " . Err.Message)
		Assert(InStr(Err.Message, Fragment, true), "expected '" . Fragment . "' in: " . Err.Message)
		return
	}
	Assert(false, "accepted an op that must be refused for '" . Fragment . "'")
}

_CMO_Accepted(Op) {
	try _ConfigMigrateValidateOp(Op, "where")
	catch as Err
		Assert(false, "refused a valid op: " . Err.Message)
}

_CMO_Variant() {
	return _CMO_Map("op", "move_ergopti_variant", "section", "layout", "key", "old", "to_key", "new",
		"base_key", "base", "alt_gr_key", "altgr", "source_key", "origin",
		"false_variant", "plain", "true_variant", "plus")
}

_CMO_Chord() {
	return _CMO_Map("op", "move_chord_action", "section", "shortcuts", "key", "k", "to_section", "other",
		"action", "copy", "conditional_key", "cond", "disabled_action", "none", "platform", "macos")
}





; ==================================
; ==================================
; ======= 2/ Common fields =========
; ==================================
; ==================================

_CMO_ShapeAndFields() {
	for Bad in [[], "rename", _CMO_Map("section", "a"), _CMO_Map("op", 3)]
		_CMO_Refused(Bad, "an op must be an inline table with an op name")
	_CMO_Refused(_CMO_Map("op", "rename_all"), "unknown op 'rename_all'")
	Valid := _CMO_Map("op", "move_section", "section", "a.b", "to_section", "c-d.e_f")
	_CMO_Accepted(Valid)
	_CMO_Refused(_CMO_With(Valid, "to_section", "-"), "move_section needs 'to_section'")
	_CMO_Refused(_CMO_With(Valid, "extra", 1), "move_section does not take 'extra'")
	for Path in ["", "a.", ".a", "a..b", "a b", "é", 3]
		_CMO_Refused(_CMO_With(Valid, "section", Path), "'section' must be a dotted path of bare segments")
	_CMO_Refused(_CMO_With(Valid, "to_section", "x y"), "'to_section' must be a dotted path of bare segments")
	Keyed := _CMO_Map("op", "rename", "section", "a", "key", "Old_key-1", "to_key", "new")
	_CMO_Accepted(Keyed)
	for Key in ["a.b", "", "a b", 4]
		_CMO_Refused(_CMO_With(Keyed, "key", Key), "'key' must be one bare segment")
	_CMO_Refused(_CMO_With(Keyed, "to_key", "a.b"), "'to_key' must be one bare segment")
}
Test("config migrate ops: every op names known fields with bare paths and keys (config-migrate-op-fields)",
	_CMO_ShapeAndFields)

_CMO_TargetsAndEncoding() {
	for Name in ["rename", "copy_if_absent"] {
		_CMO_Accepted(_CMO_Map("op", Name, "section", "a", "key", "k", "to_key", "j"))
		_CMO_Accepted(_CMO_Map("op", Name, "section", "a", "key", "k", "to_section", "b"))
		_CMO_Refused(_CMO_Map("op", Name, "section", "a", "key", "k"), Name . " needs to_section or to_key")
	}
	Encode := _CMO_Map("op", "encode_value", "section", "a", "key", "k", "to_section", "b", "to_key", "j",
		"encoding", "user_profile_registry")
	_CMO_Accepted(Encode)
	_CMO_Refused(_CMO_With(Encode, "encoding", "User_Profile_Registry"), "encode_value names no known encoding")
	_CMO_Refused(_CMO_With(Encode, "encoding", "base64"), "encode_value names no known encoding")
}
Test("config migrate ops: moves name a destination and encodings are known (config-migrate-op-targets)",
	_CMO_TargetsAndEncoding)

_CMO_Prefixes() {
	Valid := _CMO_Map("op", "rename_prefix", "section", "a", "prefix", "old_", "to_prefix", "new_")
	_CMO_Accepted(Valid)
	for Field in ["prefix", "to_prefix"]
		_CMO_Refused(_CMO_With(Valid, Field, "a.b"), "'prefix' and 'to_prefix' must be bare key text")
	for Pair in [["ab", "abc"], ["abc", "ab"], ["ab", "ab"]]
		_CMO_Refused(_CMO_With(Valid, "prefix", Pair[1], "to_prefix", Pair[2]), "prefixes must not extend each other")
	_CMO_Accepted(_CMO_With(Valid, "prefix", "ab_", "to_prefix", "abc_"))
}
Test("config migrate ops: renamed prefixes never match a renamed key again (config-migrate-op-prefix)",
	_CMO_Prefixes)





; ============================================
; ============================================
; ======= 3/ Variant and chord moves =========
; ============================================
; ============================================

_CMO_VariantMoves() {
	Valid := _CMO_Variant()
	_CMO_Accepted(Valid)
	_CMO_Accepted(_CMO_With(Valid, "neutral_variant", "neutral"))
	for Field in ["base_key", "alt_gr_key", "source_key", "false_variant", "true_variant"]
		_CMO_Refused(_CMO_With(Valid, Field, "a.b"), "variant intent fields must be declared bare identifiers")
	_CMO_Refused(_CMO_With(Valid, "to_key", "old"), "distinct source, destination and choices")
	_CMO_Refused(_CMO_With(Valid, "true_variant", "plain"), "distinct source, destination and choices")
	for Neutral in ["plain", "plus", "a.b"]
		_CMO_Refused(_CMO_With(Valid, "neutral_variant", Neutral), "neutral variant must be a distinct")
	; Choices are compared exactly: another case is another choice.
	_CMO_Accepted(_CMO_With(Valid, "neutral_variant", "Plain"))
	for Field in ["base_key", "alt_gr_key", "source_key"] {
		for Other in ["old", "new"]
			_CMO_Refused(_CMO_With(Valid, Field, Other), "variant intent participants must be distinct")
	}
	_CMO_Refused(_CMO_With(Valid, "alt_gr_key", "base"), "variant intent participants must be distinct")
}
Test("config migrate ops: a variant handoff names distinct participants (config-migrate-op-variant)",
	_CMO_VariantMoves)

_CMO_ChordMoves() {
	Valid := _CMO_Chord()
	_CMO_Accepted(Valid)
	for Platform in ["windows", "Macos", 1]
		_CMO_Refused(_CMO_With(Valid, "platform", Platform), "move_chord_action requires platform macos")
	for Field in ["action", "disabled_action"] {
		for Bad in ["", "a b", 2]
			_CMO_Refused(_CMO_With(Valid, Field, Bad), "'" . Field . "' must be an action id")
	}
	_CMO_Refused(_CMO_With(Valid, "to_section", "shortcuts"), "move_chord_action must change section")
}
Test("config migrate ops: a chord move targets macOS and another section (config-migrate-op-chord)",
	_CMO_ChordMoves)





; =====================================
; =====================================
; ======= 4/ Values and conditions ====
; =====================================
; =====================================

_CMO_Members() {
	Valid := _CMO_Map("op", "rebuild_map", "section", "a", "key", "k")
	_CMO_Accepted(Valid)
	_CMO_Accepted(_CMO_With(Valid, "member_fields", ["x", "y"]))
	for Bad in [[], "x", Map()]
		_CMO_Refused(_CMO_With(Valid, "member_fields", Bad), "member_fields must be a non-empty array")
	for Bad in [["x", "x"], ["x.y"], [1]]
		_CMO_Refused(_CMO_With(Valid, "member_fields", Bad), "member_fields must be distinct bare keys")
}
Test("config migrate ops: rebuilt map members are distinct bare keys (config-migrate-op-members)", _CMO_Members)

_CMO_ValueMaps() {
	Valid := _CMO_Map("op", "map_value", "section", "a", "key", "k",
		"map", [_CMO_Map("from", "a", "to", TOML_Bool(true)), _CMO_Map("from", 1, "to", 2.5)])
	_CMO_Accepted(Valid)
	for Bad in [[], "x"]
		_CMO_Refused(_CMO_With(Valid, "map", Bad), "map_value needs a non-empty map")
	for Pair in ["x", _CMO_Map("from", 1), _CMO_Map("to", 1), _CMO_Map("from", 1, "to", 2, "also", 3),
		_CMO_Map("from", [], "to", 1), _CMO_Map("from", 1, "to", Map())]
		_CMO_Refused(_CMO_With(Valid, "map", [Pair]), "each map entry is { from, to } with scalar values")
}
Test("config migrate ops: a value map pairs scalars (config-migrate-op-map)", _CMO_ValueMaps)

_CMO_Deletes() {
	Valid := _CMO_Map("op", "delete_when", "section", "a", "key", "k", "when_key", "j", "when_value", 0)
	_CMO_Accepted(Valid)
	_CMO_Refused(_CMO_With(Valid, "when_value", [1]), "delete_when compares a scalar when_value")
	_CMO_Refused(_CMO_With(Valid, "when_key", "k"), "bare when_key other than its key")
	_CMO_Refused(_CMO_With(Valid, "when_key", "a.b"), "bare when_key other than its key")
	_CMO_Accepted(_CMO_Map("op", "delete", "section", "a"))
}
Test("config migrate ops: a conditional delete compares another key (config-migrate-op-delete)", _CMO_Deletes)

_CMO_Conditions() {
	Valid := _CMO_Map("op", "set_if_absent_when", "section", "a", "key", "k", "value", 1,
		"when", [_CMO_Map("section", "b", "key", "c", "value", 2)])
	_CMO_Accepted(Valid)
	_CMO_Refused(_CMO_With(Valid, "value", []), "set_if_absent_when writes a scalar")
	for Bad in [[], "x"]
		_CMO_Refused(_CMO_With(Valid, "when", Bad), "set_if_absent_when needs a non-empty when")
	_CMO_Refused(_CMO_With(Valid, "when", [_CMO_Map("section", "b")]), "each when entry is")
}
Test("config migrate ops: a conditional write needs a readable condition (config-migrate-op-when)", _CMO_Conditions)

_CMO_Companions() {
	Valid := _CMO_Map("op", "import_companion", "file", "old-ai_1.toml", "section", "a", "to_section", "b")
	_CMO_Accepted(Valid)
	_CMO_Accepted(_CMO_With(Valid, "key", "k"))
	for Name in ["dir/x.toml", "..\x.toml", "x.json", "x.toml.bak", ".toml", 5]
		_CMO_Refused(_CMO_With(Valid, "file", Name), "names its file bare, as name.toml")
}
Test("config migrate ops: a companion file is named bare (config-migrate-op-companion)", _CMO_Companions)

_CMO_Defaults() {
	Valid := _CMO_Map("op", "set_if_absent", "section", "a", "key", "k", "value", 1)
	for Value in [1, "x", 1.5, TOML_Bool(false), [], [1, "a"]]
		_CMO_Accepted(_CMO_With(Valid, "value", Value))
	_CMO_Refused(_CMO_With(Valid, "value", Map()), "set_if_absent writes a scalar or an array")
	for Items in [[[1]], [1, Map()]]
		_CMO_Refused(_CMO_With(Valid, "value", Items), "set_if_absent arrays hold scalars only")
}
Test("config migrate ops: a default is a scalar or a flat array (config-migrate-op-default)", _CMO_Defaults)

_CMO_Versions() {
	for Good in [1, 2, 3.0, 40]
		AssertTrue(_ConfigMigrateIsVersion(Good), Good)
	for Bad in [0, -1, 1.5, 0.0, -3.0, "2", [], TOML_Bool(true)]
		AssertFalse(_ConfigMigrateIsVersion(Bad))
}
Test("config migrate ops: a schema version is a positive integral number (config-migrate-op-version)", _CMO_Versions)
