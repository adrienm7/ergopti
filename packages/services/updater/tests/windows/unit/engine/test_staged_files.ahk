; tests/unit/updater/engine/test_staged_files.ahk

; ==============================================================================
; MODULE: Prepared Update File Tests
; DESCRIPTION:
; The new program and the script that puts it in place are files the updater made
; itself, side by side. The process that fills them is told which files they are,
; and neither is trusted, handed over or deleted when another took its name.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/capture_files.ahk

; The prepared files, with the readings of CaptureFiles_Ledger.
class _UpdStg_Ledger extends _UpdaterStagedArtifactRetirement {
	Change := 0, Readings := 0, Opened := 0, Closed := 0

	Snapshot(Handle) {
		Seen := super.Snapshot(Handle)
		this.Readings += 1
		if IsObject(this.Change)
			this.Change.Call(Seen, Handle, this.Readings)
		return Seen
	}

	Open(Arguments*) {
		Handle := super.Open(Arguments*)
		this.Opened += Handle ? 1 : 0
		return Handle
	}

	CloseProbe(Handle) {
		this.Closed += 1
		return super.CloseProbe(Handle)
	}
}

_UpdStg_New(NewExe, SwapScript, Capture := unset) {
	Artifacts := {NewExe: NewExe, SwapScript: SwapScript}
	if IsSet(Capture)
		Artifacts.CurlCapture := Capture
	Owner := _UpdStg_Ledger(Artifacts)
	CaptureFiles_Known().Push(Owner)
	return Owner
}

_UpdStg_Refusal(Fn) {
	try Fn.Call()
	catch Error as Refusal
		return Refusal.Message
	return ""
}

; Closes what a test made Windows leave open.
_UpdStg_Settle(Owner) {
	CaptureFiles_End({ProbeCloseDebt: Owner.ProbeCloseDebt, Directory: 0, Files: Map()})
	Owner.ProbeCloseDebt := []
}





; ===================================
; ===================================
; ======= 1/ Making the files =======
; ===================================
; ===================================

_UpdStg_Made(Folder) {
	Bare := _UpdaterStagedArtifactRetirement({NewExe: ""})
	AssertEqual(0, Bare.Capture)
	AssertEqual(0, Bare.Paths.Count, "an empty name is no file")
	AssertFalse(Bare.ExclusiveAllocated)
	Kept := _UpdaterCurlCaptureLedger()
	Owner := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1", Kept)
	AssertEqual(ObjPtr(Kept), ObjPtr(Owner.Capture))
	AssertEqual(Folder . "\new.exe|" . Folder . "\swap.ps1", Owner.Paths["NewExe"] . "|" . Owner.Paths["SwapScript"])
	AssertEqual(false, Owner.Validate(), "nothing is made yet")
	Latched := []
	Owner.Change := (*) => Latched.Push(Owner.Acquiring)
	AssertEqual("folder 0 7 3, folder 0 3 3, file 0 7 1, file 0 7 1",
		CaptureFiles_Openings(() => AssertEqual("", UpdaterLog_Of(() => AssertTrue(Owner.AcquireExclusive())))))
	Owner.Change := 0
	AssertTrue(Latched.Length > 0 && Latched[1], "not removed while they are made")
	AssertFalse(Owner.Acquiring)
	AssertTrue(Owner.ExclusiveAllocated)
	AssertEqual(Folder, Owner.Directory["path"])
	AssertTrue(Owner.Directory["directory"])
	AssertEqual(2, Owner.Files.Count)
	for Name, Path in Owner.Paths {
		AssertEqual(Path, Owner.Files[Name]["path"])
		AssertFalse(Owner.Files[Name]["directory"])
		AssertTrue(NativeRules_Open(Owner.Files[Name]["handle"]))
		AssertEqual("", FileRead(Path))
	}
	AssertEqual(4, Owner.Opened)
	AssertEqual(1, Owner.Closed, "the files and their folder stay held")
	AssertTrue(Owner.Validate())
	AssertEqual(false, Owner.AcquireExclusive(), "made once")
	Upper := _UpdStg_New(StrUpper(Folder) . "\new2.exe", Folder . "\swap2.ps1")
	AssertTrue(Upper.AcquireExclusive(), "one folder however it is written")
}
Test("Prepared update: its two files are new and side by side (updater-staged-files)", () => CaptureFiles_With(_UpdStg_Made))

