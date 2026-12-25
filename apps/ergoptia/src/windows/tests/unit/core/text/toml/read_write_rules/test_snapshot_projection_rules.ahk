; tests/unit/core/text/toml/read_write_rules/test_snapshot_projection_rules.ahk

; ==============================================================================
; MODULE: Configuration Snapshot Projection Rules
; DESCRIPTION:
; One decode of config.toml gives every boot reader its rows, its section cache
; and its table arrays. These cases pin which section and key a record gets, the
; text kept beside its value, and when a shared decode is served again.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TSNP_Rows(Rows) {
	Report := ""
	for Row in Rows
		Report .= "<" . Row.Section . "> <" . Row.Key . "> " . Row.Raw . " " . _TLSB_Show(Row.Value) . " " . _TLSB_Show(Row.Typed)
			. (Row.HasOwnProp("ChildRaw") ? " " . _TLSB_Show(Row.ChildRaw) : "") . "`n"
	return Report
}

_TSNP_Records() {
	Snapshot := ConfigTomlDecodeSnapshot('top = 1`n[script]`nlocale = "en" # c`nconfirm_quit = true`n[a]`nt = { x = true, y.z = "s" }`nl = [true]`n"p.q" = 0x10`n')
	AssertEqual('<> <top> 1 i:1 i:1 i:0`n<script> <locale> "en" s:en s:en i:0`n<script> <confirm_quit> true i:1 bool:1 i:0`n'
		. '<a> <t> { x = true, y.z = "s" } {x=i:1|y={z=s:s}} {x=bool:1|y={z=s:s}} {x=s:true|y={z=s:"s"}}`n'
		. '<a> <l> [true] [i:1] [bool:1] i:0`n<a> <p.q> 0x10 i:16 i:16 i:0`n', _TSNP_Rows(Snapshot.Rows))
	AssertEqual("{={top=i:1}|a={l=[i:1]|p.q=i:16|t={x=i:1|y={z=s:s}}}|script={confirm_quit=i:1|locale=s:en}}", _TLSB_Show(Snapshot.Cache))
	AssertEqual("0 0", Snapshot.SkippedRecords . " " . Snapshot.ArrayRows.Length)
	AssertFalse(Snapshot.Cache["a"]["l"] == Snapshot.Rows[5].Value, "a row and the cache never share one array")
	AssertTrue(Snapshot.Document["script"]["confirm_quit"] is TOML_Bool)
}
Test("config snapshot rules: a record keeps its literal text, without the comment, beside its native and typed values", _TSNP_Records)

_TSNP_InlineSections() {
	Snapshot := ConfigTomlDecodeSnapshot('script = { locale = "en", confirm_quit = 1 }`nhotstrings = { personal = { "x.y" = { enabled = true } } }`n'
		. 'other = { k = { v = 1 } }`n"script.x" = { a = 1 }`n')
	AssertEqual('<script> <confirm_quit> 1 i:1 i:1 i:0`n<script> <locale> "en" s:en s:en i:0`n<hotstrings.personal."x.y"> <enabled> true i:1 bool:1 i:0`n'
		. '<> <other> { k = { v = 1 } } {k={v=i:1}} {k={v=i:1}} {k={v=s:1}}`n<> <script.x> { a = 1 } {a=i:1} {a=i:1} {a=s:1}`n', _TSNP_Rows(Snapshot.Rows))
	Record := ConfigTomlDecodeSnapshot("hotstrings.autocorrection = { brands_consumer = { enabled = 1 } }`n").Rows
	AssertEqual("<hotstrings.autocorrection> <brands_consumer> {enabled = 1} {enabled=i:1} {enabled=i:1} {enabled=s:1}`n", _TSNP_Rows(Record), "a feature record stays one row")
}
Test("config snapshot rules: only a declared section expands its inline table", _TSNP_InlineSections)

_TSNP_TableArrays() {
	Snapshot := ConfigTomlDecodeSnapshot("[[r]]`nk = 1`n[[r]]`n[r.s]`nq = 1`n[[r.n]]`nw = 1`n [[p.'l.m']]`nk = true`n[p]`nz = 1`n")
	AssertEqual("<> <r> [{k = 1}, {n = [{w = 1}], s = {q = 1}}] [{k=i:1}|{n=[{w=i:1}]|s={q=i:1}}] [{k=i:1}|{n=[{w=i:1}]|s={q=i:1}}]`n"
		. "<p> <l.m> [{k = true}] [{k=i:1}] [{k=bool:1}]`n", _TSNP_Rows(Snapshot.ArrayRows), "each outer array is named once")
	AssertEqual(4, Snapshot.SkippedRecords)
	AssertEqual("<p> <z> 1 i:1 i:1 i:0`n", _TSNP_Rows(Snapshot.Rows))
	AssertEqual("{p={z=i:1}}", _TLSB_Show(Snapshot.Cache))
}
Test("config snapshot rules: table arrays are named and never enter the cache", _TSNP_TableArrays)

