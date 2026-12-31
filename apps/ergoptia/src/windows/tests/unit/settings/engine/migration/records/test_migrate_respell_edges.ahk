; tests/unit/settings/engine/migration/records/test_migrate_respell_edges.ahk

; ==============================================================================
; MODULE: Config Migration Respelling Edges
; DESCRIPTION:
; Corners of the respelling of hand-edited tables: the sets of addressed names,
; nested values, table arrays, the order of the kept tables and each refusal with
; the reason the migration reports.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Addressed names =======
; ==================================
; ==================================

_RSE_AddressesAreSetsOfNames() {
	Ops := _ConfigMigrateRespelledOps()
	for Name in ["rename", "copy_if_absent", "delete", "delete_when", "map_value", "set_if_absent", "set_if_absent_when"]
		AssertEqual(true, Ops.Get(Name, "absent"), Name . " addresses a plain table")
	AssertEqual(7, Ops.Count)
	Out := _CMS_Addressed([
		_CMS_Op("rebuild_map", "section", "layout", "key", "letters"),
		_CMS_Op("rename", "section", "a", "key", "k", "to_section", "b"),
		_CMS_Op("set_if_absent_when", "section", "g", "key", "k", "when", [Map("section", "cond", "key", "c")])])
	for Name in ["layout.letters", "a", "b", "g", "cond"]
		AssertEqual(true, Out["tables"].Get(Name, "absent"), Name . " is an addressed table")
	for Name in ["a", "cond"]
		AssertEqual(true, Out["sources"].Get(Name, "absent"), Name . " is a table an op reads")
}
Test("config respell: addressed tables and read tables are sets of names (config-respell-sets)",
	_RSE_AddressesAreSetsOfNames)

_RSE_EveryInlineTableIsMarked() {
	InArray := Map(), InMap := Map(), Outer := Map("list", [1, [InArray]], "child", InMap), Inline := Map()
	_ConfigMigrateRespellMark(Outer, Inline)
	for Name, Value in Map("the value itself", Outer, "a table in an array", InArray, "a table in a table", InMap)
		AssertEqual(true, Inline.Get(Value, "absent"), Name . " is an inline value")
	AssertEqual(3, Inline.Count, "a number or an array is no table")
}
Test("config respell: every table inside an inline value is inline too (config-respell-mark)",
	_RSE_EveryInlineTableIsMarked)

_RSE_PathsAreRendered() {
	AssertEqual("", _ConfigMigrateRespellPath([]), "the root has an empty path")
	AssertEqual('a."b.c"', _ConfigMigrateRespellPath(["a", "b.c"]))
}
Test("config respell: a path quotes only what needs it, and the root has none (config-respell-path)",
	_RSE_PathsAreRendered)





; ==================================
; ==================================
; ======= 2/ Rewritten files =======
; ==================================
; ==================================

_RSE_NothingToRespellKeepsTheFile() {
	AssertEqual("", _CMS_Respell("", ["h"], ["h"]), "an empty file stays empty")
	; The keys of a table array belong to one element, whatever addresses its name.
	for Source in ["[[list]]`na.b = 1`n", '[[list]]`n"k" = 1`n']
		AssertEqual(Source, _CMS_Respell(Source, ["list"], ["list"]))
}
Test("config respell: an empty file and table arrays stay as written (config-respell-untouched)",
	_RSE_NothingToRespellKeepsTheFile)

_RSE_TheOutermostTableWinsInAnyOrder() {
	_CMS_Rewrites("[h]`nk = 2`n`n[h.a.b]`nc = 1`n`n", '[h.a]`nb.c = 1`n["h"]`nk = 2`n', ["h"])
}
Test("config respell: a table respelled after its child still owns it (config-respell-order)",
	_RSE_TheOutermostTableWinsInAnyOrder)





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_RSE_RefusalsNameTheirReason() {
	Bom := Chr(0xFEFF)
	_RCA_Refuses(_CMS_Respell.Bind('[[a]]`n[a."b"]`nk = 1`n', ["a.b"]), "the hand-edited table [a.b] cannot be respelled")
	; The second mark is text of the file, which the parser would drop.
	_RCA_Refuses(_CMS_Respell.Bind(Bom . Bom . "[h]`na.b = 1`n", ["h.a"]),
		"the configuration has no exact physical image to respell")
}
Test("config respell: a refusal names the table or the reason (config-respell-reasons)", _RSE_RefusalsNameTheirReason)

_RSE_AnotherConfigurationIsNeverReturned() {
	; No known spelling breaks the rewrite, so the final comparison is made to fail.
	TOML_SameValue.DefineProp("Call", { Call: (*) => false })
	try _RCA_Refuses(_CMS_Respell.Bind("[h]`na.b = 1`n", ["h.a"]),
		"the respelled hand-edited tables would not read back as the same configuration")
	finally TOML_SameValue.DeleteProp("Call")
	_CMS_Rewrites("[h]`n`n[h.a]`nb = 1`n`n", "[h]`na.b = 1`n", ["h.a"])
}
Test("config respell: a rewrite that reads back differently is refused (config-respell-proof)",
	_RSE_AnotherConfigurationIsNeverReturned)
