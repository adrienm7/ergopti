; tests/unit/settings/engine/migration/records/test_record_scan_bytes.ahk

; ==============================================================================
; MODULE: Migration Record Scan and Render Bytes
; DESCRIPTION:
; What the physical record scan answers for hand-written spellings a careless
; scanner would cut in the wrong place, and the exact bytes the renderer writes
; around an edit: line ends, indentation, blank lines and untouched neighbors.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Lines and records =======
; ====================================
; ====================================

; "key first-last" for each record, with "m" after one holding a multiline string.
_RSB_Shape(Source) {
	Text := ""
	for Record in _ConfigMigrateRecordScan(Source).Records
		Text .= (A_Index > 1 ? " " : "") . Record.Key . " " . Record.First . "-" . Record.Last
			. (Record.MultilineString ? "m" : "")
	return Text
}

_RSB_LinesKeepTheirEnds() {
	Text := ""
	for Line in _ConfigMigrateRecordLines("a`r`nb`nc`rd")
		Text .= "<" . Line.Text . "|" . StrReplace(StrReplace(Line.Eol, "`r", "R"), "`n", "N") . ">"
	AssertEqual("<a|RN><b|N><c|R><d|>", Text, "a last line of one character is still a line")
}
Test("config migrate records: every line keeps its text and its own line end (record-lines)", _RSB_LinesKeepTheirEnds)