_TSNP_Helpers() {
	Document := Map("a", Map("l", [1], "t", Map("x", 1)), "s", 5)
	Owner := "ValueError: Configuration record has no semantic owner"
	_TLSB_Rows(_ConfigTomlArrayMember, [["i:1", Document, ["a", "l", "x"]], ["i:0", Document, ["a", "l"]], ["i:0", Document, ["a", "t", "x"]], ["i:0", Document, ["zz"]], [Owner, Document, ["zz", "x"]], [Owner, Document, ["s", "x", "y"]]])
	_TLSB_Rows(_ConfigTomlSection, [["s:", ["a"]], ["s:a", ["a", "b"]], ['s:a."b.c"', ["a", "b.c", "d"]]])
	_TLSB_Rows(_ConfigTomlRawTree, [["{a=s:1|b={c=s:'x'}}", Map("a", 1, "b", Map("c", "x")), "{a = 1, b.c = 'x'}"], ["{a=s:1}", Map("a", 1), Map("a", "1")], ["ValueError: Configuration inline record lost its source child", Map("z", 1), "{a = 1}"]])
	_TLSB_Rows(_ConfigTomlDynamicPersonal, [["i:1", ["hotstrings", "personal"]], ["i:1", ["hotstrings", "personal", ""]], ["i:0", ["hotstrings"]], ["i:0", ["Hotstrings", "personal"]], ["i:0", ["hotstrings", "Personal"]], ["i:0", "hotstrings.personal"]])
	Source := Map("b", TOML_Bool(1), "l", [TOML_Bool(0), Map("x", 1)])
	Copy := _ConfigTomlNativeValue(Source, false)
	AssertEqual("{b=bool:1|l=[bool:0|{x=i:1}]}", _TLSB_Show(Copy))
	AssertEqual("{b=i:1|l=[i:0|{x=i:1}]}", _TLSB_Show(_ConfigTomlNativeValue(Source)))
	AssertFalse(Copy["b"] == Source["b"] || Copy["l"] == Source["l"] || Copy["l"][2] == Source["l"][2], "a typed copy shares nothing")
}
Test("config snapshot rules: sections, array members and inline text resolve by exact names", _TSNP_Helpers)

_TSNP_BootValues() {
	Read(Section, Key, Rows*) {
		AssertTrue(ConfigTomlBootSnapshotValue({ Rows: Rows }, Section, Key, &Value))
		return Value
	}
	Level(Value, Raw, Section := "script", Key := "log_level") => { Section: Section, Key: Key, Value: Value, Raw: Raw }
	_TLSB_Rows(Read, [["s:INFO", "script", "log_level"], ["s:DEBUG", "script", "log_level", Level("DEBUG", '"DEBUG" # c')], ["s:INFO", "script", "log_level", Level("LOUD", '"LOUD"')], ["s:INFO", "script", "log_level", Level("DEBUG", "DEBUG")],
		["s:DEBUG", "script", "log_level", Level(1, "1", "other"), Level(1, "1", , "other"), Level("DEBUG", '"DEBUG"'), Level("ERROR", '"ERROR"')],
		["Error: Missing required feature manifest default: script.zz", "script", "zz"]])
}
Test("config snapshot rules: a boot value falls back to the shipped default", _TSNP_BootValues)

