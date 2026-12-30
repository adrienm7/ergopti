; tests/unit/core/text/toml/read_write_rules/test_broken_lines.ahk

; ==============================================================================
; MODULE: TOML Broken Lines (Windows)
; DESCRIPTION:
; Replays common/tests/corpus/toml/broken_line_vectors.json through the document
; reader the editors write with and the flat reader the driver starts from, as the
; macOS and Linux suites do through their readers
; (common/tests/lua/core_text/toml_reader/broken_line_vectors_contract.lua).
;
; ROOT CAUSE ENCODED:
; The document reader opened a value on every line, one that assigns nothing
; included: after ``junk {`` it took the rest of the file for one record and refused
; it, while the flat reader skipped the line and served the settings after it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TBL_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\toml\broken_line_vectors.json", "UTF-8"))
}

_TBL_Replay(Vector) {
	Source := Vector["toml"], Expected := "", Seen := "", Text := ""
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	for Header in Vector["headers"]
		Expected .= "[" . Header . "]"
	for Row in Physical {
		Text .= Row.Text
		if Row.Kind == "header"
			Seen .= "[" . Row.Section . "]"
	}
	AssertExact(Expected, Seen, "the document reader sees the headers")
	AssertExact(1, Document["seen"]["after"], "and the table after the line")
	AssertExact(Source, Text, "each line keeps its bytes")
	AssertExact("seen", Records[Records.Length].NativeSection, "the last record is in that table")

	Path := A_Temp . "\ergopti_broken_lines_" . DllCall("GetCurrentProcessId", "UInt") . ".toml"
	FileAppend(Source, Path, "UTF-8-RAW")
	try AssertExact(1, TOML_ParseFreshFile(Path)["seen"]["after"], "the flat reader reads the same table")
	finally FileDelete(Path)
}

_TBL_Register() {
	Vectors := _TBL_Corpus()["vectors"]
	for Vector in Vectors
		Test("toml broken line: " . Vector["id"], _TBL_Replay.Bind(Vector))
	Test("toml broken line: the corpus holds its cases",
		() => AssertTrue(Vectors.Length >= 11, "got " . Vectors.Length))
}
_TBL_Register()

; A broken line is opaque to the writers, whatever ends it, and it ends with its line.
_TBL_OpaqueRecord() {
	for Source in ["junk {", "junk {`n", "`tjunk {`r`n", "[t]`njunk ["] {
		TOML_ParseDocument(Source, &Records, &Physical)
		Last := Physical[Physical.Length]
		AssertExact(0, Records.Length, "no assignment")
		AssertExact("opaque", Last.Kind, Source)
		AssertExact(Source, (Physical.Length == 2 ? Physical[1].Text : "") . Last.Text, "its exact bytes")
		AssertExact(Physical.Length == 2 ? "t" : "", Last.Section, "its table")
	}
	TOML_ParseDocument("  # note`n`t`n[a]`n", , &Physical)
	AssertExact("trivia|trivia|header", Physical[1].Kind . "|" . Physical[2].Kind . "|" . Physical[3].Kind,
		"a comment, a blank line and a header are no broken line")
}
Test("toml broken line: it is one opaque record", _TBL_OpaqueRecord)

; A damaged value read as text can be replaced from the application like any other,
; and its comment stays. A quote in that comment opens no text either.
_TBL_RewritesBareValue() {
	for Row in [["a[", ""], ["a]", ""], ["a{ [", ""], ["a[", "  # c ["], ["a[", " # " . Chr(39) . Chr(39) . Chr(39)],
			["a[", " # " . Chr(34) . Chr(34) . Chr(34)], ["a", " # ]"], ["it" . Chr(39) . "s [", " # c"]] {
		for Eol in ["`n", "`r`n"] {
			Head := "[s]" . Eol, After := Eol . "[seen]" . Eol . "after = 1" . Eol
			Source := Head . "b = " . Row[1] . Row[2] . After
			AssertExact(Row[1], TOML_ParseDocument(Source)["s"]["b"], Source)
			Built := TOML_BuildConfigDocumentCandidate(Source, [{ Section: "s", Key: "b", Value: 2 }], [])
			AssertExact(Head . "b = 2" . Row[2] . After, Built["content"], Source)
		}
	}
}
Test("toml broken line: a damaged bare value is replaced and keeps its comment", _TBL_RewritesBareValue)
