; tests/unit/settings/engine/migration/test_legacy_folder_clones_and_store.ahk

; ==============================================================================
; MODULE: Legacy Folder Clones, Store and Messages (Windows)
; DESCRIPTION:
; The App Cloner clones, the registry store and the boot messages of the legacy
; folder migration: what stays, what moves and what a refusal leaves behind,
; on a private tree and a private registry key.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk

; Runs Body(Scene) over a private old root, new root and Start Menu.
_LFC_WithClones(Body) {
	static Seq := 0
	Seq += 1
	Root := TestLongTemp() . "\driver_test_legacy_clones_" . A_TickCount . "_" . Seq
	Folder := AppCloner_LoadFamilies(_SharedDir)["profile_folder"]
	Scene := Map("name", "FormerName", "local", Root . "\Local", "root", Root . "\Current", "menu", Root . "\Menu",
		"old_profiles", Root . "\Local\FormerName\" . Folder, "new_profiles", Root . "\Current\" . Folder,
		"old_menu", Root . "\Menu\FormerName", "new_menu", Root . "\Menu\" . AppDirsFolderName(), "report",
		Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", []))
	DirCreate(Scene["old_menu"])
	SavedGate := FSWriteGate.Fn
	try Body(Scene)
	finally {
		FSWriteGate.Fn := SavedGate
		DirDelete(Root, true)
	}
}

_LFC_Profile(Scene, Id, Text := "P") {
	Dir := Scene["old_profiles"] . "\" . Id
	DirCreate(Dir)
	FileAppend(Text, Dir . "\Prefs", "UTF-8-RAW")
	return Dir
}

_LFC_Shortcut(Scene, Name, Arguments) {
	Path := Scene["old_menu"] . "\" . Name . ".lnk"
	FileCreateShortcut(A_WinDir . "\notepad.exe", Path, A_WinDir, Arguments)
	return Path
}

_LFC_Run(Scene, Ports := "") {
	LegacyFolderMigrateClones(Scene["name"], Scene["local"], Scene["root"], Scene["menu"], Scene["report"], Ports)
}

_LFC_Arguments(Path) {
	FileGetShortcut(Path, , , &Arguments)
	return Arguments
}

_LFC_Read(Path) {
	return FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "<absent>"
}





; ================================
; ================================
; ======= 1/ Clone moves =========
; ================================
; ================================

_LFC_ShortcutKeepsEveryField() {
	_LFC_WithClones(Body)
	Body(Scene) {
		First := Scene["old_menu"] . "\full.lnk"
		FileCreateShortcut(A_WinDir . "\notepad.exe", First, A_WinDir, "--a b", "Described", A_WinDir . "\explorer.exe", , 2)
		Fields := LegacyFolderReadShortcut(First)
		Copy := Scene["new_menu"] . "\deeper\copy.lnk"
		LegacyFolderWriteShortcut(Copy, Fields)
		Written := LegacyFolderReadShortcut(Copy)
		AssertEqual("--a b", Written["arguments"])
		AssertEqual("Described", Written["description"])
		AssertEqual(2, Written["icon_number"])
		AssertEqual(Fields["run_state"], Written["run_state"])
		for Field in ["target", "working_directory", "icon_file"] {
			AssertTrue(Written[Field] != "", Field . " is written")
			AssertEqual(Fields[Field], Written[Field], Field)
		}
	}
}
Test("legacy folder clones: a rewritten shortcut keeps every field", _LFC_ShortcutKeepsEveryField)

_LFC_OnlyTheNamedProfileFollows() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Old := _LFC_Profile(Scene, "one")
		_LFC_Shortcut(Scene, "Clone One", "--dir=" . Old . " --x")
		_LFC_Shortcut(Scene, "Native", "--plain")
		_LFC_Run(Scene)
		AssertEqual("P", _LFC_Read(Scene["new_profiles"] . "\one\Prefs"))
		AssertEqual("--dir=" . Scene["new_profiles"] . "\one --x", _LFC_Arguments(Scene["new_menu"] . "\Clone One.lnk"),
			"an unquoted id ends at the space")
		AssertEqual("--plain", _LFC_Arguments(Scene["new_menu"] . "\Native.lnk"), "a native clone just moves")
		AssertEqual(3, Scene["report"]["moved"].Length, "the profile and both shortcuts")
		AssertEqual(0, Scene["report"]["warnings"].Length)
		AssertFalse(DirExist(Scene["old_profiles"]))
		AssertFalse(DirExist(Scene["old_menu"]))
	}
}
Test("legacy folder clones: each shortcut moves with the profile its command names", _LFC_OnlyTheNamedProfileFollows)

