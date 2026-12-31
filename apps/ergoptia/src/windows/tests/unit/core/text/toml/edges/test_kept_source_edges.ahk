; tests/unit/core/text/toml/edges/test_kept_source_edges.ahk

; ==============================================================================
; MODULE: Edges of the Kept Source
; DESCRIPTION:
; A save writes its own rows and keeps the user's lines. These are the places
; where the two meet: blanks that are no text of the user, spellings that stay,
; and the names whose change is refused rather than guessed.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_config_document_edits.ahk

; Blanks and line breaks around a row the save owns are nothing of the user's.
_TKSE_OwnedFile() {
	Candidate := Chr(0xFEFF) . "[a]`nk = 2`n"
	for Source in ["[a]`r`nk = 1`r`n`r`n", "[a] `r`nk = 1", "[a]`t`r`nk = 1", "`t[a]`nk = 1", " [a]`nk = 1", "[a]`nk = 1`n `t`r`n"]
		AssertTrue(_TOML_RetainForeignRecords(Source, Candidate, [_TCWR_Set("a", "k", 2)], []) == Candidate, "case " . A_Index)
	Kept := _TOML_RetainForeignRecords("[a] # mine`r`nk = 1`r`n", Candidate, [_TCWR_Set("a", "k", 2)], [])
	AssertEqual(Chr(0xFEFF) . "[a] # mine`r`nk = 2`r`n", Kept, "a comment is")
}
Test("toml writer: blanks are no text of the user (kept-source-edges)", _TKSE_OwnedFile)

_TKSE_Refusals() {
	Admit(Source, Before, After, Candidate, Updates := [], Prefixes := []) =>
		TOML_AdmitWriterCandidate(Source, Before, After, Candidate, Updates, Prefixes)["preserve_source"]
	One := Map("a", Map("k", 1)), Two := Map("a", Map("k", 2))
	Inline := 'hotstrings = { terminators = [], x = 1 }`n'
	_TLSB_Rows(Admit, [
		["ValueError: The physical TOML candidate differs from the requested model", "[a]`nk = 1`n", One, Two, "[a]`nk = 3`n", [_TCWR_Set("a", "k", 3)]],
		["ValueError: The inline candidate differs outside its admitted partitions", Inline . "[a]`nk = 1`n", One, Two, "[a]`nk = 3`n", [_TCWR_Set("a", "k", 3)]],
		["ValueError: An inline or array parent cannot lend namespace replacement authority", Inline . "[[a.b]]`nk = 1`n", Map("a.b", Map("k", 1)), Map(), "", [], ["A"]],
		["ValueError: An array cannot lend inline sibling write authority", Inline . "[[a.b.c]]`nk = 1`n", Map("a.b.c", Map("k", 1)), Map(), "", [_TCWR_Set("A", "B", 1)]],
		["ValueError: The record owner requires its dedicated typed editor", Inline, Map(), Map(), "", [_TCWR_Set("hotstrings", "Terminator_States", 1)]]])
	_TLSB_Rows(_TOML_RewrittenLineTail, [["ValueError: A configuration assignment lost its source delimiter", "words"], ["s: # c", 'a="x" # c'], ["s:`r`n", "a = 1`r`n"]])
}
Test("toml writer: a file that would not say what was asked is refused (kept-source-edges)", _TKSE_Refusals)

