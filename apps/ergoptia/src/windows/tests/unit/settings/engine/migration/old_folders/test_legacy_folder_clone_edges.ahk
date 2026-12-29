; tests/unit/settings/engine/migration/old_folders/test_legacy_folder_clone_edges.ahk

; ==============================================================================
; MODULE: Legacy Folder Clone and Store Edges (Windows)
; DESCRIPTION:
; App Cloner clones whose names, spelling or leftovers are unusual, the Start
; Menu folder they are looked for in, and a registry store that is empty,
; shared with other settings or only partly copied.
; ==============================================================================

#Requires AutoHotkey v2.0

; The one warning of a scene, as "from > to : detail".
_LFCE_Warning(Scene) {
	AssertEqual(1, Scene["report"]["warnings"].Length)
	Row := Scene["report"]["warnings"][1]
	return Row["from"] . " > " . Row["to"] . " : " . Row["detail"]
}

; A clone whose shortcut names its profile between quotes.
_LFCE_Clone(Scene, Id) {
	Old := _LFC_Profile(Scene, Id, "BYTES " . Id)
	return {profile: Old, shortcut: _LFC_Shortcut(Scene, Id, '--d="' . Old . '" --x')}
}

; Two clone identifiers. An identifier is made of the words the user typed, so
; none of them may have a meaning of its own.
_LFCE_Ids() {
	return ["work", "mutated"]
}





; ========================================
; ========================================
; ======= 1/ Whatever the clone id =======
; ========================================
; ========================================

_LFCE_EveryIdMoves() {
	for Id in _LFCE_Ids()
		_LFCE_MovesWhole(Id)
}

