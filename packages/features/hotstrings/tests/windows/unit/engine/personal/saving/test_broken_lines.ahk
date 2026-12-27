; tests/unit/hotstrings/engine/personal/saving/test_broken_lines.ahk

; ==============================================================================
; MODULE: Saving Beside a Line Nobody Can Read
; DESCRIPTION:
; The editor lists the other hotstrings of a file one line of which is broken.
; That line is the user's: no save may lose it. The editor refuses to save and
; leaves the file as it is; a setting is added around the line.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ The broken lines =======
; ===================================
; ===================================

; What a user may leave in the file, each between two hotstrings that are fine.
_PBL_Broken() {
	Quote := Chr(34)
	return [Quote . "half = { output = 1 }", "k ] = 3", "broken line", Quote . "late" . Quote . " = { output = " . Quote . "never closed, is_word = true }",
		"'open = 'x'", Quote . "a\q" . Quote . " = { output = " . Quote . "x" . Quote . " }", Quote . "long" . Quote . " = { output = '''never closed }",
		Quote . "list" . Quote . " = { output = " . Quote . "x" . Quote . ", alternatives = [ " . Quote . "y" . Quote]
}

_PBL_Text(Broken) => "[[a]]`n" . _PSV_Line("x") . "`n" . Broken . "`n" . _PSV_Line("z") . "`n"

_PBL_Editor() {
	Refused(Source, Path, Logged) {
		Data := ReadPersonalToml(true)
		if !Data["sections"].Has("a")
			Data := _PRS_Model()
		Data["sections"]["a"]["entries"].Push(_PSV_Row("new"))
		Live := []
		AssertEqual(PERSONAL_TOML_COMMIT_FAILED, PersonalTomlCommitAndReload(Data, , , , , (*) => Live.Push(1)), "the save is refused")
		AssertExact(Source, FSReadUtf8Exact(Path), "and the file stays as it was")
		AssertEqual(0, Live.Length, "nothing the file does not hold is typed")
		AssertTrue(_PRS_Take(Logged) != "", "the log says why")
	}
	for Broken in _PBL_Broken()
		_PRS_WithFile(_PBL_Text(Broken), Refused.Bind(_PBL_Text(Broken)))
	Shown(Path, Logged) => AssertEqual(2, ReadPersonalToml(true)["sections"]["a"]["entries"].Length, "the others are listed")
	_PRS_WithFile(_PBL_Text("broken line"), Shown)
}
Test("personal save: the editor never saves over a line it cannot read (personal-broken-lines)", _PBL_Editor)

_PBL_Settings() {
	Kept(Source, Path, Logged) {
		Done := _HCW_PatchTomlMeta(Path, "a", "delay", 0.4)
		Text := FSReadUtf8Exact(Path)
		AssertTrue(Done == true, "the setting is saved: " . _PRS_Take(Logged))
		AssertExact(Source, SubStr(Text, 1, StrLen(Source)), "the setting is added behind the user's own lines")
		AssertTrue(_HCW_PatchTomlMeta(Path, "a", "delay", 0.5) == true)
		AssertExact(Source, SubStr(FSReadUtf8Exact(Path), 1, StrLen(Source)), "and changed there")
	}
	for Broken in _PBL_Broken()
		_PRS_WithFile(_PBL_Text(Broken), Kept.Bind(_PBL_Text(Broken)))
}
Test("personal save: a setting of a section leaves a broken line as it is (personal-broken-lines)", _PBL_Settings)