_LFC_OrphanProfilesMoveOrGoToTheBackup() {
	_LFC_WithClones(Body)
	Body(Scene) {
		_LFC_Profile(Scene, "orphan", "O")
		_LFC_Profile(Scene, "clash", "OLD")
		DirCreate(Scene["new_profiles"] . "\clash")
		FileAppend("NEW", Scene["new_profiles"] . "\clash\Prefs", "UTF-8-RAW")
		_LFC_Run(Scene)
		AssertEqual("O", _LFC_Read(Scene["new_profiles"] . "\orphan\Prefs"))
		AssertEqual("NEW", _LFC_Read(Scene["new_profiles"] . "\clash\Prefs"))
		Backup := Scene["root"] . "\" . AppDirsMigrationBackupFolder() . "\FormerName\"
			. AppCloner_LoadFamilies(_SharedDir)["profile_folder"] . "\clash"
		AssertEqual("OLD", _LFC_Read(Backup . "\Prefs"))
		AssertFalse(DirExist(Scene["old_profiles"]))
	}
}
Test("legacy folder clones: a profile no shortcut names moves, a clash is backed up", _LFC_OrphanProfilesMoveOrGoToTheBackup)

_LFC_ExistingShortcutOrProfileKeepsTheClone() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Old := _LFC_Profile(Scene, "dup", "OLD")
		Shortcut := _LFC_Shortcut(Scene, "dup", '--d="' . Old . '"')
		DirCreate(Scene["new_menu"])
		FileAppend("NEWER", Scene["new_menu"] . "\dup.lnk")
		Other := _LFC_Profile(Scene, "both", "OLD2")
		Second := _LFC_Shortcut(Scene, "both", '--d="' . Other . '"')
		DirCreate(Scene["new_profiles"] . "\both")
		_LFC_Run(Scene)
		AssertEqual("OLD", _LFC_Read(Old . "\Prefs"), "the profile its shortcut names stays")
		AssertEqual("OLD2", _LFC_Read(Other . "\Prefs"))
		AssertTrue(FileExist(Shortcut) && FileExist(Second), "both old shortcuts stay")
		AssertEqual("NEWER", _LFC_Read(Scene["new_menu"] . "\dup.lnk"))
		AssertFalse(FileExist(Scene["new_menu"] . "\both.lnk"))
		AssertEqual(2, Scene["report"]["warnings"].Length)
		AssertEqual(0, Scene["report"]["moved"].Length)
		Details := ""
		for Row in Scene["report"]["warnings"]
			Details .= Row["from"] . " > " . Row["to"] . " : " . Row["detail"] . "`n"
		AssertContains(Details, Shortcut . " > " . Scene["new_menu"] . "\dup.lnk : a shortcut of that name already exists")
		AssertContains(Details, "the profile " . Scene["new_profiles"] . "\both already exists")
	}
}
Test("legacy folder clones: a taken shortcut or profile name keeps the clone in place", _LFC_ExistingShortcutOrProfileKeepsTheClone)

_LFC_UnreadableShortcutFreezesOrphans() {
	_LFC_WithClones(Body)
	Body(Scene) {
		FileAppend("garbage, not a shortcut", Scene["old_menu"] . "\bad.lnk")
		_LFC_Profile(Scene, "maybe", "M")
		_LFC_Run(Scene)
		AssertEqual("M", _LFC_Read(Scene["old_profiles"] . "\maybe\Prefs"), "it may be the unreadable clone's")
		AssertTrue(FileExist(Scene["old_menu"] . "\bad.lnk"))
		AssertEqual(1, Scene["report"]["warnings"].Length)
		AssertEqual(0, Scene["report"]["moved"].Length)
	}
}
Test("legacy folder clones: while a shortcut is unreadable no unnamed profile moves", _LFC_UnreadableShortcutFreezesOrphans)