_LFCE_MovesWhole(Id) {
	_LFC_WithClones(Body)
	Body(Scene) {
		Clone := _LFCE_Clone(Scene, Id)
		_LFC_Run(Scene)
		AssertEqual("BYTES " . Id, _LFC_Read(Scene["new_profiles"] . "\" . Id . "\Prefs"))
		AssertEqual('--d="' . Scene["new_profiles"] . "\" . Id . '" --x',
			_LFC_Arguments(Scene["new_menu"] . "\" . Id . ".lnk"))
		AssertEqual(2, Scene["report"]["moved"].Length)
		AssertEqual(Clone.profile, Scene["report"]["moved"][1]["from"], "the profile first, then what names it")
		AssertEqual(Clone.shortcut, Scene["report"]["moved"][2]["from"])
		AssertEqual(0, Scene["report"]["warnings"].Length)
	}
}
Test("legacy clone edges: a clone moves whatever its name (legacy-clone-any-id)", _LFCE_EveryIdMoves)

_LFCE_EveryIdStaysWithItsShortcut() {
	for Id in _LFCE_Ids()
		_LFCE_StaysWhole(Id)
}

_LFCE_StaysWhole(Id) {
	_LFC_WithClones(Taken)
	Taken(Scene) {
		Clone := _LFCE_Clone(Scene, Id)
		DirCreate(Scene["new_menu"])
		FileAppend("NEWER", Scene["new_menu"] . "\" . Id . ".lnk")
		_LFC_Run(Scene)
		_LFCE_Stayed(Scene, Clone, Id, "a shortcut of that name already exists")
	}
	_LFC_WithClones(Doubled)
	Doubled(Scene) {
		Clone := _LFCE_Clone(Scene, Id)
		DirCreate(Scene["new_profiles"] . "\" . Id)
		_LFC_Run(Scene)
		_LFCE_Stayed(Scene, Clone, Id, "the profile " . Scene["new_profiles"] . "\" . Id . " already exists")
	}
	_LFC_WithClones(Refused)
	Refused(Scene) {
		Clone := _LFCE_Clone(Scene, Id)
		_LFC_Run(Scene, Map("write_shortcut", (Path, Fields) => _LFC_Refuse()))
		_LFCE_Stayed(Scene, Clone, Id, "shortcut refused")
		AssertFalse(FileExist(Scene["new_menu"] . "\" . Id . ".lnk"), "no second shortcut")
	}
}

_LFCE_Stayed(Scene, Clone, Id, Detail) {
	AssertEqual("BYTES " . Id, _LFC_Read(Clone.profile . "\Prefs"), Detail)
	AssertTrue(FileExist(Clone.shortcut), Detail)
	AssertEqual(Clone.shortcut . " > " . Scene["new_menu"] . "\" . Id . ".lnk : " . Detail, _LFCE_Warning(Scene))
	AssertEqual(0, Scene["report"]["moved"].Length + Scene["report"]["backed_up"].Length, Detail)
}
Test("legacy clone edges: a clone that cannot move stays whatever its name (legacy-clone-any-id-kept)",
	_LFCE_EveryIdStaysWithItsShortcut)

; A shortcut that names no profile has nothing to do with the profiles there.
_LFCE_NativeShortcutBesideAProfile() {
	_LFC_WithClones(Body)
	Body(Scene) {
		for Id in _LFCE_Ids() {
			_LFC_Profile(Scene, Id, "OLD")
			DirCreate(Scene["new_profiles"] . "\" . Id)
		}
		_LFC_Shortcut(Scene, "Native", "--plain")
		_LFC_Run(Scene)
		AssertEqual("--plain", _LFC_Arguments(Scene["new_menu"] . "\Native.lnk"))
		AssertEqual(0, Scene["report"]["warnings"].Length, "a native clone has no profile to clash")
	}
}
Test("legacy clone edges: a native clone moves beside any profile (legacy-clone-native)",
	_LFCE_NativeShortcutBesideAProfile)





; ======================================
; ======================================
; ======= 2/ Spelling and debris =======
; ======================================
; ======================================

_LFCE_CaseOfTheCommandLine() {
	_LFC_WithClones(Moves)
	Moves(Scene) {
		Old := _LFC_Profile(Scene, "work", "W")
		_LFC_Shortcut(Scene, "work", '--d="' . StrUpper(Old) . '"')
		_LFC_Run(Scene)
		AssertEqual('--d="' . Scene["new_profiles"] . '\WORK"', _LFC_Arguments(Scene["new_menu"] . "\work.lnk"),
			"Windows paths ignore case")
		AssertEqual("W", _LFC_Read(Scene["new_profiles"] . "\work\Prefs"))
	}
	_LFC_WithClones(Stays)
	Stays(Scene) {
		Old := _LFC_Profile(Scene, "work", "W")
		_LFC_Shortcut(Scene, "work", '--d="' . Scene["old_profiles"] . '\WORK"')
		DirCreate(Scene["new_menu"])
		FileAppend("NEWER", Scene["new_menu"] . "\work.lnk")
		_LFC_Run(Scene)
		AssertEqual("W", _LFC_Read(Old . "\Prefs"), "the profile a kept shortcut names stays, whatever its case")
	}
}
Test("legacy clone edges: a command line in another case still names its profile (legacy-clone-case)",
	_LFCE_CaseOfTheCommandLine)

_LFCE_MissingProfile() {
	_LFC_WithClones(Body)
	Body(Scene) {
		_LFC_Shortcut(Scene, "lost", '--d="' . Scene["old_profiles"] . '\lost"')
		_LFC_Run(Scene)
		AssertEqual('--d="' . Scene["new_profiles"] . '\lost"', _LFC_Arguments(Scene["new_menu"] . "\lost.lnk"))
		AssertEqual(1, Scene["report"]["moved"].Length)
		AssertEqual(0, Scene["report"]["warnings"].Length)
	}
}
Test("legacy clone edges: a shortcut whose profile was deleted still moves (legacy-clone-missing-profile)",
	_LFCE_MissingProfile)

_LFCE_RefusedSteps() {
	_LFC_WithClones(ProfileHeld)
	ProfileHeld(Scene) {
		Clone := _LFCE_Clone(Scene, "work")
		Refuse(Path) {
			if (Path == Clone.profile)
				throw Error("profile refused")
		}
		FSWriteGate.Fn := Refuse
		_LFC_Run(Scene)
		_LFCE_Stayed(Scene, Clone, "work", "profile refused")
	}
	_LFC_WithClones(ShortcutHeld)
	ShortcutHeld(Scene) {
		Clone := _LFCE_Clone(Scene, "work"), Lock := 0
		Hold(Path) {
			if (Path == Clone.shortcut && !Lock)
				Lock := FileOpen(Clone.shortcut, "r -d")
		}
		FSWriteGate.Fn := Hold
		try _LFC_Run(Scene)
		finally {
			if Lock
				Lock.Close()
		}
		_LFCE_Stayed(Scene, Clone, "work", "the old shortcut " . Clone.shortcut . " could not be deleted")
	}
	_LFC_WithClones(NewShortcut)
	NewShortcut(Scene) {
		Fields := LegacyFolderReadShortcut(_LFC_Shortcut(Scene, "plain", "--a"))
		Copy := Scene["new_menu"] . "\copy.lnk", Asked := ""
		FSWriteGate.Fn := (Path) => Asked .= Path . "|"
		LegacyFolderWriteShortcut(Copy, Fields)
		AssertEqual(Copy . "|", Asked, "the write gate is asked for the new shortcut")
		Fields["target"] := A_WinDir . "\..\" . SubStr(A_WinDir, 4) . "\notepad.exe"
		Said := ""
		try LegacyFolderWriteShortcut(Copy, Fields)
		catch as Err
			Said := Err.Message
		AssertEqual("The shortcut " . Copy . " did not keep its new command line.", Said)
	}
}
Test("legacy clone edges: each refused step says why and undoes the move (legacy-clone-refused-steps)",
	_LFCE_RefusedSteps)

; The old profile name is taken again before the move back: neither folder may
; then be swept to the backup, since the boot stops and the user decides.
_LFCE_BlockedMoveBack() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Clone := _LFCE_Clone(Scene, "work")
		Block(Path, Fields) {
			DirCreate(Clone.profile)
			FileAppend("AGAIN", Clone.profile . "\Prefs", "UTF-8-RAW")
			throw Error("write refused")
		}
		_LFC_Run(Scene, Map("write_shortcut", Block))
		AssertEqual(1, Scene["report"]["kept"].Length)
		Row := Scene["report"]["kept"][1]
		AssertEqual("restore_failed", Row["reason"])
		AssertTrue(Row["detail"] != "")
		AssertEqual("AGAIN", _LFC_Read(Clone.profile . "\Prefs"))
		AssertEqual("BYTES work", _LFC_Read(Scene["new_profiles"] . "\work\Prefs"))
		AssertEqual(0, Scene["report"]["backed_up"].Length)
	}
}
Test("legacy clone edges: a blocked move back touches neither folder (legacy-clone-blocked-back)",
	_LFCE_BlockedMoveBack)





; ====================================
; ====================================
; ======= 3/ Start Menu folder =======
; ====================================
; ====================================

_LFCE_NoStartMenu() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Probed := []
		Watch(Self, Path) {
			Probed.Push(Path)
			return ""
		}
		DirExist.DefineProp("Call", {Call: Watch})
		try LegacyFolderMigrateClones(Scene["name"], Scene["local"], Scene["root"], "", Scene["report"])
		finally DirExist.DeleteProp("Call")
		AssertTrue(Probed.Length > 0)
		for Path in Probed
			AssertTrue(Path == "" || Path == Scene["old_profiles"], "« " . Path . " » is not the application's to read")
	}
}
Test("legacy clone edges: without a Start Menu only the profiles are looked for (legacy-clone-no-menu)",
	_LFCE_NoStartMenu)

_LFCE_DriveRootIsNoStartMenu() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Source := _LFC_Shortcut(Scene, "stray", "--plain")
		SplitPath(Source, , , , , &Drive)
		Stray := Drive . "\driver_test_stray_" . A_TickCount . "_" . Random(1, 999999) . ".lnk"
		try FileCopy(Source, Stray)
		catch
			TestNotExecuted("This account cannot write at the root of the drive; run as an administrator.")
		Saved := A_WorkingDir
		try {
			SetWorkingDir(Drive . "\")
			LegacyFolderMigrateClones(Scene["name"], Scene["local"], Scene["root"], "", Scene["report"])
			AssertTrue(FileExist(Stray))
			AssertEqual(0, Scene["report"]["warnings"].Length, "the user's own shortcuts are not clones")
		} finally {
			SetWorkingDir(Saved)
			FileDelete(Stray)
		}
	}
}
Test("legacy clone edges: a shortcut at the root of the drive is no clone (legacy-clone-drive-root)",
	_LFCE_DriveRootIsNoStartMenu)

_LFCE_RealStartMenu() {
	Saved := EnvGet("APPDATA")
	try {
		EnvSet("APPDATA", A_AppData)
		AssertEqual(A_Programs, LegacyFolderProgramsDir(), "the real profile uses the real Start Menu")
	} finally EnvSet("APPDATA", Saved)
}
Test("legacy clone edges: the real profile answers its own Start Menu (legacy-clone-real-menu)",
	_LFCE_RealStartMenu)

; Where Windows keeps the Start Menu and AppData cannot be changed for a test,
; so a private child runs the shipped rule over two variables of its own.
_LFCE_RedirectedStartMenu() {
	global _DriverDir
	Root := TestLongTemp() . "\driver_test_legacy_menu_" . A_TickCount
	DirCreate(Root)
	try {
		Module := FileRead(_DriverDir . "\settings\engine\migration\legacy_folder_migration.ahk", "UTF-8")
		Module := StrReplace(Module, "A_Programs", "Own_Programs", true, &Programs)
		Module := StrReplace(Module, "A_AppData", "Own_AppData", true, &AppData)
		AssertTrue(Programs > 0 && AppData > 0, "the rule reads both folders")
		FileAppend(Module, Root . "\module.ahk", "UTF-8")
		Script := Root . "\subject.ahk", Output := Root . "\out.txt"
		FileAppend('#Requires AutoHotkey v2.0`n#Warn All, Off`n#Include ' . Root . '\module.ahk`n'
			. 'AppFoldersBase(Name) => Own_Base`n'
			. 'for Row in [["C:\R", "D:\Menu", "C:\R"], ["C:\R", "D:\Menu", "C:\Private"],`n'
			. '`t["C:\R", "C:\Roam\Menu", "C:\R"], ["D:\", "D:\Menu", "E:\P"]] {`n'
			. '`tOwn_AppData := Row[1], Own_Programs := Row[2], Own_Base := Row[3]`n'
			. '`tFileAppend("<" LegacyFolderProgramsDir() ">", "*")`n}`nExitApp(0)`n', Script, "UTF-8")
		RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script
			. '" > "' . Output . '" 2>&1"', , "Hide")
		; A redirected Start Menu serves the real profile only, and a profile at
		; the root of a drive still finds the menu inside it
		AssertEqual("<D:\Menu><><C:\Roam\Menu><E:\P\Menu>", FileRead(Output, "UTF-8"))
	} finally DirDelete(Root, true)
}
Test("legacy clone edges: a redirected Start Menu serves the real profile only (legacy-clone-redirected-menu)",
	_LFCE_RedirectedStartMenu)





; =================================
; =================================
; ======= 4/ Registry store =======
; =================================
; =================================

_LFCE_StoreReport() {
	return Map("moved", [], "removed", [], "kept", [])
}

_LFCE_EmptyAndSharedStores() {
	_LFC_WithStore(Body)
	Body(Parent) {
		App := Parent . "\" . LegacyFolderFormerNames()[1]
		RegCreateKey(App . "\Storage")
		RegWrite("mine", "REG_SZ", App . "\Other", "setting")
		Report := _LFCE_StoreReport()
		LegacyFolderMigrateRegistry(Report)
		AssertEqual(1, Report["moved"].Length)
		AssertTrue(Reg_KeyExists(Parent . "\" . AppDirsFolderName() . "\Storage"), "an empty store still arrives")
		AssertEqual("mine", RegRead(App . "\Other", "setting"), "another key of the application stays")
		AssertEqual(0, Report["removed"].Length)
	}
}
Test("legacy store edges: an empty store moves and a neighbor key stays (legacy-store-empty)",
	_LFCE_EmptyAndSharedStores)

_LFCE_DroppedValueKeepsTheOldStore() {
	_LFC_WithStore(Body)
	Body(Parent) {
		Old := Parent . "\" . LegacyFolderFormerNames()[1] . "\Storage"
		RegWrite("deep", "REG_SZ", Old . "\nested", "n")
		Report := _LFCE_StoreReport()
		; The write answers success and stores nothing
		RegWrite.DefineProp("Call", {Call: (*) => ""})
		try LegacyFolderMigrateRegistry(Report)
		finally RegWrite.DeleteProp("Call")
		AssertEqual("deep", RegRead(Old . "\nested", "n"), "the old store is deleted only once every value arrived")
		AssertEqual(1, Report["kept"].Length)
		AssertEqual(1, LegacyFolderMigrationFailures(Report).Length)
	}
}
Test("legacy store edges: a value that did not arrive keeps the old store (legacy-store-dropped)",
	_LFCE_DroppedValueKeepsTheOldStore)

_LFCE_StoreIsTheOneTheDriverReads() {
	AssertEqual(STORAGE_REG_BASE, LEGACY_FOLDER_REGISTRY_PARENT . "\" . AppDirsFolderName() . "\Storage")
}
Test("legacy store edges: the store moves to the key the driver reads (legacy-store-key)",
	_LFCE_StoreIsTheOneTheDriverReads)