_TSNP_PublishedCache() {
	global ConfigurationFile
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Body(Path) {
		global ConfigurationFile := Path
		Cache := ParseConfigTomlFile(Path)
		Value := "untouched"
		AssertFalse(ConfigTomlTryReadBootValue(Map(), "script", "log_level", &Value), "a cache of its own has no source")
		AssertEqual("untouched", Value)
		AssertTrue(ConfigTomlTryReadBootValue(Cache, "script", "log_level", &Value))
		AssertEqual("DEBUG", Value)
		Text := FSReadStrict(Path)
		AssertTrue(ConfigTomlSourceDocument(Text) == _ConfigTomlSnapshots[Path].Document, "the admitted text serves its own document")
		AssertFalse(ConfigTomlSourceDocument(Text . "# c") == _ConfigTomlSnapshots[Path].Document)
		_TOML_InvalidateParseCache(Path)
		AssertFalse(ConfigTomlSourceDocument(Text) == _ConfigTomlSnapshots[Path].Document, "a retired generation serves nothing")
		AssertFalse(ConfigTomlTryReadBootValue(Cache, "script", "log_level", &Value), "nor does it answer a boot value")
		Cache := ParseConfigTomlFile(Path)
		for Other in ["", Path . "x"] {
			ConfigurationFile := Other
			AssertFalse(ConfigTomlTryReadBootValue(Cache, "script", "log_level", &Value))
		}
	}
	try _FMS_WithSource("projection_rules", '[script]`nlog_level = "DEBUG"`n', Body)
	finally ConfigurationFile := IsSet(Saved) ? Saved : unset
	_TLSB_Rows(ConfigTomlSourceDocument, [["TypeError: Configuration source must be a String", 5]])
}
Test("config snapshot rules: boot values and documents come from the published generation only", _TSNP_PublishedCache)

_TSNP_BootRefusal() {
	Body(Path) {
		global _ConfigBootReadFailed := false
		AssertEqual("{}", _TLSB_Show(ParseConfigTomlFile(Path)))
		AssertTrue(_ConfigBootReadFailed, "the session keeps its write protection")
		AssertFalse(TOML_WriteRefusal(Path) == "")
		AssertFalse(_ConfigTomlSnapshots.Has(Path))
	}
	_FMS_WithSource("projection_refusal", "[a]`nx = 1`nx = 2`n", Body)
}
Test("config snapshot rules: a source that cannot be admitted blocks the session's writes", _TSNP_BootRefusal)

_TSNP_SharedDecode() {
	static Sequence := 0
	Sequence += 1
	Tag := "decode_rules_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Sequence
	Text(Name) => Tag . Name . " = 1"
	First := ConfigTomlDecodeSnapshotShared(Text("a"))
	Added := _TFRB_Counted(() => AssertTrue(ConfigTomlDecodeSnapshotShared(Text("a")) == First))
	AssertEqual("{config.snapshot_shared_hit=i:1}", _TLSB_Show(Added))
	AssertFalse(ConfigTomlDecodeSnapshotShared(Text("A")) == First, "case is part of the text")
	loop 2
		ConfigTomlDecodeSnapshotShared(Text("n" . A_Index))
	AssertTrue(ConfigTomlDecodeSnapshotShared(Text("a")) == First, "four decodes are kept")
	ConfigTomlDecodeSnapshotShared(Text("n3"))
	Added := _TFRB_Counted(() => AssertFalse(ConfigTomlDecodeSnapshotShared(Text("a")) == First))
	AssertEqual(1, Added["config.snapshot_shared_miss"], "the fifth drops the oldest")
	for Extra in [0, 1] {
		Long := "# " . Tag
		Long .= Format("{:" . (262144 + Extra - StrLen(Long)) . "}", "")
		Kept := ConfigTomlDecodeSnapshotShared(Long)
		AssertEqual(Extra ? 0 : 1, ConfigTomlDecodeSnapshotShared(Long) == Kept, "a text over 262144 characters is not kept")
	}
	_TLSB_Rows(ConfigTomlDecodeSnapshotShared, [["TypeError: Configuration source must be a String", 5]])
}
Test("config snapshot rules: the shared decode keeps four texts of bounded size", _TSNP_SharedDecode)

_TSNP_ReadOwners() {
	global _ConfigTomlSnapshotReadOwners
	Saved := _ConfigTomlSnapshotReadOwners
	try {
		_ConfigTomlSnapshotReadOwners := Map()
		loop 33
			_ConfigTomlSnapshotReadOwnerCount("o" . A_Index)
		_ConfigTomlSnapshotReadOwnerCount("o1")
		Owners := ConfigTomlSnapshotReadOwnersTake()
		AssertEqual("32 2 0", Owners.Count . " " . Owners["o1"] . " " . Owners.Has("o33"), "the record stops at 32 owners and still counts them")
		AssertEqual("{}", _TLSB_Show(ConfigTomlSnapshotReadOwnersTake()), "taking the owners clears them")
	} finally _ConfigTomlSnapshotReadOwners := Saved
}
Test("config snapshot rules: snapshot reads are counted for a bounded set of owners", _TSNP_ReadOwners)
