; tests/unit/core/lifecycle/engine/test_legacy_exe_rename.ahk
;
; ==============================================================================
; MODULE: Former Executable Name Migration Tests
; DESCRIPTION:
; Replays the update of a 1.1.x install: its updater swapped the ErgoptiPlus.exe
; alias of this release in place, so this build starts as ErgoptiPlus.exe. Real
; files and shortcuts live in a temporary folder only; the user's Startup and
; Send To folders, the registry and process launches go through fakes.
; ==============================================================================

_LERFixtureRoot() {
	Root := A_Temp . "\ergopti-legacy-rename-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	DirCreate(Root . "\install")
	DirCreate(Root . "\startup")
	DirCreate(Root . "\sendto")
	; A_Temp can be an 8.3 path (C:\Users\RUNNER~1): the Shell reads shortcut
	; targets back in long form, so the fixture works in long form too.
	Long := Buffer(32768 * 2)
	if !DllCall("kernel32\GetLongPathNameW", "Str", Root, "Ptr", Long, "UInt", 32768, "UInt")
		throw OSError(A_LastError, "GetLongPathNameW")
	return StrGet(Long)
}

_LERApprovalFake(Values) {
	Fake := {Values: Values}
	Fake.Read := (Self, Name) => Self.Values.Get(Name, "")
	Fake.Write := (Self, Name, Value) => Self.Values.Set(Name, Value)
	Fake.Delete := (Self, Name) => Self.Values.Delete(Name)
	return Fake
}

_LERShortcutTarget(Link) {
	FileGetShortcut(Link, &Target, , &Arguments)
	return {Target: Target, Arguments: Arguments}
}

; One install as a 1.1.x update leaves it, moved through the whole hand-over.
; Each assertion fails if its step is removed from LegacyRename_Handoff.
_TestLegacyRenameReplaysOneOneUpdate() {
	Root := _LERFixtureRoot()
	OldExe := Root . "\install\" . LEGACY_EXE_NAME
	NewExe := Root . "\install\" . Identifiers.App.EXE
	Other := Root . "\install\other.exe"
	FileAppend("the build the 1.1.x updater swapped in", OldExe)
	FileAppend("another program", Other)
	FileCreateShortcut(OldExe, Root . "\startup\ErgoptiPlus.lnk", Root . "\install", "", "Ergopti login startup")
	FileCreateShortcut(OldExe, Root . "\startup\My Ergopti.lnk", Root . "\install")
	FileCreateShortcut(Other, Root . "\startup\Other.lnk", Root . "\install")
	FileCreateShortcut(OldExe, Root . "\sendto\App Cloner.lnk", Root . "\install",
		"/force --bundled-app cloner --", "Clone an app", OldExe, , 1)
	; The user disabled the startup in Startup Apps: it must stay disabled.
	Approval := _LERApprovalFake(Map("ErgoptiPlus.lnk", "030000000000000000000000"))
	Calls := []
	try {
		Result := LegacyRename_Handoff({
			Exe: OldExe,
			Pid: 4242,
			StartupFolder: Root . "\startup",
			SendToFolder: Root . "\sendto",
			Approval: Approval,
			Version: (*) => "1.2.0.0",
			Launch: (Exe, Env) => Calls.Push(["launch", Exe, Env]),
			Exit: () => Calls.Push(["exit"])
		})
		AssertEqual(NewExe, Result, "the hand-over names the current executable")
		AssertTrue(FSSameBytes(OldExe, NewExe), "Ergoptia.exe holds the running build")

		AssertFalse(FileExist(Root . "\startup\ErgoptiPlus.lnk"), "the former login shortcut is gone")
		AssertTrue(FileExist(Root . "\startup\Ergoptia.lnk") != "", "the login shortcut has the current name")
		AssertEqual(StrLower(NewExe), StrLower(_LERShortcutTarget(Root . "\startup\Ergoptia.lnk").Target),
			"the renamed login shortcut starts Ergoptia.exe")
		AssertEqual("030000000000000000000000", Approval.Values.Get("Ergoptia.lnk", ""),
			"the disabled Startup Apps state follows the renamed shortcut")
		AssertFalse(Approval.Values.Has("ErgoptiPlus.lnk"), "the former approval value is removed")
		AssertEqual(StrLower(NewExe), StrLower(_LERShortcutTarget(Root . "\startup\My Ergopti.lnk").Target),
			"a login shortcut the user named keeps its name and starts Ergoptia.exe")
		; startup-shortcut-product-name: it read « Ergopti login startup » after an update
		FileGetShortcut(Root . "\startup\My Ergopti.lnk", , , , &Description)
		AssertEqual(StartupShortcutDescription(), Description, "a retargeted login shortcut is described by the product name")
		AssertEqual(StrLower(Other), StrLower(_LERShortcutTarget(Root . "\startup\Other.lnk").Target),
			"a foreign shortcut is left alone")

		SendTo := _LERShortcutTarget(Root . "\sendto\App Cloner.lnk")
		AssertEqual(StrLower(NewExe), StrLower(SendTo.Target), "the Send To shortcut starts Ergoptia.exe")
		AssertEqual("/force --bundled-app cloner --", SendTo.Arguments, "the Send To arguments are kept")

		AssertEqual(2, Calls.Length, "the copy starts its successor, then exits")
		AssertEqual("launch", Calls[1][1], "the successor starts before this copy exits")
		AssertEqual(NewExe, Calls[1][2], "the successor is Ergoptia.exe")
		AssertEqual(OldExe, Calls[1][3][LEGACY_RENAME_RETIRE_ENV], "the successor is told which file to delete")
		AssertEqual("4242", Calls[1][3][LEGACY_RENAME_PARENT_ENV], "the successor waits for this copy")
		AssertEqual("exit", Calls[2][1], "the former copy exits")
	} finally {
		DirDelete(Root, true)
	}
}
Test("Rename: a 1.1.x install updated in place moves to Ergoptia.exe with its shortcuts (legacy-exe-rename)",
	_TestLegacyRenameReplaysOneOneUpdate)

