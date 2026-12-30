; tests/unit/core/text/toml/edges/test_flat_file_edges.ahk

; ==============================================================================
; MODULE: Edges of the Flat Reader and Writer
; DESCRIPTION:
; What a read by sections skips without judging it, where a comment starts after
; many quotes, which abandoned stages a save removes, and what a rendered file
; keeps in order. Each row is one text or one save, with its whole answer.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk





; ============================
; ============================
; ======= 1/ Reading =========
; ============================
; ============================

_TFFE_Read() {
	Flat(Text, Filter := 0) => _ParseTomlFileImpl("flat-edges", false, false, Text, false, , Filter)
	Keep := (Section) => Section == "keep"
	_TLSB_Rows(Flat, [["{a={#k=i:1}}", '[a]`n"#k" = 1`n# k = 2`n#`n'],
		["{keep={y=i:1}|skip={}}", '[skip]`n"\u0000" = 1`n[keep]`ny = 1', Keep],
		['{a={x=[s:a ]|z=i:3}}', '[a]`nx = ["a\`n"]`nz = 3'],
		["ValueError: TOML string contains an unsupported Unicode scalar.", '"\u0000" = 1`n[a]'],
		["{keep={y=i:1}|skip={}}", '[skip]`nx=[`n["a"]`n]`n[keep]`ny = 1', Keep]])
	Three := StrReplace("xxx", "x", Chr(34)), Four := Three . Chr(34)
	_TLSB_Rows(TOML_StripInlineComment, [["s:" . Three . "a" . Four, Three . "a" . Four . "# c"],
		["s:" . Three . Three, Three . Three . "# c"], ["s:''''a'''", "''''a'''# c"]])
	Cut := "a" . Chr(0) . "\n"
	AssertEqual(4, StrLen(TOML_UnescapeBasicStringContents(Cut)), "a text TOML forbids comes back as written")
	AssertEqual("ValueError", _TFFE_Raised(() => TOML_EscapeBasicStringContents(Cut)))
	_TLSB_Rows(TOML_CoerceValue, [["s:mutated", "mutated"], ["s:", ""], ["s:", "  "]])
}
Test("toml flat reader: a skipped section is not judged and a comment starts after its quotes (flat-file-edges)", _TFFE_Read)

_TFFE_Raised(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err)
	return ""
}

_TFFE_ConfigPath() {
	_TLSB_Rows(ResolveConfigPath, [["s:C:\d", "", "C:\d"], ["s:C:\d", " _ ", "C:\d"], ["s:C:\own", " C:\own ", "C:\d"], ["s:_x", "_x", "C:\d"]])
}
Test("toml paths: an empty or underscore path is the default one (flat-file-edges)", _TFFE_ConfigPath)





; ============================
; ============================
; ======= 2/ Writing =========
; ============================
; ============================

_TFFE_Render() {
	Named := { ToString: (*) => "x" }
	_TLSB_Rows(TOML_RenderValue, [['s:"x"', Named], ["s:5", 5], ['s:"5"', "5"]])
	_TLSB_Rows(TOML_RenderKey, [['s:"1.5"', 1.5], ["i:5", 5]])
}
Test("toml writer: an object is written as the text it gives (flat-file-edges)", _TFFE_Render)

; The text TOML_BatchWrite leaves in a file that held Source.
_TFFE_Saved(Folder, Source, Updates, Prefixes := []) {
	Path := Folder . "\saved_" . Random(1, 999999999) . ".toml"
	FileAppend(Source, Path, "UTF-8-RAW")
	Answer := TOML_BatchWrite(Path, Updates, Prefixes)
	return Answer . " " . StrReplace(FSReadUtf8Exact(Path), Chr(0xFEFF), "^")
}

_TFFE_Save(Folder) {
	Two := [_TCWR_Set("b", "x", 1), _TCWR_Set("c", "y", 1)]
	_TLSB_Rows(_TFFE_Saved, [
		; Keys are sorted as a reader sorts them, whatever their case.
		["s:1 ^[a]`nb = 1`nC = 2`n", Folder, "", [_TCWR_Set("a", "C", 2), _TCWR_Set("a", "b", 1)]],
		["s:1 ^[a]`n5 = 1`n", Folder, "", [_TCWR_Set("a", 5, 1)]],
		; What is replaced goes with its comments, so the rest is a file of the driver's own.
		["s:1 ^[b]`nx = 1`n`n`n`n`n`n[c]`ny = 1`n", Folder, "[a]`nk = 1 # c`n[b]`nx = 1`n[c]`ny = 2`n", Two, ["a"]]])
}
Test("toml writer: a file of the driver's own is written in its own order (flat-file-edges)", () => _TFRB_InFolder(_TFFE_Save))