; A shortcut write that succeeds but whose old shortcut cannot be deleted, then
; a writer that leaves a half-written shortcut: both are undone.
_LFC_FailedCloneMoveIsUndone() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Old := _LFC_Profile(Scene, "back", "B")
		Shortcut := _LFC_Shortcut(Scene, "back", '--d="' . Old . '"')
		Refuse(Path) {
			if (Path == Shortcut)
				throw Error("delete refused")
		}
		FSWriteGate.Fn := Refuse
		_LFC_Run(Scene)
		FSWriteGate.Fn := 0
		AssertEqual("B", _LFC_Read(Old . "\Prefs"), "the profile is back where the shortcut names it")
		AssertFalse(DirExist(Scene["new_profiles"] . "\back"))
		AssertTrue(FileExist(Shortcut))
		AssertFalse(FileExist(Scene["new_menu"] . "\back.lnk"), "no second shortcut")
		AssertEqual(1, Scene["report"]["warnings"].Length)
		AssertContains(Scene["report"]["warnings"][1]["detail"], "delete refused")
		AssertEqual(0, Scene["report"]["moved"].Length)
		Half(Path, Fields) {
			DirCreate(Scene["new_menu"])
			FileAppend("half", Path)
			throw Error("half written")
		}
		_LFC_Run(Scene, Map("write_shortcut", Half))
		AssertEqual("B", _LFC_Read(Old . "\Prefs"))
		AssertFalse(FileExist(Scene["new_menu"] . "\back.lnk"), "the partial shortcut is removed")
		AssertEqual("B", _LFC_Read(Old . "\Prefs"), "the sweep leaves the kept clone's profile")
	}
}
Test("legacy folder clones: a clone that cannot finish moving is put back", _LFC_FailedCloneMoveIsUndone)





; ==================================
; ==================================
; ======= 2/ Registry store ========
; ==================================
; ==================================

; Runs Body(Parent) with the store migration pointed at a private key.
_LFC_WithStore(Body) {
	global LEGACY_FOLDER_REGISTRY_PARENT
	Saved := LEGACY_FOLDER_REGISTRY_PARENT
	LEGACY_FOLDER_REGISTRY_PARENT := "HKCU\Software\LegacyFolderStoreTest_" . A_TickCount . "_" . Random(1, 999999)
	try Body(LEGACY_FOLDER_REGISTRY_PARENT)
	finally {
		try RegDeleteKey(LEGACY_FOLDER_REGISTRY_PARENT)
		LEGACY_FOLDER_REGISTRY_PARENT := Saved
	}
}

_LFC_StoreKeepsOtherContent() {
	_LFC_WithStore(Body)
	Body(Parent) {
		Names := LegacyFolderFormerNames()
		App := Parent . "\" . Names[1]
		Current := Parent . "\" . AppDirsFolderName() . "\Storage"
		RegWrite("s", "REG_SZ", App . "\Storage", "a")
		RegWrite("%x%", "REG_EXPAND_SZ", App . "\Storage\deep\er", "e")
		RegCreateKey(App . "\Storage\hollow")
		RegWrite("mine", "REG_SZ", App, "setting")
		Report := Map("moved", [], "removed", [], "kept", [])
		LegacyFolderMigrateRegistry(Report)
		AssertEqual("s", RegRead(Current, "a"))
		AssertEqual("%x%", RegRead(Current . "\deep\er", "e"))
		AssertTrue(Reg_KeyExists(Current . "\hollow"), "an empty subkey follows")
		AssertFalse(Reg_KeyExists(App . "\Storage"))
		AssertEqual("mine", RegRead(App, "setting"), "an application key with other content stays")
		AssertEqual(0, Report["removed"].Length)
		AssertEqual(App . "\Storage", Report["moved"][1]["from"])
		AssertEqual(Current, Report["moved"][1]["to"])
		AssertEqual(0, Report["kept"].Length)
	}
}
Test("legacy folder store: the old storage key moves and other content stays", _LFC_StoreKeepsOtherContent)

_LFC_EmptiedApplicationKeyIsReportedRemoved() {
	_LFC_WithStore(Body)
	Body(Parent) {
		App := Parent . "\" . LegacyFolderFormerNames()[1]
		RegWrite("v", "REG_SZ", App . "\Storage", "a")
		Report := Map("moved", [], "removed", [], "kept", [])
		LegacyFolderMigrateRegistry(Report)
		AssertEqual(1, Report["removed"].Length)
		AssertEqual(App, Report["removed"][1])
		Again := Map("moved", [], "removed", [], "kept", [])
		LegacyFolderMigrateRegistry(Again)
		AssertEqual(0, Again["moved"].Length + Again["removed"].Length + Again["kept"].Length)
	}
}
Test("legacy folder store: an emptied application key is removed once", _LFC_EmptiedApplicationKeyIsReportedRemoved)

