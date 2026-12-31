; tests/unit/core/text/toml/edges/test_odd_texts.ahk

; ==============================================================================
; MODULE: Odd Texts
; DESCRIPTION:
; Texts a damaged file, another program or a direct caller can give: characters
; nobody types, half characters, two byte order marks, a rendered text that holds
; more than its writer puts there. Each is read or refused, never reinterpreted.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_config_document_edits.ahk

_TODD_Characters() {
	SO := Chr(14), VT := Chr(11), None := Chr(0)
	_TLSB_Rows(TOML_ParseDocument, [["{a=s:" . SO . "5}", "a = " . SO . "5"],
		["ValueError: TOML inline table members require a key and value", "t = { a = [1]," . SO . "}"],
		["ValueError: TOML inline table members require a key and value", "t = { a = [1]," . VT . "}"]])
	_TLSB_Rows(_TOML_RewrittenLineTail, [["s: # c", "a = x😀y # c"], ["s: # c", 'a = "😀" # c']])
	Quote := '"' . None . 'b" c'
	AssertTrue(_TOML_DocumentValue(Quote) == Quote, "a quote before other text is no string")
	Quote := '"ab"' . None
	AssertEqual(5, StrLen(_TOML_DocumentValue(Quote)), "nor one after a string")
}
Test("toml document: a character nobody types stays in its value (odd-texts)", _TODD_Characters)

; Where a token ends is told even when its text is refused.
_TODD_Spans() {
	Span(Text, Start := 1) {
		Position := Start, End := 0
		try _TOML_DocumentToken(Text, &Position, "`n", , , &End)
		return Position . " " . End
	}
	_TLSB_Rows(Span, [["s:4 3", '"\'], ["s:4 3", "'''"], ["s:2 0", "`nb`n#", -1]])
}
Test("toml document: a refused token still says where it ended (odd-texts)", _TODD_Spans)

_TODD_HalfCharacters() {
	Half := '"a' . Chr(0xDC00) . '"'
	AssertEqual("", _TCWR_Mismatches([["unchanged", "[" . Half . "]`nk = 1`n", []],
		["unchanged", "[[" . Half . "]]`nk = 1`n", _TCWR_Delete("a", "b")]]), "a header nobody changes is not judged")
}
Test("toml config edit: half a character in a header stops no save beside it (odd-texts)", _TODD_HalfCharacters)

_TODD_TwoMarks() {
	Mark := Chr(0xFEFF), Line := "hotstrings = { terminators = [], x = 1 }`n"
	Edit(Source, Before, Candidate := "") => TOML_AdmitWriterCandidate(Source, Before, Before, Candidate, [_TCWR_Set("hotstrings", "x", 2)], [])["content"]
	_TLSB_Rows(Edit, [["ValueError: Cannot retain an unclassified TOML source record", Mark . Mark . "# c`n" . Line, Map()],
		["s:" . Mark . "hotstrings = { terminators = [], x = 2}`n", Mark . Line, Map()],
		["ValueError: The inline parent changed a foreign array", Line . "[[r]]`nk = 1`n", Map(), "[r]`nz = 2`n"]])
	Written := ""
	Write() {
		Written := Edit(Mark . Line, Map())
	}
	Read := _TFRB_Counted(Write)
	AssertEqual(StrLen(Mark . Line) + 2 * StrLen(Written), Read["toml.document_chars"], "the source, then the changed text before and after the merge")
}
Test("toml writer: a second byte order mark is text, not a mark (odd-texts)", _TODD_TwoMarks)

; What is read to admit a new header is the file and that header, no more.
_TODD_HeaderReading() {
	Source := "[a]`nk = 1`n", Added := "[b]`nx = 1`n"
	Read := _TFRB_Counted(() => TOML_BuildConfigDocumentCandidate(Source, [_TCWR_Set("b", "x", 1)], []))
	AssertEqual(3, Read["toml.document_parse"])
	AssertEqual(3 * StrLen(Source) + StrLen("`n[b]`n") + StrLen(Added), Read["toml.document_chars"])
}
Test("toml config edit: a new header is admitted on the file as it is (odd-texts)", _TODD_HeaderReading)

_TODD_RenderedText() {
	Keep(Source, Candidate) => _TOML_RetainForeignRecords(Source, Candidate, [], [])
	Mark := Chr(0xFEFF)
	_TLSB_Rows(Keep, [["s:" . Mark . "[[x]]`nb = 2`n[[x]]`n", "[[x]]`n[[x]]`n", "[x]`nb = 2`n"],
		["s:" . Mark . "[b]`ny = 1`n[a]`n", "[b]`ny = 1`n", "[a]`njunk`n"]])
	Document := TOML_ParseDocument("x = 1`n", , &Physical)
	AssertExact(false, _TOML_AdmitInlineTerminatorParent("x = 1`n", Document, Physical, Map(), Map(), "", [], []))
	Owner := { Path: ["t"], NativeSection: "", Raw: "{ m = {} }" }
	AssertEqual("ValueError: An inline table keeps the container at t.m whole", _TLSB_Outcome(_TOML_ConfigAdmitOwnedEdit,
		Owner, ["t", "m"], Map("found", true, "value", Map()), "m", false))
}
Test("toml writer: a row is added once and only from its own table (odd-texts)", _TODD_RenderedText)

; A backslash that ends a line joins it to the next one; at the end of the text it
; joins nothing, and escapes nothing either.
_TODD_LastBackslash() {
	Text(Body) => _TOML_DocumentValue(StrReplace("xxx", "x", Chr(34)) . Body . StrReplace("xxx", "x", Chr(34)))
	Refused := "ValueError: A TOML multiline string ends with a backslash that escapes nothing"
	_TLSB_Rows(Text, [[Refused, "a\ "], [Refused, "a\`t "], [Refused, "\ "], [Refused, "a\`n b\  "],
		["s:ab", "a\  `n b"], ["s:a", "a\ `n "], ["s:a\ ", "a\\ "], ["s:a ", "a "]])
}
Test("toml document: a multiline text cannot end with a backslash and blanks (odd-texts)", _TODD_LastBackslash)
