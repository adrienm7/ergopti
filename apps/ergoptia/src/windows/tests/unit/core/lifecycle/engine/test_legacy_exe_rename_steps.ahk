; tests/unit/core/lifecycle/engine/test_legacy_exe_rename_steps.ahk

; ==============================================================================
; MODULE: Former Executable Name Step Tests
; DESCRIPTION:
; Each step of the move to the current executable name on its own: the names it
; recognises, the copy it publishes, the shortcuts it leaves alone, and what the
; successor accepts. The whole move is in test_legacy_exe_rename.ahk, whose
; private folders these tests use. No program is started and no user folder or
; registry value is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Root, OldExe, NewExe, Lines) in a private install folder.
_LRS_With(Body) {
	global _LOGGER_DEDUP_KEY
	Root := _LERFixtureRoot(), Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Root, Root . "\install\" . LEGACY_EXE_NAME, Root . "\install\" . Identifiers.App.EXE, Lines)
	finally {
		LoggerClearTestSink()
		DirDelete(Root, true)
	}
}

; What Body threw, "" when it returned.
_LRS_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_LRS_Raise(Text, *) {
	throw Error(Text)
}

_LRS_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}

_LRS_TheNames() {
	Stem := RegExReplace(LEGACY_EXE_NAME, "i)\.exe$")
	for Path, Expected in Map("C:\a\" . LEGACY_EXE_NAME, 1, StrUpper(LEGACY_EXE_NAME), 1, "C:\" . LEGACY_EXE_NAME . "\other.exe", 0, "C:\a\" . LEGACY_EXE_NAME . ".bak", 0,
			"C:\a\" . Identifiers.App.EXE, 0, "", 0)
		AssertEqual(Expected, LegacyRename_IsLegacyExe(Path), Path)
	AssertEqual(0, LegacyRename_IsLegacyExe(5))
	AssertEqual(0, LegacyRename_IsLegacyExe(Map()), "an object is no path")
	AssertEqual("D:\my app\" . Identifiers.App.EXE, LegacyRename_TargetPath("D:\my app\" . LEGACY_EXE_NAME))
	AssertEqual(Stem . ".lnk", LegacyRename_StartupLinkName())
}
Test("rename: the former executable is known by its file name (legacy-exe-rename-steps)", _LRS_TheNames)

_LRS_Publications(Root, OldExe, NewExe, Lines) {
	Never := _LRS_Raise.Bind("must not be read")
	FileAppend("this build", OldExe)
	AssertEqual("published", LegacyRename_PublishCopy(OldExe, NewExe, Never), "with nothing there, no version is compared")
	AssertEqual("this build", FileRead(NewExe))
	AssertEqual("same", LegacyRename_PublishCopy(OldExe, NewExe, Never))
	for Row in [["1.2.0.0", "kept", "other build"], ["1.1.9.0", "published", "this build"], ["1.1.10.0", "published", "this build"],
			["1.1.11.0", "kept", "other build"]] {
		FileOpen(NewExe, "w").Write("other build")
		Answer := LegacyRename_PublishCopy(OldExe, NewExe, _LRS_Version.Bind(OldExe, "1.1.10.0", Row[1]))
		AssertEqual(Row[2], Answer, "beside version " . Row[1])
		AssertEqual(Row[3], FileRead(NewExe))
	}
	FileOpen(NewExe, "w").Write("not a program")
	AssertEqual("published", LegacyRename_PublishCopy(OldExe, NewExe, _LRS_Version.Bind(OldExe, "1.1.10.0", "")),
		"a file without a version is no newer build")
	AssertEqual(1, _LRS_Count(Lines, "The version of the existing '" . NewExe . "' cannot be read (no version); it is replaced."))
	; A stage an interrupted move left behind is replaced, and none stays.
	FileDelete(NewExe)
	Stage := NewExe . "." . ProcessExist() . ".part"
	FileAppend("half a copy", Stage)
	AssertEqual("published", LegacyRename_PublishCopy(OldExe, NewExe, Never))
	AssertEqual("this build", FileRead(NewExe))
	AssertFalse(FileExist(Stage))
	FileOpen(NewExe, "w").Write("other")
	AssertEqual("no version", _LRS_Thrown(() => LegacyRename_PublishCopy(OldExe, NewExe, _LRS_Raise.Bind("no version"))),
		"a running build that cannot name its version publishes nothing")
	AssertEqual("other", FileRead(NewExe))
	FileDelete(OldExe), FileDelete(NewExe)
	AssertEqual("The copy to '" . Stage . "' failed or differs from the running file", _LRS_Thrown(() => LegacyRename_PublishCopy(OldExe, NewExe, Never)))
	AssertFalse(FileExist(NewExe))
}
_LRS_Version(OldExe, Own, Existing, Path) {
	if Path == OldExe
		return Own
	if Existing == ""
		throw Error("no version")
	return Existing
}
Test("rename: only an older or unknown build is replaced (legacy-exe-rename-steps)", () => _LRS_With(_LRS_Publications))

_LRS_TheLoginShortcuts(Root, OldExe, NewExe, Lines) {
	Folder := Root . "\startup", Approval := _LERApprovalFake(Map())
	FileAppend("x", OldExe), FileAppend("x", NewExe)
	FileAppend("note", Folder . "\" . LEGACY_EXE_NAME . ".txt")
	FileCreateShortcut(OldExe, Folder . "\With arguments.lnk", Root . "\install", "--other")
	FileCreateShortcut(NewExe, Folder . "\Current.lnk", Root . "\install")
	AssertEqual(0, LegacyRename_MigrateStartupFolder(Folder, OldExe, NewExe, Approval), "nothing here starts the former copy by itself")
	AssertEqual("--other", _LERShortcutTarget(Folder . "\With arguments.lnk").Arguments)
	FileCreateShortcut(OldExe, Folder . "\Mine.lnk", Root . "\install")
	FileCreateShortcut(OldExe, Folder . "\" . LegacyRename_StartupLinkName(), Root . "\install")
	AssertEqual(2, LegacyRename_MigrateStartupFolder(Folder, OldExe, NewExe, Approval))
	AssertEqual(0, Approval.Values.Count, "a startup nobody disabled has no value to move")
	AssertEqual(1, _LRS_Count(Lines, "The login shortcut 'Mine.lnk' now starts '" . NewExe . "'."))
	AssertEqual(1, _LRS_Count(Lines, "The login shortcut '" . LegacyRename_StartupLinkName() . "' is now '" . StartupLinkName() . "' and starts '" . NewExe . "'."))
	AssertEqual(0, _LRS_Count(Lines, "The Startup Apps approval of"))
	AssertEqual(0, LegacyRename_MigrateStartupFolder(Folder, OldExe, NewExe, Approval), "a second pass finds nothing left")
}
Test("rename: only a plain shortcut to the former copy is moved (legacy-exe-rename-steps)", () => _LRS_With(_LRS_TheLoginShortcuts))

_LRS_TheSendToShortcuts(Root, OldExe, NewExe, Lines) {
	Folder := Root . "\sendto"
	AssertEqual(0, LegacyRename_MigrateSendTo(Root . "\absent", OldExe, NewExe))
	FileAppend("x", OldExe), FileAppend("x", NewExe), FileAppend("x", Root . "\install\icon.ico")
	FileCreateShortcut(OldExe, Folder . "\Bare.lnk", Root . "\install", "--a", "Text A")
	FileCreateShortcut(OldExe, Folder . "\Own icon.lnk", Root . "\install", "--b", "Text B", Root . "\install\icon.ico", , 1)
	FileCreateShortcut(OldExe, Folder . "\Former icon.lnk", Root . "\startup", "--c", "Text C", OldExe, , 1)
	FileCreateShortcut(NewExe, Folder . "\Current.lnk", Root . "\install", "--d")
	FileAppend("x", Folder . "\note.txt")
	AssertEqual(3, LegacyRename_MigrateSendTo(Folder, OldExe, NewExe))
	for Row in [["Bare", "--a", "Text A", "", "\install"], ["Own icon", "--b", "Text B", Root . "\install\icon.ico", "\install"],
			["Former icon", "--c", "Text C", NewExe, "\startup"]] {
		FileGetShortcut(Folder . "\" . Row[1] . ".lnk", &Target, &Directory, &Arguments, &Description, &Icon)
		AssertEqual(StrLower(NewExe), StrLower(Target), Row[1])
		AssertEqual(StrLower(Root . Row[5]), StrLower(Directory), Row[1])
		AssertEqual(Row[2], Arguments)
		AssertEqual(Row[3], Description)
		AssertEqual(StrLower(Row[4]), StrLower(Icon), Row[1])
		AssertEqual(1, _LRS_Count(Lines, "The Send To shortcut '" . Row[1] . ".lnk' now starts '" . NewExe . "'."))
	}
	AssertEqual(0, LegacyRename_MigrateSendTo(Folder, OldExe, NewExe))
}
Test("rename: a Send To shortcut keeps everything but its program (legacy-exe-rename-steps)", () => _LRS_With(_LRS_TheSendToShortcuts))

_LRS_WhyARemovalIsRefused() {
	Dir := "C:\App", Current := Identifiers.App.EXE
	for Row in [
		[Dir . "\" . LEGACY_EXE_NAME, "1", Dir . "\" . Current, ""], [Dir . "\" . LEGACY_EXE_NAME, "4294967295", Dir . "\" . StrUpper(Current), ""],
		[Dir . "\" . LEGACY_EXE_NAME, "1", Dir . "\" . LEGACY_EXE_NAME, "this executable is not " . Current],
		["C:\" . LEGACY_EXE_NAME, "1", Dir . "\" . Current, "'C:\" . LEGACY_EXE_NAME . "' is not the former executable beside this one"],
		[Dir . "\" . LEGACY_EXE_NAME, "0", Dir . "\" . Current, "the former copy's process id '0' is malformed"],
		[Dir . "\" . LEGACY_EXE_NAME, "12345678901", Dir . "\" . Current, "the former copy's process id '12345678901' is malformed"],
		[Dir . "\" . LEGACY_EXE_NAME, "", Dir . "\" . Current, "the former copy's process id '' is malformed"]
	]
		AssertEqual(Row[4], LegacyRename_RetireRefusal(Row[1], Row[2], Row[3]))
}
Test("rename: a removal is refused with its reason (legacy-exe-rename-steps)", _LRS_WhyARemovalIsRefused)

_LRS_AnInheritedRemoval() {
	Outcome := "before"
	AssertEqual("", LegacyRename_TakeInheritedRetire(&Outcome))
	AssertEqual("", Outcome, "an ordinary start inherits nothing")
	for Row in [["C:\App\" . LEGACY_EXE_NAME, "5"], ["C:\App\" . LEGACY_EXE_NAME, ""], ["", "5"]] {
		EnvSet(LEGACY_RENAME_RETIRE_ENV, Row[1]), EnvSet(LEGACY_RENAME_PARENT_ENV, Row[2])
		try {
			AssertEqual("", LegacyRename_TakeInheritedRetire(&Outcome), "this runner is not the current executable: it deletes nothing")
			AssertEqual("refused: this executable is not " . Identifiers.App.EXE, Outcome)
			AssertEqual("", EnvGet(LEGACY_RENAME_RETIRE_ENV) . EnvGet(LEGACY_RENAME_PARENT_ENV), "no child inherits the request again")
		} finally EnvSet(LEGACY_RENAME_RETIRE_ENV, ""), EnvSet(LEGACY_RENAME_PARENT_ENV, "")
	}
}
Test("rename: an inherited removal is taken once and checked (legacy-exe-rename-steps)", _LRS_AnInheritedRemoval)

_LRS_TheRemovalEnds(Root, OldExe, NewExe, Lines) {
	global _LegacyRenameRetireAttempts
	Saved := _LegacyRenameRetireAttempts
	try {
		_LegacyRenameRetireAttempts := 0
		FileAppend("x", OldExe)
		_LegacyRenameRetirePoll(OldExe)
		AssertEqual(1, _LegacyRenameRetireAttempts)
		AssertFalse(FileExist(OldExe))
		AssertEqual(1, _LRS_Count(Lines, "Removed the former executable '" . OldExe . "'."))
		; The last attempt says so and arms no other one: a folder cannot be deleted as a file.
		_LegacyRenameRetireAttempts := LEGACY_RENAME_DELETE_ATTEMPTS - 1
		_LegacyRenameRetirePoll(Root . "\install")
		AssertEqual(1, _LRS_Count(Lines, "The former executable '" . Root . "\install' could not be removed after "
			. LEGACY_RENAME_DELETE_ATTEMPTS . " attempts; it can be deleted by hand."))
		AssertEqual(2, Lines.Length)
	} finally _LegacyRenameRetireAttempts := Saved
	AssertEqual(0, LegacyRename_RetireOnce(Root . "\install", (*) => true), "a file that is still there was not removed")
	AssertEqual(1, LegacyRename_RetireOnce(OldExe, (*) => true))
	AssertEqual(0, LegacyRename_RetireOnce(OldExe, (*) => false))
}
Test("rename: the removal ends in a success or its last attempt (legacy-exe-rename-steps)", () => _LRS_With(_LRS_TheRemovalEnds))

_LRS_TheStartIsLogged(Root, OldExe, NewExe, Lines) {
	LegacyRename_ArmAfterReady("", "")
	AssertEqual(0, Lines.Length, "an ordinary start says nothing")
	LegacyRename_ArmAfterReady("", "the former copy exited")
	AssertContains(Lines[1], "Started by the move from the former name: the former copy exited.")
	AssertContains(Lines[1], "[INFO]")
	LegacyRename_ArmAfterReady("", "refused: no")
	AssertContains(Lines[2], "The inherited removal of the former executable was refused: no.")
	AssertContains(Lines[2], "[ERROR]")
	AssertEqual(2, Lines.Length)
}
Test("rename: a start after the move logs what it inherited (legacy-exe-rename-steps)", () => _LRS_With(_LRS_TheStartIsLogged))

_LRS_AFailedLaunchLeavesNoValue(Root, OldExe, NewExe, Lines) {
	Name := "LIFECYCLE_TEST_RENAME_STEP"
	AssertTrue(_LRS_Thrown(() => _LegacyRenameLaunch(NewExe, Map(Name, "x"))) != "", "a program that is not there cannot start")
	AssertEqual("", EnvGet(Name), "and no later child inherits its values")
}
Test("rename: a launch that fails cleans the environment (legacy-exe-rename-steps)", () => _LRS_With(_LRS_AFailedLaunchLeavesNoValue))

_LRS_APausedDriverWaits(Root, OldExe, NewExe, Lines) {
	WasSuspended := A_IsSuspended
	Suspend(true)
	try {
		LegacyRename_HandoffTick()
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "The move to '" . Identifiers.App.EXE . "' waits: the driver is paused or downloading an update.")
	} finally {
		SetTimer(LegacyRename_HandoffTick, 0)
		Suspend(WasSuspended)
	}
}
Test("rename: a paused driver is not replaced (legacy-exe-rename-steps)", () => _LRS_With(_LRS_APausedDriverWaits))
