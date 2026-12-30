; tests/unit/core/fs/test_owned_publication.ahk

; ==============================================================================
; MODULE: Owned Publication
; DESCRIPTION:
; Follows the publications that hold their stage by handle: the text replacement,
; the verified restore copy, the new-file publication and the configuration
; entries over them. Each refusal is provoked at one step, and the target, the
; stage and the receipt are compared after it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\scratch_folder.ahk

_OwnPub_Raise(Message := "step") {
	throw Error(Message)
}

; Ends the case where Windows' backup streams do not exist: Wine answers
; ERROR_NOT_SUPPORTED to every BackupRead.
_OwnPub_NeedsBackupStreams(Path) {
	File := FileOpen(Path, "r"), Block := Buffer(64), Context := 0, Got := 0
	Read := DllCall("kernel32\BackupRead", "Ptr", File.Handle, "Ptr", Block, "UInt", Block.Size, "UInt*", &Got,
		"Int", false, "Int", false, "Ptr*", &Context, "Int")
	Code := A_LastError
	if Context
		DllCall("kernel32\BackupRead", "Ptr", File.Handle, "Ptr", 0, "UInt", 0, "UInt*", &Got, "Int", true, "Int", false,
			"Ptr*", &Context, "Int")
	File.Close()
	if !Read && Code == 50
		TestNotExecuted("BackupRead is not implemented on this host; run on Windows.")
}

; Whether this host is Wine, whose files keep no protected access list.
_OwnPub_IsWine() {
	Module := DllCall("kernel32\GetModuleHandleW", "Str", "ntdll.dll", "Ptr")
	return DllCall("kernel32\GetProcAddress", "Ptr", Module, "AStr", "wine_get_version", "Ptr") != 0
}





; ===================================
; ===================================
; ======= 1/ Text replacement =======
; ===================================
; ===================================

_OwnPub_Replaces(Folder) {
	Path := Folder . "\a.txt", Detail := "old", Receipt := 0, Phases := []
	for Text in ["one", "t" . Chr(0xE9) . "`n", ""] {
		Published := FSWriteReplaceOwned(Path, Text, ".stage", &Detail, 0, 0, 0, true, &Receipt)
		AssertTrue(Published is Integer && Published == 1, "case " . A_Index)
		AssertEqual(["6f6e65", "74c3a90a", ""][A_Index], CoreFileHex(Path), "the text's UTF-8 bytes")
		AssertEqual("", Detail, "nothing to explain")
		AssertEqual(1, Receipt.renamed)
		AssertEqual(1, Receipt.durable)
		AssertEqual("a.txt", CoreFolderNames(Folder), "no stage stays")
	}
	FSWriteReplaceOwned(Path, "x", ".stage", , , , , , , (Handle, Phase) => (Phases.Push(Phase), 1))
	AssertEqual(2, Phases.Length, "the bytes are flushed twice")
	AssertEqual("stage", Phases[1], "before the target changes")
	AssertEqual("published", Phases[2], "and after")
}
Test("owned publication: a replacement is complete, durable and leaves no stage",
	() => CoreScratchFolder(_OwnPub_Replaces))

