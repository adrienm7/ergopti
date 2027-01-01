; tests/unit/core/text/toml/edges/test_snapshot_edges.ahk

; ==============================================================================
; MODULE: Edges of the Configuration Snapshot
; DESCRIPTION:
; Which cache counts as the one the start published, when two snapshots differ
; by the least thing, and what a name without letters is taken for.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk

; The start's cache is known by its identity, and only once a snapshot owns it.
_TSNE_BootCache() {
	global ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots
	Saved := [ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots], Cache := Map()
	try {
		ConfigurationFile := "C:\snapshot-edges.toml"
		for State in [[Map(), Map()], [Map(ConfigurationFile, Cache), Map()], [Map(ConfigurationFile, Map()), Map(ConfigurationFile, { Cache: Cache })],
				[Map(ConfigurationFile, Cache), Map(ConfigurationFile, { Cache: Map() })]] {
			_ParseTomlCache := State[1], _ConfigTomlSnapshots := State[2]
			AssertExact(0, ConfigTomlBootSnapshot(Cache), "case " . A_Index)
		}
		ConfigurationFile := "", _ParseTomlCache := Map("", Cache), _ConfigTomlSnapshots := Map("", { Cache: Cache })
		AssertExact(0, ConfigTomlBootSnapshot(Cache), "without a file there is no start's cache")
	} finally ConfigurationFile := Saved[1], _ParseTomlCache := Saved[2], _ConfigTomlSnapshots := Saved[3]
}
Test("config snapshot: another cache is never taken for the start's (snapshot-edges)", _TSNE_BootCache)

; The same three kinds, made from a class of another name that says the same type.
class _TSNE_Map extends Map {
}
class _TSNE_Array extends Array {
}
class _TSNE_Object extends Object {
}

_TSNE_Differences() {
	Odd := TOML_Bool(1), Other := TOML_Bool(1)
	Odd.Value := "a", Other.Value := "a"
	Rows := [["i:1", Map("a", {}), Map("a", {})], ["i:0", Map("a", {}), Map("b", {})], ["i:0", { a: {} }, { b: {} }], ["i:1", { a: {} }, { a: {} }],
		["i:0", Odd, Other], ["i:1", TOML_Bool(1), TOML_Bool(1)]]
	for Pair in [[Map, _TSNE_Map], [Array, _TSNE_Array], [Object, _TSNE_Object]] {
		Pair[2].Prototype.__Class := Pair[1].Prototype.__Class
		AssertEqual(Type(Pair[1]()), Type(Pair[2]()))
		Rows.Push(["i:0", Pair[1](), Pair[2]()], ["i:0", Pair[2](), Pair[1]()], ["i:1", Pair[1](), Pair[1]()])
	}
	_TLSB_Rows(_ConfigTomlSnapshotEqual, Rows)
}
Test("config snapshot: two objects are equal only when made alike (snapshot-edges)", _TSNE_Differences)

_TSNE_EmptyNames() {
	Places(Source) {
		Text := ""
		for Row in ConfigTomlDecodeSnapshot(Source).Rows
			Text .= "<" . Row.Section . "|" . Row.Key . ">"
		return Text
	}
	_TLSB_Rows(Places, [["s:<metrics|a>", "metrics = { a = 1 }"], ['s:<""|metrics>', '"".metrics = { a = 1 }'], ['s:<metrics|a.b>', 'metrics."a.b" = { c = 1 }'], ['s:<metrics|a.b>', 'metrics."a.b" = 1']])
	Before := _ConfigTomlSnapshotReads
	try ConfigTomlReadSnapshot("")
	AssertEqual(Before + 1, _ConfigTomlSnapshotReads, "each read counts once")
}
Test("config snapshot: an empty name is a name of its own (snapshot-edges)", _TSNE_EmptyNames)

; Windows takes « C:/A.TOML » and « c:\a.toml » for one file: a save under one name
; may leave nothing kept under the other.
_TSNE_Spellings() {
	global ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots, _TomlFileCache, _TomlFileSectionCounts
	Saved := [ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots, _TomlFileCache, _TomlFileSectionCounts]
	Path := "C:\Edges\Snapshot.toml", Other := "c:/edges/SNAPSHOT.toml", Beside := "C:\Edges\Snapshot.toml.bak"
	; A timer of the driver may read its own file meanwhile: only these three count.
	Kept() {
		Text := ""
		for Held in [_ParseTomlCache, _ConfigTomlSnapshots, _TomlFileCache, _TomlFileSectionCounts] {
			for Name in Held
				Text .= (Name == Path ? "path " : Name == Other ? "other " : Name == Beside ? "beside " : "")
			Text .= "| "
		}
		return Text
	}
	Fill() {
		_ParseTomlCache := Map(), _ConfigTomlSnapshots := Map(), _TomlFileCache := Map(), _TomlFileSectionCounts := Map()
		for Name in [Path, Other, Beside] {
			Cache := Map()
			_ParseTomlCache[Name] := Cache, _ConfigTomlSnapshots[Name] := { Cache: Cache, Source: "a = 1", Document: Cache }
			_TomlFileCache[Name] := "a = 1", _TomlFileSectionCounts[Name] := Map()
		}
	}
	try {
		ConfigurationFile := Path
		Fill()
		_TOML_InvalidateParseCache(Other)
		AssertEqual("beside | path beside other | path beside other | path beside other | ", Kept(), "what was parsed of the file")
		Fill()
		_ParseTomlGroupConfig_InvalidatePath(Other)
		AssertEqual("path beside other | path beside other | beside | beside | ", Kept(), "what was read of the file")
		Fill(), Stale := _ConfigTomlSnapshots[Path].Document
		AssertTrue(ConfigTomlSourceDocument("a = 1") == Stale, "a published snapshot is served")
		_TOML_InvalidateParseCache(Other)
		AssertFalse(ConfigTomlSourceDocument("a = 1") == Stale, "and no more after a save under another name")
	} finally ConfigurationFile := Saved[1], _ParseTomlCache := Saved[2], _ConfigTomlSnapshots := Saved[3], _TomlFileCache := Saved[4], _TomlFileSectionCounts := Saved[5]
}
Test("config snapshot: a file is forgotten under every spelling of its path (snapshot-edges)", _TSNE_Spellings)
