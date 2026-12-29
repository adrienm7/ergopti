; tests/unit/settings/engine/migration/old_folders/test_legacy_folder_run_edges.ahk

; ==============================================================================
; MODULE: Legacy Folder Run Edges (Windows)
; DESCRIPTION:
; A whole boot migration on a private profile: where each clash is backed up,
; how paths.toml follows folders chosen below the old root, and the language,
; dialog and log line of each message.
; ==============================================================================

#Requires AutoHotkey v2.0

; The log lines of one call, joined.
_LFRE_Logged(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

; The backup folder of the private profile's root.
_LFRE_Backup() {
	return RTrim(AppFoldersRoot(), "\") . "\" . AppDirsMigrationBackupFolder()
}

_LFRE_Read(Path) {
	return FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "<absent>"
}

; Runs the migration over a paths.toml whose Key names Folder.
_LFRE_RunNaming(Key, Folder) {
	_LFM_Put(AppFoldersPathsFile(), Key . ' = "' . StrReplace(Folder, "\", "/") . '/"`n')
	return LegacyFolderMigrationRun(AppFoldersPathsFile())
}

; The folder paths.toml names for Key, without its trailing separator.
_LFRE_Named(Key) {
	return LegacyFolderNormalize(LegacyFolderPathsValue(_LFRE_Read(AppFoldersPathsFile()), Key))
}





; ===============================
; ===============================
; ======= 1/ Whole report =======
; ===============================
; ===============================

_LFRE_ReportParts() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		Parts := ""
		for Part, Value in Report
			Parts .= Part . "=" . (Value is Array ? Value.Length : Value) . " "
		AssertEqual("backed_up=0 kept=0 moved=0 paths_file=absent removed=0 restored=0 warnings=0 ", Parts)
	}
}
Test("legacy run edges: a new user's report is empty (legacy-run-report)", _LFRE_ReportParts)

_LFRE_StoreAndLog() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest(), Report := 0
		_LFM_Put(Roaming . "\" . Name . "\" . AppDirsLogBootstrapName(), "LOG")
		Old := LEGACY_FOLDER_REGISTRY_PARENT . "\" . Name . "\Storage"
		Current := LEGACY_FOLDER_REGISTRY_PARENT . "\" . AppDirsFolderName() . "\Storage"
		RegWrite("v", "REG_SZ", Old, "a")
		Said := _LFRE_Logged(() => Report := LegacyFolderMigrationRun(AppFoldersPathsFile()))
		AssertEqual("v", RegRead(Current, "a"), "the registry store moves with the folders")
		NewLog := LoggerDefaultLogsDir() . AppDirsLogBootstrapName()
		AssertEqual("LOG", _LFRE_Read(NewLog))
		AssertEqual(NewLog, Report["moved"][1]["to"], "the report spells the path plainly")
		AssertContains(Said, "Moved legacy folder entry '" . Old . "' to '" . Current . "'.")
		AssertContains(Said, "' to '" . NewLog . "'.")
	}
}
Test("legacy run edges: the store moves and every move is logged (legacy-run-store)", _LFRE_StoreAndLog)

; Each key lands under its own name, from the root of a hive on.
_LFRE_CopiedKeysKeepTheirNames() {
	Copy := LEGACY_FOLDER_REGISTRY_PARENT . "\ergopti_test_hive_" . A_ScriptHwnd . "_" . A_TickCount
	Names(Key) {
		Text := ""
		loop reg Key, "K"
			Text .= A_LoopRegName . "`n"
		return Sort(Text)
	}
	try {
		LegacyFolderCopyRegistryKey("HKCC\", Copy . "\")
		AssertTrue(Names("HKCC") != "", "this Windows has a hardware profile")
		AssertEqual(Names("HKCC"), Names(Copy))
	} finally RegDeleteKey(Copy)
}
Test("legacy run edges: a copied store keeps the names of its keys (legacy-run-store-names)",
	_LFRE_CopiedKeysKeepTheirNames)





; ================================
; ================================
; ======= 2/ Backup places =======
; ================================
; ================================

_LFRE_ClashesKeepTheirPath() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest(), Parent := AppDirsMigrationWindowsLegacyConfigParent()
		OldPaths := Roaming . "\" . Name . "\paths.toml", OldConfig := Home . "\" . Parent . "\" . Name
		_LFM_Put(AppFoldersPathsFile(), "# newer`n")
		_LFM_Put(OldPaths, "# older`n")
		_LFM_Put(AppFoldersDefaultConfigDir() . "config.toml", "NEWER")
		_LFM_Put(OldConfig . "\config.toml", "OLDER")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		PathsSlot := _LFRE_Backup() . "\" . AppDirsMigrationWindowsLegacyPathsFileBaseEnv() . "\" . Name . "\paths.toml"
		ConfigSlot := _LFRE_Backup() . "\" . Parent . "\" . Name
		AssertEqual("# older`n", _LFRE_Read(PathsSlot))
		AssertEqual("OLDER", _LFRE_Read(ConfigSlot . "\config.toml"))
		AssertEqual("NEWER", _LFRE_Read(AppFoldersDefaultConfigDir() . "config.toml"))
		AssertEqual(2, Report["backed_up"].Length)
		AssertEqual(PathsSlot, Report["backed_up"][1]["to"])
		AssertEqual(ConfigSlot, Report["backed_up"][2]["to"])
	}
}
Test("legacy run edges: a clash is backed up under its own old path (legacy-run-backups)",
	_LFRE_ClashesKeepTheirPath)

; The journal of the newest builds lies in the LocalAppData root itself.
_LFRE_LocalJournalIsSettledFirst() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		global _DefaultLogsDir
		OldPaths := Local_ . "\" . _LFM_Newest() . "\paths.toml"
		_LFM_Put(OldPaths, "# older`n")
		_LFM_Put(OldPaths . CONFIG_TRANSITION_WAL_SUFFIX, "not a journal")
		SavedLogs := IsSet(_DefaultLogsDir) ? _DefaultLogsDir : ""
		_DefaultLogsDir := Local_ . "\logs\"
		Refused := false
		try LegacyFolderMigrationRun(AppFoldersPathsFile())
		catch
			Refused := true
		finally _DefaultLogsDir := SavedLogs
		AssertTrue(Refused, "a journal nobody can read stops the boot")
		AssertEqual("# older`n", _LFRE_Read(OldPaths), "nothing moved away from the journal")
		AssertFalse(FileExist(AppFoldersPathsFile()))
	}
}
Test("legacy run edges: a journal in the old application root is settled first (legacy-run-local-journal)",
	_LFRE_LocalJournalIsSettledFirst)

