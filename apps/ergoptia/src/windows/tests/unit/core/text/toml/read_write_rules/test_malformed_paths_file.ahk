; tests/unit/core/text/toml/read_write_rules/test_malformed_paths_file.ahk

; ==============================================================================
; MODULE: Malformed Paths File
; DESCRIPTION:
; ReadPathsToml runs while the driver boots, with keys already bound and no error
; net: a paths.toml a user left malformed must fall back to the default folder
; with a logged reason, as a locked one does. Its parse stood outside the guard,
; so one missing quote stopped the boot half-way.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TMPF_FallsBack(Folder) {
	for Index, Source in ['ConfigDirPath = "D:/x', "[a`nx = 1", "x = 1`nx = 2"]
		_TMPF_FallsBackFor(Folder . "\paths_" . Index . ".toml", Source)
}

_TMPF_FallsBackFor(Path, Source) {
	FileAppend(Source, Path, "UTF-8-RAW")
	Lines := _TFRB_Logged("TomlPaths", () => AssertEqual("{}", _TLSB_Show(ReadPathsToml(Path)), Source))
	AssertEqual(1, Lines.Length, "one line says why: " . Source)
	AssertContains(Lines[1], "Cannot read '" . Path . "'")
	AssertEqual(Source, FileRead(Path, "UTF-8"), "the user's file is left for them to correct")
}
Test("toml paths locator: a malformed file falls back to the default folder (malformed-paths-file)",
	() => _TFRB_InFolder(_TMPF_FallsBack))
