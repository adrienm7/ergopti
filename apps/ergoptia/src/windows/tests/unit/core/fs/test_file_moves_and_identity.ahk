; tests/unit/core/fs/test_file_moves_and_identity.ahk

; ==============================================================================
; MODULE: File Moves, Deletions and Identity
; DESCRIPTION:
; Pins what the Windows file system adapter does to names: moves, copies,
; deletions, guards, folders and change notifications. Each refusal must leave both
; the source and the destination as they were, and each strict entry must tell an
; absent file from one it could not inspect.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\scratch_folder.ahk





; ===================================
; ===================================
; ======= 1/ Moves and copies =======
; ===================================
; ===================================

_FileMov_Replace(Folder) {
	A := Folder . "\a", B := Folder . "\b", Error := 99
	CoreWriteHex(A, "61"), CoreWriteHex(B, "62")
	Moved := FSAtomicMoveReplace(A, B, &Error)
	AssertTrue(Moved is Integer && Moved == 1)
	AssertEqual(0, Error, "a success has no error")
	AssertEqual("61", CoreFileHex(B), "the destination is the source")
	AssertEqual("", FileExist(A), "which is gone")
	AssertFalse(FSAtomicMoveReplace(A, B, &Error), "an absent source")
	AssertEqual(2, Error, "is named by its Win32 error")
	AssertEqual("61", CoreFileHex(B), "and the destination stays")
	AssertFalse(FSAtomicMoveReplace(B, Folder . "\none\b", &Error), "an absent folder")
	AssertEqual(3, Error)
	AssertEqual("61", CoreFileHex(B), "the source stays")
	for Pair in [["", B], [B, ""], [5, B], [B, "x" . Chr(0)]] {
		Error := 99
		AssertFalse(FSAtomicMoveReplace(Pair[1], Pair[2], &Error), "no path, case " . A_Index)
		AssertEqual(0, Error, "no native call, no native error")
		AssertFalse(FSAtomicMoveCreate(Pair[1], Pair[2]), "nor for a creation")
		AssertFalse(FSMove(Pair[1], Pair[2]), "nor for a move")
		AssertFalse(FSCopyCreateVerified(Pair[1], Pair[2]), "nor for a copy")
	}
	AssertEqual("61", CoreFileHex(B))
}
Test("file moves: a replacement is whole or changes nothing", () => CoreScratchFolder(_FileMov_Replace))

_FileMov_Create(Folder) {
	A := Folder . "\a", B := Folder . "\b", C := Folder . "\c"
	CoreWriteHex(A, "61"), CoreWriteHex(B, "62")
	AssertEqual(0, FSAtomicMoveCreate(A, B), "a taken name refuses")
	AssertEqual("61", CoreFileHex(A), "the source stays")
	AssertEqual("62", CoreFileHex(B), "the destination too")
	AssertEqual(1, FSAtomicMoveCreate(A, C), "a free name is taken")
	AssertEqual("61", CoreFileHex(C))
	AssertEqual("", FileExist(A))

	Refused := FSMove(C, B)
	AssertTrue(Refused is Integer && Refused == 0, "a plain move never replaces")
	AssertEqual("62", CoreFileHex(B))
	FileDelete(B)
	Moved := FSMove(C, B)
	AssertTrue(Moved is Integer && Moved == 1, "a free name is taken by it too")
	AssertEqual("61", CoreFileHex(B))
	AssertEqual("b", CoreFolderNames(Folder))
}
Test("file moves: a creation or a plain move never replaces a file", () => CoreScratchFolder(_FileMov_Create))