; An old build that died while it first wrote paths.toml left its journal alone:
; carried to the new root, that journal names another file and stops every boot.
_LFRE_JournalWithoutItsFile() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		for Base in [Local_, Roaming] {
			OldPaths := Base . "\" . _LFM_Newest() . "\paths.toml", Port := ConfigTransitionProductionPort()
			DirCreate(Base . "\" . _LFM_Newest())
			AssertEqual("ok", ConfigTransitionPrepare(OldPaths,
				[Map("path", OldPaths, "new_present", 1, "new_content", "# first`n")], Port, "first")["status"])
			LegacyFolderMigrationRun(AppFoldersPathsFile())
			AssertEqual("absent", ConfigTransitionInspect(AppFoldersPathsFile(), Port)["kind"], Base)
			AssertEqual("absent", ConfigTransitionInspect(OldPaths, Port)["kind"], Base)
			ConfigTransitionRecoverAtBootOrThrow(AppFoldersPathsFile())
		}
	}
}
Test("legacy run edges: a journal whose paths.toml was never written is settled first (legacy-run-lone-journal)",
	_LFRE_JournalWithoutItsFile)

; Recovery is asked where an old build left something, and nowhere else.
_LFRE_WhereRecoveryIsAsked() {
	for Row in [["nothing", [], 0], ["paths.toml", [""], 1], ["a journal", [CONFIG_TRANSITION_WAL_SUFFIX], 1],
			["both", ["", CONFIG_TRANSITION_WAL_SUFFIX], 1]] {
		Left := Row, Asked := []
		_LFM_WithProfile(Body)
		AssertEqual(Left[3], Asked.Length, Left[1])
	}
	Body(Local_, Roaming, Home) {
		OldPaths := Roaming . "\" . _LFM_Newest() . "\paths.toml"
		for Suffix in Left[2]
			_LFM_Put(OldPaths . Suffix, "# left`n")
		ConfigTransitionRecoverAtBootOrThrow.DefineProp("Call", { Call: (_, Path, *) => Asked.Push(Path) })
		try LegacyFolderMigrationRun(AppFoldersPathsFile())
		finally ConfigTransitionRecoverAtBootOrThrow.DeleteProp("Call")
		for Path in Asked
			AssertEqual(OldPaths, Path)
	}
}
Test("legacy run edges: recovery is asked only where an old build left something (legacy-run-recovery-places)",
	_LFRE_WhereRecoveryIsAsked)