; A save asks nobody when its caller names nobody to ask.
_TFFE_Unasked(Folder) {
	Path := Folder . "\unasked.toml"
	AssertExact(true, _TOML_BatchWriteImpl(Path, [], [], "write"))
	AssertExact(true, _TOML_BatchWriteImpl(Path, [_TCWR_Set("a", "x", 1)], [], "write"))
	AssertEqual("^[a]`nx = 1`n", StrReplace(FSReadUtf8Exact(Path), Chr(0xFEFF), "^"))
}
Test("toml writer: a save without an admission to ask is written (flat-file-edges)", () => _TFRB_InFolder(_TFFE_Unasked))

; A replaced table is taken out of the text before the merge: one reading more, with
; the byte order mark when the file has one.
_TFFE_ReplacedReading(Folder) {
	Path := Folder . "\read.toml"
	Units(Source) {
		return _TFRB_Counted(() => _TOML_BatchWriteImpl(Path, [_TCWR_Set("b", "x", 1)], ["a"], "build", Source, 1))["toml.document_chars"]
	}
	Text := "[a]`nk = 1`n[b]`nx = 1`n"
	_TLSB_Rows(Units, [["i:" . Units(Text) + 3, Chr(0xFEFF) . Text]])
}
Test("toml writer: the byte order mark follows the text through a replacement (flat-file-edges)", () => _TFRB_InFolder(_TFFE_ReplacedReading))

; Another reader finds the file gone unreadable while a save reads it.
_TFFE_LostMeanwhile(Folder) {
	global _LOGGER_TEST_SINK, _TomlReadFailures, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Path := Folder . "\lost.toml", Source := "[a]`nx = [1,", Answer := "", Said := [], Saved := _LOGGER_TEST_SINK
	FileAppend(Source, Path, "UTF-8-RAW")
	Listen(Line) {
		if InStr(Line, "[TomlParse]")
			_TomlReadFailures[Path] := true
		else if InStr(Line, "[TomlWrite]")
			Said.Push(Line)
	}
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	LoggerSetTestSink(Listen)
	try Answer := TOML_BatchWrite(Path, [_TCWR_Set("a", "y", 1)])
	finally _LOGGER_TEST_SINK := Saved
	AssertExact(false, Answer)
	AssertEqual(1, Said.Length)
	AssertContains(Said[1], "the current contents could not be read")
	AssertEqual(Source, FileRead(Path, "UTF-8"))
}
Test("toml writer: a file another reader could not read is not written (flat-file-edges)", () => _TFRB_InFolder(_TFFE_LostMeanwhile))

; A first file is stamped with the schema it follows, whatever its first setting is.
_TFFE_FirstFile(Folder) {
	Built(Section, Key) => InStr(TOML_BuildConfigUpdatedContent(Folder . "\none.toml", [_TCWR_Set(Section, Key, 1)])["content"], "schema_version = ") > 0
	_TLSB_Rows(Built, [["i:1", "", "k"], ["i:1", "a", "k"], ["i:1", "a", "_meta"]])
}
Test("toml writer: a first configuration says which schema it follows (flat-file-edges)", () => _TFRB_InFolder(_TFFE_FirstFile))

_TFFE_Stages(Folder) {
	Path := Folder . "\kept.toml", Stage := Path . ".4294967295-1.tmp"
	; Whether a stage of this age goes when stages of MaxAgeMs may.
	Removed(Seconds, MaxAgeMs) {
		FileAppend("x", Stage)
		FileSetTime(DateAdd(A_Now, -Seconds, "Seconds"), Stage)
		_TOML_ReapStaleTemps(Path, MaxAgeMs)
		Gone := !FileExist(Stage)
		if !Gone
			FileDelete(Stage)
		return Gone
	}
	; Ten hours old, against eighteen seconds more, then against that very age.
	_TLSB_Rows(Removed, [["i:0", 36000, 36018000], ["i:1", 36000, 36000000], ["i:1", 36000, 35982000]])
	AssertEqual(60000, StaleTempAgeMs(), "a minute tells an abandoned stage from a slow writer")
}
Test("toml writer: only a stage old enough is removed (flat-file-edges)", () => _TFRB_InFolder(_TFFE_Stages))
