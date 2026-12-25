; tests/unit/core/fs/test_read_range_refusals.ahk

; ==============================================================================
; MODULE: Exact Range Read Refusal Tests
; DESCRIPTION:
; A range of a file that is missing or held by another program is answered as not
; read. It used to leave the function as an error no caller expected.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../support/filesystem_write_lock.ahk

_FRR_Refusals() {
	Path := _FSWL_Path()
	AssertFalse(FSReadRange(Path, 0, 1)["ok"], "a missing file")
	Lock := 0
	try {
		FileAppend("abcdef", Path, "UTF-8-RAW")
		Lock := FileOpen(Path, "r-rwd")
		AssertFalse(FSReadRange(Path, 0, 3)["ok"], "a file another program holds")
		Lock.Close(), Lock := 0
		Read := FSReadRange(Path, 2, 3)
		AssertTrue(Read["ok"])
		AssertEqual("cde", StrGet(Read["buffer"], 3, "UTF-8"))
		AssertFalse(FSReadRange(Path, 4, 3)["ok"], "a range past the end")
	} finally {
		if IsObject(Lock)
			Lock.Close()
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("Exact range read: a file that cannot be opened is answered, not thrown (read-range-refusal)", _FRR_Refusals)