_UpdStg_NotMade(Folder) {
	DirCreate(Folder . "\sub")
	for Pair in [["", Folder . "\s1"], [Folder . "\a1", Folder . "\sub\s1"], ["a1.exe", "s1.ps1"], [Folder . "\a1", 7],
		[Folder . "\a1" . Chr(0) . "x", Folder . "\s1"]] {
		Owner := _UpdStg_New(Pair[1], Pair[2])
		AssertEqual("", CaptureFiles_Openings(() => AssertEqual(false, Owner.AcquireExclusive())), "nothing is opened")
		AssertFalse(Owner.Acquiring)
		AssertEqual(0, Owner.Files.Count, "case " . A_Index)
	}
	for Name in ["Retired", "Acquiring", "ExclusiveAllocated"] {
		Owner := _UpdStg_New(Folder . "\a2", Folder . "\s2")
		Owner.%Name% := true
		AssertEqual(false, Owner.AcquireExclusive(), Name)
	}
	Owner := _UpdStg_New(Folder . "\a2", Folder . "\s2")
	Owner.ProbeCloseDebt.Push(1)
	AssertEqual(false, Owner.AcquireExclusive())
	Owner.ProbeCloseDebt := []
	AssertFalse(FileExist(Folder . "\a2"))
	; A folder that does not open leaves nothing to remove.
	Owner := _UpdStg_New(Folder . "\none\a1", Folder . "\none\s1")
	AssertEqual(false, Owner.AcquireExclusive())
	AssertEqual(0, Owner.Files.Count)
	AssertEqual(true, Owner.Retire())
	; A name already taken is somebody else's file.
	FileAppend("not mine", Folder . "\s3")
	Owner := _UpdStg_New(Folder . "\a3", Folder . "\s3")
	AssertEqual(false, Owner.AcquireExclusive())
	AssertEqual(false, Owner.Validate())
	AssertEqual(1, Owner.Files.Count, "only the file it made is its own")
	AssertTrue(Owner.Retire())
	AssertFalse(FileExist(Folder . "\a3"))
	AssertEqual("not mine", FileRead(Folder . "\s3"))
	Owner := _UpdStg_New(Folder . "\a4", Folder . "\s4")
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CreateFileW", 2, , -1), () => Owner.AcquireExclusive()), "a folder not held")
	AssertEqual(0, Owner.Files.Count)
	Owner := _UpdStg_New(Folder . "\a5", Folder . "\s5")
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CloseHandle"), () => Owner.AcquireExclusive()), "a hold that does not close")
	AssertEqual(false, Owner.Validate())
	_UpdStg_Settle(Owner)
	AssertTrue(Owner.Validate())
}
Test("Prepared update: a name already taken is not used (updater-staged-files)", () => CaptureFiles_With(_UpdStg_NotMade))





; ====================================
; ====================================
; ======= 2/ Handing them over =======
; ====================================
; ====================================

_UpdStg_Valid(Folder) {
	Owner := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1")
	Owner.AcquireExclusive()
	for Name in ["Retired", "Acquiring"] {
		Owner.%Name% := true
		AssertEqual(false, Owner.Validate())
		Owner.%Name% := false
	}
	Owner.ExclusiveAllocated := false
	AssertEqual(false, Owner.Validate())
	Owner.ExclusiveAllocated := true
	Owner.ProbeCloseDebt.Push(1)
	AssertEqual(false, Owner.Validate())
	Owner.ProbeCloseDebt := []
	AssertTrue(Owner.Validate())
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CloseHandle", 3), () => Owner.Validate()), "a hold that does not close")
	AssertEqual(1, Owner.ProbeCloseDebt.Length)
	_UpdStg_Settle(Owner)
	Broken(*) {
		throw Error("no memory")
	}
	Owner.Change := Broken
	AssertEqual("no memory", _UpdStg_Refusal(() => Owner.Validate()), "any other failure is not hidden")
	Owner.Change := 0
	Owner.Change := (Seen, *) => (Seen["volume"] := 0xAB, Seen["index_high"] := 0x1, Seen["index_low"] := 0xCDEF)
	AssertEqual("000000ab:000000010000cdef", Owner.Identity(Owner.Directory), "the number Windows gives the file")
	for Key, Value in Map("ok", false, "delete_pending", true)
		AssertEqual("Staged native identity was refused.", _UpdStg_IdentityRefusal(Owner, Key, Value))
	Owner.Change := 0
	FileMove(Folder . "\new.exe", Folder . "\moved")
	FileAppend("not mine", Folder . "\new.exe")
	AssertEqual(false, Owner.Validate(), "another program in its place")
	AssertEqual(false, Owner.Retire())
	AssertEqual("not mine", FileRead(Folder . "\new.exe"))
}

