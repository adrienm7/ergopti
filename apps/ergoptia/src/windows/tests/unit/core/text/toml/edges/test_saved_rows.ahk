; tests/unit/core/text/toml/edges/test_saved_rows.ahk

; ==============================================================================
; MODULE: Rows a Save Must Not Lose
; DESCRIPTION:
; Two batches the writer refused as a whole. A key that ends with a line break
; was written without quotes, so it named another setting and the last check
; stopped the save. A table that keeps its value, under a header of its own, was
; written a second time, and every other change of the save was lost with it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_config_document_edits.ahk

_TSRW_LineBreakKey() {
	_TLSB_Rows(TOML_RenderKey, [["s:" . '"a\n"', "a`n"], ["s:a", "a"], ["s:" . '""', ""]])
	AssertEqual("", _TCWR_Mismatches([
		['[s]`n"a\n" = 1`nb = 1`n', "[s]`nb = 1`n", _TCWR_Set("s", "a`n", 1)],
		['t = { b = 1,"a\n" = 2 }`n', "t = { b = 1 }`n", _TCWR_Set("t", "a`n", 2)]]), "the key keeps its line break")
}
Test("toml config edit: a key that ends with a line break is quoted (saved-rows)", _TSRW_LineBreakKey)

_TSRW_UnchangedTable() {
	Source := "[a]`n[a.b]`nx = 1`n", Same := _TCWR_Set("a", "b", Map("x", 1))
	AssertEqual("", _TCWR_Mismatches([
		["unchanged", Source, Same], [Source . "[s]`nk = 2`n", Source, [Same, _TCWR_Set("s", "k", 2)]],
		["[a]`nc = 3`n[a.b]`nx = 1`n", Source, [Same, _TCWR_Set("a", "c", 3)]],
		["[[r]]`nx = 1`n[s]`nk = 2`n", "[[r]]`nx = 1`n", [_TCWR_Set("", "r", [Map("x", 1)]), _TCWR_Set("s", "k", 2)]]]), "the other rows are saved")
}
Test("toml config edit: a table that keeps its value stops no other row (saved-rows)", _TSRW_UnchangedTable)