; A dashboard may be reading the file a move replaces. FileMove deletes it first: its
; name goes with the last reader, and a refused move then leaves neither content.
_FileMov_ReplaceRead(Folder) {
	A := Folder . "\a", B := Folder . "\b"
	; The second reader lets nobody delete the file
	for Sharing in ["r", "r-d"] {
		CoreWriteHex(A, "61"), CoreWriteHex(B, "62")
		Reader := FileOpen(B, Sharing), Code := 0
		try Moved := FSAtomicMoveReplace(A, B, &Code)
		finally Reader.Close()
		AssertEqual(Moved ? "61" : "62", CoreFileHex(B), Sharing . ": the new content, or the old one: never none")
		AssertEqual(Moved ? "" : "A", FileExist(A), Sharing . ": a refused move keeps its source")
		AssertEqual(!Moved, Code != 0, Sharing . ": and says why")
	}
	AssertFalse(Moved, "a file nobody may delete is not replaced")
}
Test("file moves: a file being read is replaced or kept, never lost (file-move-read)", () => CoreScratchFolder(_FileMov_ReplaceRead))

_FileMov_Copy(Folder) {
	A := Folder . "\a", B := Folder . "\b"
	CoreWriteHex(A, "00ff0a")
	Copied := FSCopyCreateVerified(A, B)
	AssertTrue(Copied is Integer && Copied == 1)
	AssertEqual("00ff0a", CoreFileHex(B))
	AssertEqual("00ff0a", CoreFileHex(A), "a copy leaves its source")
	CoreWriteHex(A, "61")
	AssertFalse(FSCopyCreateVerified(A, B), "a taken name refuses")
	AssertEqual("00ff0a", CoreFileHex(B), "and stays")
	AssertFalse(FSCopyCreateVerified(Folder . "\none", Folder . "\c"), "an absent source")
	AssertEqual("a,b", CoreFolderNames(Folder), "creates nothing")
}
Test("file moves: a verified copy never replaces a file", () => CoreScratchFolder(_FileMov_Copy))

_FileMov_Same(Folder) {
	A := Folder . "\a", B := Folder . "\b", None := Folder . "\none"
	for Row in [["", "", 1], ["6162", "6162", 1], ["6162", "6163", 0], ["6162", "61", 0], ["61", "", 0], ["0061", "0062", 0]] {
		CoreWriteHex(A, Row[1]), CoreWriteHex(B, Row[2])
		Same := FSSameBytes(A, B)
		AssertTrue(Same is Integer, "a Boolean")
		AssertEqual(Row[3], Same, "<" . Row[1] . "> and <" . Row[2] . ">")
		AssertEqual(Row[3], FSSameBytesStrict(A, B), "strictly, <" . Row[1] . "> and <" . Row[2] . ">")
		AssertEqual(Row[3], FSHoldsBytes(A, FileRead(B, "RAW")), "in memory, <" . Row[1] . "> and <" . Row[2] . ">")
	}
	AssertEqual(0, FSSameBytes(A, None), "a file that cannot be read is not the same")
	AssertEqual(0, FSSameBytes(None, None), "not even as itself")
	AssertEqual("OSError", CoreThrownType(FSSameBytesStrict, A, None), "a strict comparison says so")
	AssertEqual("OSError", CoreThrownType(FSHoldsBytes, None, Buffer(0)))
}
Test("file identity: two files are the same byte for byte", () => CoreScratchFolder(_FileMov_Same))





; ============================
; ============================
; ======= 2/ Deletions =======
; ============================
; ============================

_FileMov_Deletes(Folder) {
	Path := Folder . "\a"
	for Fn in [FSDelete, FSDeleteStrict] {
		CoreWriteHex(Path, "61")
		AssertEqual(1, Fn(Path), Fn.Name . ": a file")
		AssertEqual("", FileExist(Path))
		AssertEqual(1, Fn(Path), Fn.Name . ": an absent file is deleted already")
		AssertEqual(1, Fn(Folder . "\none\a"), Fn.Name . ": in an absent folder too")
	}
	CoreWriteHex(Path, "61")
	Held := FileOpen(Path, "r-d")
	Refused := FSDelete(Path)
	AssertTrue(Refused is Integer && Refused == 0, "a file in use")
	AssertEqual("OSError", CoreThrownType(FSDeleteStrict, Path), "is told by a strict deletion")
	Held.Close()
	AssertEqual("61", CoreFileHex(Path), "and stays")
	AssertFalse(FSDelete(Folder), "a folder is not deleted as a file")
}
Test("file deletion: absence is success, a refusal is not", () => CoreScratchFolder(_FileMov_Deletes))

