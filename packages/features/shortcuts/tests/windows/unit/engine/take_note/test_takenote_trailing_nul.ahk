; tests/unit/shortcuts/engine/take_note/test_takenote_trailing_nul.ahk

; ==============================================================================
; MODULE: A note path whose last unit is a NUL
; DESCRIPTION:
; Win32 reads a path up to its first NUL, so a destination that ends with one
; names its existing prefix. The note adapter counts every unit, the last one
; included, and refuses such a path instead of taking it for the folder.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The last unit =======
; ================================
; ================================

_TNTN_TrailingNul() {
	Root := A_Temp . "\ergopti_note_tail_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Created := false
	try {
		Creation := FSCreateDirectoryExclusiveStrict(Root)
		Created := Creation is Integer && Creation == 1
		AssertTrue(Created, "the folder the path names is there")
		Quoted := JsonStringLiteral(Root)
		Counted := JsonParse(SubStr(Quoted, 1, StrLen(Quoted) - 1) . '\u0000"')
		AssertEqual(StrLen(Root) + 1, StrLen(Counted), "the NUL is the path's last unit")
		AssertTrue(FileExist(Counted) != "", "Windows itself reads the folder before the NUL")
		AssertFalse(_TakeNoteNative.FileExists(Counted), "the note adapter refuses a path that ends with a NUL")
		AssertTrue(_TakeNoteNative.FileExists(Root), "and still sees the folder written without it")
	} finally {
		if Created
			DirDelete(Root)
	}
}
Test("take note: a destination ending with a NUL is no existing folder (take-note-counted-nul)", _TNTN_TrailingNul)
