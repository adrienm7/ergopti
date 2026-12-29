; tests/unit/core/fs/edges/test_refused_reads_and_moves.ahk

; ==============================================================================
; MODULE: Refused Reads, Writes And Moves Answer False
; DESCRIPTION:
; Each entry of the file system answers false, never a success, when it is given
; no usable path, when Windows refuses a step of an exact read or raises in a
; move, and when a reader or a mover it captured is replaced while the caller's
; admission runs. A false success there would let a caller publish or delete on
; bytes it never read.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\native_calls.ahk

_TRRM_Folder() {
	Dir := A_Temp . "\test_refused_reads_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	return Dir
}

_TRRM_NoPath() {
	for Path in ["", 0, "a" . Chr(0) . "b"] {
		Label := Type(Path) . " " . StrLen(String(Path))
		AssertEqual(false, FSRead(Path), "read of " . Label)
		AssertEqual(false, FSReadUtf8Exact(Path), "exact read of " . Label)
		AssertEqual(false, FSWrite(Path, "x"), "write of " . Label)
		AssertEqual(false, FSWriteDurable(Path, "x"), "durable write of " . Label)
		AssertEqual(false, FSDelete(Path), "delete of " . Label)
	}
}
Test("file system: a path that is none is refused with false (refused-reads-and-moves)", _TRRM_NoPath)

; One invalid byte decodes to a replacement character three bytes long: the read
; would hand over more than its budget allows.
_TRRM_BoundedDecodedPastBudget() {
	Dir := _TRRM_Folder()
	try {
		Path := Dir . "\control.txt"
		Bytes := Buffer(1, 0xFF)
		Writer := FileOpen(Path, "w")
		Writer.RawWrite(Bytes, 1)
		Writer.Close()
		AssertEqual(false, FSReadBounded(Path, 1), "a byte that decodes past the budget")
		FileDelete(Path)
		FileAppend("ab", Path, "UTF-8-RAW")
		AssertEqual("ab", FSReadBounded(Path, 2), "a text within the budget")
	} finally DirDelete(Dir, true)
}
Test("file system: a bounded read whose text decodes past its budget is refused (refused-reads-and-moves)",
	_TRRM_BoundedDecodedPastBudget)

; The size Windows reports: the real one, or Sizes in turn while some are left.
_TRRM_Size(Sizes, Args*) {
	Answered := NativeCalls_Real("kernel32\GetFileSizeEx", Args*)
	if Sizes.Length
		%Args[4]% := Sizes.RemoveAt(1)
	return Answered
}

_TRRM_ExactReadRefusals() {
	Dir := _TRRM_Folder()
	try {
		Path := Dir . "\bytes.txt"
		FileAppend("abc", Path, "UTF-8-RAW")
		Read := () => FSReadUtf8Exact(Path)
		AssertEqual("abc", Read(), "the bytes as Windows gives them")
		AssertEqual(false, NativeCalls_With([["kernel32\GetFileSizeEx", NativeCalls_Refusal(5)]], Read),
			"a refused size")
		AssertEqual(false, NativeCalls_With([["kernel32\GetFileSizeEx", _TRRM_Size.Bind([0x80000000])]], Read),
			"a size past the native domain")
		AssertEqual(false, NativeCalls_With([["kernel32\GetFileSizeEx", _TRRM_Size.Bind([3, 4])]], Read),
			"a size that changed during the read")
		AssertEqual(false, NativeCalls_With([["kernel32\ReadFile", NativeCalls_Refusal(5)]], Read),
			"a refused read")
		AssertFalse(FileReadActivityBusy(Path), "every refused read let its activity go")
	} finally DirDelete(Dir, true)
}
Test("file system: an exact read Windows refuses a step of gives no bytes (refused-reads-and-moves)",
	_TRRM_ExactReadRefusals)

_TRRM_Raise(*) {
	throw Error("the move raised")
}