_OwnPub_RefusedInputs(Folder) {
	Path := Folder . "\a.txt", Detail := "", Receipt := 0
	CoreWriteHex(Path, "61")
	for Row in [["", "x", ".s"], [Path, 5, ".s"], [Path, "x", ""], [Path, "x", ".\s"], [Path, "x", "./s"], [Path, "x", ":s"]] {
		Refused := FSWriteReplaceOwned(Row[1], Row[2], Row[3], &Detail, , , , , &Receipt)
		AssertTrue(Refused is Integer && Refused == 0, "input " . A_Index)
		AssertEqual("inadmissible text publication path or stage suffix", Detail)
		AssertEqual(0, Receipt.renamed . Receipt.durable, "and nothing happened")
	}
	for Value in ["a.txt", Folder . "\", Folder . "\..", Folder . "\.", Folder . "\a:b"] {
		AssertFalse(FSWriteReplaceOwned(Value, "x", ".s", &Detail), "target " . A_Index)
		AssertEqual("text publication requires an existing parent and target leaf", Detail, "target " . A_Index)
	}
	for Value in [1, "", "flush"] {
		AssertFalse(FSWriteReplaceOwned(Path, "x", ".s", &Detail, , , , , , Value), "flush " . A_Index)
		AssertEqual("owned text flush adapter is not callable", Detail)
	}
	AssertFalse(FSWriteReplaceOwned(Folder . "\none\a", "x", ".s", &Detail), "an absent folder")
	AssertTrue(Detail != "", "is explained")
	AssertEqual("61", CoreFileHex(Path), "the target never changed")
	AssertEqual("a.txt", CoreFolderNames(Folder))
}
Test("owned publication: an unusable target, stage or port changes nothing",
	() => CoreScratchFolder(_OwnPub_RefusedInputs))

; One refused publication over "a.txt": its detail, after the common checks.
_OwnPub_Refused(Folder, Renamed, Args*) {
	Path := Folder . "\a.txt", Detail := "", Receipt := 0
	CoreWriteHex(Path, "61")
	Refused := FSWriteReplaceOwned(Path, "new", ".s", &Detail, Args[1], Args[2], Args[3], true, &Receipt, Args[4])
	AssertTrue(Refused is Integer && Refused == 0, "the publication is refused")
	AssertEqual(Renamed, Receipt.renamed, "whether the target changed")
	AssertEqual(0, Receipt.durable, "nothing is acknowledged as durable")
	AssertEqual(Renamed ? "6e6577" : "61", CoreFileHex(Path), "the target's bytes")
	AssertEqual("a.txt", CoreFolderNames(Folder), "no stage stays")
	return Detail
}

_OwnPub_RefusedSteps(Folder) {
	for Flush in [(*) => 0, (*) => "1", (*) => 2]
		AssertEqual("owned text stage flush was not acknowledged", _OwnPub_Refused(Folder, 0, 0, 0, 0, Flush))
	AssertEqual("published, but published text flush was not acknowledged",
		_OwnPub_Refused(Folder, 1, 0, 0, 0, (Handle, Phase) => Phase == "stage" ? 1 : 0))
	for Before in [(*) => 0, (*) => "1", (*) => 2]
		AssertEqual("owned text publication preflight refused", _OwnPub_Refused(Folder, 0, 0, Before, 0, 0))
	for Before in [1, "", "x"]
		AssertEqual("owned text publication preflight is not callable", _OwnPub_Refused(Folder, 0, 0, Before, 0, 0))
	AssertEqual("step", _OwnPub_Refused(Folder, 0, 0, (*) => _OwnPub_Raise(), 0, 0), "a preflight that throws is explained")
	for Admission in [(*) => 0, (*) => "1", (*) => 2, (*) => _OwnPub_Raise(), 1, "x"]
		AssertEqual("owned text publication final admission refused", _OwnPub_Refused(Folder, 0, 0, 0, Admission, 0))
	AssertEqual("step", _OwnPub_Refused(Folder, 0, (*) => _OwnPub_Raise(), 0, 0, 0), "a stage that cannot be created")

	Path := Folder . "\a.txt", Order := []
	AssertEqual(1, FSWriteReplaceOwned(Path, "ok", ".s", , 0, (*) => (Order.Push("before " . CoreFileHex(Path)), 1),
		(*) => (Order.Push("admission"), 1)))
	AssertEqual(2, Order.Length)
	AssertEqual("before 61", Order[1], "the preflight still sees the former target")
	AssertEqual("admission", Order[2])
	AssertEqual("6f6b", CoreFileHex(Path))
}
Test("owned publication: each refused step says so and keeps the target",
	() => CoreScratchFolder(_OwnPub_RefusedSteps))