_LFC_RefusedStoreMoveIsAFailureRow() {
	_LFC_WithStore(Body)
	Body(Parent) {
		Old := Parent . "\" . LegacyFolderFormerNames()[1] . "\Storage"
		RegWrite("v", "REG_SZ", Old, "a")
		Report := Map("moved", [], "removed", [], "kept", [])
		Refuse(From, To) {
			throw Error("copy refused")
		}
		LegacyFolderMigrateRegistry(Report, Refuse)
		Row := Report["kept"][1]
		AssertEqual("rename_failed", Row["reason"])
		AssertEqual(Old, Row["from"])
		AssertEqual(Parent . "\" . AppDirsFolderName() . "\Storage", Row["to"])
		AssertEqual("copy refused", Row["detail"])
		AssertEqual(0, Report["moved"].Length)
		AssertEqual("v", RegRead(Old, "a"))
	}
}
Test("legacy folder store: a refused copy names both keys and keeps the old one", _LFC_RefusedStoreMoveIsAFailureRow)





; ================================
; ================================
; ======= 3/ Boot answers ========
; ================================
; ================================

_LFC_OnlyRefusedMovesStopTheBoot() {
	Rows := []
	for Reason in ["backup_exists", "rename_failed", "parent_unavailable", "remove_failed", "list_failed",
		"restore_failed", "refused", "other"]
		Rows.Push(Map("from", "f", "to", "t", "reason", Reason))
	Stopping := ""
	for Row in LegacyFolderMigrationFailures(Map("kept", Rows))
		Stopping .= Row["reason"] . " "
	AssertEqual("rename_failed parent_unavailable list_failed restore_failed refused ", Stopping)
}
Test("legacy folder messages: only a move the system refused stops the boot", _LFC_OnlyRefusedMovesStopTheBoot)

_LFC_MessagesKeepTheUsersLocale() {
	global _I18nLocale
	Saved := _I18nLocale
	Shown := []
	try {
		_I18nLocale := "zz-test"
		Quiet := Map("kept", [Map("from", "f", "to", "t", "reason", "backup_exists")])
		AssertFalse(LegacyFolderMigrationStopOnFailure(Quiet, (Title, Body) => Shown.Push(Body)))
		AssertEqual(0, Shown.Length, "a warning shows no blocking message")
		Refused := Map("kept", [Map("from", "C:\from-x", "to", "C:\to-y", "reason", "list_failed")])
		AssertTrue(LegacyFolderMigrationStopOnFailure(Refused, (Title, Body) => Shown.Push(Body)))
		for Part in ["C:\from-x", "C:\to-y", "list_failed"]
			AssertContains(Shown[1], Part, "without a detail the reason is named")
		Refused["kept"][1]["detail"] := "DETAIL-Z"
		LegacyFolderMigrationStopOnFailure(Refused, (Title, Body) => Shown.Push(Body))
		AssertContains(Shown[2], "DETAIL-Z")
		AssertEqual("zz-test", _I18nLocale, "the caller's locale is restored")
		AssertFalse(LegacyFolderMigrationWarnClones(Map(), (Body) => Shown.Push(Body)))
		Warned := Map("warnings", [Map("from", "C:\lnk-a", "to", "C:\lnk-b", "detail", "DETAIL-W")])
		AssertTrue(LegacyFolderMigrationWarnClones(Warned, (Body) => Shown.Push(Body)))
		for Part in ["C:\lnk-a", "C:\lnk-b"]
			AssertContains(Shown[3], Part)
		AssertEqual("zz-test", _I18nLocale)
	} finally {
		_I18nLocale := Saved
	}
}
Test("legacy folder messages: they name the paths and leave the locale alone", _LFC_MessagesKeepTheUsersLocale)

; A native clone's shortcut names no profile, and is often the only one.
_LFC_LoneNativeShortcut() {
	_LFC_WithClones(Body)
	Body(Scene) {
		_LFC_Shortcut(Scene, "Native", "--plain")
		_LFC_Run(Scene)
		AssertEqual("--plain", _LFC_Arguments(Scene["new_menu"] . "\Native.lnk"))
		AssertEqual(1, Scene["report"]["moved"].Length)
		AssertEqual(0, Scene["report"]["warnings"].Length)
	}
}
Test("legacy folder clones: a lone native shortcut moves", _LFC_LoneNativeShortcut)

_LFC_UnwritableNativeShortcutStays() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Old := _LFC_Shortcut(Scene, "Native", "--plain")
		_LFC_Run(Scene, Map("write_shortcut", (Path, Fields) => _LFC_Refuse()))
		AssertEqual(1, Scene["report"]["warnings"].Length, "a warning, the old shortcut keeps working")
		AssertEqual(0, Scene["report"]["kept"].Length, "nothing to restore, so the boot goes on")
		AssertTrue(FileExist(Old))
	}
}
_LFC_Refuse() {
	throw Error("shortcut refused")
}
Test("legacy folder clones: a native shortcut that cannot be written only warns", _LFC_UnwritableNativeShortcutStays)