_FileMov_Receipts() {
	for Row in [[Map("deleted", true), 1], [Map("deleted", 1, "error", 5), 1], [Map("deleted", false, "error", 2), 1],
			[Map("deleted", false, "error", 3), 1], [Map("deleted", false, "error", 5), 0], [Map("deleted", false), 0],
			[Map("deleted", "1", "error", 5), 0], [Map("deleted", 2, "error", 5), 0], [Map("deleted", false, "error", "2"), 0],
			[Map(), 0], [5, 0], [0, 0]] {
		Answer := _FSDeleteWith("x", _FileMov_Answering(Row[1]))
		AssertTrue(Answer is Integer && Answer == Row[2], "the receipt " . A_Index)
	}
	AssertFalse(_FSDeleteWith("x", (*) => _FileMov_Raise()), "a deletion that throws")
}
_FileMov_Answering(Value) => (*) => Value
_FileMov_Raise() {
	throw Error("denied")
}
Test("file deletion: only an exact receipt is a success", _FileMov_Receipts)

_FileMov_Verified(Folder) {
	Path := Folder . "\a", Asked := []
	CoreWriteHex(Path, "61")
	AssertEqual(0, FSDeleteVerified(Path, (Name) => (Asked.Push(Name), false)), "a file its owner does not know")
	AssertEqual(1, Asked.Length)
	AssertEqual(Path, Asked[1], "is asked by its path")
	AssertEqual("61", CoreFileHex(Path), "and stays")
	AssertEqual(1, FSDeleteVerified(Path, (*) => true))
	AssertEqual("", FileExist(Path), "a known file goes")
	AssertEqual(0, FSDeleteVerified(Path, (*) => true), "an absent file was not deleted here")
	AssertEqual(0, FSDeleteVerified("", (*) => true))
	DirCreate(Folder . "\d")
	AssertEqual(0, FSDeleteVerified(Folder . "\d", (*) => true), "a folder")
	AssertEqual("d\", CoreFolderNames(Folder))
	; Nobody can put another file in its place while its owner looks at it.
	CoreWriteHex(Path, "61")
	Moves := []
	AssertEqual(0, FSDeleteVerified(Path, (*) => (Moves.Push(CoreThrownType(FileMove, Path, Folder . "\old")), false)))
	AssertTrue(Moves[1] != "", "the move fails: the file is held during the verification")
	AssertEqual("61", CoreFileHex(Path))
	; A file still open elsewhere is kept for a later try.
	Reader := FileOpen(Path, "r")
	AssertEqual(0, FSDeleteVerified(Path, (*) => true), "a file in use")
	Reader.Close()
	AssertEqual("61", CoreFileHex(Path))
}
Test("file deletion: a verified deletion removes only the file it verified",
	() => CoreScratchFolder(_FileMov_Verified))

_FileMov_Guards(Folder) {
	Path := Folder . "\guard", Contended := true
	Handle := FSOpenExclusiveGuard(Path, &Contended)
	AssertTrue(Handle is Integer && Handle > 0)
	AssertFalse(Contended)
	try {
		AssertEqual(0, FSOpenExclusiveGuard(Path, &Contended), "a second owner")
		AssertTrue(Contended, "is told that another one holds it")
	} finally
		AssertEqual(1, FSCloseExclusiveGuard(Handle))
	CoreWriteHex(Path, "61")
	Handle := FSOpenExclusiveGuard(Path, &Contended)
	AssertTrue(Handle > 0, "a released guard is taken again")
	AssertFalse(Contended)
	FSCloseExclusiveGuard(Handle)
	AssertEqual("61", CoreFileHex(Path), "without losing its content")
	DirCreate(Folder . "\d")
	AssertEqual(0, FSOpenExclusiveGuard(Folder . "\d", &Contended), "a folder is no guard")
	AssertFalse(Contended, "nor a competition")
	AssertEqual(0, FSOpenExclusiveGuard(Folder . "\none\g", &Contended), "an absent folder")
	AssertFalse(Contended)
	AssertEqual(0, FSCloseExclusiveGuard(0), "no guard to release")
}
Test("file guards: one owner at a time, and a lost race is told", () => CoreScratchFolder(_FileMov_Guards))





; ===========================
; ===========================
; ======= 3/ Identity =======
; ===========================
; ===========================

_FileMov_Existence(Folder) {
	CoreWriteHex(Folder . "\a", "")
	AssertEqual(1, FSStrictExists(Folder . "\a"))
	AssertEqual(1, FSStrictExists(Folder))
	AssertEqual(0, FSStrictExists(Folder . "\none"))
	AssertEqual(0, FSStrictExists(Folder . "\none\a"))
	AssertEqual("OSError", CoreThrownType(FSStrictExists, "C:\<>|"), "a name Windows refuses is not an absent file")
}
Test("file identity: only the two not-found errors are an absence", () => CoreScratchFolder(_FileMov_Existence))

; Gives a file one write time, in 100 ns since 1601.
_FileMov_SetWriteTime(Path, Time) {
	File := FileOpen(Path, "rw")
	try AssertTrue(DllCall("kernel32\SetFileTime", "Ptr", File.Handle, "Ptr", 0, "Ptr", 0, "Int64*", Time, "Int"))
	finally File.Close()
}

_FileMov_Snapshots(Folder) {
	A := Folder . "\a", B := Folder . "\b"
	CoreWriteHex(A, "616263"), CoreWriteHex(B, "616263")
	_FileMov_SetWriteTime(A, 132223500450000000)
	First := FileOpen(A, "r"), Second := FileOpen(B, "r"), Again := FileOpen(A, "r")
	try {
		One := FSHandleSnapshot(First.Handle), Two := FSHandleSnapshot(Second.Handle), Same := FSHandleSnapshot(Again.Handle)
		AssertEqual(7, One.Count)
		AssertEqual(1, One["ok"])
		AssertEqual(3, One["size"])
		for Name in ["volume", "index_high", "index_low", "write_high", "write_low", "size"]
			AssertEqual(One[Name], Same[Name], "the same file has the same " . Name)
		AssertEqual(One["volume"], Two["volume"], "two files of one volume")
		AssertTrue(One["index_low"] != Two["index_low"] || One["index_high"] != Two["index_high"], "are two files")
	} finally
		First.Close(), Second.Close(), Again.Close()
	for Handle in [0, -1, "text"] {
		None := FSHandleSnapshot(Handle)
		AssertEqual(1, None.Count, "no file, case " . A_Index)
		AssertEqual(0, None["ok"])
	}
	AssertEqual(132223500450000000, FSWriteFiletime(A), "the exact time the file was given")
	AssertEqual("OSError", CoreThrownType(FSWriteFiletime, Folder . "\none"))
}
Test("file identity: a snapshot tells two files apart and dates one", () => CoreScratchFolder(_FileMov_Snapshots))

_FileMov_LargeSize(Folder) {
	File := FileOpen(Folder . "\a", "w")
	File.Length := 70000
	AssertEqual(70000, FSHandleSnapshot(File.Handle)["size"], "a size above two bytes")
	File.Close()
}
Test("file identity: a size is a whole number of bytes", () => CoreScratchFolder(_FileMov_LargeSize))

_FileMov_BufferMove() {
	Bytes := Buffer(5)
	loop 5
		NumPut("UChar", A_Index, Bytes, A_Index - 1)
	FSBufferMove(Bytes, Bytes.Ptr + 1, 3)
	Text := ""
	loop 5
		Text .= NumGet(Bytes, A_Index - 1, "UChar")
	AssertEqual("23445", Text, "three bytes move over themselves, the others stay")
}
Test("file identity: a buffer move accepts overlapping spans", _FileMov_BufferMove)

_FileMov_TemporaryOwners() {
	Target := "config.toml"
	for Name in ["config.toml.4294967295-1.tmp", "config.toml.4294967294-1234567890123456789.tmp"]
		AssertEqual(1, FSAtomicTempOwnerIsGone(Name, Target), "a window that is gone: " . Name)
	for Name in ["config.toml." . A_ScriptHwnd . "-1.tmp", "config.toml.4294967296-1.tmp", "config.toml.0-1.tmp",
			"config.toml.4294967295-0.tmp", "config.toml.4294967295-01.tmp", "config.toml.04294967295-1.tmp",
			"config.toml.4294967295.tmp", "config.toml.4294967295-1.tmp.bak", "config.toml.4294967295-1.TMP",
			"Config.toml.4294967295-1.tmp", "other.4294967295-1.tmp", "config.toml", ""]
		AssertEqual(0, FSAtomicTempOwnerIsGone(Name, Target) ? 1 : 0, "kept: " . Name)
	AssertFalse(FSAtomicTempOwnerIsGone(".4294967295-1.tmp", ""), "no target at all")
}
Test("file identity: a stage is abandoned only when its exact owner window is gone", _FileMov_TemporaryOwners)





; ==========================
; ==========================
; ======= 4/ Folders =======
; ==========================
; ==========================

_FileMov_Listing(Folder) {
	CoreWriteHex(Folder . "\b.txt", ""), CoreWriteHex(Folder . "\a", "")
	DirCreate(Folder . "\sub\deep"), CoreWriteHex(Folder . "\sub\inner", "")
	FileSetAttrib("+H", Folder . "\a")
	Join(Paths) {
		Text := ""
		for Path in Paths
			Text .= Path . "`n"
		return Trim(Sort(Text), "`n")
	}
	AssertEqual(Folder . "\a`n" . Folder . "\b.txt", Join(FSListDirectoryStrict(Folder)), "the files, hidden ones too")
	AssertEqual(Folder . "\sub", Join(FSListDirectoryStrict(Folder, true)), "the folders, without the dots")
	AssertEqual(Folder . "\sub", Join(FSListDirectoryStrict(Folder . "\", 5)), "a final separator is not doubled")
	AssertEqual(Folder . "\sub\inner", Join(FSListDirectoryStrict(Folder . "\sub/")))
	AssertEqual(0, FSListDirectoryStrict(Folder . "\none").Length, "an absent folder is empty")
	AssertEqual(0, FSListDirectoryStrict(Folder . "\sub\deep").Length, "an empty folder too")
	AssertEqual("ValueError", CoreThrownType(FSListDirectoryStrict, Folder . "\b.txt"), "a file is no folder")
	; The enumeration is closed: the folder can go.
	DirDelete(Folder . "\sub\deep")
	AssertEqual("", DirExist(Folder . "\sub\deep"))
}
Test("folders: a listing names every direct child of one kind", () => CoreScratchFolder(_FileMov_Listing))

_FileMov_Creation(Folder) {
	Path := Folder . "\new"
	Created := FSCreateDirectoryExclusiveStrict(Path)
	AssertTrue(Created is Integer && Created == 1)
	AssertEqual("OSError", CoreThrownType(FSCreateDirectoryExclusiveStrict, Path), "a taken name")
	AssertEqual("OSError", CoreThrownType(FSCreateDirectoryExclusiveStrict, Folder . "\x\y"), "a missing parent is not created")
	Existing := FSEnsureDirectoryStrict(Path)
	AssertTrue(Existing is Integer && Existing == 0, "an existing folder is not created")
	Missing := FSEnsureDirectoryStrict(Folder . "\x\y")
	AssertTrue(Missing is Integer && Missing == 1, "missing parents are")
	AssertEqual("D", DirExist(Folder . "\x\y"))
	CoreWriteHex(Folder . "\file", "")
	AssertEqual("OSError", CoreThrownType(FSEnsureDirectoryStrict, Folder . "\file\y"), "a file in the way")
}
Test("folders: an exclusive creation adopts nothing", () => CoreScratchFolder(_FileMov_Creation))

_FileMov_Resolution(Folder) {
	DirCreate(Folder . "\Long Name Folder")
	Deep := Folder . "\Long Name Folder"
	AssertEqual(Deep, FSResolveDirectoryPath(Deep . "\"), "no final separator")
	AssertEqual(Deep, FSResolveDirectoryPath(Folder . "\none\..\Long Name Folder"), "dots are resolved")
	AssertEqual("C:\", FSResolveDirectoryPath("C:\"), "a root keeps its own")
	AssertEqual("Error", CoreThrownType(FSResolveDirectoryPath, Folder . "\none"), "an absent folder")
	for Path in ["", 5, Folder . "\*", Folder . "\Long?Name Folder", Chr(0)]
		AssertEqual("Error", CoreThrownType(FSResolveDirectoryPath, Path), "no folder name, case " . A_Index)
	AssertEqual("C:\x\b", FSResolveAbsolutePath("C:\x\.\a\..\b"), "an absolute path needs no file")
	AssertEqual(A_WorkingDir == "C:\" ? "C:\rel" : RTrim(A_WorkingDir, "\") . "\rel", FSResolveAbsolutePath("rel"),
		"a relative one starts at the working folder")
}
Test("folders: paths are resolved to absolute long ones", () => CoreScratchFolder(_FileMov_Resolution))

_FileMov_Links(Folder) {
	CoreWriteHex(Folder . "\a", "")
	for Path in [Folder, Folder . "\a", Folder . "\none"]
		AssertEqual(0, FSIsReparsePoint(Path) ? 1 : 0, "no link: " . Path)
	DirCreate(Folder . "\target")
	; A folder link that an unprivileged process may create in developer mode. Wine
	; answers a success without making one, so the link itself is looked at.
	DllCall("kernel32\CreateSymbolicLinkW", "Str", Folder . "\link", "Str", Folder . "\target", "UInt", 0x3, "UChar")
	Attributes := DllCall("kernel32\GetFileAttributesW", "Str", Folder . "\link", "UInt")
	if Attributes == 0xFFFFFFFF || !(Attributes & 0x400)
		TestNotExecuted("This host makes no symbolic link for this user; enable the developer mode of Windows.")
	AssertEqual(1, FSIsReparsePoint(Folder . "\link") ? 1 : 0, "a link to a folder")
	DirDelete(Folder . "\link")
}
Test("folders: a link is told from what it points to", () => CoreScratchFolder(_FileMov_Links))

_FileMov_Notifications(Folder) {
	; FILE_NOTIFY_CHANGE_FILE_NAME
	Handle := FSChangeNotificationOpen(Folder, false, 0x1)
	try {
		Quiet := FSChangeNotificationTaken(Handle)
		AssertTrue(Quiet is Integer && Quiet == 0, "nothing changed yet")
		loop 2 {
			CoreWriteHex(Folder . "\file" . A_Index, "")
			Taken := false, Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
			while !Taken && A_TickCount < Deadline {
				Taken := FSChangeNotificationTaken(Handle)
				if !Taken
					Sleep(5)
			}
			AssertTrue(Taken, "a new file is seen, time " . A_Index)
		}
	} finally
		Closed := FSChangeNotificationClose(Handle)
	AssertTrue(Closed is Integer && Closed == 1)
	AssertEqual("OSError", CoreThrownType(FSChangeNotificationOpen, Folder . "\none", false, 0x1), "an absent folder")
}
Test("folders: a change is taken once and the next one seen", () => CoreScratchFolder(_FileMov_Notifications))

_FileMov_Drives() {

	AssertEqual(3, FSDriveType(SubStr(A_WinDir, 1, 3)), "the system drive is a fixed one")
	AssertEqual(1, FSDriveType("no root"), "a text that is no root")
	for Root in ["", 5, 0]
		AssertEqual("ValueError", CoreThrownType(FSDriveType, Root), "no root at all")
}
Test("folders: a drive type needs a root", _FileMov_Drives)
