; tests/meta/core/fs/test_file_replacement.ahk

; ==============================================================================
; MODULE: File Replacement Guard
; DESCRIPTION:
; FileMove replaces a file by deleting it and then moving: when another program holds
; that file open, both contents can be lost, and the typing history once was. The
; driver replaces through FSAtomicMoveReplace, one native call.
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether these arguments of FileMove, « (…) » included, may replace: a third one other
; than a literal no.
_FRPL_Replaces(Arguments) {
	Arguments := SubStr(Arguments, 2, -1)
	loop
		Arguments := RegExReplace(Arguments, "\([^()]*\)", "", &Count)
	until !Count
	Parts := StrSplit(Arguments, ",", " `t`r`n")
	return Parts.Length > 2 && !RegExMatch(Parts[3], "i)^(?:false|0)$")
}

_FRPL_Guard() {
	for Row in [["(A, B)", false], ["(A, B, false)", false], ["(F(A, 1), B, 0)", false], ["(A, B, true)", true],
			["(F(A), B, 1)", true], ["(A, B, Overwrite)", true]]
		AssertEqual(Row[2], _FRPL_Replaces(Row[1]), Row[1])
	Source := _DriverSourceNoComments(), Seen := 0, At := 1
	while At := RegExMatch(Source, "i)\bFileMove(\((?:[^()]++|(?1))*\))", &Match, At) {
		AssertFalse(_FRPL_Replaces(Match[1]), Match[0] . ": replace a file with FSAtomicMoveReplace")
		Seen += 1, At += Match.Len
	}
	AssertTrue(Seen > 0, "the moves of the driver were read")
}
Test("File replacement: the driver never lets FileMove replace a file (file-replacement-guard)", _FRPL_Guard)
