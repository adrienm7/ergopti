; tests/meta/core/fs/test_file_replacement.ahk

; ==============================================================================
; MODULE: File Replacement Guard
; DESCRIPTION:
; FileMove replaces a file by deleting it and then moving: when another program holds
; that file open, both contents can be lost, and the typing history once was. The
; driver replaces through FSAtomicMoveReplace, one native call.
; ==============================================================================

#Requires AutoHotkey v2.0

; The calls of FileMove that may replace: a third argument other than a literal no.
_FRPL_Replacing(Source) {
	Found := [], At := 1
	while At := RegExMatch(Source, "i)\bFileMove(\((?:[^()]++|(?1))*\))", &Match, At) {
		Arguments := SubStr(Match[1], 2, -1)
		loop
			Arguments := RegExReplace(Arguments, "\([^()]*\)", "", &Count)
		until !Count
		Parts := StrSplit(Arguments, ",", " `t`r`n")
		if Parts.Length > 2 && !RegExMatch(Parts[3], "i)^(?:false|0)$")
			Found.Push(Match[0])
		At += Match.Len
	}
	return Found
}

_FRPL_Guard() {
	for Row in [["FileMove(A, B)", 0], ["FileMove(A, B, false)", 0], ["FileMove(F(A, 1), B, 0)", 0], ["FileMove(A, B, true)", 1],
			["filemove(F(A), B, 1)", 1], ["FileMove(A, B, Overwrite)", 1], ["FSMove(A, B, true)", 0]]
		AssertEqual(Row[2], _FRPL_Replacing(Row[1]).Length, Row[1])
	Source := _DriverSourceNoComments()
	AssertTrue(InStr(Source, "FileMove(") > 0, "the driver was read")
	AssertEqual("", ArrayJoin(_FRPL_Replacing(Source), " / "), "replace a file with FSAtomicMoveReplace")
}
Test("File replacement: the driver never lets FileMove replace a file (file-replacement-guard)", _FRPL_Guard)
