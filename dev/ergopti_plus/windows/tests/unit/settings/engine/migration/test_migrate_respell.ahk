; tests/unit/settings/engine/migration/test_migrate_respell.ahk

; ==============================================================================
; MODULE: Config Migration Respelling Tests
; DESCRIPTION:
; A hand edit may spell a migrated table with dotted keys, an inline table or
; quoted segments. Before the steps run, such a spelling becomes plain headers
; and nothing else changes: values keep their source text, foreign records stay
; byte for byte, and a source that cannot be rewritten exactly is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Addresses ========
; ==============================
; ==============================

_CMS_Set(Names*) {
	Set := Map()
	Set.CaseSense := "On"
	for Name in Names
		Set[Name] := true
	return Set
}

_CMS_Keys(Set) {
	Names := []
	for Name in Set
		Names.Push(Name)
	Text := ""
	for Name in SortArray(Names)
		Text .= (Text == "" ? "" : " ") . Name
	return Text
}

_CMS_Op(Name, Pairs*) {
	Op := Map("op", Name)
	loop Pairs.Length // 2
		Op[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	return Op
}

_CMS_Step(From, Driver, Ops) {
	return Map("from", From, "drivers", _CMS_Set(Driver), "ops", Ops)
}

_CMS_Addressed(Ops) {
	return ConfigMigrateRespellAddressed(Map("steps", [_CMS_Step(1, "ahk", Ops)]), "ahk", 1)
}

_CMS_OpsAddressSectionsAndDestinations() {
	Out := _CMS_Addressed([
		_CMS_Op("rename", "section", "a", "key", "k", "to_section", "b"),
		_CMS_Op("copy_if_absent", "section", "c", "key", "k"),
		_CMS_Op("delete", "section", "d", "key", "k"),
		_CMS_Op("delete_when", "section", "e", "key", "k"),
		_CMS_Op("map_value", "section", "f", "key", "k"),
		_CMS_Op("set_if_absent", "section", "g", "key", "k"),
		_CMS_Op("set_if_absent_when", "section", "h", "key", "k")])
	AssertEqual("a b c d e f g h", _CMS_Keys(Out["tables"]),
		"every plain op addresses its section and destination")
	AssertEqual("a c d e f", _CMS_Keys(Out["sources"]),
		"a set_if_absent op only writes, so it opens no inline source")
}
Test("config respell: plain ops address their sections and destinations (config-respell-addressed)",
	_CMS_OpsAddressSectionsAndDestinations)

_CMS_RebuildMapAndOtherOps() {
	Out := _CMS_Addressed([
		_CMS_Op("rebuild_map", "section", "layout", "key", "letters"),
		_CMS_Op("move_section", "section", "legacy", "to_section", "modern"),
		_CMS_Op("rename_prefix", "section", "prefixed", "prefix", "x_")])
	AssertEqual("layout.letters", _CMS_Keys(Out["tables"]), "only the rebuilt map is a table")
	AssertEqual("", _CMS_Keys(Out["sources"]), "a map written as one inline value stays as written")
}
Test("config respell: a rebuilt map is addressed, ops owning their source are not (config-respell-addressed-rebuild)",
	_CMS_RebuildMapAndOtherOps)

_CMS_ConditionsAddressTheirSections() {
	Out := _CMS_Addressed([_CMS_Op("set_if_absent_when", "section", "g", "key", "k",
		"when", [Map("section", "cond", "key", "c"), Map("section", "other", "key", "c", "file", "companion.toml")])])
	AssertEqual("cond g", _CMS_Keys(Out["tables"]), "a condition section is a table, a companion file is not")
	AssertEqual("cond", _CMS_Keys(Out["sources"]), "a condition reads its section")
}
Test("config respell: conditions address the sections they read (config-respell-addressed-when)",
	_CMS_ConditionsAddressTheirSections)

_CMS_OnlyPendingStepsOfTheDriver() {
	Registry := Map("steps", [
		_CMS_Step(1, "ahk", [_CMS_Op("delete", "section", "past", "key", "k")]),
		_CMS_Step(2, "ahk", [_CMS_Op("delete", "section", "now", "key", "k")]),
		_CMS_Step(3, "ahk", [_CMS_Op("delete", "section", "next", "key", "k")]),
		_CMS_Step(3, "hs", [_CMS_Op("delete", "section", "mac", "key", "k")])])
	AssertEqual("next now", _CMS_Keys(ConfigMigrateRespellAddressed(Registry, "ahk", 2)["tables"]),
		"steps already applied and steps of another driver are ignored")
}
Test("config respell: only the pending steps of this driver address tables (config-respell-addressed-steps)",
	_CMS_OnlyPendingStepsOfTheDriver)





; ==========================================
; ==========================================
; ======= 2/ Rewritten spellings ===========
; ==========================================
; ==========================================

_CMS_Respell(Source, Tables, Sources := []) {
	return ConfigMigrateRespell(Source, Map("tables", _CMS_Set(Tables*), "sources", _CMS_Set(Sources*)))
}

_CMS_Rewrites(Expected, Source, Tables, Sources := []) {
	Actual := _CMS_Respell(Source, Tables, Sources)
	Assert(StrCompare(Actual, Expected, true) == 0,
		"respelled bytes differ: " . StrReplace(StrReplace(Source . " -> " . Actual, "`r", "\r"), "`n", "\n"))
}

_CMS_DottedKeysBecomeHeaders() {
	Source := "[hotstrings]`nautocorrection.names.enabled = false`nother = 1`n"
	_CMS_Rewrites("[hotstrings]`nother = 1`n`n[hotstrings.autocorrection.names]`nenabled = false`n`n",
		Source, ["hotstrings.autocorrection.names"])
	; A table below the addressed one is related too, so is one above it.
	_CMS_Rewrites("[h]`n`n[h.a.b]`nc = 1`n`n", "[h]`na.b.c = 1`n", ["h"])
	_CMS_Rewrites("[h]`n`n[h.a]`nb = 1`n`n", "[h]`na.b = 1`n", ["h.a.b.c"])
}
Test("config respell: dotted keys become headers (config-respell-dotted)", _CMS_DottedKeysBecomeHeaders)

_CMS_UnrelatedSpellingsAreLeftAlone() {
	for Source in [
		"[h]`na.b = 1`n",
		"a.b = 1`n",
		"[h.other]`nk = 1`n",
		'["q.r"]`nk = 1`n',
		"[ h . other ]`nk = 1`n",
		"[h]`nx = { y = 1 }`n",
		"[[list]]`na.b = 1`n"
	]
		AssertEqual(Source, _CMS_Respell(Source, ["hx", "a.bz"], ["hx"]), "nothing addresses " . Source)
	; A section whose name only shares a prefix is not below the addressed one.
	AssertEqual("[hotstringsx]`na.b = 1`n", _CMS_Respell("[hotstringsx]`na.b = 1`n", ["hotstrings"]))
	; Spaces inside a plain header are not a respelling: the flat model reads it.
	AssertEqual("[ h . a ]`nk = 1`n", _CMS_Respell("[ h . a ]`nk = 1`n", ["h.a"]))
	; A plain one-value key under its own header needs nothing.
	AssertEqual("[h]`nk = 1`n", _CMS_Respell("[h]`nk = 1`n", ["h"], ["h"]))
}
Test("config respell: unrelated and already plain spellings keep every byte (config-respell-unrelated)",
	_CMS_UnrelatedSpellingsAreLeftAlone)

_CMS_QuotedSpellingsBecomePlain() {
	_CMS_Rewrites("[h]`nk = 1`n`n", '[h]`n"k" = 1`n', ["h"])
	_CMS_Rewrites("[h.a]`nk = 1`n`n", '["h".a]`nk = 1`n', ["h.a"])
	; A literal-string key is a quoted segment as well.
	_CMS_Rewrites("[h]`nk = 1`n`n", "[h]`n'k' = 1`n", ["h.k"])
	; A dotted key at the root opens its first segment.
	_CMS_Rewrites("z = 1`n`n[a.b]`nc = 2`n`n", "z = 1`na.b.c = 2`n", ["a.b"])
}
Test("config respell: quoted segments become plain headers (config-respell-quoted)",
	_CMS_QuotedSpellingsBecomePlain)

_CMS_InlineTablesOpenOnlyOnTheWayToASection() {
	Source := "[a]`nb = { c = 1, d = { e = 2 } }`n"
	_CMS_Rewrites("[a]`n`n[a.b]`nc = 1`nd = {e = 2}`n`n", Source, ["a.b"], ["a.b"])
	_CMS_Rewrites("[a]`n`n[a.b]`nc = 1`n`n[a.b.d]`ne = 2`n`n", Source, ["a.b.d"], ["a.b.d"])
	; A source above an inline table opens it, a table not read does not.
	AssertEqual(Source, _CMS_Respell(Source, ["a.b"], []), "no op reads the inline table")
	; An empty inline table keeps a header of its own.
	_CMS_Rewrites("[a]`n`n[a.b]`n`n", "[a]`nb = {}`n", ["a.b"], ["a.b"])
}
Test("config respell: inline tables open only on the way to an addressed section (config-respell-inline)",
	_CMS_InlineTablesOpenOnlyOnTheWayToASection)

_CMS_ValuesKeepTheirSourceText() {
	_CMS_Rewrites("[h]`n`n[h.a]`nhex = 0x1F`nliteral = 'x y'`n`n",
		"[h]`na.hex = 0x1F`na.literal = 'x y'`n", ["h.a"])
	; A token holding a comment marker or a newline is rendered again instead.
	_CMS_Rewrites('[h]`n`n[h.a]`nnote = "x # y"`n`n', "[h]`na.note = 'x # y'`n", ["h.a"])
	Multi := "[h]`na.list = [`n  1,`n  2,`n]`n"
	_CMS_Rewrites("[h]`n`n[h.a]`nlist = [1, 2]`n`n", Multi, ["h.a"])
}
Test("config respell: values keep their source text (config-respell-tokens)", _CMS_ValuesKeepTheirSourceText)

_CMS_ForeignRecordsAndLineEndingsStay() {
	Bom := Chr(0xFEFF)
	Source := Bom . "# header comment`r`n[keep]`r`nx  =  'y' # note`r`n`r`n[h]`r`na.b = 1`r`n"
	_CMS_Rewrites(Bom . "# header comment`r`n[keep]`r`nx  =  'y' # note`r`n`r`n[h]`r`n`r`n[h.a]`r`nb = 1`r`n`r`n",
		Source, ["h.a"])
	; A kept line without a terminator gets the file's one before the new block.
	_CMS_Rewrites("[keep]`nx = 1`n`n[a]`nb = 2`n`n", "a.b = 2`n[keep]`nx = 1", ["a"])
}
Test("config respell: foreign records, BOM and CRLF are preserved (config-respell-foreign)",
	_CMS_ForeignRecordsAndLineEndingsStay)

_CMS_OutermostRootOwnsItsSubtree() {
	; Both a quoted header and a dotted key below it respell: one block each.
	_CMS_Rewrites("[h]`nk = 2`n`n[h.a]`nj = 1`n`n",
		'["h"]`nk = 2`n[h.a]`nj = 1`n', ["h"])
	_CMS_Rewrites("[h.a]`nj = 1`n`n[h.a.b]`nc = 3`n`n",
		'[h.a]`n"j" = 1`nb.c = 3`n', ["h.a"])
}
Test("config respell: an outer respelled table owns every record below it (config-respell-nested)",
	_CMS_OutermostRootOwnsItsSubtree)

_CMS_UnrepresentableSourcesAreRefused() {
	; A dotted key inside a table array element reaches no plain table.
	AssertThrows(() => _CMS_Respell('["a".b]`nk = 1`n[[a]]`nj = 1`n', ["a.b"]),
		"a table-array parent cannot be respelled as a header")
	AssertThrows(() => _CMS_Respell("[h]`na.b = 1`na.b = 2`n", ["h.a"]),
		"a duplicated key is not a readable document")
}
Test("config respell: a source that cannot be rewritten exactly is refused (config-respell-refusal)",
	_CMS_UnrepresentableSourcesAreRefused)