_TRRM_MoveRaises() {
	Dir := _TRRM_Folder()
	try {
		Source := Dir . "\stage.tmp", Destination := Dir . "\settings.toml"
		FileAppend("new", Source, "UTF-8-RAW")
		NativeError := 7
		Moved := NativeCalls_With([["kernel32\MoveFileExW", _TRRM_Raise]],
			() => FSAtomicMoveReplace(Source, Destination, &NativeError))
		AssertEqual(false, Moved, "a move that raised did not happen")
		AssertEqual(0, NativeError, "a move that raised has no error of Windows")
		AssertTrue(FileExist(Source) != "", "the stage stays")
		AssertEqual("", FileExist(Destination), "nothing is published")
	} finally DirDelete(Dir, true)
}
Test("file system: a move that raises answers false without an error of Windows (refused-reads-and-moves)",
	_TRRM_MoveRaises)

; An admission that replaces the captured function, as a hooked owner would, then says yes.
_TRRM_Replacing(Target) {
	Admit() {
		Target.DefineProp("Call", { Call: (*) => true })
		return 1
	}
	return Admit
}

_TRRM_Replaced(Target, Fn) {
	try return Fn(_TRRM_Replacing(Target))
	finally {
		if Target.HasOwnProp("Call")
			Target.DeleteProp("Call")
	}
}

_TRRM_ReplacedDuringAdmission() {
	Dir := _TRRM_Folder()
	try {
		Source := Dir . "\stage.tmp", Destination := Dir . "\settings.toml"
		FileAppend("new", Source, "UTF-8-RAW")
		AssertEqual(false, _TRRM_Replaced(_FSHeldRename, (Admit) => FSConfigHeldRename(0, 0, "x", true, Admit)),
			"a held rename replaced during the admission")
		NativeError := 0
		AssertEqual(false, _TRRM_Replaced(FSAtomicMoveReplace,
			(Admit) => FSConfigAtomicMoveReplace(Source, Destination, &NativeError, Admit)),
			"a replacing move replaced during the admission")
		AssertEqual(false, _TRRM_Replaced(FSAtomicMoveCreate,
			(Admit) => FSConfigAtomicMoveCreate(Source, Destination, Admit)),
			"a creating move replaced during the admission")
		AssertEqual(false, _TRRM_Replaced(FSDeleteStrict, (Admit) => FSConfigDeleteStrict(Source, Admit)),
			"a delete replaced during the admission")
		AssertTrue(FileExist(Source) != "", "the stage stays")
		AssertEqual("", FileExist(Destination), "nothing is published")
	} finally DirDelete(Dir, true)
}
Test("file system: a mover replaced during the admission is refused (refused-reads-and-moves)",
	_TRRM_ReplacedDuringAdmission)

; Replaces the handle reader once Windows opened the file, as a hook would.
_TRRM_OpenThenReplace(Args*) {
	_FSReadUtf8ExactHandle.DefineProp("Call", { Call: (*) => "forged" })
	return NativeCalls_Real("kernel32\CreateFileW", Args*)
}

_TRRM_ReaderReplacedAfterOpening() {
	Dir := _TRRM_Folder()
	try {
		Path := Dir . "\settings.toml"
		FileAppend("abc", Path, "UTF-8-RAW")
		try Got := NativeCalls_With([["kernel32\CreateFileW", _TRRM_OpenThenReplace]],
			() => FSConfigReadUtf8Exact(Path))
		finally {
			if _FSReadUtf8ExactHandle.HasOwnProp("Call")
				_FSReadUtf8ExactHandle.DeleteProp("Call")
		}
		AssertEqual(false, Got, "a reader replaced once the file is open hands nothing over")
		AssertFalse(FileReadActivityBusy(Path), "the refused read let its activity go")
		AssertEqual("abc", FSConfigReadUtf8Exact(Path), "the genuine reader reads again")
	} finally DirDelete(Dir, true)
}
Test("config read: a reader replaced once the file is open is refused (refused-reads-and-moves)",
	_TRRM_ReaderReplacedAfterOpening)
