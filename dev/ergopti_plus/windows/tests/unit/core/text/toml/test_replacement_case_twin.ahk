; tests/unit/core/text/toml/test_replacement_case_twin.ahk

; ==============================================================================
; MODULE: TOML Section Replacement Beside A Case Twin
; DESCRIPTION:
; Replacing a section owns the lines of that exact name only. In a file that also
; holds a table array, [P] was taken for [p]: its lines were written again in the
; writer's own form, so the user's spacing and the comment of the line were lost.
; ==============================================================================

#Requires AutoHotkey v2.0

; Writes a source, replaces the namespace p and hands back the file's text.
_TRCT_Replace(Source, Updates) {
	Path := A_Temp . "\test_replacement_twin_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	try {
		FileAppend(Source, Path, "UTF-8-RAW")
		AssertTrue(TOML_BatchWrite(Path, Updates, ["p"]), "the replacement is written")
		return FileRead(Path, "UTF-8")
	} finally {
		_TOML_InvalidateParseCache(Path)
		if FileExist(Path)
			FileDelete(Path)
	}
}

_TRCT_ArrayFile() {
	Source := "[[r]]`nk = 1`n[P]`nz=1 # mine`n[P.child]`ny=2`n[p]`nx = 1`n"
	AssertEqual("[[r]]`nk = 1`n[P]`nz=1 # mine`n[P.child]`ny=2`n", _TRCT_Replace(Source, []),
		"only the exact name and its children are dropped")
	AssertEqual("[[r]]`nk = 1`n[P]`nz=1 # mine`n[P.child]`ny=2`n[p]`nx = 5`n",
		RegExReplace(_TRCT_Replace(Source, [{ Section: "p", Key: "x", Value: 5 }]), "`n{2,}", "`n"),
		"the new content of p leaves its twin as the user wrote it")
}
Test("toml replacement: a case twin keeps its lines and comments beside a table array (toml-replacement-twin)", _TRCT_ArrayFile)

_TRCT_Children() {
	AssertEqual("[[r]]`nk = 1`n[p_other]`nz=1`n",
		_TRCT_Replace("[[r]]`nk = 1`n[p_other]`nz=1`n[p]`nx = 1`n[p.a.b]`ny = 1`n", []),
		"children go with their parent, a longer name stays")
}
Test("toml replacement: children are dropped with their parent beside a table array (toml-replacement-twin)", _TRCT_Children)
