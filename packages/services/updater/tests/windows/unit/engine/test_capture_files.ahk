; tests/unit/updater/engine/test_capture_files.ahk

; ==============================================================================
; MODULE: Download File Tests
; DESCRIPTION:
; An update is written to files only the updater made: they are new, they stay
; the same files while the download runs, and a file or a folder put in their
; place is neither read nor deleted.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/capture_files.ahk

; What Fn refuses with: the operation Windows refused, else the message.
_UpdCap_Refusal(Fn) {
	try Fn.Call()
	catch OSError as Refusal
		return Refusal.What
	catch Error as Refusal
		return Refusal.Message
	return ""
}





; ===================================
; ===================================
; ======= 1/ Making the files =======
; ===================================
; ===================================

_UpdCap_Made(Folder) {
	Capture := CaptureFiles_Ledger()
	CaptureFiles_Known().Push(Capture)
	AssertEqual("", Capture.Path)
	for Name in ["Directory", "Worker", "NativeState", "Acquiring", "Running", "Retired"]
		AssertEqual(0, Capture.%Name%, "a new download has no " . Name)
	AssertEqual(0, Capture.Files.Count + Capture.ProbeCloseDebt.Length)
	AssertEqual(false, Capture.ValidatePaths())
	Parent := Folder . "\new\place"
	AssertEqual("", UpdaterLog_Of(() => AssertEqual(ObjPtr(Capture), ObjPtr(Capture.Acquire(Parent . "\")))))
	AssertTrue(RegExMatch(Capture.Path, "^\Q" . Parent . "\E\\curl\.[0-9a-f]{32}$") > 0, Capture.Path)
	AssertTrue(DirExist(Capture.Path) != "")
	AssertEqual(Capture.Path, Capture.Directory["path"])
	AssertTrue(Capture.Directory["directory"])
	AssertEqual(2, Capture.Files.Count)
	for Name in ["artifact.bin", "headers.bin"] {
		Entry := Capture.Files[Name]
		AssertEqual(Capture.Path . "\" . Name, Entry["path"])
		AssertFalse(Entry["directory"])
		AssertTrue(NativeRules_Open(Entry["handle"]))
		AssertEqual("", FileRead(Entry["path"]))
	}
	AssertTrue(NativeRules_Open(Capture.Directory["handle"]))
	AssertFalse(Capture.Acquiring)
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Capture.ValidatePaths())))
	AssertEqual("Curl capture has already been initialized.", _UpdCap_Refusal(() => Capture.Acquire(Folder)))
	for Name in ["Retired", "Acquiring"] {
		Other := CaptureFiles_Ledger()
		Other.%Name% := true
		AssertEqual("Curl capture has already been initialized.", _UpdCap_Refusal(() => Other.Acquire(Folder)))
	}
	AssertTrue(CaptureFiles_New(Parent).Path != Capture.Path, "each download has its own folder")
	AssertTrue(Capture.Retire())
	AssertFalse(DirExist(Capture.Path))
}
Test("Download files: each download gets its own new files (updater-capture-files)", () => CaptureFiles_With(_UpdCap_Made))

; Windows refuses one step: nothing is kept but what still has to be closed.
_UpdCap_NotMade(Folder) {
	global _UpdaterCurlCaptureDebt
	Check(Rule, What) {
		Capture := CaptureFiles_Ledger()
		CaptureFiles_Known().Push(Capture)
		TestTimersHeld(() => (AssertEqual(What, NativeRules_With(Rule, () => _UpdCap_Refusal(() => Capture.Acquire(Folder)))),
			AssertFalse(Capture.Acquiring, What),
			AssertTrue(_UpdaterCurlCaptureDebt.Has(ObjPtr(Capture)), "it is tidied up a moment later"),
			AssertTrue(_Updater_RetryCurlCaptureDebt(), What)))
		AssertTrue(Capture.Retired)
		Left := 0
		loop files Folder . "\*", "DFR"
			Left += 1
		AssertEqual(0, Left, "nothing is left on the disk: " . What)
	}
	Check(NativeRules_Refuse("CoCreateGuid", , , -1), "Curl capture identity allocation refused.")
	Check(NativeRules_Refuse("CreateDirectoryW"), "Curl capture directory allocation refused.")
	Check(NativeRules_Refuse("CreateFileW", 2, , -1), "Curl capture exclusive file allocation refused.")
	Check(NativeRules_Refuse("GetFileInformationByHandle"), "Curl capture file identity refused.")
	Check(NativeRules_Refuse("GetFileInformationByHandleEx", 2), "Curl capture file identity refused.")
	Capture := CaptureFiles_Ledger()
	AssertEqual("Curl capture directory identity refused.", NativeRules_With(NativeRules_Refuse("CreateFileW", 1, , -1),
		() => _UpdCap_Refusal(() => Capture.Acquire(Folder))))
	AssertEqual(false, Capture.Retire(), "a folder that was never held is not deleted by its name")
	AssertTrue(DirExist(Capture.Path) != "")
}
Test("Download files: files Windows refuses are tidied up (updater-capture-files)", () => CaptureFiles_With(_UpdCap_NotMade))





; ===============================
; ===============================
; ======= 2/ Holding them =======
; ===============================
; ===============================

; Windows gives a closed handle's number to the next thing opened, here by the test and on
; a loaded machine by another thread: the file it held still tells that it was closed.
_UpdCap_NumberUsedAgain(Folder) {
	static TRIES := 64
	Capture := CaptureFiles_Ledger(), Others := []
	Handle := Capture.Open(Folder . "\closed.bin", 0, 1, false), File := NativeRules_File(Handle)
	AssertTrue(Capture.CloseProbe(Handle))
	loop TRIES
		Others.Push(Capture.Open(Folder . "\next" . A_Index . ".bin", 0, 1, false))
	until Others[Others.Length] == Handle
	AssertTrue(NativeRules_Open(Handle), "setup: the number is open again")
	NativeRules_AssertClosed(Handle, File)
	for Other in Others
		AssertTrue(Capture.CloseProbe(Other))
}
Test("Download files: a closed handle is known by its file, whoever has its number (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_NumberUsedAgain))

; How each file is opened: new ones only, never through a link.
_UpdCap_Opening(Folder) {
	Seen := []
	Record(Name, Arguments) {
		if Name == "CreateFileW"
			Seen.Push(Arguments.Clone())
		return ""
	}
	Capture := CaptureFiles_Ledger()
	Path := Folder . "\one.bin"
	New := NativeRules_With(Record, () => Capture.Open(Path, 0, 1, false))
	AssertTrue(NativeRules_Open(New))
	AssertEqual(0, Capture.Open(Path, 0, 1, false), "a file that exists is not a new one")
	Again := NativeRules_With(Record, () => Capture.Open(Path, 0x10000, 3, false, 3))
	AssertTrue(NativeRules_Open(Again), "it can be opened again as it is")
	AssertEqual(0, Capture.Open(Folder, 0, 3, false), "a folder is no file")
	Held := NativeRules_With(Record, () => Capture.Open(Folder, 0, 3, true))
	AssertTrue(NativeRules_Open(Held))
	for Index, Expected in [[0, 7, 1, 0x00200080], [0x10000, 3, 3, 0x00200080], [0, 7, 3, 0x02200000]] {
		AssertEqual(Expected[1], Seen[Index][5], "the rights asked for, case " . Index)
		AssertEqual(Expected[2], Seen[Index][7], "what others may do meanwhile, case " . Index)
		AssertEqual(Expected[3], Seen[Index][11], "new or existing, case " . Index)
		AssertEqual(Expected[4], Seen[Index][13], "a link itself, never its target, case " . Index)
	}
	for Handle in [New, Again, Held] {
		File := NativeRules_File(Handle)
		AssertTrue(Capture.CloseProbe(Handle))
		NativeRules_AssertClosed(Handle, File)
	}
	AssertEqual(0, Capture.ProbeCloseDebt.Length)
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CloseHandle"), () => Capture.CloseProbe(77)))
	AssertEqual(77, Capture.ProbeCloseDebt[1], "a handle Windows did not close is not forgotten")
	Capture.ProbeCloseDebt := []
}
Test("Download files: only a new file is written, never through a link (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Opening))

; What the system says of a file, field by field.
_UpdCap_Reading(Folder) {
	Capture := _UpdaterCurlCaptureLedger()
	Attributes := 0, Pending := 0
	Describe(Name, Arguments) {
		if Name == "GetFileInformationByHandle" {
			NumPut("UInt", Attributes, Arguments[5], 0), NumPut("UInt", 11, Arguments[5], 28)
			NumPut("UInt", 2, "UInt", 5, "UInt", 3, "UInt", 21, "UInt", 22, Arguments[5], 32)
			return 1
		}
		if Name == "GetFileInformationByHandleEx" {
			AssertEqual(1, Arguments[5])
			AssertEqual(24, Arguments[9])
			NumPut("UChar", Pending, Arguments[7], 20)
			return 1
		}
		return ""
	}
	Read(Rule := Describe) => NativeRules_With(Rule, () => Capture.Snapshot(9))
	Seen := Read()
	AssertTrue(Seen["ok"])
	AssertEqual("0 0 11 21 22 3 8589934597", Seen["directory"] . " " . Seen["delete_pending"] . " " . Seen["volume"] . " "
		. Seen["index_high"] . " " . Seen["index_low"] . " " . Seen["links"] . " " . Seen["size"])
	Attributes := 0x30, Pending := 1
	AssertEqual("1 1", Read()["directory"] . " " . Read()["delete_pending"])
	Attributes := 0x410
	AssertFalse(Read()["ok"], "a link is not the file")
	AssertFalse(Capture.Snapshot(0)["ok"])
	AssertFalse(Read(NativeRules_Refuse("GetFileInformationByHandle"))["ok"])
	Seen := Map("ok", true, "directory", 0, "volume", 1, "index_high", 2, "index_low", 3, "size", 4)
	Other := Seen.Clone(), Other["size"] := 5
	AssertTrue(Capture.Same(Seen, Other), "a file that grew is the same one")
	for Key in ["ok", "directory", "volume", "index_high", "index_low"] {
		Other := Seen.Clone(), Other[Key] := Key == "ok" ? false : 9
		AssertEqual(false, Capture.Same(Seen, Other), "another " . Key)
		AssertEqual(false, Capture.Same(Other, Seen), "another " . Key)
	}
}
Test("Download files: a file is known by its number, not by its name (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Reading))

; While a folder is held it cannot be renamed, whatever is asked of it.
_UpdCap_Lease(Folder) {
	Capture := CaptureFiles_New(Folder)
	Asked := []
	Record(Name, Arguments) {
		if Name == "CreateFileW"
			Asked.Push(Arguments[5] . " " . Arguments[7] . " " . Arguments[11])
		return ""
	}
	Lease := NativeRules_With(Record, () => Capture.AcquireDirectoryLease())
	AssertTrue(NativeRules_Open(Lease))
	AssertTrue(Capture.CloseProbe(Lease))
	; Others may read and write in it (1 and 2), not rename nor delete it (4).
	AssertEqual("0 3 3", Asked[1], "the folder is held as it is")
	Lease := NativeRules_With(Record, () => Capture.AcquireDirectoryLease(true))
	AssertEqual("65536 3 3", Asked[2], "and by who may delete it, to delete it")
	Capture.CloseProbe(Lease)
	Empty := CaptureFiles_Ledger()
	AssertEqual(0, Empty.AcquireDirectoryLease())
	Handle := Capture.Directory["handle"]
	Capture.Directory["handle"] := 0
	AssertEqual(0, Capture.AcquireDirectoryLease())
	Capture.Directory["handle"] := Handle
	Capture.ProbeCloseDebt.Push(1)
	AssertEqual(0, Capture.AcquireDirectoryLease(), "not while another handle waits to be closed")
	Capture.ProbeCloseDebt := []
	Refused(Reading, Key, Value, Opens) {
		Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0
		Capture.Change := (Seen, Handle, Number) => Number == Reading ? Seen[Key] := Value : 0
		AssertEqual(0, Capture.AcquireDirectoryLease(), Key . " of reading " . Reading)
		AssertEqual(Opens, Capture.Opened, Key . " of reading " . Reading)
		AssertEqual(Opens, Capture.Closed, "what was opened is closed")
	}
	Refused(1, "ok", false, 0), Refused(1, "directory", false, 0), Refused(1, "delete_pending", true, 0)
	Refused(2, "ok", false, 1), Refused(2, "index_low", -1, 1), Refused(2, "delete_pending", true, 1)
	; Both readings say it is no folder: the same thing twice is not a folder.
	Capture.Change := 0
	AssertEqual(0, NativeRules_With(NativeRules_Refuse("CreateFileW", 1, , -1), () => Capture.AcquireDirectoryLease()))
}
Test("Download files: their folder is held while it is looked at (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Lease))

; 0x10000 (65536) is the right to delete; sharing 3 lets others read and write,
; 7 delete too; disposition 1 makes a new file, 3 opens the one that exists.
_UpdCap_Openings(Folder) {
	Capture := CaptureFiles_Ledger()
	CaptureFiles_Known().Push(Capture)
	AssertEqual("folder 0 7 3, file 0 7 1, file 0 7 1", CaptureFiles_Openings(() => Capture.Acquire(Folder)))
	AssertEqual("folder 0 3 3, file 0 3 3, file 0 3 3", CaptureFiles_Openings(() => Capture.ValidatePaths()))
	AssertEqual("folder 65536 3 3, file 65536 3 3, delete 1, file 65536 3 3, delete 1, delete 1", CaptureFiles_Openings(() => Capture.Retire()))
}
; What a file is, and the folder its number names.
_UpdCap_Read(Folder) {
	Capture := CaptureFiles_Ledger()
	CaptureFiles_Known().Push(Capture)
	Number(Name, Arguments) {
		if Name != "CoCreateGuid"
			return ""
		loop 16
			NumPut("UChar", (A_Index - 1) * 17, Arguments[3], A_Index - 1)
		return 0
	}
	NativeRules_With(Number, () => Capture.Acquire(Folder))
	AssertEqual(Folder . "\curl.00112233445566778899aabbccddeeff", Capture.Path, "the whole number names the folder")
	Entry := Capture.Files["artifact.bin"]
	FileSetAttrib("+R", Entry["path"])
	Seen := Capture.Snapshot(Entry["handle"])
	FileSetAttrib("-R", Entry["path"])
	AssertTrue(Seen["ok"], "a read-only file is no link")
	AssertEqual(false, Seen["directory"], "nor a folder")
	; A failure while the folder is held gives it back and is told as it is.
	Broken(Snapshot, Handle, Count) {
		if Count == 2
			throw Error("no memory")
	}
	Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0, Capture.Change := Broken
	AssertEqual("no memory", _UpdCap_Refusal(() => Capture.AcquireDirectoryLease()))
	AssertEqual("1 1", Capture.Opened . " " . Capture.Closed)
	Capture.Change := 0
	AssertEqual(0, NativeRules_With(NativeRules_Refuse("CreateFileW", 1, , -1), () => Capture.AcquireDirectoryLease()))
	AssertEqual(0, Capture.ProbeCloseDebt.Length, "a folder that did not open is not left to close")
}
Test("Download files: a file is read as Windows describes it (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Read))

Test("Download files: each is opened with the rights its use needs (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Openings))

_UpdCap_StillTheirs(Folder) {
	Capture := CaptureFiles_New(Folder)
	Body := Capture.Files["artifact.bin"]["path"]
	for Name in ["Retired", "Acquiring"] {
		Capture.%Name% := true
		AssertEqual(false, Capture.ValidatePaths())
		Capture.%Name% := false
	}
	Taken := Capture.Files.Delete("headers.bin")
	AssertEqual(false, Capture.ValidatePaths(), "both files or none")
	Capture.Files["headers.bin"] := Taken
	Refused(Reading, Key, Value) {
		Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0
		Capture.Change := (Seen, Handle, Number) => Number == Reading ? Seen[Key] := Value : 0
		AssertEqual(false, Capture.ValidatePaths(), Key . " of reading " . Reading)
		AssertEqual(Capture.Opened, Capture.Closed, "what was opened is closed")
	}
	; The folder is read twice, then each file twice: the held one and the named one.
	Refused(1, "ok", false), Refused(3, "ok", false), Refused(4, "index_high", -1), Refused(4, "delete_pending", true)
	Refused(4, "links", 2), Refused(4, "links", 0), Refused(6, "index_low", -1)
	Capture.Change := (Seen, Handle, Number) => Number == 3 || Number == 4 ? Seen["directory"] := true : 0
	Capture.Readings := 0
	AssertEqual(false, Capture.ValidatePaths(), "a folder in the place of a file")
	Capture.Change := 0
	Linked := CaptureFiles_New(Folder)
	AssertTrue(DllCall("CreateHardLinkW", "Str", Folder . "\second_name", "Str", Linked.Files["artifact.bin"]["path"], "Ptr", 0,
		"Int") != 0)
	AssertEqual(false, Linked.ValidatePaths(), "a file reached by a second name")
	AssertTrue(Capture.ValidatePaths())
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CreateFileW", 2, , -1), () => Capture.ValidatePaths()))
	Refusal := "Curl capture namespace lease closure was refused."
	AssertEqual(Refusal, NativeRules_With(NativeRules_Refuse("CloseHandle", 3),
		() => _UpdCap_Refusal(() => Capture.ValidatePaths())))
	CaptureFiles_End({ProbeCloseDebt: Capture.ProbeCloseDebt, Directory: 0, Files: Map()})
	Capture.ProbeCloseDebt := []
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CloseHandle", 1), () => Capture.ValidatePaths()),
		"a file that could not be closed again is not cleared")
	CaptureFiles_End({ProbeCloseDebt: Capture.ProbeCloseDebt, Directory: 0, Files: Map()})
	Capture.ProbeCloseDebt := []
	FileMove(Body, Folder . "\moved")
	FileAppend("another file", Body)
	AssertEqual(false, Capture.ValidatePaths())
}
Test("Download files: a file put in their place is refused (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_StillTheirs))





; ===============================
; ===============================
; ======= 3/ The progress =======
; ===============================
; ===============================

; A running download process, whose answers a test sets.
class _UpdCap_Worker {
	Id := 4321, Ends := true, Terminated := 0

	processId() => this.Id

	terminate() {
		this.Terminated += 1
		return this.Ends
	}
}

_UpdCap_Progress(Folder) {
	Capture := CaptureFiles_New(Folder)
	Worker := _UpdCap_Worker()
	for Nothing in [0, "x"]
		AssertEqual("Curl capture worker ownership refused.", _UpdCap_Refusal(_UpdCap_Attach.Bind(Capture, Nothing)))
	Capture.Attach(Worker)
	AssertEqual(ObjPtr(Worker), ObjPtr(Capture.Worker))
	AssertEqual("Curl capture worker ownership refused.", _UpdCap_Refusal(() => Capture.Attach(_UpdCap_Worker())), "one process")
	Ended := CaptureFiles_Ledger()
	Ended.Retired := true
	AssertEqual("Curl capture worker ownership refused.", _UpdCap_Refusal(() => Ended.Attach(Worker)))
	State := Map("TerminalClaimed", false, "TreeQuiesced", false, "ProcessHandle", 5, "JobHandle", 6)
	for Pair in [[0, Map("Assigned", true)], [State, 0], [State, Map()], [State, Map("Assigned", false)]]
		AssertEqual("Curl capture native owner was refused.", _UpdCap_Refusal(_UpdCap_Adopt.Bind(Capture, Pair[1], Pair[2])))
	AssertEqual(0, Capture.NativeState)
	Capture.OnNativeAdopt(State, Map("Assigned", true))
	AssertEqual(ObjPtr(State), ObjPtr(Capture.NativeState))
	Exited := false, Active := 1, ExitError := "", CountError := ""
	HasExited(This, Handle, &Diagnostic) {
		AssertEqual(5, Handle)
		Diagnostic := ExitError
		return Exited
	}
	Count(This, Handle, &Diagnostic) {
		AssertEqual(6, Handle)
		Diagnostic := CountError
		return Active
	}
	; Named parameters: a list of arguments would lose the variable of the reason.
	Size(Expected := 10, Asked := Worker) {
		_SR_TreeProcessHasExited.DefineProp("Call", {Call: HasExited})
		_SR_TreeActiveProcessCount.DefineProp("Call", {Call: Count})
		try return Capture.ObserveBody(Asked, Expected)
		finally _SR_TreeProcessHasExited.DeleteProp("Call"), _SR_TreeActiveProcessCount.DeleteProp("Call")
	}
	Body := Capture.Files["artifact.bin"]["path"]
	AssertEqual(0, Size(), "nothing has arrived")
	AssertEqual("folder 0 3 3, file 0 3 3", CaptureFiles_Openings(Size))
	FileAppend("12345", Body, "UTF-8-RAW")
	AssertEqual(5, Size())
	AssertEqual(5, Size(6))
	AssertEqual("", CaptureFiles_Openings(() => Size(0)), "no file is looked at for a download of nothing")
	AssertEqual("folder 0 3 3, file 0 3 3", CaptureFiles_Openings(() => Size(1)))
	Capture.Change := (Seen, *) => Seen["size"] := 1
	AssertEqual(1, Size(), "its first byte counts")
	Capture.Change := 0, Capture.Worker := {}
	AssertEqual(0, Size(, Capture.Worker), "a worker that names no process")
	Capture.Worker := Worker, Worker.Id := 1
	AssertEqual(5, Size())
	Worker.Id := 4321
	for Expected in [5, 4, 0, -1, "10"]
		AssertEqual(0, Size(Expected), "of a whole of " . Expected)
	AssertEqual(0, Size(, _UpdCap_Worker()), "another process")
	AssertEqual(0, Size(, 0))
	Worker.Id := 0
	AssertEqual(0, Size(), "a process that has not started")
	Worker.Id := 4321
	for Key, Value in Map("TerminalClaimed", true, "TreeQuiesced", true, "ProcessHandle", 0, "JobHandle", 0) {
		Saved := State[Key]
		State[Key] := Value
		AssertEqual(0, Size(), Key)
		State.Delete(Key)
		AssertEqual(0, Size(), "without " . Key)
		State[Key] := Saved
	}
	Exited := true
	AssertEqual(0, Size(), "a process that ended")
	Exited := false, ExitError := "unknown"
	AssertEqual(0, Size(), "a process nobody can ask")
	ExitError := "", Active := 0
	AssertEqual(0, Size())
	Active := 1, CountError := "unknown"
	AssertEqual(0, Size())
	CountError := ""
	_UpdCap_ProgressOfAnother(Capture, Size)
	AssertEqual(5, Size())
	Capture.Retired := true
	AssertEqual(0, Size())
	Capture.Retired := false, Capture.NativeState := 0
	AssertEqual(0, Size())
	Capture.NativeState := State
	Taken := Capture.Files.Delete("artifact.bin")
	AssertEqual(0, Size())
	Capture.Files["artifact.bin"] := Taken
}

_UpdCap_Attach(Capture, Worker) => Capture.Attach(Worker)
_UpdCap_Adopt(Capture, State, Native) => Capture.OnNativeAdopt(State, Native)

; The size is only ever the one of the updater's own file.
_UpdCap_ProgressOfAnother(Capture, Size) {
	Refused(Reading, Key, Value) {
		Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0
		Capture.Change := (Seen, Handle, Number) => Number == Reading ? Seen[Key] := Value : 0
		AssertEqual(0, Size(), Key . " of reading " . Reading)
		AssertEqual(Capture.Opened, Capture.Closed)
	}
	Refused(1, "ok", false), Refused(3, "ok", false), Refused(4, "index_low", -1), Refused(4, "delete_pending", true)
	Refused(4, "links", 2)
	Capture.Change := (Seen, Handle, Number) => Number == 3 || Number == 4 ? Seen["directory"] := true : 0
	Capture.Readings := 0
	AssertEqual(0, Size())
	Capture.Change := 0
	AssertEqual(0, NativeRules_With(NativeRules_Refuse("CreateFileW", 2, , -1), () => Size()))
	for Nth, Words in ["Curl capture observer handle closure was refused.", "Curl capture namespace lease closure was refused."] {
		AssertEqual(Words, _UpdCap_CloseRefusal(Size, Nth))
		CaptureFiles_End({ProbeCloseDebt: Capture.ProbeCloseDebt, Directory: 0, Files: Map()})
		Capture.ProbeCloseDebt := []
	}
}

_UpdCap_CloseRefusal(Size, Nth) => NativeRules_With(NativeRules_Refuse("CloseHandle", Nth), () => _UpdCap_Refusal(() => Size()))
Test("Download files: the progress shown is the one of the updater's own file (updater-capture-files)",
	() => CaptureFiles_With(_UpdCap_Progress))
