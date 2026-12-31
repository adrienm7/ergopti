; tests/unit/updater/engine/test_capture_files_end.ahk

; ==============================================================================
; MODULE: Download File Removal Tests
; DESCRIPTION:
; The end of a download removes its files once the process that wrote them is
; gone, and only them. What cannot be removed yet is kept and tried again, and a
; file that took the place of one of them is left alone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/capture_files.ahk





; ===========================
; ===========================
; ======= 1/ One file =======
; ===========================
; ===========================

; A new file held by its own entry, as a download's are.
_UpdCen_Entry(Capture, Path) => Map("path", Path, "handle", Capture.Open(Path, 0, 1, false), "directory", false)

_UpdCen_OneFile(Folder) {
	Capture := CaptureFiles_Ledger()
	CaptureFiles_Known().Push(Capture)
	Number := 0
	New() {
		Entry := _UpdCen_Entry(Capture, Folder . "\file" . ++Number)
		Capture.Files[Number] := Entry
		Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0, Capture.Change := 0
		return Entry
	}
	Entry := New()
	Handle := Entry["handle"], File := NativeRules_File(Handle)
	AssertTrue(Capture.RetireEntry(Entry))
	AssertFalse(FileExist(Entry["path"]))
	AssertEqual(0, Entry["handle"])
	NativeRules_AssertClosed(Handle, File)
	AssertTrue(Entry["retired"])
	AssertTrue(Capture.RetireEntry(Entry), "a file removed stays removed")
	AssertEqual(false, Capture.RetireEntry(Map("path", Folder . "\x", "handle", 0, "directory", false)), "a file never held")
	Kept(Reading, Key, Value) {
		Entry := New()
		Capture.Change := (Seen, Handle, Count) => Count == Reading ? Seen[Key] := Value : 0
		AssertEqual(false, Capture.RetireEntry(Entry), Key . " of reading " . Reading)
		AssertTrue(FileExist(Entry["path"]) != "", "the file stays")
		AssertTrue(NativeRules_Open(Entry["handle"]))
		AssertFalse(Entry.Has("retired"))
		AssertEqual(Capture.Opened, Capture.Closed)
	}
	Kept(1, "ok", false), Kept(1, "directory", true), Kept(1, "links", 2), Kept(1, "links", 0)
	Kept(2, "ok", false), Kept(2, "index_low", -1)
	Without(Rule, Label) {
		Entry := New()
		AssertEqual(false, NativeRules_With(Rule, () => Capture.RetireEntry(Entry)), Label)
		AssertTrue(Entry["handle"] != 0 && !Entry.Has("retired"), Label)
		return Entry
	}
	Without(NativeRules_Refuse("GetFileInformationByHandle", 1), "a file Windows does not describe")
	Without(NativeRules_Refuse("CreateFileW", 1, 5, -1), "a file another program holds")
	Without(NativeRules_Refuse("CreateFileW", 1, 2, -1), "a name that is gone while the file is not")
	Without(NativeRules_Refuse("SetFileInformationByHandle"), "a file Windows will not delete")
	Without(NativeRules_Refuse("CloseHandle", 1), "a probe that does not close")
	CaptureFiles_End({ProbeCloseDebt: Capture.ProbeCloseDebt, Directory: 0, Files: Map()})
	Capture.ProbeCloseDebt := []
	Without(NativeRules_Refuse("CloseHandle", 2), "a file that does not close")
	; A file already on its way out has no name any more.
	for ErrorCode, Expected in Map(2, true, 3, true, 5, false)
		_UpdCen_OnItsWay(Capture, New(), ErrorCode, Expected)
	Moved := New()
	FileMove(Moved["path"], Folder . "\elsewhere")
	FileAppend("not mine", Moved["path"])
	AssertEqual(false, Capture.RetireEntry(Moved))
	AssertEqual("not mine", FileRead(Moved["path"]), "the file in its place is left alone")
}

_UpdCen_OnItsWay(Capture, Entry, ErrorCode, Expected) {
	Capture.Change := (Seen, Handle, Count) => Seen["delete_pending"] := true
	AssertEqual(Expected, NativeRules_With(NativeRules_Refuse("CreateFileW", 1, ErrorCode, -1), () => Capture.RetireEntry(Entry)))
	AssertEqual(Expected, Entry["handle"] == 0)
}
Test("Download removal: a file is removed by who made it, and no other (updater-capture-end)",
	() => CaptureFiles_With(_UpdCen_OneFile))

; Answers that this file's name no longer opens.
_UpdCen_NameGone(Path, ErrorCode, Name, Arguments) {
	if Name != "CreateFileW" || Arguments[3] != Path
		return ""
	A_LastError := ErrorCode
	return -1
}

; What NTFS says of a file deleted while it is held: it has no link left, and its
; name opens no more, refused (5) or gone (2) as the Windows version deletes. Wine
; counts one link until the last handle closes.
_UpdCen_Deleted(Folder) {
	for ErrorCode in [2, 5] {
		Capture := CaptureFiles_New(Folder)
		Entry := Capture.Files["artifact.bin"]
		Held := Entry["handle"], File := NativeRules_File(Held)
		FileDelete(Entry["path"])
		Capture.Change := (Seen, Handle, Count) => Handle == Held ? (Seen["links"] := 0, Seen["delete_pending"] := true) : 0
		AssertTrue(NativeRules_With(_UpdCen_NameGone.Bind(Entry["path"], ErrorCode), () => Capture.Retire()),
			"a download an antivirus deleted holds up no later update: " . ErrorCode)
		NativeRules_AssertClosed(Held, File)
		AssertFalse(DirExist(Capture.Path))
	}
}
Test("Download removal: a file already deleted under it is let go (updater-capture-end)",
	() => CaptureFiles_With(_UpdCen_Deleted))





