; tests/unit/core/text/toml/test_line_breaks.ahk

; ==============================================================================
; MODULE: TOML Line Break Tests
; DESCRIPTION:
; A carriage return that stands alone ends a line for the Windows readers that
; scan a file line by line. The document parser and the configuration writer replay the
; vectors shared with macOS and Linux (tests/meta/corpus, group toml-line-breaks).
; ==============================================================================

#Requires AutoHotkey v2.0

_TLB_WithFile(Text, Action) {
	static Sequence := 0
	Sequence += 1
	Path := A_Temp . "\ergopti_line_breaks_" . A_ScriptHwnd . "_" . Sequence . ".toml"
	FileAppend(Text, Path, "UTF-8-RAW")
	try Action.Call(Path)
	finally FileDelete(Path)
}

_TLB_FlatReader() {
	_TLB_WithFile("[a]`rx = 1`ry = [1, # one`r2]`r`r`n# note`r[b]`nz = 3`rw = 4`n", (Path) => _TLB_CheckFlat(Path))
}

_TLB_CheckFlat(Path) {
	Sections := TOML_ParseFreshFile(Path)
	AssertEqual("1|2|3|4", Sections["a"]["x"] . "|" . Sections["a"]["y"].Length . "|" . Sections["b"]["z"]
		. "|" . Sections["b"]["w"])
}
Test("TOML line breaks: the flat reader keeps the setting before a lone carriage return (toml-line-breaks)", _TLB_FlatReader)

_TLB_FinalBreaks() {
	for Text, Expected in Map("a`r`n", "`r`n", "a`r", "`r", "a`n", "`n", "a`n`r", "`r", "a`r`nb", "", "", "")
		AssertEqual(Expected, _TOML_FinalLineBreak(Text))
	AssertEqual("a`n`r`nb`n`n", TOML_LoneReturnsAsLineFeeds("a`r`r`nb`n`r"), "the text keeps its length")
}
Test("TOML line breaks: each line break is told apart (toml-line-breaks)", _TLB_FinalBreaks)

_TLB_MetaPatch() {
	Source := "[_meta]`rpriority = 40`r[[one]]`r"
	AssertEqual("[_meta]`npriority = 50`n[[one]]`n", _HCW_BuildTomlMetaPatch("", "priority", 50, Source),
		"the patch replaces the field instead of adding a second table")
}
Test("TOML line breaks: a metadata patch finds a table cut by a lone carriage return (toml-line-breaks)", _TLB_MetaPatch)

_TLB_MigrationStamp() {
	Scan := 0
	AssertEqual("[_meta]`nk = 1`rschema_version = 7`n",
		_ConfigMigrateStampCandidate("[_meta]`nk = 1`rschema_version = 6`n", 7, Scan))
	AssertEqual("[_meta]`r`nschema_version = 7`r`nk = 1`r`n",
		_ConfigMigrateStampCandidate("[_meta]`r`nk = 1`r`n", 7, Scan))
}
Test("TOML line breaks: the migration stamp finds its line after a lone carriage return (toml-line-breaks)", _TLB_MigrationStamp)
