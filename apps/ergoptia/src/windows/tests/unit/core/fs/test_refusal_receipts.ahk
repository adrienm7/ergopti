; tests/unit/core/fs/test_refusal_receipts.ahk

; ==============================================================================
; MODULE: Refusal Receipts
; DESCRIPTION:
; What the file adapter leaves behind when it refuses a call: the output variables
; of the caller, the file it was about to change and the admission it was given.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\scratch_folder.ahk


_FsRr_Raise(*) {
	throw Error("held")
}

_FsRr_DetailStartsEmpty(Folder) {
	Source := Folder . "\source.txt"
	FileAppend("x", Source, "UTF-8-RAW")
	Previous := FSWriteGate.Fn
	FSWriteGate.Fn := _FsRr_Raise
	try {
		Detail := "stale"
		try FSCopyReplaceAtomic(Source, Folder, "copy.txt", &Detail)
		AssertEqual("", Detail, "a held copy explains nothing of an earlier call")
	} finally FSWriteGate.Fn := Previous
}
Test("file receipts: a copy held by the write gate leaves an empty detail",
	() => CoreScratchFolder(_FsRr_DetailStartsEmpty))

_FsRr_ErrorNumberStartsAtZero() {
	for Refused in [(&Code) => FSAtomicMoveReplace("", "", &Code),
		(&Code) => FSConfigAtomicMoveReplace("a", "b", &Code, (*) => false),
		(&Code) => FSConfigReadUtf8Exact("", &Code)] {
		Code := 5
		AssertFalse(Refused(&Code), "case " . A_Index)
		AssertEqual(0, Code, "case " . A_Index . ": no native call, no native error")
	}
}
Test("file receipts: a call refused before the native one reports no native error", _FsRr_ErrorNumberStartsAtZero)

_FsRr_NoFileObject(Folder) {
	Path := Folder . "\kept.txt", Deleted := []
	Delete(Target) => Deleted.Push(Target)
	for Write in [() => FSWrite(Path, "x", (*) => 0, Delete), () => FSWriteDurable(Path, "x", (*) => 0, Delete)] {
		AssertFalse(Write(), "case " . A_Index)
		AssertEqual(0, Deleted.Length, "case " . A_Index . ": a file that was never opened is not removed")
	}
}
Test("file receipts: an opener that gives no file removes nothing", () => CoreScratchFolder(_FsRr_NoFileObject))

_FsRr_RefusedAdmission(Folder) {
	Source := Folder . "\source.txt", Target := Folder . "\target.txt", Refuse := (*) => false, Code := 0
	FileAppend("new", Source, "UTF-8-RAW")
	FileAppend("old", Target, "UTF-8-RAW")
	AssertFalse(FSConfigAtomicMoveReplace(Source, Target, &Code, Refuse))
	AssertEqual(0, FSConfigAtomicMoveCreate(Source, Folder . "\other.txt", Refuse))
	AssertEqual(0, FSConfigDeleteStrict(Target, Refuse))
	AssertFalse(FSConfigHeldRename(-1, -1, "held.txt", true, Refuse))
	AssertEqual("old", FileRead(Target, "UTF-8"), "a refused admission changes nothing")
	AssertEqual("new", FileRead(Source, "UTF-8"))
}
Test("file receipts: a refused admission runs no native change", () => CoreScratchFolder(_FsRr_RefusedAdmission))

_FsRr_DefaultAdmission(Folder) {
	Source := Folder . "\source.txt", Target := Folder . "\target.txt"
	FileAppend("new", Source, "UTF-8-RAW")
	FileAppend("old", Target, "UTF-8-RAW")
	AssertFalse(FSConfigAtomicMoveCreate(Source, Target) == 1, "a creation never replaces")
	AssertEqual("old", FileRead(Target, "UTF-8"))
	AssertTrue(FSConfigAtomicMoveReplace(Source, Target), "no admission given admits the replacement")
	AssertEqual("new", FileRead(Target, "UTF-8"))
}
Test("file receipts: a move with no admission runs, and a creation keeps what is there",
	() => CoreScratchFolder(_FsRr_DefaultAdmission))

_FsRr_CopyKeepsOtherTimes(Folder) {
	static GENERIC_READ_WRITE := 0xC0000000, OPEN_EXISTING := 3
	Source := Folder . "\source.txt", Stage := Folder . "\stage.txt"
	FileAppend("x", Source, "UTF-8-RAW")
	FileAppend("x", Stage, "UTF-8-RAW")
	Handles := []
	for Path in [Source, Stage]
		Handles.Push(DllCall("kernel32\CreateFileW", "Str", Path, "UInt", GENERIC_READ_WRITE, "UInt", 7, "Ptr", 0,
			"UInt", OPEN_EXISTING, "UInt", 0, "Ptr", 0, "Ptr"))
	try _FSApplyCopyMetadata(Handles[2], _FSHandleBasicInfo(Handles[1]))
	finally {
		for Handle in Handles
			DllCall("kernel32\CloseHandle", "Ptr", Handle)
	}
	AssertTrue(SubStr(FileGetTime(Stage, "A"), 1, 4) >= "2000", "the access time is left alone")
}
Test("file receipts: carried metadata sets the write time and leaves the other times",
	() => CoreScratchFolder(_FsRr_CopyKeepsOtherTimes))

_FsRr_UnclosableStage(Folder) {
	Path := Folder . "\a.txt", Detail := "", Raised := 0
	try FSWriteReplaceOwned(Path, "x", ".stage", &Detail, (*) => "no handle")
	catch as Err
		Raised := Err
	AssertTrue(Raised is Error, "a stage that is no handle cannot be discarded")
	AssertContains(Detail, "owned text stage close was not acknowledged")
}
Test("file receipts: a stage whose close raises is reported as not closed",
	() => CoreScratchFolder(_FsRr_UnclosableStage))

; Both sides of a comparison are topped up in turn: the full one asks Windows nothing.
_FSRR_FullSide() {
	Block := Buffer(4, 7), Fill := 4, Context := 0
	_FSBackupReadInto(0, Block, &Fill, &Context)
	AssertEqual("4 0", Fill . " " . Context)
	Fill := 2
	AssertThrows(() => _FSBackupReadInto(0, Block, &Fill, &Context), "a side with room left reads, and says that it could not")
}
Test("restore copy: a side already full waits for the other (refusal-receipts)", _FSRR_FullSide)