; =====================================
; =====================================
; ======= 2/ The whole download =======
; =====================================
; =====================================

_UpdCen_Whole(Folder) {
	Capture := CaptureFiles_New(Folder)
	Worker := CaptureFiles_Worker()
	Capture.Attach(Worker)
	Held := Capture.Directory["handle"], File := NativeRules_File(Held)
	for Name in ["Running", "Acquiring"] {
		Capture.%Name% := true
		AssertEqual(false, Capture.Retire())
		Capture.%Name% := false
	}
	Capture.ProbeCloseDebt.Push(1)
	AssertEqual(false, Capture.Retire())
	Capture.ProbeCloseDebt := []
	AssertEqual(0, Worker.Terminated)
	Worker.Ends := false
	AssertEqual(false, Capture.Retire(), "a process that still runs keeps its files")
	AssertTrue(FileExist(Capture.Files["artifact.bin"]["path"]) != "")
	AssertFalse(Capture.Running)
	Worker.Ends := true
	Worker.During := () => AssertEqual(false, Capture.Retire(), "one removal at a time")
	AssertTrue(Capture.Retire())
	AssertEqual(2, Worker.Terminated)
	AssertFalse(DirExist(Capture.Path))
	NativeRules_AssertClosed(Held, File)
	AssertEqual(0, Capture.Directory["handle"])
	AssertEqual(0, Capture.Worker)
	AssertTrue(Capture.Retired)
	AssertFalse(Capture.Running)
	AssertEqual(Capture.Opened, Capture.Closed)
	AssertTrue(Capture.Retire(), "removed once")
	AssertEqual(2, Worker.Terminated)
	Empty := CaptureFiles_Ledger()
	AssertTrue(Empty.Retire(), "a download that never began has nothing to remove")
	Begun := CaptureFiles_Ledger(), Latched := []
	CaptureFiles_Known().Push(Begun)
	Begun.Change := (*) => Latched.Push(Begun.Acquiring)
	Begun.Acquire(Folder)
	AssertTrue(Latched.Length > 0 && Latched[1], "it is not removed while its files are made")
	AssertFalse(Empty.Acquiring)
	Odd := CaptureFiles_Ledger()
	Odd.Files["x"] := Map()
	AssertEqual(false, Odd.Retire(), "files without their folder are not guessed")
	AssertFalse(Odd.Retired)
}
Test("Download removal: it waits for the process that writes (updater-capture-end)",
	() => CaptureFiles_With(_UpdCen_Whole))

_UpdCen_Later(Folder) {
	; Removes in two attempts: Rule spoils the first.
	Twice(Rule, Label, FilesGone) {
		Capture := CaptureFiles_New(Folder)
		AssertEqual(false, NativeRules_With(Rule, () => Capture.Retire()), Label)
		AssertFalse(Capture.Retired || Capture.Running, Label)
		AssertTrue(Capture.Directory["handle"] != 0, Label)
		Gone := 0
		for Name, Entry in Capture.Files
			Gone += Entry["handle"] == 0
		AssertEqual(FilesGone, Gone, Label)
		CaptureFiles_End({ProbeCloseDebt: Capture.ProbeCloseDebt, Directory: 0, Files: Map()})
		Capture.ProbeCloseDebt := []
		if DirExist(Capture.Path)
			AssertTrue(Capture.Retire(), Label)
	}
	Twice(NativeRules_Refuse("CreateFileW", 1, , -1), "a folder that is not reached", 0)
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 1), "one file that stays", 1)
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 2), "the other one", 1)
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 3), "a folder that stays", 2)
	Twice(NativeRules_Refuse("CloseHandle", 1), "a probe that does not close", 0)
	Twice(NativeRules_Refuse("CloseHandle", 5), "a folder that does not close", 2)
	Capture := CaptureFiles_New(Folder)
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CloseHandle", 6), () => Capture.Retire()), "a hold that does not close")
	AssertFalse(Capture.Retired)
	AssertEqual(1, Capture.ProbeCloseDebt.Length)
	; A file moved away is not removed, and keeps its empty folder.
	Moved := CaptureFiles_New(Folder)
	for Name, Entry in Moved.Files
		FileMove(Entry["path"], Folder . "\kept_" . Name)
	AssertEqual(false, Moved.Retire())
	AssertTrue(DirExist(Moved.Path) != "" && Moved.Directory["handle"] != 0)
	; The folder now has another file of somebody else.
	Shared := CaptureFiles_New(Folder)
	FileAppend("not mine", Shared.Path . "\other.txt")
	AssertEqual(false, Shared.Retire())
	AssertEqual("not mine", FileRead(Shared.Path . "\other.txt"))
	FileDelete(Shared.Path . "\other.txt")
	AssertTrue(Shared.Retire(), "it goes once it is empty")
}
Test("Download removal: what stays is removed at the next attempt (updater-capture-end)",
	() => CaptureFiles_With(_UpdCen_Later))