; A stale former copy never replaces a newer Ergoptia.exe, and a failed step
; stops the move before the successor starts.
_TestLegacyRenameKeepsNewerAndStopsOnFailure() {
	Root := _LERFixtureRoot()
	OldExe := Root . "\install\" . LEGACY_EXE_NAME
	NewExe := Root . "\install\" . Identifiers.App.EXE
	FileAppend("stale former build", OldExe)
	FileAppend("newer current build", NewExe)
	Versions := Map(StrLower(OldExe), "1.2.0.0", StrLower(NewExe), "1.3.0.0")
	try {
		AssertEqual("kept", LegacyRename_PublishCopy(OldExe, NewExe, (Path) => Versions[StrLower(Path)]),
			"a newer Ergoptia.exe is kept")
		AssertEqual("newer current build", FileRead(NewExe), "the newer build is untouched")
		Versions[StrLower(NewExe)] := "1.1.5.0"
		AssertEqual("published", LegacyRename_PublishCopy(OldExe, NewExe, (Path) => Versions[StrLower(Path)]),
			"an older Ergoptia.exe is replaced")
		AssertTrue(FSSameBytes(OldExe, NewExe), "the replacement holds the running build")

		; An unknown approval state is never guessed: the move stops before launch.
		FileCreateShortcut(OldExe, Root . "\startup\ErgoptiPlus.lnk", Root . "\install")
		Calls := []
		Refused := false
		try LegacyRename_Handoff({Exe: OldExe, Pid: 1, StartupFolder: Root . "\startup",
			SendToFolder: Root . "\sendto", Approval: _LERApprovalFake(Map("ErgoptiPlus.lnk", "ff0000000000000000000000")),
			Version: (*) => "1.2.0.0", Launch: (*) => Calls.Push("launch"), Exit: () => Calls.Push("exit")})
		catch
			Refused := true
		AssertTrue(Refused, "an unknown approval state stops the move")
		AssertEqual(0, Calls.Length, "a stopped move neither starts the successor nor exits")
		AssertTrue(FileExist(Root . "\startup\ErgoptiPlus.lnk") != "", "the former shortcut stays when the move stops")

		Refused := false
		try LegacyRename_Handoff({Exe: NewExe})
		catch ValueError
			Refused := true
		AssertTrue(Refused, "only a copy running under the former name moves")
	} finally {
		DirDelete(Root, true)
	}
}
Test("Rename: a newer Ergoptia.exe is kept and a failed step stops the move (legacy-exe-rename)",
	_TestLegacyRenameKeepsNewerAndStopsOnFailure)

