; tests/unit/settings/engine/migration/test_migrate_model_ops.ahk

; ==============================================================================
; MODULE: Config Migration Model Ops Tests
; DESCRIPTION:
; Each step of the registry rewrites the typed settings model. A wrong rewrite
; loses or invents a user's setting, so every op is exercised against the exact
; model it must leave, including the cases it must leave untouched.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Model helpers ========
; =================================
; =================================

_CMM_Map(Pairs*) {
	Out := Map()
	loop Pairs.Length // 2
		Out[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	return Out
}

_CMM_Text(Value) {
	if Value is Map {
		Out := ""
		for Key, Child in Value
			Out .= (Out == "" ? "" : ",") . Key . "=" . _CMM_Text(Child)
		return "{" . Out . "}"
	}
	if Value is Array {
		Out := ""
		for Child in Value
			Out .= (A_Index == 1 ? "" : ",") . _CMM_Text(Child)
		return "[" . Out . "]"
	}
	if Value is TOML_Bool
		return Value.Value ? "true" : "false"
	return (Value is String) ? "'" . Value . "'" : String(Value)
}

_CMM_Apply(Model, Op, Context := 0) {
	_ConfigMigrateApplyOp(Model, Op, Context)
	return _CMM_Text(Model)
}

_CMM_Op(Name, Pairs*) {
	Op := _CMM_Map(Pairs*)
	Op["op"] := Name
	return Op
}





; =============================
; =============================
; ======= 2/ Equality =========
; =============================
; =============================

_CMM_SameModel() {
	Full := _CMM_Map("a", _CMM_Map("k", 1))
	AssertTrue(ConfigMigrateSameModel(Full, _CMM_Map("a", _CMM_Map("k", 1))))
	AssertTrue(ConfigMigrateSameModel(Full, _CMM_Map("a", _CMM_Map("k", 1), "empty", Map())),
		"a section without keys and an absent one are the same")
	AssertTrue(ConfigMigrateSameModel(_CMM_Map("a", _CMM_Map("k", 1), "empty", Map()), Full))
	AssertTrue(ConfigMigrateSameModel(Map(), _CMM_Map("e", Map())))
	for Other in [Map(), _CMM_Map("a", _CMM_Map("k", 2)), _CMM_Map("a", _CMM_Map("j", 1)),
		_CMM_Map("a", _CMM_Map("k", 1), "b", _CMM_Map("k", 1)), _CMM_Map("a", _CMM_Map("k", 1, "j", 1)),
		_CMM_Map("a", _CMM_Map("k", "1"))] {
		AssertFalse(ConfigMigrateSameModel(Full, Other), _CMM_Text(Other))
		AssertFalse(ConfigMigrateSameModel(Other, Full), _CMM_Text(Other))
	}
}
Test("config migrate model: equality ignores empty sections only (config-migrate-model-same)", _CMM_SameModel)

_CMM_CloneIsIndependent() {
	Model := _CMM_Map("a", _CMM_Map("k", 1))
	Copy := _ConfigMigrateClone(Model)
	Copy["a"]["k"] := 2
	Copy["b"] := Map()
	AssertEqual("{a={k=1}}", _CMM_Text(Model), "the source model is not changed through its copy")
}
Test("config migrate model: a clone owns its sections (config-migrate-model-clone)", _CMM_CloneIsIndependent)





; ===========================
; ===========================
; ======= 3/ Moves ==========
; ===========================
; ===========================

_CMM_Renames() {
	Op := _CMM_Op("rename", "section", "a", "key", "old", "to_key", "new")
	AssertEqual("{a={new=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("old", 1)), Op))
	AssertEqual("{a={new=2}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("old", 1, "new", 2)), Op),
		"an existing target keeps its value and the old one is dropped")
	AssertEqual("{a={other=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("other", 1)), Op))
	AssertEqual("{}", _CMM_Apply(Map(), Op), "nothing to move creates nothing")
	Away := _CMM_Op("rename", "section", "a", "key", "k", "to_section", "b")
	AssertEqual("{b={k=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1)), Away), "the emptied section goes")
	AssertEqual("{a={j=2},b={k=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1, "j", 2)), Away))
}
Test("config migrate model: rename moves one value and keeps an occupied target (config-migrate-model-rename)",
	_CMM_Renames)

_CMM_Copies() {
	Op := _CMM_Op("copy_if_absent", "section", "a", "key", "k", "to_section", "b.c")
	AssertEqual("{a={k=1},b.c={k=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1)), Op))
	AssertEqual("{a={k=1},b.c={k=2}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "b.c", _CMM_Map("k", 2)), Op))
	AssertEqual("{a={j=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("j", 1)), Op))
	AssertEqual("{}", _CMM_Apply(Map(), Op))
	; A value named b occupies the whole namespace below it, so does a child table.
	AssertEqual("{a={k=1},b={c=5}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "b", _CMM_Map("c", 5)), Op))
	AssertEqual("{a={k=1},b.c.k={x=1}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "b.c.k", _CMM_Map("x", 1)), Op))
	AssertEqual("{a={k=1},b.c.k.d={x=1}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "b.c.k.d", _CMM_Map("x", 1)), Op))
	AssertEqual("{a={k=1},b.c={k=1},b.c.kk={x=1}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "b.c.kk", _CMM_Map("x", 1)), Op),
		"a sibling sharing a prefix occupies nothing")
	Sibling := _CMM_Op("copy_if_absent", "section", "a", "key", "k", "to_key", "j")
	AssertEqual("{a={j=[1,2],k=[1,2]}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", [1, 2])), Sibling))
	Model := _CMM_Map("a", _CMM_Map("k", [1]))
	_ConfigMigrateApplyOp(Model, Sibling)
	Model["a"]["j"].Push(9)
	AssertEqual(1, Model["a"]["k"].Length, "the copy owns its value")
}
Test("config migrate model: copy_if_absent never overwrites a namespace (config-migrate-model-copy)", _CMM_Copies)

_CMM_PrefixRenames() {
	Op := _CMM_Op("rename_prefix", "section", "a", "prefix", "old_", "to_prefix", "new_")
	AssertEqual("{a={keep=3,new_x=1,new_y=2,xold_=4}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("old_x", 1, "old_y", 2, "keep", 3, "xold_", 4)), Op))
	AssertEqual("{}", _CMM_Apply(Map(), Op))
	Occupied := _CMM_Map("a", _CMM_Map("old_x", 1, "old_y", 2, "new_y", 3))
	try {
		_ConfigMigrateApplyOp(Occupied, Op)
		Assert(false, "an occupied target must refuse the whole rename")
	} catch ConfigMigratePrefixRefusal as Err {
		AssertContains(Err.Message, "[a] old_y")
		AssertContains(Err.Message, "new_y")
	}
	AssertEqual("{a={new_y=3,old_x=1,old_y=2}}", _CMM_Text(Occupied), "no key moved before the refusal")
}
Test("config migrate model: a prefix rename moves every key or none (config-migrate-model-prefix)",
	_CMM_PrefixRenames)

_CMM_SectionMoves() {
	Move := _CMM_Op("move_section", "section", "a", "to_section", "z")
	AssertEqual("{ab={k=4},z={k=1},z.b={k=2},z.b.c={k=3}}", _CMM_Apply(_CMM_Map(
		"a", _CMM_Map("k", 1), "a.b", _CMM_Map("k", 2), "a.b.c", _CMM_Map("k", 3), "ab", _CMM_Map("k", 4)), Move))
	AssertEqual("{z={j=9,k=8}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "z", _CMM_Map("k", 8, "j", 9)), Move))
	AssertEqual("{}", _CMM_Apply(_CMM_Map("a", Map()), Move), "an empty section moves to nothing")
	Merge := _CMM_Op("merge_into", "section", "a", "to_section", "z")
	AssertEqual("{a.b={k=3},z={j=2,k=1}}",
		_CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "z", _CMM_Map("j", 2), "a.b", _CMM_Map("k", 3)), Merge),
		"a merge takes the section alone, not its children")
	AssertEqual("{}", _CMM_Apply(Map(), Merge))
}
Test("config migrate model: sections move with their children, merges do not (config-migrate-model-sections)",
	_CMM_SectionMoves)





; ==================================
; ==================================
; ======= 4/ Value rewrites ========
; ==================================
; ==================================

_CMM_MapValues() {
	Op := _CMM_Op("map_value", "section", "a", "key", "k",
		"map", [_CMM_Map("from", "x", "to", "y"), _CMM_Map("from", "y", "to", "z")])
	AssertEqual("{a={k='y'}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", "x")), Op), "the first matching pair only")
	AssertEqual("{a={k='z'}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", "y")), Op))
	AssertEqual("{a={k='q'}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", "q")), Op))
	AssertEqual("{a={j='x'}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("j", "x")), Op))
	AssertEqual("{}", _CMM_Apply(Map(), Op))
}
Test("config migrate model: a value map rewrites one match (config-migrate-model-map)", _CMM_MapValues)

