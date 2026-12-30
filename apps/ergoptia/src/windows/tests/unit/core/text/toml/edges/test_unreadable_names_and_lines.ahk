; tests/unit/core/text/toml/edges/test_unreadable_names_and_lines.ahk

; ==============================================================================
; MODULE: Names and Lines TOML Cannot Read
; DESCRIPTION:
; What the readers and the writer answer when one name or one line is damaged:
; the damaged one is refused or left out, and nothing around it changes meaning.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_category_registration.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_long_and_broken_entries.ahk





; ============================
; ============================
; ======= 1/ Reading =========
; ============================
; ============================

; A table alone, its flag only in the comment: no assignment, so nothing is read.
_TUNL_NoAssignment() {
	_TLSB_Rows(HS_EntryLineTemplate, [["i:1", "{} # template = 1"]])
	_TLSB_Rows(HS_EntryLineDisabled, [["i:1", "{} # enabled = 1"]])
	_TLSB_Rows(HS_EntryLineConflicts, [["s:", "{conflicts}"]])
	_TLSB_Rows(HS_EntryLineAction, [["ValueError: A hotstring entry line has no assignment.", "{} # action = 1"]])
}
Test("hotstring files: a line without an assignment is never typed (unreadable-lines)", _TUNL_NoAssignment)

_TUNL_HashTrigger(Folder) {
	for Reader in ["section", "pack"] {
		Loaded := _TLBE_Load(Folder, '[one]`n"#tag" = { output = "label", is_case_sensitive = true }`n# "off" = { output = "no" }`n#`n"##" = { output = "title", is_case_sensitive = true }`n', Reader)
		AssertEqual("{##=s:title|#tag=s:label}", _TLSB_Show(Loaded), Reader)
	}
}
Test("hotstring files: a trigger that starts with a hash is no comment (unreadable-lines)",
	() => _TLCR_WithCatalogue(_TUNL_HashTrigger))

_TUNL_SectionsOrder(Folder) {
	Read(Text) {
		Path := Folder . "\order_" . Random(1, 999999999) . ".toml"
		FileAppend(Text, Path, "UTF-8-RAW")
		return ReadTomlSectionsOrder("rules", Path)
	}
	_TLSB_Rows(Read, [["[s:a]", '[_meta]`n# note`nsections_order = ["a"]`n'],
		["[]", '[_meta]`n[#x]`nsections_order = ["a"]`n']])
}
Test("hotstring files: a damaged header ends the file's own settings (unreadable-lines)",
	() => _TLEF_Isolated(_TUNL_SectionsOrder))

_TUNL_OpenEscape() {
	Sections := _ParseTomlFileImpl("unreadable-lines", false, false, '[a]`nx = ["1"] "\`ny = [`n1]`nz = 2')
	AssertEqual('{a={x=s:["1"] "\|y=[i:1]|z=i:2}}', _TLSB_Show(Sections), "the next list opens on its own bracket")
}
Test("toml flat reader: an escape left open does not reach the next list (unreadable-lines)", _TUNL_OpenEscape)





; ============================
; ============================
; ======= 2/ Writing =========
; ============================
; ============================

; What the writer answers, then what the file holds.
_TUNL_Written(Folder, Source, Updates, Prefixes) {
	Path := Folder . "\written_" . Random(1, 999999999) . ".toml", Answer := ""
	FileAppend(Source, Path, "UTF-8-RAW")
	Write() {
		Answer := TOML_BatchWrite(Path, Updates, Prefixes)
	}
	Lines := _TFRB_Logged("TomlWrite", Write)
	AssertTrue(FSReadUtf8Exact(Path) == Source, "a refused write leaves the file as it was")
	return Answer . " " . (Lines.Length ? RegExReplace(Lines[1], "s)^.*?': (.*?)\. No file was changed\.$", "$1") : "")
}

; The bare record at the top and the table array keep each source out of the plain
; writer, so that these names reach the checks that protect the user's own rows.
_TUNL_RefusedNames(Folder) {
	Bare := "x = 1`n[a]`nk = 1`n", Listed := "[a]`nk = 1`n[[r]]`nx = 1`n", Bad := '"\q"'
	Refused := "s:0 A TOML key contains an invalid escape"
	_TLSB_Rows(_TUNL_Written, [
		[Refused, Folder, Bare, [], [Bad]],
		[Refused, Folder, Bare, [_TCWR_Delete(Bad, "k")], []],
		[Refused, Folder, Listed, [], ["a", Bad]],
		[Refused, Folder, Listed, [_TCWR_Set("a", "k", 2), _TCWR_Delete(Bad, "k")], []]])
}
Test("toml writer: a name TOML refuses is refused, never taken for another (unreadable-names)",
	() => _TFRB_InFolder(_TUNL_RefusedNames))

; The only section goes with its comment: what is left starts at the first line.
_TUNL_NoLeadingBlankLines() {
	Candidate := Chr(0xFEFF) . "[b]`nx = 1`n`n`n`n`n`n[c]`ny = 1`n"
	Result := TOML_AdmitWriterCandidate("[a]`nk = 1 # note`n", Map("a", Map("k", 1)),
		Map("b", Map("x", 1), "c", Map("y", 1)), Candidate, [_TCWR_Set("b", "x", 1), _TCWR_Set("c", "y", 1)], ["a"])
	AssertEqual(Candidate, Result["content"])
	AssertEqual(false, Result["preserve_source"])
}
Test("toml writer: a file whose first section goes starts without empty lines (unreadable-names)", _TUNL_NoLeadingBlankLines)

_TUNL_NothingFound() {
	_TLSB_Rows(_TOML_ConfigLastDottedSibling, [["i:0", [], ["a"], 0, [], Map()], ["i:0", [], ["a", "b"], 0, [], Map()]])
	_TLSB_Rows(_TOML_ConfigFoldedTables, [["i:0", 5, ["a"], 1], ["i:0", Map("A", 5), ["a", "b", "c"], 1], ["i:2", Map("A", Map(), "a", Map()), ["a", "b"], 1]])
}
Test("toml config edit: a place that is not there counts for nothing (unreadable-names)", _TUNL_NothingFound)