_UpdStg_IdentityRefusal(Owner, Key, Value) {
	Owner.Change := (Seen, *) => Seen[Key] := Value
	return _UpdStg_Refusal(() => Owner.Identity(Owner.Directory))
}
Test("Prepared update: a file that is no longer the updater's is refused (updater-staged-files)",
	() => CaptureFiles_With(_UpdStg_Valid))

_UpdStg_Told(Folder) {
	Owner := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1")
	Transport() => {Prefix: "UPDATER_STG_TEST", Environment: [{Name: "UPDATER_STG_TEST_URL", Value: "u"}]}
	Refused := "Parent-owned staged artifact transport was refused."
	Tell(To, From := Owner) => _UpdStg_Refusal(() => _Updater_BindStagedArtifactTransport(To, From))
	AssertEqual(Refused, Tell(Transport()), "before the files are made")
	Owner.AcquireExclusive()
	for To in [0, Map(), {Environment: Transport().Environment}, {Prefix: "UPDATER_STG_TEST"}, {Prefix: "UPDATER_STG_TEST", Environment: 7},
		{Prefix: "UPDATER_STG_TEST", Environment: []}, {Prefix: "OTHER", Environment: Transport().Environment}]
		AssertEqual(Refused, Tell(To), "case " . A_Index)
	AssertEqual(Refused, Tell(Transport(), 0))
	AssertEqual(Refused, Tell(Transport(), _UpdaterCurlCaptureLedger()))
	Owner.ExclusiveAllocated := false
	AssertEqual(Refused, Tell(Transport()))
	Owner.ExclusiveAllocated := true
	Names := ["UPDATER_STG_TEST_STAGING_DIRECTORY_ID", "UPDATER_STG_TEST_STAGED_EXECUTABLE_ID", "UPDATER_STG_TEST_SWAP_WORKER_ID"]
	To := Transport()
	try {
		AssertEqual("", Tell(To))
		AssertEqual(4, To.Environment.Length)
		for Index, Value in [Owner.Identity(Owner.Directory), Owner.Identity(Owner.Files["NewExe"]),
			Owner.Identity(Owner.Files["SwapScript"])] {
			AssertEqual(Names[Index], To.Environment[Index + 1].Name)
			AssertEqual(Value, To.Environment[Index + 1].Value)
			AssertEqual(Value, EnvGet(Names[Index]), "the process inherits which files are meant")
		}
		AssertEqual("Staged artifact transport has already been initialized.", Tell(To))
		AssertEqual(4, To.Environment.Length)
	} finally
		for Name in Names
			EnvSet(Name)
}
Test("Prepared update: the process that fills the files knows which they are (updater-staged-files)",
	() => CaptureFiles_With(_UpdStg_Told))





; ================================
; ================================
; ======= 3/ Removing them =======
; ================================
; ================================

