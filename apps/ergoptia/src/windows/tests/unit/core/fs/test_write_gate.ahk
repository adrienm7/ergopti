; tests/unit/core/fs/test_write_gate.ahk

; ==============================================================================
; MODULE: Write Gate Tests
; DESCRIPTION:
; A driver prepared beside the running one takes over before it changes a file
; (core/lifecycle/engine/reload/take_over.ahk). These tests hold every entry of the
; file system adapter that changes one to the gate, with real files: a gate that
; refuses must leave the disk as it was.
; ==============================================================================

#Requires AutoHotkey v2.0

; The entries, each on its own file of Dir.
_FSWG_Changes(Dir) {
	return Map(
		"FSWrite", () => FSWrite(Dir . "\present.txt", "new"),
		"FSWriteDurable", () => FSWriteDurable(Dir . "\present.txt", "new"),
		"FSWriteCreateDurable", () => FSWriteCreateDurable(Dir . "\created.txt", "new"),
		"FSWriteCreateNewDurable", () => FSWriteCreateNewDurable(Dir . "\created.txt", "new"),
		"FSAppend", () => FSAppend(Dir . "\present.txt", "new"),
		"FSOpenWrite", () => FSOpenWrite(Dir . "\present.txt"),
		"FSWriteBytesStrict", () => FSWriteBytesStrict(Dir . "\present.txt", FSUtf8Bytes("new")),
		"FSWriteReplaceOwned", () => FSWriteReplaceOwned(Dir . "\present.txt", "new", ".stage"),
		"FSCopyCreateVerified", () => FSCopyCreateVerified(Dir . "\present.txt", Dir . "\copy.txt"),
		"FSCopyReplaceAtomic", () => FSCopyReplaceAtomic(Dir . "\present.txt", Dir, "copy.txt"),
		"FSMove", () => FSMove(Dir . "\present.txt", Dir . "\moved.txt"),
		"FSAtomicMoveReplace", () => FSAtomicMoveReplace(Dir . "\present.txt", Dir . "\moved.txt"),
		"FSAtomicMoveCreate", () => FSAtomicMoveCreate(Dir . "\present.txt", Dir . "\moved.txt"),
		"FSDelete", () => FSDelete(Dir . "\present.txt"),
		"FSDeleteStrict", () => FSDeleteStrict(Dir . "\present.txt"),
		"FSDeleteVerified", () => FSDeleteVerified(Dir . "\present.txt", (*) => true),
		"FSOpenExclusiveGuard", () => FSOpenExclusiveGuard(Dir . "\guard.lock"),
		"FSEnsureDirectoryStrict", () => FSEnsureDirectoryStrict(Dir . "\folder"),
		"FSCreateDirectoryExclusiveStrict", () => FSCreateDirectoryExclusiveStrict(Dir . "\folder"))
}

_FSWG_State(Dir) {
	State := ""
	Loop Files, Dir . "\*", "FD"
		State .= A_LoopFileName . "=" . (InStr(A_LoopFileAttrib, "D") ? "" : FileRead(A_LoopFileFullPath, "UTF-8")) . ";"
	return State
}

_FSWG_Refuse(Seen, Path) {
	Seen.Push(Path)
	throw Error("held")
}

_FSWG_EveryChangeAsksTheGate() {
	Dir := A_Temp . "\ergopti_write_gate_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir)
	Previous := FSWriteGate.Fn
	try {
		FileAppend("old", Dir . "\present.txt", "UTF-8-RAW")
		Before := _FSWG_State(Dir)
		for Name, Change in _FSWG_Changes(Dir) {
			Seen := [], Message := ""
			FSWriteGate.Fn := _FSWG_Refuse.Bind(Seen)
			try Change.Call()
			catch as Err
				Message := Err.Message
			FSWriteGate.Fn := 0
			AssertEqual(1, Seen.Length, Name . " must ask the gate before it changes a file")
			Assert(InStr(Seen[1], Dir) == 1, Name . " must name the file")
			AssertEqual("held", Message, Name . " must hand the gate's refusal to its caller")
			AssertEqual(Before, _FSWG_State(Dir), Name . " must not touch the disk before the gate answered")
		}
	} finally {
		FSWriteGate.Fn := Previous
		DirDelete(Dir, true)
	}
}
Test("file system: every change of a file asks the write gate first (reload-handover-write-gate)",
	_FSWG_EveryChangeAsksTheGate)

_FSWG_AnEmptySweepIsNoChange() {
	Dir := A_Temp . "\ergopti_write_gate_none_" . A_ScriptHwnd . "_" . A_TickCount
	Previous := FSWriteGate.Fn, Seen := []
	FSWriteGate.Fn := (Path) => Seen.Push(Path)
	try {
		Assert(FSDelete(Dir . "\absent.txt"), "an absent file is already deleted")
		Assert(!FSEnsureDirectoryStrict(A_Temp), "an existing folder is not created")
	} finally FSWriteGate.Fn := Previous
	AssertEqual(0, Seen.Length, "nothing changed, so the boot may go on preparing")
}
Test("file system: deleting nothing and finding a folder change nothing (reload-handover-write-gate)",
	_FSWG_AnEmptySweepIsNoChange)