_RSB_ValuesEndWhereTomlEndsThem() {
	Three := Chr(34) . Chr(34) . Chr(34)
	for Row in [
		["an escaped quote does not close a multiline string", "x = " . Three . "a\" . Three . " [ b" . Three . "`ny = 1", "x 1-1m y 2-2"],
		["an escaped backslash does not hide the closing quotes", "x = " . Three . "a\\" . Three . "`ny = 1", "x 1-1m y 2-2"],
		["an empty multiline string is closed at once", "x = " . Three . Three . "`ny = 1", "x 1-1m y 2-2"],
		["a bracket in a comment opens nothing", "x = 1 # [`ny = 1", "x 1-1 y 2-2"],
		["an empty string is closed at once", 'x = ["", 1]`ny = 1', "x 1-1 y 2-2"],
		["an escaped backslash does not hide the closing quote", 'x = ["\\", 1]`ny = 1', "x 1-1 y 2-2"],
		["an unclosed string owns its last bracket", 'x = "a[`ny = 1', "x 1-1 y 2-2"],
		["an empty literal string is closed at once", "x = ['', 1]`ny = 1", "x 1-1 y 2-2"],
		["the bracket right after a literal string counts", "x = ['a']`ny = 1", "x 1-1 y 2-2"],
		["an unclosed literal string owns the rest of its line", "x = '[b`ny = 1", "x 1-1 y 2-2"],
		["an array opened right after the equals sign may end lines later", "x=[1,`n2]`ny = 1", "x 1-2 y 3-3"],
		["an inline table on two lines is one record", "x = {`na = 1 }`ny = 2", "x 1-2 y 3-3"],
		["a multiline string opened on a later line marks its record", "x = [`n" . Three . "a" . Three . "`n]`ny = 1", "x 1-3m y 4-4"],
		["an indented comment is no record", "  # note [`ny = 1", "y 2-2"]
	]
		AssertEqual(Row[3], _RSB_Shape(Row[2]), Row[1])
}
Test("config migrate records: a value ends where TOML ends it (record-value-ends)", _RSB_ValuesEndWhereTomlEndsThem)

_RSB_HeadersAreReadWithoutTheirSpaces() {
	Scan := _ConfigMigrateRecordScan("root = 1`n`t[ a . b ] # note`nk = 1`n")
	AssertEqual(1, Scan.Headers.Length)
	AssertEqual("a.b", Scan.Headers[1].Section, "spaces around a segment are not part of its name")
	AssertTrue(Scan.Headers[1].Bare, "a spaced header is still a plain one")
	AssertEqual(0, Scan.Records[1].Header, "a value above the first header has no owner")
	AssertEqual("a.b", Scan.Records[2].Header.Section)
}
Test("config migrate records: a spaced header names the same section (record-header-spaces)",
	_RSB_HeadersAreReadWithoutTheirSpaces)

_RSB_UnclosedValuesAreRefused() {
	Three := Chr(34) . Chr(34) . Chr(34)
	for Source in ["a = [", "a = [ [ ]", "a = " . Three . "text"]
		_RCA_Refuses(_ConfigMigrateRecordScan.Bind(Source), "unterminated TOML assignment in the migration source")
}
Test("config migrate records: an unclosed value refuses the whole scan (record-unterminated)",
	_RSB_UnclosedValuesAreRefused)





; ========================
; ========================
; ======= 2/ Names =======
; ========================
; ========================

_RSB_KeysAreCutAtTheirEquals() {
	for Row in [["a=", "a"], ['"\\" = 1', '"\\"'], ['"" = 1', '""'], ["word", ""], ["  a.b  = 1", "a.b"]]
		AssertEqual(Row[2], _ConfigMigrateRecordAssignmentKey(Row[1]), "the key of " . Row[1])
}
Test("config migrate records: a key is the text before its equals sign (record-key-text)", _RSB_KeysAreCutAtTheirEquals)

_RSB_PathsMatchByWholeSegments() {
	for Row in [
		["a.b", ["a", "b"], true], ["a", ["a"], true],
		["a.b", ["a"], false], ["a", ["a", "b"], false],
		["a.b", ["a", "B"], false], ["a.b", ["x", "b"], false],
		["a.b", ["a.b"], false], ["a.b", false, false]
	]
		AssertEqual(Row[3], _ConfigMigrateRecordMatchesParts(Row[1], Row[2]), Row[1] . " and row " . A_Index)
	AssertFalse(_ConfigMigrateRecordPartsUnder(false, ["a"]), "an unreadable header is under nothing")
	AssertFalse(_ConfigMigrateRecordPartsUnder(["a"], false), "nothing is under an unreadable header")
}
Test("config migrate records: a path matches by whole, case-exact segments (record-path-match)",
	_RSB_PathsMatchByWholeSegments)





; =================================
; =================================
; ======= 3/ Rendered bytes =======
; =================================
; =================================

_RSB_Set(Section, Key, Value) {
	return { Section: Section, Key: Key, Value: Value }
}

_RSB_EditsWriteTheseBytes() {
	for Row in [
		["a first setting in an empty file", "", [_RSB_Set("a", "k", 1)], [], "[a]`nk = 1`n"],
		["a header without a line end gets one", "[a]", [_RSB_Set("a", "k", 1)], [], "[a]`nk = 1`n"],
		["a replaced last line stays without a line end", "[s]`nk = 1", [_RSB_Set("s", "k", 2)], [], "[s]`nk = 2"],
		["a key added after an unfinished line starts its own", "[s]`nk = 1", [_RSB_Set("s", "n", 2)], [], "[s]`nk = 1`nn = 2`n"],
		["a table added after an unfinished line starts its own", "x = 1", [_RSB_Set("a", "k", 1)], [], "x = 1`n`n[a]`nk = 1`n"],
		["a dropped table keeps the root and a longer name", "r = 1`n[source]`nk = 1`n[sourcex]`nk = 2`n", [], ["source"],
			"r = 1`n[sourcex]`nk = 2`n"],
		["a replaced value keeps its indentation", "[s]`n `t k = 1`n", [_RSB_Set("s", "k", 2)], [], "[s]`n `t k = 2`n"],
		["an unreadable header keeps its records", "[a b]`nk = 1`n", [_RSB_Set("z", "k", 1)], [], "[a b]`nk = 1`n`n[z]`nk = 1`n"],
		["a value may take the name of a dropped table", "[foo.bar]`nk = 1`n", [_RSB_Set("foo", "bar", 2)], ["foo.bar"],
			"[foo]`nbar = 2`n"],
		["a new line follows the file's line ends", "[a]`r`nx = 1`r`n", [_RSB_Set("a", "k", 1)], [], "[a]`r`nx = 1`r`nk = 1`r`n"]
	]
		AssertEqual(Row[5], _ConfigMigrateRenderRecords(Row[2], Row[3], Row[4])["content"], Row[1])
}
Test("config migrate records: an edit writes only its own bytes (record-render-bytes)", _RSB_EditsWriteTheseBytes)

_RSB_TheCallersScanIsRendered() {
	; The plan validates one scan; rendering another would write unchecked records.
	Scan := _ConfigMigrateRecordScan("[a]`nk = 1`n")
	AssertEqual("[a]`nk = 1`n", _ConfigMigrateRenderRecords("other = 1`n", [], [], Scan)["content"])
	AssertEqual("other = 1`n", _ConfigMigrateRenderRecords("other = 1`n", [], [])["content"], "no scan: the text is scanned")
}
Test("config migrate records: the renderer writes the scan its caller checked (record-render-scan)",
	_RSB_TheCallersScanIsRendered)
