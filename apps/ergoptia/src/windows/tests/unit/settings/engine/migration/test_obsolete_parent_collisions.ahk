; tests/unit/settings/engine/migration/test_obsolete_parent_collisions.ahk

; ==============================================================================
; MODULE: Obsolete Configuration Collision Tests
; DESCRIPTION:
; A scope reset must not destroy obsolete source the user has not cleaned yet:
; a neutral write onto a retained path is dropped, everything else keeps its
; row in order, and any write that would overwrite, delete an ancestor of or
; reach below an obsolete map refuses before anything is written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




; The writer row is an object the policy hands back untouched.
_TOPC_Op(Parts, Neutral, Row) => { parts: Parts, neutral: Neutral, row: { name: Row } }
_TOPC_Entry(Parts, Descendants) => { parts: Parts, descendants: Descendants }

_TOPC_Join(Rows) {
	Out := ""
	for Row in Rows
		Out .= (A_Index == 1 ? "" : ",") . Row.name
	return Out
}

_TOPC_Preserve(Operations, Obsolete) => _TOPC_Join(ConfigObsoleteParentsPreserve(Operations, Obsolete))

_TOPC_UnrelatedRowsKeepTheirOrder() {
	Obsolete := [_TOPC_Entry(["a", "old"], false), _TOPC_Entry(["gone"], true)]
	Operations := [
		_TOPC_Op(["a", "new"], true, "sibling"),
		_TOPC_Op(["a", "old"], true, "retained"),
		_TOPC_Op(["b"], false, "other"),
		_TOPC_Op(["a", "OLD"], false, "case twin"),
		_TOPC_Op(["gone", "below"], true, "below map"),
		_TOPC_Op(["gon"], false, "shorter name"),
		_TOPC_Op(["a.old"], false, "literal dot"),
		_TOPC_Op(["b", "c"], false, "deeper"),
	]
	AssertEqual("sibling,other,case twin,shorter name,literal dot,deeper", _TOPC_Preserve(Operations, Obsolete))
	AssertEqual("one,two", _TOPC_Preserve([_TOPC_Op(["x"], false, "one"), _TOPC_Op(["y"], false, "two")], []),
		"nothing obsolete keeps every row")
	AssertEqual("", _TOPC_Preserve([], Obsolete), "no operation, no row")
}
Test("obsolete configuration: only writes onto retained source are dropped", _TOPC_UnrelatedRowsKeepTheirOrder)

_TOPC_CollisionsRefuse() {
	Scalar := [_TOPC_Entry(["a", "old"], false)]
	Deep := [_TOPC_Entry(["a", "old"], true)]
	Rows := [
		["overwriting a retained value", [_TOPC_Op(["a", "old"], false, 1)], Scalar],
		["deleting an ancestor of it", [_TOPC_Op(["a"], true, 1)], Deep],
		["writing an ancestor of it", [_TOPC_Op(["a"], false, 1)], Scalar],
		["reaching below a retained value", [_TOPC_Op(["a", "old", "x"], true, 1)], Scalar],
		["overwriting below a retained map", [_TOPC_Op(["a", "old", "x"], false, 1)], Deep],
		["a later entry colliding", [_TOPC_Op(["a", "old"], true, 1)],
			[_TOPC_Entry(["a", "old"], false), _TOPC_Entry(["a", "old", "x"], false)]],
		["the same path twice", [_TOPC_Op(["k"], true, 1), _TOPC_Op(["k"], true, 2)], []],
	]
	for Row in Rows
		AssertRefused("ValueError", Row[1] == "the same path twice" ? "cannot hide duplicate effects"
			: "collides with retained obsolete source", ConfigObsoleteParentsPreserve.Bind(Row[2], Row[3]))
	AssertEqual("1,2", _TOPC_Preserve([_TOPC_Op(["k"], true, 1), _TOPC_Op(["K"], true, 2)], []),
		"paths differing only by case are two effects")
	AssertEqual("1,2", _TOPC_Preserve([_TOPC_Op(["k", "a"], true, 1), _TOPC_Op(["k"], true, 2)], []),
		"a path and its parent are two effects")
}
Test("obsolete configuration: a collision refuses the whole preparation", _TOPC_CollisionsRefuse)

_TOPC_Sparse(Item) {
	List := []
	List.Length := 2
	List[2] := Item
	return List
}

_TOPC_MalformedInputRefuses() {
	Good := _TOPC_Op(["k"], true, "row")
	Entry := _TOPC_Entry(["o"], false)
	Rows := [
		["preparation requires dense arrays", "k", []], ["preparation requires dense arrays", [], "k"],
		["operations must be dense records", _TOPC_Sparse(Good), []],
		["entries must be dense records", [], _TOPC_Sparse(Entry)],
		["operations must be dense records", ["k"], []], ["entries must be dense records", [], ["k"]],
		["paths must be nonempty dense arrays", [_TOPC_Op([], true, 1)], []],
		["paths must be nonempty dense arrays", [], [_TOPC_Entry([], false)]],
		["paths must be nonempty dense arrays", [_TOPC_Op("k", true, 1)], []],
		["paths require exact string segments", [_TOPC_Op(_TOPC_Sparse("k"), true, 1)], []],
		["paths require exact string segments", [_TOPC_Op([5], true, 1)], []],
		["descendant policy must be Boolean", [], [_TOPC_Entry(["o"], 2)]],
		["descendant policy must be Boolean", [], [_TOPC_Entry(["o"], "1")]],
		["require native neutral intent and a writer row", [_TOPC_Op(["k"], 2, 1)], []],
		["require native neutral intent and a writer row", [_TOPC_Op(["k"], "1", 1)], []],
		["require native neutral intent and a writer row", [{ parts: ["k"], neutral: true, row: "text" }], []],
	]
	for Row in Rows
		AssertRefused("TypeError", Row[1], ConfigObsoleteParentsPreserve.Bind(Row[2], Row[3]))
}
Test("obsolete configuration: a malformed request is refused by type", _TOPC_MalformedInputRefuses)