; The successor deletes only the former executable beside it, as handed over.
_TestLegacyRenameSuccessorRetiresOnlyItsSibling() {
	Dir := "C:\Users\u\AppData\Local\Programs\Ergopti"
	Self := Dir . "\" . Identifiers.App.EXE
	AssertEqual("", LegacyRename_RetireRefusal(Dir . "\ErgoptiPlus.exe", "4242", Self),
		"the former executable beside this one is retired")
	AssertEqual("", LegacyRename_RetireRefusal(Dir . "\ERGOPTIPLUS.EXE", "4242", Self),
		"Windows names are case-insensitive")
	Assert(LegacyRename_RetireRefusal("C:\Windows\explorer.exe", "4242", Self) != "",
		"any other file is refused")
	Assert(LegacyRename_RetireRefusal("D:\elsewhere\ErgoptiPlus.exe", "4242", Self) != "",
		"a former executable in another folder is refused")
	Assert(LegacyRename_RetireRefusal(Dir . "\ErgoptiPlus.exe", "12; rd", Self) != "",
		"a malformed process id is refused")
	Assert(LegacyRename_RetireRefusal(Dir . "\ErgoptiPlus.exe", "4242", Dir . "\ErgoptiPlus.exe") != "",
		"only Ergoptia.exe retires the former file")

	Root := _LERFixtureRoot()
	Old := Root . "\install\" . LEGACY_EXE_NAME
	FileAppend("former", Old)
	try {
		AssertFalse(LegacyRename_RetireOnce(Old, (*) => false), "a locked file is reported as still there")
		AssertTrue(FileExist(Old) != "", "a refused deletion keeps the file")
		AssertTrue(LegacyRename_RetireOnce(Old), "the former executable is deleted")
		AssertFalse(FileExist(Old), "the former executable is gone")
	} finally {
		DirDelete(Root, true)
	}
}
Test("Rename: the successor deletes only the former executable beside it (legacy-exe-rename)",
	_TestLegacyRenameSuccessorRetiresOnlyItsSibling)

; The 1.1.x swap worker starts this build with an ErgoptiPlus-named boot-ready
; event and rolls the update back unless this build signals it.
_TestLegacyRenameBootReadyFromOneOneSwap() {
	Guid := "0123456789abcdef0123456789ABCDEF"
	AssertEqual("Local\ErgoptiPlus.Updater.BootReady." . Guid,
		_Updater_ValidateBootReadyEventName("Local\ErgoptiPlus.Updater.BootReady." . Guid),
		"the 1.1.x swap worker's event is accepted")
	AssertEqual("Local\Ergoptia.Updater.BootReady." . Guid,
		_Updater_ValidateBootReadyEventName("Local\Ergoptia.Updater.BootReady." . Guid),
		"this release's swap worker event is accepted")
	AssertEqual("", _Updater_ValidateBootReadyEventName("Local\Other.Updater.BootReady." . Guid),
		"a foreign event is refused")
	Swap := FileRead(A_ScriptDir . "\..\vendor\ergopti_updater_swap.ps1", "UTF-8")
	Assert(InStr(Swap, '$EventName="Local\Ergoptia.Updater.BootReady."') > 0,
		"this release's swap worker names its event Ergoptia")
}
Test("Rename: the boot-ready event of a 1.1.x swap is still signalled (legacy-exe-rename)",
	_TestLegacyRenameBootReadyFromOneOneSwap)

; The entry holds both mutexes, current first, takes the hand-over before them
; and arms the move only after the inherited boot-ready signal.
_TestLegacyRenameEntryWiring() {
	Code := _StripFullLineComments(_DriverFileSource(Identifiers.App.AHK))
	Assert(InStr(Code, "global DRIVER_MUTEX_NAMES := [DRIVER_MUTEX_NAME, LEGACY_DRIVER_MUTEX_NAME]") > 0,
		"the entry holds the current mutex, then the former one")
	AssertEqual("Local\ErgoptiPlusDriver", LEGACY_DRIVER_MUTEX_NAME, "the former mutex is the 1.1.x one")
	TakePos := InStr(Code, "LegacyRename_TakeInheritedRetire(")
	MutexPos := InStr(Code, "CreateMutexW")
	Assert(TakePos > 0 && TakePos < MutexPos, "the successor waits for the former copy before the mutex")
	ReadyPos := InStr(Code, "_Updater_ArmRecoveryMaintenanceAfterReady()")
	ArmPos := InStr(Code, "LegacyRename_ArmAfterReady(")
	Assert(ReadyPos > 0 && ArmPos > ReadyPos, "the move is armed after the inherited boot-ready signal")
	Assert(LEGACY_RENAME_HANDOFF_DELAY_MS > 750, "the move waits past the 1.1.x swap probation")
}
Test("Rename: the entry holds both mutexes and arms the move after boot-ready (legacy-exe-rename)",
	_TestLegacyRenameEntryWiring)