_LFC_BlankRunStateIsWritten() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Fields := LegacyFolderReadShortcut(_LFC_Shortcut(Scene, "blank", "--a"))
		Fields["run_state"] := ""
		Fields["icon_number"] := ""
		Copy := Scene["new_menu"] . "\blank.lnk"
		LegacyFolderWriteShortcut(Copy, Fields)
		AssertEqual("--a", _LFC_Arguments(Copy))
	}
}
Test("legacy folder clones: blank numeric fields are left out of the shortcut", _LFC_BlankRunStateIsWritten)

; The shell rewrites a dotted target, so the shortcut read back is another one.
_LFC_ChangedCommandIsRefused() {
	_LFC_WithClones(Body)
	Body(Scene) {
		Fields := LegacyFolderReadShortcut(_LFC_Shortcut(Scene, "dotted", "--a"))
		Fields["target"] := A_WinDir . "\..\" . SubStr(A_WinDir, 4) . "\notepad.exe"
		Copy := Scene["new_menu"] . "\dotted.lnk"
		Said := ""
		try LegacyFolderWriteShortcut(Copy, Fields)
		catch as Err
			Said := Err.Message
		AssertContains(Said, Copy, "the refusal names the shortcut")
		AssertContains(Said, "did not keep its new command line")
	}
}
Test("legacy folder clones: a shortcut that does not keep its command is refused", _LFC_ChangedCommandIsRefused)

; Without a test seam the boot shows a blocking dialog and exits, so a private
; child runs it with passive translation and dialog ports.
_LFC_DefaultStopShowsDialogAndExits() {
	global _DriverDir
	Root := TestLongTemp() . "\driver_test_legacy_stop_" . A_TickCount
	DirCreate(Root)
	try {
		Script := Root . "\subject.ahk", Output := Root . "\out.txt"
		FileAppend('#Requires AutoHotkey v2.0`n#Warn All, Off`n'
			. '#Include ' . _DriverDir . '\settings\engine\migration\legacy_folder_migration.ahk`n'
			. 'global _I18nLocale := "en", _I18nCacheLoaded := false`n'
			. 't(Key) => Key`n_I18nDetectSystemLocale() => "en"`nLoggerError(*) => 0`n'
			. 'Ui_MsgBox(Text, Title := "", Options := "") => FileAppend("DIALOG " Options " " Text "``n", "*")`n'
			. 'OnError((Failure, *) => (FileAppend("THREW " Failure.Message "``n", "*"), ExitApp(9)))`n'
			. 'LegacyFolderMigrationStopOnFailure(Map("kept", [Map("from", "old", "to", "new",`n'
			. '`t"reason", "rename_failed")]))`n'
			. 'ExitApp(0)`n', Script, "UTF-8")
		Code := RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script
			. '" > "' . Output . '" 2>&1"', , "Hide")
		Said := FileRead(Output, "UTF-8")
		AssertContains(Said, "DIALOG Iconx launcher.fatal.title", "a blocking error dialog led by the fatal title")
		AssertEqual(1, Code, "then the process exits, so the next start retries: " . Said)
	} finally DirDelete(Root, true)
}
Test("legacy folder migration: a refused move shows a dialog then exits (legacy-folder-migration-fail-fast)",
	_LFC_DefaultStopShowsDialogAndExits)

; A folder chosen below <old root>\config follows its data to the backup when
; the new configuration folder is already taken.
_LFC_ChosenBelowOldRootConfigFollowsItsData() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest()
		Old := Local_ . "\" . Name . "\config"
		_LFM_Put(Roaming . "\" . Name . "\paths.toml", 'ConfigDirPath = "' . StrReplace(Old, "\", "/") . '/mine/"`n')
		_LFM_Put(Old . "\mine\config.toml", "PERSONAL")
		_LFM_Put(RTrim(AppFoldersDefaultConfigDir(), "\") . "\config.toml", "NEWER")
		LegacyFolderMigrationRun(AppFoldersPathsFile())
		Text := FileRead(AppFoldersPathsFile(), "UTF-8")
		AssertTrue(RegExMatch(Text, '"([^"]+)"', &Chosen), Text)
		AssertEqual("PERSONAL", _LFC_Read(RTrim(StrReplace(Chosen[1], "/", "\"), "\") . "\config.toml"),
			"paths.toml names the folder that now holds the chosen configuration")
	}
}
Test("legacy folder migration: a chosen folder under the old root config follows its data",
	_LFC_ChosenBelowOldRootConfigFollowsItsData)
