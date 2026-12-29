; tests/unit/core/fs/edges/test_exact_read_close_raises.ahk

; ==============================================================================
; MODULE: Exact Reads Whose Close Raises
; DESCRIPTION:
; The exact readers hand their bytes over only once Windows acknowledged the
; close of their handle. A close that raises instead of answering leaves the
; activity of the path held as a debt, and the bytes read are not trusted.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\native_calls.ahk

; Closes the handle for real, then raises as a refused native call would.
_TERCR_CloseThenRaise(Args*) {
	NativeCalls_Real("kernel32\CloseHandle", Args*)
	throw Error("the close raised")
}

; Releases the activities a raised close left on Path, so no later test meets them.
_TERCR_ReleaseDebt(Path) {
	Key := FileReadActivityKey(Path)
	Left := []
	for , Row in _FileReadActivityState().owners
		if Row.key == Key
			Left.Push(Row.token)
	for Token in Left
		FileReadActivityLeave(Token)
	return Left.Length
}

_TERCR_Read(Reader) {
	Dir := A_Temp . "\test_exact_read_close_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	Path := Dir . "\held.txt"
	try {
		FileAppend("bytes", Path, "UTF-8-RAW")
		AssertEqual("bytes", Reader(Path), "a close Windows acknowledges hands the bytes over")
		AssertFalse(FileReadActivityBusy(Path), "an acknowledged close leaves no activity")
		try Got := NativeCalls_With([["kernel32\CloseHandle", _TERCR_CloseThenRaise]], () => Reader(Path))
		finally Held := _TERCR_ReleaseDebt(Path)
		AssertEqual(false, Got, "a close that raised hands no bytes over")
		AssertEqual(1, Held, "a close that raised keeps the activity of its path as a debt")
	} finally DirDelete(Dir, true)
}

_TERCR_ExactRead() {
	_TERCR_Read(FSReadUtf8Exact)
}
Test("exact read: a close that raises gives no bytes and keeps its debt (exact-read-close-raises)",
	_TERCR_ExactRead)

_TERCR_ConfigRead() {
	_TERCR_Read((Path) => FSConfigReadUtf8Exact(Path))
}
Test("config read: a close that raises gives no bytes and keeps its debt (exact-read-close-raises)",
	_TERCR_ConfigRead)