_OwnPub_Collisions(Folder) {
	Path := Folder . "\a.txt", Detail := ""
	CoreWriteHex(Path, "61"), CoreWriteHex(Path . ".s", "62")
	AssertFalse(FSWriteReplaceOwned(Path, "new", ".s", &Detail), "a stage name in use")
	AssertContains(Detail, "0xC0000035", "is a name collision")
	AssertEqual("62", CoreFileHex(Path . ".s"), "the other's file is untouched")
	AssertEqual("61", CoreFileHex(Path))
	FileDelete(Path . ".s")
	AssertFalse(FSWriteReplaceOwned(Path, "new", ".s", &Detail, 0, 0, 0, false), "a target that must be new")
	AssertContains(Detail, "0xC0000035", "is a name collision")
	AssertEqual("61", CoreFileHex(Path))
	AssertEqual("a.txt", CoreFolderNames(Folder))
	AssertEqual(1, FSWriteReplaceOwned(Folder . "\b", "new", ".s", &Detail, 0, 0, 0, false), "a new target")
	AssertEqual("6e6577", CoreFileHex(Folder . "\b"))
}
Test("owned publication: a taken stage or target name is left to its owner",
	() => CoreScratchFolder(_OwnPub_Collisions))

_OwnPub_StrictControl(Folder) {
	Path := Folder . "\a.txt"
	FSWriteUtf8ReplaceStrict(Path, "one")
	AssertEqual("6f6e65", CoreFileHex(Path))
	CoreWriteHex(Path . ".tmp", "62")
	Message := ""
	try FSWriteUtf8ReplaceStrict(Path, "two")
	catch as Err
		Message := Err.Message
	AssertEqual(1, InStr(Message, "Diagnostic control publication failed: relative open"), "the reason is given: " . Message)
	AssertEqual("6f6e65", CoreFileHex(Path))
}
Test("owned publication: a strict control publication throws its reason",
	() => CoreScratchFolder(_OwnPub_StrictControl))

_OwnPub_Conditions(Folder) {
	Path := Folder . "\a.txt", Seen := []
	Report := (Category) => Seen.Push(Category)
	Unusable := "a publication needs a path, a string payload and a source precondition"
	for Row in [["", "x", Map("status", "absent")], [Path, 5, Map("status", "absent")], [Path, "x", 0], [Path, "x", Map()],
			[Path, "x", Map("status", "error")], [Path, "x", Map("status", "ok")], [Path, "x", Map("status", "ok", "content", 5)]] {
		Result := FSWriteIfUnchanged(Row[1], Row[2], Row[3], Report)
		AssertEqual(0, Result["committed"], "input " . A_Index)
		AssertEqual(Unusable, Result["detail"], "input " . A_Index)
		AssertEqual(A_Index, Seen.Length, "each refusal is reported")
		AssertEqual(Unusable, Seen[A_Index])
	}
	CoreWriteHex(Path, "61")
	AssertEqual("the source changed since it was read",
		FSWriteIfUnchanged(Path, "x", Map("status", "ok", "content", "A"))["detail"], "a change of case")
	AssertEqual("the publication was refused",
		FSWriteIfUnchangedAdmitted(Path, "x", Map("status", "ok", "content", "a"), 0, (*) => 0)["detail"])
	AssertEqual("publication admission required",
		FSWriteIfUnchangedAdmitted(Path, "x", Map("status", "ok", "content", "a"), 0, 0)["detail"])
	AssertEqual("61", CoreFileHex(Path))
	Done := FSWriteIfUnchanged(Path, "b", Map("status", "ok", "content", "a"), Report)
	AssertEqual(1, Done["committed"])
	AssertEqual("", Done["detail"])
	AssertEqual(7, Seen.Length, "a success reports nothing")
	AssertEqual("62", CoreFileHex(Path))
	AssertEqual("a.txt", CoreFolderNames(Folder))
}
Test("owned publication: a conditional publication names its refusal",
	() => CoreScratchFolder(_OwnPub_Conditions))





; ===============================
; ===============================
; ======= 2/ Restore copy =======
; ===============================
; ===============================