_CMM_Wraps() {
	Op := _CMM_Op("wrap_value", "section", "a", "key", "k", "to_key", "enabled")
	AssertEqual("{a.k={enabled=true}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", TOML_Bool(true))), Op))
	AssertEqual("{a={j=1},a.k={enabled='x'}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", "x", "j", 1)), Op))
	for Value in [[1], Map()]
		AssertEqual("{a={k=" . _CMM_Text(Value) . "}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", Value)), Op))
	AssertEqual("{a={j=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("j", 1)), Op))
	AssertEqual("{}", _CMM_Apply(Map(), Op))
}
Test("config migrate model: a scalar row becomes its switch table (config-migrate-model-wrap)", _CMM_Wraps)

_CMM_Deletes() {
	Key := _CMM_Op("delete", "section", "a", "key", "k")
	AssertEqual("{a={j=2}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1, "j", 2)), Key))
	AssertEqual("{}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1)), Key), "an emptied section goes")
	AssertEqual("{a={j=2}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("j", 2)), Key))
	AssertEqual("{}", _CMM_Apply(Map(), Key))
	All := _CMM_Op("delete", "section", "a")
	AssertEqual("{ab={k=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1), "a.b", _CMM_Map("k", 1),
		"ab", _CMM_Map("k", 1)), All), "a whole table goes with its children")
	When := _CMM_Op("delete_when", "section", "a", "key", "k", "when_key", "w", "when_value", 0)
	AssertEqual("{a={w=0}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1, "w", 0)), When))
	for Model in [_CMM_Map("a", _CMM_Map("k", 1, "w", 1)), _CMM_Map("a", _CMM_Map("k", 1, "w", "0")),
		_CMM_Map("a", _CMM_Map("k", 1, "w", [0])), _CMM_Map("a", _CMM_Map("k", 1)),
		_CMM_Map("a", _CMM_Map("w", 0))] {
		Before := _CMM_Text(Model)
		AssertEqual(Before, _CMM_Apply(Model, When))
	}
	AssertEqual("{}", _CMM_Apply(Map(), When))
}
Test("config migrate model: deletes remove only what their witness allows (config-migrate-model-delete)",
	_CMM_Deletes)

_CMM_Defaults() {
	Op := _CMM_Op("set_if_absent", "section", "a", "key", "k", "value", 5)
	AssertEqual("{a={k=5}}", _CMM_Apply(Map(), Op))
	AssertEqual("{a={j=1,k=5}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("j", 1)), Op))
	AssertEqual("{a={k=1}}", _CMM_Apply(_CMM_Map("a", _CMM_Map("k", 1)), Op))
	AssertThrows(() => _ConfigMigrateApplyOp(Map(), _CMM_Op("shuffle", "section", "a")),
		"an op the driver does not know is never skipped")
}
Test("config migrate model: a default never replaces a value (config-migrate-model-default)", _CMM_Defaults)

_CMM_Encodes() {
	Op := _CMM_Op("encode_value", "section", "a", "key", "k", "to_section", "b", "to_key", "v")
	Model := _CMM_Map("a", _CMM_Map("k", [_CMM_Map("b", TOML_Bool(false), "a", [1, "x"]), _CMM_Map()]))
	_ConfigMigrateApplyOp(Model, Op)
	AssertEqual("{b={v='v1:W3siYSI6WzEsIngiXSwiYiI6ZmFsc2V9LHt9XQ=='}}", _CMM_Text(Model),
		'the base64 of [{"a":[1,"x"],"b":false},{}]')
	for Source in [_CMM_Map("a", _CMM_Map("k", [])), _CMM_Map("a", _CMM_Map("k", "text")),
		_CMM_Map("a", _CMM_Map("k", [1])), _CMM_Map("a", _CMM_Map("j", [Map()])),
		_CMM_Map("a", _CMM_Map("k", [Map()]), "b", _CMM_Map("v", "kept"))] {
		Before := _CMM_Text(Source)
		AssertEqual(Before, _CMM_Apply(Source, Op), "what cannot be encoded stays")
	}
	AssertEqual("{}", _CMM_Apply(Map(), Op))
	AssertEqual('[true,2,"a\"b"]', _ConfigMigrateCanonicalJson([TOML_Bool(true), 2, 'a"b']))
}
Test("config migrate model: an array of tables becomes one encoded value (config-migrate-model-encode)",
	_CMM_Encodes)

_CMM_Rebuilds() {
	Op := _CMM_Op("rebuild_map", "section", "a", "key", "apps")
	AssertEqual("{a={apps={com.x=1,com.y.z=[1,2],plain='v'}}}", _CMM_Apply(_CMM_Map(
		"a.apps", _CMM_Map("plain", "v"), "a.apps.com", _CMM_Map("x", 1),
		"a.apps.com.y", _CMM_Map("z", [1, 2])), Op))
	; Only a map with a table below it is rebuilt, and never over an inline one.
	for Model in [_CMM_Map("a.apps", _CMM_Map("k", 1)), _CMM_Map("a", _CMM_Map("apps", 1), "a.apps.x", _CMM_Map("k", 1)),
		_CMM_Map("a.apps.x", _CMM_Map("k", Map())), _CMM_Map("a.apps.x", _CMM_Map("k", [Map()])),
		_CMM_Map("a.apps.x", _CMM_Map("k.q", 1))] {
		Before := _CMM_Text(Model)
		AssertEqual(Before, _CMM_Apply(Model, Op))
	}
}
Test("config migrate model: a map split into tables becomes one value (config-migrate-model-rebuild)",
	_CMM_Rebuilds)

_CMM_RebuildsRecords() {
	Op := _CMM_Op("rebuild_map", "section", "a", "key", "apps", "member_fields", ["on", "name"])
	AssertEqual("{a={apps={com.x={name='n',on=true}}}}",
		_CMM_Apply(_CMM_Map("a.apps", Map(), "a.apps.com.x", _CMM_Map("on", TOML_Bool(true), "name", "n")), Op))
	for Model in [_CMM_Map("a.apps", _CMM_Map("k", 1), "a.apps.x", _CMM_Map("on", 1)),
		_CMM_Map("a.apps.x", _CMM_Map("other", 1)), _CMM_Map("a.apps.x", _CMM_Map("on", [1]))] {
		Before := _CMM_Text(Model)
		AssertEqual(Before, _CMM_Apply(Model, Op))
	}
}
Test("config migrate model: per-application records rebuild only from declared fields (config-migrate-model-records)",
	_CMM_RebuildsRecords)