_UpdStg_Removed(Folder) {
	Capture := CaptureFiles_New(Folder)
	Worker := CaptureFiles_Worker()
	Capture.Attach(Worker)
	Owner := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1", Capture)
	Owner.AcquireExclusive()
	Held := Owner.Directory["handle"], File := NativeRules_File(Held)
	Waits(Label) {
		AssertEqual(false, Owner.Retire(), Label)
		AssertFalse(Owner.Retired || Owner.Running, Label)
		AssertTrue(FileExist(Folder . "\new.exe") != "", Label)
	}
	Owner.Acquiring := true
	Waits("while it is made")
	Owner.Acquiring := false, Owner.Running := true
	AssertEqual(false, Owner.Retire())
	Owner.Running := false
	Owner.ProbeCloseDebt.Push(1)
	Waits("while a handle waits")
	Owner.ProbeCloseDebt := []
	for Name in ["Running", "Acquiring"] {
		Capture.%Name% := true
		Waits("while the download itself is " . Name)
		Capture.%Name% := false
	}
	AssertEqual(0, Worker.Terminated)
	Worker.Ends := false
	Waits("while the process runs")
	AssertEqual(1, Worker.Terminated)
	Worker.Ends := true
	Worker.During := () => AssertEqual(false, Owner.Retire(), "one removal at a time")
	AssertTrue(Owner.Retire())
	AssertTrue(Capture.Retired, "the download goes first")
	AssertFalse(DirExist(Capture.Path))
	AssertFalse(FileExist(Folder . "\new.exe") || FileExist(Folder . "\swap.ps1"))
	AssertTrue(DirExist(Folder) != "", "the shared folder stays")
	NativeRules_AssertClosed(Held, File)
	AssertEqual(0, Owner.Directory["handle"])
	AssertEqual(0, Owner.Capture)
	AssertTrue(Owner.Retired)
	AssertFalse(Owner.Running)
	AssertTrue(Owner.Retire())
	Unmade := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1")
	FileAppend("not mine", Folder . "\new.exe")
	AssertTrue(Unmade.Retire(), "a name is no file of its own")
	AssertEqual("not mine", FileRead(Folder . "\new.exe"))
}
Test("Prepared update: its files go after the process that fills them (updater-staged-files)",
	() => CaptureFiles_With(_UpdStg_Removed))

; The process that fills the files is stopped even while they cannot be removed.
_UpdStg_StoppedFirst(Folder) {
	Capture := CaptureFiles_New(Folder)
	Worker := CaptureFiles_Worker()
	Capture.Attach(Worker)
	Owner := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1", Capture)
	Owner.AcquireExclusive()
	Capture.ProbeCloseDebt.Push(1)
	AssertEqual(false, Owner.Retire())
	AssertEqual(1, Worker.Terminated)
	Capture.ProbeCloseDebt := []
	AssertEqual(true, Owner.Retire())
	Second := _UpdStg_New(Folder . "\new.exe", Folder . "\swap.ps1")
	Second.AcquireExclusive()
	AssertEqual(false, NativeRules_With(NativeRules_Refuse("CreateFileW", 1, , -1), () => Second.Retire()))
	AssertTrue(FileExist(Folder . "\new.exe") != "" && FileExist(Folder . "\swap.ps1") != "", "no file goes without the folder")
	AssertEqual(0, Second.ProbeCloseDebt.Length)
}
Test("Prepared update: its process is stopped before anything is removed (updater-staged-files)",
	() => CaptureFiles_With(_UpdStg_StoppedFirst))

_UpdStg_Later(Folder) {
	Number := 0
	Twice(Rule, Label, WithDownload := false) {
		Number += 1
		New := Folder . "\new" . Number
		Owner := WithDownload ? _UpdStg_New(New, Folder . "\swap" . Number, CaptureFiles_New(Folder))
			: _UpdStg_New(New, Folder . "\swap" . Number)
		Owner.AcquireExclusive()
		AssertEqual(false, NativeRules_With(Rule, () => Owner.Retire()), Label)
		AssertFalse(Owner.Retired || Owner.Running, Label)
		AssertTrue(Owner.Directory["handle"] != 0, Label)
		_UpdStg_Settle(Owner)
		AssertTrue(Owner.Retire(), Label)
		AssertFalse(FileExist(New), Label)
	}
	Twice(NativeRules_Refuse("CreateFileW", 1, , -1), "a folder that is not reached")
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 1), "a file that stays")
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 2), "the other one")
	Twice(NativeRules_Refuse("CloseHandle", 5), "a hold that does not close")
	Twice(NativeRules_Refuse("CloseHandle", 6), "a folder that does not close")
	Twice(NativeRules_Refuse("SetFileInformationByHandle", 1), "a download that stays", true)
}
Test("Prepared update: what stays is removed at the next attempt (updater-staged-files)",
	() => CaptureFiles_With(_UpdStg_Later))