; The one line that holds the hotstring settings is changed inside its braces.
_TKSE_InlineParent() {
	Parent(Source) {
		Document := TOML_ParseDocument(Source, , &Physical)
		return _TOML_InlineTerminatorParent(Physical, Document)
	}
	_TLSB_Rows(Parent, [["i:1", "# c`nhotstrings = { terminators = [] }`n"], ["i:0", "x = 1`n[hotstrings]`nterminators = []`n"], ["i:0", "[s]`nhotstrings = 1`n[hotstrings]`nterminators = []`n"], ["i:0", "x = 1`n"]])
	Source := "# top`nhotstrings = { terminators = [], x = 1 }`n[s]`nhotstrings = 5`n", Sections := Map("s", Map("hotstrings", 5))
	Edit(Updates) => TOML_AdmitWriterCandidate(Source, Sections, Sections, "[s]`nhotstrings = 5`n", Updates, [])
	Result := Edit([_TCWR_Set("hotstrings", "x", 2)])
	AssertEqual(Chr(0xFEFF) . "# top`nhotstrings = { terminators = [], x = 2}`n[s]`nhotstrings = 5`n", Result["content"])
	Document := TOML_ParseDocument(Source, , &Physical)
	Same := _TOML_AdmitInlineTerminatorParent(Source, Document, Physical, Sections, Sections, "[s]`nhotstrings = 5`n", [_TCWR_Set("hotstrings", "x", 1)], [])
	AssertEqual("{content=s:" . Source . "|preserve_source=i:1}", _TLSB_Show(Same), "a value it already has keeps the file")
	Document := TOML_ParseDocument("[[r]]`n[[s]]`n[[r]]`n", , &Physical)
	AssertEqual("[[s:r]|[s:s]]", _TLSB_Show(_TOML_ForeignArrayRoots(Physical)), "each list once, in the order of the file")
}
Test("toml writer: the line of the hotstring settings is found and edited in place (kept-source-edges)", _TKSE_InlineParent)

_TKSE_ConfigLines() {
	AssertEqual("", _TCWR_Mismatches([
		["t = 5 # c`n", "t={ a = 1 } # c`n", _TCWR_Set("", "t", 5)], ["t = {a = 2}`n", "t={ a = 1 }`n", _TCWR_Set("", "t", Map("a", 2))],
		["t = { a = 1 }`r`n", "t = { a = 1,`r`n b = 2 }`r`n", _TCWR_Delete("t", "b")], ["t = { a = 1 }`n", "t = { a = 1`t, b = 2 }`n", _TCWR_Delete("t", "b")],
		["refused: A TOML key contains an invalid escape", 't = { "\q" = 1, a = 1 }`n', _TCWR_Set("t", "a", 2)],
		["z = 2`n[s]`n[a]`nc = 3`n", "a.b = 1`nz = 2`n[s]`n", _TCWR_Set("a", "c", 3), "a"]]), "every row gives its stated file")
}
Test("toml config edit: a line is changed where it stands (kept-source-edges)", _TKSE_ConfigLines)

; The steps a save is made of, asked alone.
_TKSE_Steps() {
	_TLSB_Rows(_TOML_ConfigPath, [["[s:5]", 5], ["[s:a|s:b.c]", "a", "b.c"]])
	AssertTrue(_TKSE_Thrown(() => _TOML_ConfigPath("a", "b" . Chr(0) . "c")) != "", "a name cut by an end of text is refused")
	Document := Map("s", Map("a", Map("b", 1), "b", Map("x", 1)))
	Sibling(Paths) {
		Records := []
		for Path in Paths
			Records.Push({ Path: Path })
		return _TOML_ConfigLastDottedSibling(Records, ["s", "a", "c"], 1, [], Document)
	}
	_TLSB_Rows(Sibling, [["i:1", [["s", "a", "b"]]], ["i:0", [["s", "b", "x"]]], ["i:1", [["s", "a", "b"], ["s", "b", "x"]]], ["i:0", [["r", "a", "b"]]]])
	Empty := Map()
	_TOML_ConfigSet(Empty, ["a", "b"], { Delete: 1 })
	AssertEqual(0, Empty.Count, "removing what is not there makes no table")
	NewRows(Value, Covered*) {
		_TOML_ConfigInlineNewRows(Value, [], Covered, Rows := [])
		return Rows
	}
	_TLSB_Rows(NewRows, [["[s:m = {k = 1}]", Map("m", Map("k", 1)), ["z"]], ["[s:m.k = 1]", Map("m", Map("j", 2, "k", 1)), ["m", "j"]]])
	_TLSB_Rows(_TOML_ConfigInlineValue, [["s: 5 ", " { a = 1 } ", Map("a", 1), 5, ["t"], Map()],
		["ValueError: An inline member has no unique semantic destination", "{ m.k = 1 }", Map("m", Map("k", 1)), Map("m", 5), ["t"], Map()]])
}
Test("toml config edit: each step answers for the place it is given (kept-source-edges)", _TKSE_Steps)

; The type of the error Callback raises, "" when it returns.
_TKSE_Thrown(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err)
	return ""
}