; ====================================
; ====================================
; ======= 3/ Chosen subfolders =======
; ====================================
; ====================================

_LFRE_ChosenBelowTheOldRoot() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := Local_ . "\" . _LFM_Newest()
		_LFM_Put(Old . "\mine\config.toml", "PERSONAL")
		AssertEqual("rewritten", _LFRE_RunNaming("ConfigDirPath", Old . "\mine")["paths_file"])
		AssertEqual(AppFoldersRoot() . "mine", _LFRE_Named("ConfigDirPath"))
		AssertEqual("PERSONAL", _LFRE_Read(_LFRE_Named("ConfigDirPath") . "\config.toml"))
	}
}
Test("legacy run edges: a configuration folder chosen in the old root follows it (legacy-run-chosen-config)",
	_LFRE_ChosenBelowTheOldRoot)

_LFRE_ChosenLogsFollowTheirBackup() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Key := AppDirsLogsOverrideKey(), Name := _LFM_Newest()
		Old := Local_ . "\" . Name . "\logs"
		_LFM_Put(Old . "\mine\day.log", "OLDER")
		_LFM_Put(LoggerDefaultLogsDir() . "day.log", "NEWER")
		_LFRE_RunNaming(Key, Old . "\mine")
		AssertEqual(_LFRE_Backup() . "\" . Name . "\logs\mine", _LFRE_Named(Key),
			"the newer logs folder kept its place, so the old one is in the backup")
		AssertEqual("OLDER", _LFRE_Read(_LFRE_Named(Key) . "\day.log"))
	}
}
Test("legacy run edges: a logs folder chosen in the old one follows it to the backup (legacy-run-chosen-logs)",
	_LFRE_ChosenLogsFollowTheirBackup)

; A folder at the private stage name refuses the new paths.toml text.
_LFRE_RootConfigMovesBack() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := Local_ . "\" . _LFM_Newest() . "\config"
		_LFM_Put(Old . "\config.toml", "PERSONAL")
		_LFM_Put(AppFoldersPathsFile() . LEGACY_FOLDER_STAGE_SUFFIX . "\blocker", "x")
		Report := _LFRE_RunNaming("ConfigDirPath", Old)
		AssertEqual("write_refused", Report["paths_file"])
		AssertEqual("PERSONAL", _LFRE_Read(Old . "\config.toml"), "back in the folder paths.toml still names")
		AssertEqual(1, Report["restored"].Length)
		AssertEqual(Old, _LFRE_Named("ConfigDirPath"))
	}
}
Test("legacy run edges: the old root's configuration moves back when paths.toml cannot follow (legacy-run-config-back)",
	_LFRE_RootConfigMovesBack)





; ===========================
; ===========================
; ======= 4/ Messages =======
; ===========================
; ===========================