_OwnPub_Restores(Folder) {
	Source := Folder . "\source", Root := Folder . "\root", Detail := "old"
	CoreWriteHex(Source, "00ff61"), DirCreate(Root)
	_OwnPub_NeedsBackupStreams(Source)
	FileSetTime("20200102030405", Source, "M"), FileSetAttrib("+H", Source)
	Copied := FSCopyReplaceAtomic(Source, Root, "x/y\a.bin", &Detail)
	AssertTrue(Copied is Integer && Copied == 1, Detail)
	AssertEqual("", Detail)
	Target := Root . "\x\y\a.bin"
	AssertEqual("00ff61", CoreFileHex(Target), "the exact bytes, in the folders it names")
	AssertEqual("20200102030405", FileGetTime(Target, "M"), "with the source's time")
	AssertContains(FileGetAttrib(Target), "H", "and attributes")
	AssertEqual("00ff61", CoreFileHex(Source), "the source stays")
	AssertEqual("a.bin", CoreFolderNames(Root . "\x\y"), "no stage stays")

	FileSetAttrib("-H", Source), CoreWriteHex(Source, "62")
	AssertEqual(1, FSCopyReplaceAtomic(Source, Root, "x/y/a.bin"), "an existing target is replaced")
	AssertEqual("62", CoreFileHex(Target))
	AssertFalse(InStr(FileGetAttrib(Target), "H"), "without its former attributes")
	CoreWriteHex(Source, "")
	AssertEqual(1, FSCopyReplaceAtomic(Source, Root, "empty"), "an empty file")
	AssertEqual("", CoreFileHex(Root . "\empty"))
	; The folders are released: they can be renamed.
	DirMove(Root, Folder . "\moved")
	AssertEqual("moved\,source", CoreFolderNames(Folder))
}
Test("restore copy: bytes, time and attributes of the source", () => CoreScratchFolder(_OwnPub_Restores))

_OwnPub_RestoresLarge(Folder) {
	; Above one copy block of 65536 bytes, so several reads are compared.
	Source := Folder . "\source", Bytes := Buffer(150001)
	loop Bytes.Size // 4
		NumPut("UInt", A_Index * 2654435761 & 0xFFFFFFFF, Bytes, (A_Index - 1) * 4)
	NumPut("UChar", 0x7A, Bytes, Bytes.Size - 1)
	FSWriteBytesStrict(Source, Bytes)
	_OwnPub_NeedsBackupStreams(Source)
	AssertEqual(1, FSCopyReplaceAtomic(Source, Folder, "copy", &Detail), Detail)
	AssertEqual(150001, FileGetSize(Folder . "\copy"))
	AssertEqual(CryptoSha256Bytes(Bytes), CryptoSha256Bytes(FileRead(Folder . "\copy", "RAW")), "every block")
}
Test("restore copy: a file of several blocks is whole", () => CoreScratchFolder(_OwnPub_RestoresLarge))