; Runs Body() for an English user of a French Windows, the dialog replaced.
; The dialog raises once closed, so a stopped boot does not end the test run.
; @returns {Array} The dialogs shown, each [text, title, options].
_LFRE_OnFrenchWindows(Body) {
	global _I18nLocale, _I18nCacheLoaded
	SavedLocale := _I18nLocale
	Shown := []
	Box(Self, Args*) {
		Shown.Push(Args)
		throw Error("dialog closed")
	}
	_I18nDetectSystemLocale.DefineProp("Call", {Call: (*) => "fr"})
	Ui_MsgBox.DefineProp("Call", {Call: Box})
	try {
		_I18nLocale := "en", _I18nCacheLoaded := false
		English := t("launcher.fatal.title")
		try Body()
		catch as Err
			AssertEqual("dialog closed", Err.Message)
		AssertEqual("en", _I18nLocale)
		AssertEqual(English, t("launcher.fatal.title"), "the user's own language is read again")
	} finally {
		Ui_MsgBox.DeleteProp("Call")
		_I18nDetectSystemLocale.DeleteProp("Call")
		_I18nLocale := SavedLocale, _I18nCacheLoaded := false
	}
	return Shown
}

; The French text of a key, read before the user's language is loaded.
_LFRE_French(Key) {
	global _I18nLocale, _I18nCacheLoaded
	SavedLocale := _I18nLocale
	_I18nLocale := "fr", _I18nCacheLoaded := false
	try return t(Key)
	finally _I18nLocale := SavedLocale, _I18nCacheLoaded := false
}

_LFRE_StopMessage() {
	Report := Map("kept", [Map("from", "C:\a", "to", "C:\b", "reason", "rename_failed", "detail", "WHY")])
	Title := _LFRE_French("launcher.fatal.title")
	Text := Format(_LFRE_French("startup.folder_migration_failed"), "C:\a", "C:\b", "WHY")
	Seen := []
	_LFRE_OnFrenchWindows(() => LegacyFolderMigrationStopOnFailure(Report, (Head, Body) => Seen.Push(Head, Body)))
	AssertEqual(2, Seen.Length)
	AssertEqual(Title, Seen[1], "in the language of Windows: the configuration may not be readable")
	AssertEqual(Text, Seen[2])
	Shown := 0
	Said := _LFRE_Logged(() => Shown := _LFRE_OnFrenchWindows(() => LegacyFolderMigrationStopOnFailure(Report)))
	AssertEqual(1, Shown.Length)
	AssertEqual(Title . "`n`n" . Text, Shown[1][1])
	AssertEqual("", Shown[1][2], "the caption is the product's own")
	AssertEqual("Iconx", Shown[1][3])
	AssertContains(Said, "Boot stopped: 'C:\a' could not be moved to 'C:\b'; the next start retries.")
}
Test("legacy run edges: the stopping message speaks the language of Windows (legacy-run-stop-message)",
	_LFRE_StopMessage)

_LFRE_CloneMessage() {
	Report := Map("warnings", [Map("from", "C:\a.lnk", "to", "C:\b.lnk", "detail", "WHY")])
	Text := Format(_LFRE_French("apps.cloner.migration_shortcut_kept"), "C:\a.lnk", "C:\b.lnk", "WHY")
	Seen := []
	_LFRE_OnFrenchWindows(() => LegacyFolderMigrationWarnClones(Report, (Body) => Seen.Push(Body)))
	AssertEqual(1, Seen.Length)
	AssertEqual(Text, Seen[1])
	Shown := 0
	Said := _LFRE_Logged(() => Shown := _LFRE_OnFrenchWindows(() => LegacyFolderMigrationWarnClones(Report)))
	AssertEqual(1, Shown.Length)
	AssertEqual(Text, Shown[1][1])
	AssertEqual("", Shown[1][2])
	AssertEqual("Icon!", Shown[1][3])
	AssertContains(Said, "Kept the App Cloner clone 'C:\a.lnk' where it is: it could not move to 'C:\b.lnk' (WHY).")
}
Test("legacy run edges: the kept clone message speaks the language of Windows (legacy-run-clone-message)",
	_LFRE_CloneMessage)