_OwnPub_RestoreRefusals(Folder) {
	Source := Folder . "\source", Root := Folder . "\root", Detail := ""
	CoreWriteHex(Source, "61"), DirCreate(Root), CoreWriteHex(Root . "\a", "62")
	for Row in [["", Root, "a"], [Source, "", "a"], [Source, Root, ""]] {
		AssertFalse(FSCopyReplaceAtomic(Row[1], Row[2], Row[3], &Detail), "no path, case " . A_Index)
		AssertEqual("inadmissible path", Detail)
	}
	for Relative in ["..\a", "x/../a", "./a", "\a", "a\", "x//a", "a:b"] {
		AssertFalse(FSCopyReplaceAtomic(Source, Root, Relative, &Detail), "a path out of its folder: " . Relative)
		AssertEqual("invalid relative path", Detail)
	}
	AssertFalse(FSCopyReplaceAtomic(Folder . "\none", Root, "a", &Detail), "an absent source")
	AssertTrue(Detail != "")
	AssertFalse(FSCopyReplaceAtomic(Source, Folder . "\none", "a", &Detail), "an absent root")
	AssertTrue(Detail != "")
	AssertFalse(FSCopyReplaceAtomic(Source, Root, "a\b", &Detail), "a file where a folder must be")
	AssertContains(Detail, "relative open of a held folder refused")
	CoreWriteHex(Root . "\a.ergopti-restore.tmp", "63")
	AssertFalse(FSCopyReplaceAtomic(Source, Root, "a", &Detail), "a stage name in use")
	AssertContains(Detail, "0xC0000035")
	AssertEqual("63", CoreFileHex(Root . "\a.ergopti-restore.tmp"), "belongs to its owner")
	AssertEqual("62", CoreFileHex(Root . "\a"), "the target never changed")
	FileDelete(Root . "\a.ergopti-restore.tmp")
	Held := FileOpen(Source, "rw")
	AssertFalse(FSCopyReplaceAtomic(Source, Root, "a", &Detail), "a source being written")
	Held.Close()
	DirCreate(Root . "\d")
	AssertFalse(FSCopyReplaceAtomic(Source, Root, "d", &Detail), "a folder under the target's name")
	AssertFalse(InStr(Detail, "stayed on disk"), "its stage is removed")
	AssertEqual("a,d\", CoreFolderNames(Root))
	AssertEqual("62", CoreFileHex(Root . "\a"))
}
Test("restore copy: a refusal keeps the target and removes only its own stage",
	() => CoreScratchFolder(_OwnPub_RestoreRefusals))

_OwnPub_HeldPieces(Folder) {
	FolderHandle := _FSHoldRootFolder(Folder)
	try {
		Stage := _FSCreateHeldStage(FolderHandle, "stage", 0)
		try {
			AssertEqual("stage", CoreFolderNames(Folder))
			AssertEqual("", FSOpenRead(Folder . "\stage"), "nobody else reads a stage")
			Written := 0
			AssertEqual(1, _FSNativeWrite(Stage, FSUtf8Bytes("abc"), 3, &Written))
			AssertEqual(3, Written)
			Other := _FSCreateHeldStage(FolderHandle, "other", 0)
			AssertEqual("", _FSDiscardHeldStage(Other), "a stage goes by its handle")
			DllCall("kernel32\CloseHandle", "Ptr", Other)
			AssertEqual("stage", CoreFolderNames(Folder))
			AssertEqual(40, _FSHandleBasicInfo(Stage).Size, "four times and the attributes")
			_FSRewind(Stage)
			Bytes := Buffer(3, 0), Got := 0
			DllCall("kernel32\ReadFile", "Ptr", Stage, "Ptr", Bytes, "UInt", 3, "UInt*", &Got, "Ptr", 0, "Int")
			AssertEqual("abc", StrGet(Bytes, Got, "UTF-8"), "a rewound file reads from its start")
			_FSHeldRename(Stage, FolderHandle, "final")
			AssertEqual("final", CoreFolderNames(Folder))
		} finally
			DllCall("kernel32\CloseHandle", "Ptr", Stage)
	} finally
		DllCall("kernel32\CloseHandle", "Ptr", FolderHandle)
	AssertEqual("616263", CoreFileHex(Folder . "\final"))
	AssertContains(_FSDiscardHeldStage(-1), "; the stage stayed on disk (error ", "a stage that cannot go is told")
	for Fn in [_FSRewind, _FSHandleBasicInfo]
		AssertEqual("OSError", CoreThrownType(Fn, 0), "no handle")
	AssertEqual("OSError", CoreThrownType(_FSHoldRootFolder, Folder . "\none"))
	AssertEqual("OSError", CoreThrownType(_FSOpenHeldSource, Folder . "\none"))
}
Test("restore copy: a stage is written, renamed and discarded by its handle",
	() => CoreScratchFolder(_OwnPub_HeldPieces))

; What a comparison of two files answers, "" when they are the same.
_OwnPub_Compare(PathA, PathB) {
	A := FileOpen(PathA, "r"), B := FileOpen(PathB, "r")
	try _FSBackupStreamsCompare(A.Handle, B.Handle)
	catch as Err
		return Err.Message
	finally
		A.Close(), B.Close()
	return ""
}

_OwnPub_Comparisons(Folder) {
	A := Folder . "\a", B := Folder . "\b"
	CoreWriteHex(A, "616263"), CoreWriteHex(B, "616263")
	_OwnPub_NeedsBackupStreams(A)
	AssertEqual("", _OwnPub_Compare(A, B), "the same bytes")
	CoreWriteHex(B, "616264")
	AssertEqual("the verified copy has different bytes", _OwnPub_Compare(A, B), "the last byte")
	; The size of a stream comes before its bytes, so another length shows there.
	CoreWriteHex(B, "61626364")
	AssertEqual("the verified copy has different bytes", _OwnPub_Compare(A, B), "one byte more")
	CoreWriteHex(B, "")
	AssertTrue(_OwnPub_Compare(A, B) != "", "no byte")
}
Test("restore copy: a comparison finds the first difference", () => CoreScratchFolder(_OwnPub_Comparisons))

_OwnPub_Consume() {
	Block := FSUtf8Bytes("abcdef"), Fill := 5
	_FSBufferConsume(Block, &Fill, 2)
	AssertEqual(3, Fill, "what is left")
	AssertEqual("cde", StrGet(Block, 3, "UTF-8"), "moves to the front")
	_FSBufferConsume(Block, &Fill, 3)
	AssertEqual(0, Fill)
}
Test("restore copy: the bytes one side has ahead wait for the other", _OwnPub_Consume)





; ========================================
; ========================================
; ======= 3/ Private and new files =======
; ========================================
; ========================================

_OwnPub_PrivateRefusals(Folder) {
	for Row in [["", "d", "f", "x"], [Folder, "", "f", "x"], [Folder, "d", "", "x"], [Folder, ".", "f", "x"], [Folder, "..", "f", "x"],
			[Folder, "d\e", "f", "x"], [Folder, "d", "e/f", "x"], [Folder, "d", "f:g", "x"], [Folder, "d", "f", 5],
			[Folder, "d", "f", "a" . Chr(0) . "b"]]
		AssertEqual("ValueError", CoreThrownType(FSWritePrivateRetained, Row*), "input " . A_Index)
	AssertEqual("OSError", CoreThrownType(FSWritePrivateRetained, Folder . "\none", "d", "f", "x"), "an absent parent")
	DirCreate(Folder . "\taken")
	AssertEqual("Error", CoreThrownType(FSWritePrivateRetained, Folder, "taken", "f", "x"), "a folder that exists is not adopted")
	AssertEqual("", CoreFolderNames(Folder . "\taken"))
	if _OwnPub_IsWine() {
		Message := ""
		try FSWritePrivateRetained(Folder, "d", "f", "x")
		catch as Err
			Message := Err.Message
		AssertEqual("the directory did not retain its private ACL", Message, "a folder that cannot be private is refused")
	}
	AssertEqual("taken\", CoreFolderNames(Folder), "a refusal leaves nothing")
}
Test("private handoff: a refusal leaves neither folder nor text", () => CoreScratchFolder(_OwnPub_PrivateRefusals))

_OwnPub_Private(Folder) {
	if _OwnPub_IsWine()
		TestNotExecuted("Files keep no protected access list on Wine; run on Windows.")
	Path := FSWritePrivateRetained(Folder . "\", "own", "a.txt", "t" . Chr(0xE9))
	AssertEqual(Folder . "\own\a.txt", Path)
	AssertEqual("74c3a9", CoreFileHex(Path))
	AssertEqual("", CoreFileHex(FSWritePrivateRetained(Folder, "empty", "a.txt", "")), "an empty text")
	AssertEqual("a.txt", CoreFolderNames(Folder . "\own"))
	AssertEqual("empty\,own\", CoreFolderNames(Folder))
}
Test("private handoff: a new folder holds exactly the text", () => CoreScratchFolder(_OwnPub_Private))

_OwnPub_NewFile(Folder) {
	Source := Folder . "\source", Target := Folder . "\target"
	CoreWriteHex(Source, "efbbbf00ff")
	Receipt := FSPublishCreateOwned(Source, Target)
	AssertEqual(1, Receipt["published"])
	AssertEqual(5, Receipt["snapshot"]["size"])
	Reader := FileOpen(Target, "r")
	Seen := FSHandleSnapshot(Reader.Handle)
	Reader.Close()
	for Name in ["volume", "index_high", "index_low", "size", "write_high", "write_low"]
		AssertEqual(Seen[Name], Receipt["snapshot"][Name], "the receipt is the published file's: " . Name)
	AssertEqual("efbbbf00ff", CoreFileHex(Target), "every byte, the mark included")
	AssertEqual("source,target", CoreFolderNames(Folder), "the source stays, no stage does")

	CoreWriteHex(Source, "61")
	for Row in [[Source, Target], [Folder . "\none", Folder . "\b"], [Source, Folder . "\none\b"], [Source, Folder . "\"], [5, Folder . "\b"]] {
		Refused := FSPublishCreateOwned(Row[1], Row[2])
		AssertEqual(0, Refused["published"], "case " . A_Index)
		AssertEqual(0, Refused["snapshot"], "without a receipt, case " . A_Index)
	}
	AssertEqual("efbbbf00ff", CoreFileHex(Target), "an existing file is never replaced")
	AssertEqual("source,target", CoreFolderNames(Folder), "and no stage stays")

	CoreWriteHex(Source, "")
	AssertEqual(1, FSPublishCreateOwned(Source, Folder . "\empty")["published"], "an empty file")
	AssertEqual("", CoreFileHex(Folder . "\empty"))
	Bytes := Buffer(65537, 7)
	FSWriteBytesStrict(Source, Bytes)
	AssertEqual(1, FSPublishCreateOwned(Source, Folder . "\large")["published"], "a file above one block")
	AssertEqual(1, FSHoldsBytes(Folder . "\large", Bytes) ? 1 : 0)
}
Test("new file publication: complete, with its receipt, or nothing", () => CoreScratchFolder(_OwnPub_NewFile))





; ========================================
; ========================================
; ======= 4/ Configuration entries =======
; ========================================
; ========================================

_OwnPub_Admissions() {
	for Fn in [_FSNativeAdmissionAccepted, FSNativeAcknowledge] {
		AssertEqual(1, Fn(0), "no admission to ask")
		AssertEqual(1, Fn((*) => 1))
		AssertEqual(1, Fn((*) => true))
		for Value in [1, "", "0", {}]
			AssertEqual(0, Fn(Value), "an admission that is no function, case " . A_Index)
		for Refusal in [(*) => 0, (*) => 2, (*) => "1", (*) => 1.0, (*) => _OwnPub_Raise()]
			AssertEqual(0, Fn(Refusal), "a refusal, case " . A_Index)
	}
	AssertEqual(1, FSNativeAcknowledge(), "by default there is none")
}
Test("configuration files: only the integer 1 admits", _OwnPub_Admissions)

_OwnPub_ConfigurationMoves(Folder) {
	A := Folder . "\a", B := Folder . "\b", C := Folder . "\c", Error := 99
	CoreWriteHex(A, "61"), CoreWriteHex(B, "62")
	AssertEqual(0, FSConfigAtomicMoveReplace(A, B, &Error, (*) => 0), "a refused replacement")
	AssertEqual(0, Error, "ran no native call")
	AssertEqual(0, FSConfigAtomicMoveCreate(A, C, (*) => 0), "a refused creation")
	AssertEqual(0, FSConfigDeleteStrict(A, (*) => 0), "a refused deletion")
	AssertEqual("a,b", CoreFolderNames(Folder), "changes nothing")
	AssertEqual("62", CoreFileHex(B))
	AssertEqual(0, FSConfigAtomicMoveCreate(A, B, (*) => 1), "a taken name")
	AssertEqual(1, FSConfigAtomicMoveCreate(A, C, (*) => 1), "a free one")
	AssertEqual("61", CoreFileHex(C))
	AssertEqual(1, FSConfigAtomicMoveReplace(C, B, &Error, (*) => 1))
	AssertEqual("61", CoreFileHex(B))
	AssertEqual(0, FSConfigAtomicMoveReplace(C, B, &Error), "an absent source")
	AssertEqual(2, Error, "has its Win32 error")
	AssertEqual(1, FSConfigDeleteStrict(B, (*) => 1))
	AssertEqual("", CoreFolderNames(Folder))
	AssertEqual(1, FSConfigDeleteStrict(B), "an absent file is deleted already")
	Previous := Critical("Off")
	try {
		CoreWriteHex(A, "61"), Held := []
		FSConfigAtomicMoveCreate(A, B, (*) => (Held.Push(A_IsCritical), 1))
		AssertTrue(Held[1] > 0, "the admission and the move are one step for this driver")
		AssertEqual(0, A_IsCritical, "which ends with it")
	} finally
		Critical(Previous)
}
Test("configuration files: an admission is asked just before the native step",
	() => CoreScratchFolder(_OwnPub_ConfigurationMoves))

; Runs Body while a caller-made Call property sits on a production function.
_OwnPub_WithReplacedCall(Fn, Body) {
	Fn.DefineProp("Call", {call: (*) => 1})
	try return Body.Call()
	finally Fn.DeleteProp("Call")
}

_OwnPub_ReplacedOwners(Folder) {
	A := Folder . "\a", B := Folder . "\b"
	CoreWriteHex(A, "61")
	for Fn in [_FSNativeAdmissionAccepted, FSAtomicMoveCreate]
		AssertEqual(0, _OwnPub_WithReplacedCall(Fn, () => FSConfigAtomicMoveCreate(A, B)), "a replaced " . Fn.Name)
	for Fn in [_FSNativeAdmissionAccepted, FSAtomicMoveReplace]
		AssertEqual(0, _OwnPub_WithReplacedCall(Fn, () => FSConfigAtomicMoveReplace(A, B)), "a replaced " . Fn.Name)
	for Fn in [_FSNativeAdmissionAccepted, FSDeleteStrict, _FSDeleteNativeReceipt, _FSDeleteWith, FSStrictExists]
		AssertEqual(0, _OwnPub_WithReplacedCall(Fn, () => FSConfigDeleteStrict(A)), "a replaced " . Fn.Name)
	AssertEqual(0, _OwnPub_WithReplacedCall(_FSNativeAdmissionAccepted, () => FSNativeAcknowledge()))
	for Fn in [FSReadUtf8Exact, _FSReadUtf8ExactHandle, FileReadActivityEnter, FileReadActivityBind, FileReadActivityLeave] {
		Read := _OwnPub_WithReplacedCall(Fn, () => FSConfigReadUtf8Exact(A))
		AssertTrue(Read is Integer && Read == 0, "a replaced " . Fn.Name)
	}
	for Fn in [_FSNativeAdmissionAccepted, _FSHeldRename]
		AssertEqual(0, _OwnPub_WithReplacedCall(Fn, () => FSConfigHeldRename(0, 0, "x", true, 0)), "a replaced " . Fn.Name)
	AssertEqual("a", CoreFolderNames(Folder), "nothing moved or went")
	AssertEqual("a", FSConfigReadUtf8Exact(A), "and the originals work again")
	; An admission that replaces the step it is asked for admits nothing.
	Refused := 0
	try Refused := FSConfigAtomicMoveCreate(A, B,
		(*) => (FSAtomicMoveCreate.DefineProp("Call", {call: (*) => 1}), 1))
	finally
		FSAtomicMoveCreate.DeleteProp("Call")
	AssertEqual(0, Refused)
	AssertEqual("a", CoreFolderNames(Folder))
}
Test("configuration files: a replaced native step is never used",
	() => CoreScratchFolder(_OwnPub_ReplacedOwners))
