; tests/unit/settings/engine/migration/test_legacy_folder_migration.ahk

; ==============================================================================
; MODULE: Legacy Folder Migration Vectors Replay (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/paths/legacy_folder_migration_vectors.json
; through settings/engine/migration/legacy_folder_migration.ahk. macOS and Linux replay the same
; file through _shared/settings/engine/migration/legacy_folder_migration_core.lua, so the three drivers
; move, back up and refuse the same entries and rewrite paths.toml the same
; way. The moves run on a private tree under A_Temp, never on a user folder.
; ==============================================================================

#Requires AutoHotkey v2.0

_LFM_Corpus() {
	static Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\paths\legacy_folder_migration_vectors.json", "UTF-8"))
	return Corpus
}

; The vector path "/h/a/b" under the private tree.
_LFM_Local(Root, Path) {
	return Root . StrReplace(RTrim(Path, "/"), "/", "\")
}

; Every file and folder below Root, spelled as the vectors spell them.
; A_LoopFilePath keeps Root as spelled; A_LoopFileFullPath expands a short
; 8.3 A_Temp (C:\Users\RUNNER~1 on CI), which shifted the prefix cut.
_LFM_Snapshot(Root, &Files, &Dirs) {
	Files := Map(), Dirs := Map()
	loop files, Root . "\*", "FDR" {
		Path := StrReplace(SubStr(A_LoopFilePath, StrLen(Root) + 1), "\", "/")
		if InStr(A_LoopFileAttrib, "D")
			Dirs[Path . "/"] := true
		else
			Files[Path] := true
	}
}

_LFM_ReplayMove(Row, Index) {
	Root := A_Temp . "\ergopti_test_legacy_folder_migration_" . A_TickCount . "_" . Index
	DirCreate(Root)
	try {
		for Path in Row["tree"] {
			LocalPath := _LFM_Local(Root, Path)
			if (SubStr(Path, -1) == "/") {
				DirCreate(LocalPath)
			} else {
				SplitPath(LocalPath, , &Parent)
				DirCreate(Parent)
				FileAppend("", LocalPath)
			}
		}
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [])
		for Step in Row["plan"] {
			if Step.Has("from") {
				LegacyFolderMoveEntry(_LFM_Local(Root, Step["from"]), _LFM_Local(Root, Step["to"]),
					_LFM_Local(Root, Step["backup"]), Report)
				continue
			}
			if !Step.Has("entries") {
				LegacyFolderMergeEntries(_LFM_Local(Root, Step["from_dir"]), _LFM_Local(Root, Step["to_dir"]),
					_LFM_Local(Root, Step["backup_dir"]), Report)
				continue
			}
			; The macOS-only named merge: the Windows plan never names entries,
			; so the replay moves them one by one, as the Lua core does.
			for Name in Step["entries"]
				LegacyFolderMoveEntry(_LFM_Local(Root, Step["from_dir"] . "/" . Name),
					_LFM_Local(Root, Step["to_dir"] . "/" . Name), _LFM_Local(Root, Step["backup_dir"] . "/" . Name), Report)
			LegacyFolderRemoveIfEmpty(_LFM_Local(Root, Step["from_dir"]), Report)
		}
		_LFM_Snapshot(Root, &Files, &Dirs)
		Expected := Map()
		for Path in Row["after"] {
			Expected[Path] := true
			if (SubStr(Path, -1) == "/")
				Assert(Dirs.Has(Path), Row["name"] . ": folder " . Path . " exists")
			else
				Assert(Files.Has(Path), Row["name"] . ": file " . Path . " exists")
		}
		; A real tree keeps the parent folders the in-memory one leaves implicit,
		; so files are compared both ways and folders only one way.
		for Path in Files
			Assert(Expected.Has(Path), Row["name"] . ": no stray file " . Path)
		for Step in Row["plan"] {
			Old := (Step.Has("from") ? Step["from"] : Step["from_dir"]) . "/"
			AssertEqual(Expected.Has(Old) ? 1 : 0, Dirs.Has(Old) ? 1 : 0, Row["name"] . ": the old folder " . Old)
		}
		AssertEqual(Row["moved"], Report["moved"].Length, Row["name"] . ": moved")
		AssertEqual(Row["backed_up"], Report["backed_up"].Length, Row["name"] . ": backed up")
		AssertEqual(Row["removed"], Report["removed"].Length, Row["name"] . ": removed")
		Reasons := ""
		for Kept in Report["kept"]
			Reasons .= (Reasons == "" ? "" : ",") . Kept["reason"]
		Want := ""
		for Reason in Row["kept_reasons"]
			Want .= (Want == "" ? "" : ",") . Reason
		AssertEqual(Want, Reasons, Row["name"] . ": kept reasons")
	} finally {
		DirDelete(Root, true)
	}
}

_LFM_EveryMoveVectorReplays() {
	Corpus := _LFM_Corpus()
	AssertEqual(9, Corpus["moves"].Length, "complete move vectors, or this replay proves nothing")
	for Index, Row in Corpus["moves"]
		_LFM_ReplayMove(Row, Index)
}
Test("legacy folder migration: every shared move vector replays on a private tree (legacy-folder-migration-moves)",
	_LFM_EveryMoveVectorReplays)

_LFM_EveryPathsTextVectorReplays() {
	Corpus := _LFM_Corpus()
	AssertEqual(13, Corpus["paths_text"].Length, "complete paths.toml vectors")
	for Row in Corpus["paths_text"] {
		Rewrites := []
		for Rule in Row["rewrites"] {
			Rewrite := Map("key", Rule["key"], "old", Rule["old"], "new", Rule["new"])
			if Rule.Has("under")
				Rewrite["under"] := Rule["under"]
			Rewrites.Push(Rewrite)
		}
		Expected := Row["expected"] == JSON_NULL ? "" : Row["expected"]
		AssertEqual(Expected, LegacyFolderRewritePathsText(Row["text"], Rewrites), Row["name"])
	}
}
Test("legacy folder migration: every shared paths.toml vector replays (legacy-folder-migration-paths)",
	_LFM_EveryPathsTextVectorReplays)

_LFM_RewriteKeepsTheBackup() {
	Root := A_Temp . "\ergopti_test_legacy_folder_paths_" . A_TickCount
	DirCreate(Root)
	try {
		Path := Root . "\paths.toml"
		FileAppend('ConfigDirPath = "C:/old/"`n', Path, "UTF-8-RAW")
		Rewrites := [Map("key", "ConfigDirPath", "old", ["C:/old"], "new", "C:/new")]
		AssertEqual("rewritten", LegacyFolderRewritePathsFile(Path, Rewrites))
		AssertEqual('ConfigDirPath = "C:/old/"`n', FileRead(Path . AppDirsMigrationBackupSuffix(), "UTF-8"),
			"the backup holds the previous text")
		AssertEqual('ConfigDirPath = "C:/new/"`n', FileRead(Path, "UTF-8"), "the file names the new folder")
		FileDelete(Path)
		FileAppend('ConfigDirPath = "C:/old/" # other`n', Path, "UTF-8-RAW")
		AssertEqual("backup_taken", LegacyFolderRewritePathsFile(Path, Rewrites),
			"a backup holding other text is never replaced")
		AssertEqual('ConfigDirPath = "C:/old/" # other`n', FileRead(Path, "UTF-8"), "nothing rewritten without a backup")
		FileDelete(Path)
		FileAppend('ConfigDirPath = "C:/old/"`n', Path, "UTF-8-RAW")
		AssertEqual("rewritten", LegacyFolderRewritePathsFile(Path, Rewrites),
			"a backup an interrupted boot left with the same text is reused")
		AssertEqual("absent", LegacyFolderRewritePathsFile(Root . "\none.toml", Rewrites))
	} finally {
		DirDelete(Root, true)
	}
}
Test("legacy folder migration: paths.toml is backed up before it is rewritten (legacy-folder-migration-backup)",
	_LFM_RewriteKeepsTheBackup)

; A folder the user cannot list is a refusal, not an empty folder: loop files
; yielded nothing over it, so its entries were silently left behind. The deny
; ACE (Everyone, list folder) is removed again before the tree is deleted.
_LFM_UnlistableFolderIsReported() {
	Root := A_Temp . "\ergopti_test_legacy_folder_list_" . A_TickCount
	DirCreate(Root . "\old")
	DirCreate(Root . "\new")
	FileAppend("LEGACY", Root . "\old\storage.json")
	try {
		AssertEqual(0, RunWait('icacls "' . Root . '\old" /deny *S-1-1-0:(RD)', , "Hide"), "the deny ACE is set")
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [])
		LegacyFolderMergeEntries(Root . "\old", Root . "\new", Root . "\new\bak\old", Report)
		AssertEqual(1, Report["kept"].Length, "the refusal is reported")
		AssertEqual("list_failed", Report["kept"][1]["reason"], "not read as an empty folder")
		AssertEqual(0, Report["moved"].Length + Report["removed"].Length, "nothing moved or removed")
	} finally {
		RunWait('icacls "' . Root . '\old" /remove:d *S-1-1-0', , "Hide")
		DirDelete(Root, true)
	}
}
Test("legacy folder migration: an unlistable folder is reported, not read as empty (legacy-folder-migration-list-refused)",
	_LFM_UnlistableFolderIsReported)

; Boot runs the migration before anything reads paths.toml, and never under
; the startup smoke, which must not touch the real user folders.
_LFM_BootRunsItFirstAndNeverUnderTheSmoke() {
	Source := _DriverFileSource("boot.ahk")
	RunAt := InStr(Source, "_LegacyFolderReport := LegacyFolderMigrationRun(_PathsFile)")
	Assert(RunAt > 0, "boot runs the migration")
	StopAt := InStr(Source, "LegacyFolderMigrationStopOnFailure(_LegacyFolderReport)")
	WarnAt := InStr(Source, "LegacyFolderMigrationWarnClones(_LegacyFolderReport)")
	Assert(StopAt > RunAt && WarnAt > StopAt, "then stops on a refused move, then warns about kept clones")
	Assert(RunAt < InStr(Source, "ConfigTransitionRecoverAtBootOrThrow(_PathsFile)"), "before the transition recovery")
	Assert(RunAt < InStr(Source, "ReadPathsToml(_PathsFile)"), "before paths.toml is read")
	Guard := SubStr(Source, 1, RunAt - 1)
	Assert(RegExMatch(Guard, 'if \(_DriverStartupSmokeDir == ""\) \{\s*$'), "guarded by the startup smoke check")
}
Test("legacy folder migration: boot runs it before paths.toml, never under the smoke (legacy-folder-migration-boot-order)",
	_LFM_BootRunsItFirstAndNeverUnderTheSmoke)

; The former folder names the Windows plan walks, newest first, once each
; (products.json app.former through the generated app_dirs).
_LFM_Newest() {
	return LegacyFolderFormerNames()[1]
}
_LFM_Oldest() {
	Names := LegacyFolderFormerNames()
	return Names[Names.Length]
}

; Runs Body(Local_, Roaming, Home) with LOCALAPPDATA, APPDATA and USERPROFILE
; pointing at a private profile, so the real AppData is never read or moved.
_LFM_WithProfile(Body) {
	global LEGACY_FOLDER_REGISTRY_PARENT
	Profile := A_Temp . "\ergopti_test_legacy_folder_profile_" . A_TickCount
	; The registry store migration works on a private key, never the user's.
	SavedParent := LEGACY_FOLDER_REGISTRY_PARENT
	LEGACY_FOLDER_REGISTRY_PARENT := _LFM_RegistryParent()
	Saved := Map()
	for Name in ["LOCALAPPDATA", "APPDATA", "USERPROFILE"]
		Saved[Name] := EnvGet(Name)
	try {
		Local_ := Profile . "\Local", Roaming := Profile . "\Roaming", Home := Profile . "\Home"
		for Path in [Local_, Roaming, Home]
			DirCreate(Path)
		EnvSet("LOCALAPPDATA", Local_), EnvSet("APPDATA", Roaming), EnvSet("USERPROFILE", Home)
		Body(Local_, Roaming, Home)
	} finally {
		for Name, Value in Saved
			EnvSet(Name, Value)
		if DirExist(Profile)
			DirDelete(Profile, true)
		try RegDeleteKey(LEGACY_FOLDER_REGISTRY_PARENT)
		LEGACY_FOLDER_REGISTRY_PARENT := SavedParent
	}
}

; A private registry parent under HKCU\Software, unique to one test.
_LFM_RegistryParent() {
	return "HKCU\Software\LegacyFolderMigrationTest_" . A_TickCount . "_" . Random(1, 999999)
}

; Writes Text to Path, creating its folder.
_LFM_Put(Path, Text) {
	SplitPath(Path, , &Dir)
	DirCreate(Dir)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_LFM_FormerNamesComeFromTheManifest() {
	Names := LegacyFolderFormerNames()
	AssertTrue(Names.Length >= 2, "the single-name folder and the oldest one are both former names")
	for Name in Names
		AssertFalse(Name = AppDirsFolderName(), "a former name is never the current folder: " . Name)
	for Index, Name in Names
		for Other in Names
			if (A_Index > Index)
				AssertFalse(Name = Other && Name != Other, "each name once, whatever its case")
}
Test("legacy folder migration: the former names are the manifest's, newest first, once each (legacy-folder-migration-former-names)",
	_LFM_FormerNamesComeFromTheManifest)

; The whole Windows plan on a private profile. Both old managed Ollama folders
; land in the root's ollama folder, the second one in the backup, and every old
; folder is gone afterwards.
_LFM_WindowsPlanMovesEveryOldFolderOnAPrivateProfile() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Oldest := _LFM_Oldest(), Newest := _LFM_Newest()
		_LFM_Put(Local_ . "\" . Oldest . "\logs\old.log", "a")
		_LFM_Put(Roaming . "\" . Newest . "\paths.toml", 'ConfigDirPath = ""`n')
		_LFM_Put(Home . "\" . AppDirsMigrationWindowsLegacyConfigParent() . "\" . Oldest . "\config.toml", "x")
		Ollama := AppDirsMigrationWindowsLegacyOllamaFolders()
		AssertTrue(Ollama.Length >= 2, "the old managed Ollama folders of every former name")
		for Index, Name in Ollama
			_LFM_Put(Local_ . "\" . Name . "\versions\v" . Index, Index)
		Root := RTrim(AppFoldersRoot(), "\")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		Managed := AppFoldersManagedOllamaRoot()
		AssertEqual(Root . "\" . AppDirsWindowsManagedOllamaFolderName(), Managed, "the managed runtime is inside the root")
		Assert(FileExist(Managed . "\versions\v1"), "the first old runtime folder became the managed root")
		Assert(FileExist(Root . "\" . AppDirsMigrationBackupFolder() . "\" . Ollama[2] . "\versions\v2"),
			"the second old runtime folder went to the backup")
		Assert(FileExist(Root . "\logs\old.log"), "the old LocalAppData entries merged into the root")
		Assert(FileExist(AppFoldersPathsFile()), "the Roaming paths.toml moved into the root")
		Assert(FileExist(RTrim(AppFoldersDefaultConfigDir(), "\") . "\config.toml"), "the old configuration folder moved")
		for Name in Ollama
			Assert(!FileExist(Local_ . "\" . Name), "the old runtime folder " . Name . " is gone")
		Assert(!FileExist(Local_ . "\" . Oldest), "the old LocalAppData folder is gone")
		AssertEqual(Ollama.Length - 1, Report["backed_up"].Length, "every old runtime folder but the first backed up")
		AssertEqual(0, Report["kept"].Length, "nothing left behind")
		Again := LegacyFolderMigrationRun(AppFoldersPathsFile())
		AssertEqual(0, Again["moved"].Length + Again["backed_up"].Length + Again["kept"].Length,
			"a second boot has nothing to move")
	}
}
Test("legacy folder migration: the Windows plan moves both old Ollama folders on a private profile (legacy-folder-migration-windows-plan)",
	_LFM_WindowsPlanMovesEveryOldFolderOnAPrivateProfile)

; The 1.2.1 rename (maintainer decision, 2026-12-16): the single-name root of
; the builds up to 1.2.0 empties into the application-named root at first
; start, its paths.toml, configuration and logs included.
_LFM_SingleNameRootMovesToTheApplicationRoot() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := Local_ . "\" . _LFM_Newest()
		_LFM_Put(Old . "\paths.toml", 'ConfigDirPath = ""`n')
		_LFM_Put(Old . "\config\autohotkey\config.toml", "PERSONAL")
		_LFM_Put(Old . "\logs\day.log", "LOG")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		Root := RTrim(AppFoldersRoot(), "\")
		AssertEqual('ConfigDirPath = ""`n', FileRead(AppFoldersPathsFile(), "UTF-8"), "paths.toml moved")
		AssertEqual("PERSONAL", FileRead(RTrim(AppFoldersDefaultConfigDir(), "\") . "\autohotkey\config.toml"),
			"the configuration moved to the default configuration folder")
		AssertEqual("LOG", FileRead(Root . "\logs\day.log"), "the logs moved")
		Assert(!DirExist(Old), "the old root is removed")
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length, "no failure")
		AssertFalse(LegacyFolderMigrationStopOnFailure(Report, (*) => 0), "boot goes on")
	}
}
Test("legacy folder migration: the single-name root moves into the application root (legacy-folder-migration-single-name)",
	_LFM_SingleNameRootMovesToTheApplicationRoot)

; Both old roots on one PC: a name both hold keeps the newer data (the
; single-name root), and the older entry goes to the backup.
_LFM_NewerFolderWinsOverTheOlderOne() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Newest := _LFM_Newest(), Oldest := _LFM_Oldest()
		_LFM_Put(Local_ . "\" . Newest . "\logs\a.log", "NEW")
		_LFM_Put(Local_ . "\" . Oldest . "\logs\a.log", "OLD")
		_LFM_Put(Local_ . "\" . Oldest . "\cache\c.bin", "C")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		Root := RTrim(AppFoldersRoot(), "\")
		AssertEqual("NEW", FileRead(Root . "\logs\a.log"), "the newer folder's entry wins")
		AssertEqual("OLD", FileRead(Root . "\" . AppDirsMigrationBackupFolder() . "\" . Oldest . "\logs\a.log"),
			"the older one is kept in the backup")
		AssertEqual("C", FileRead(Root . "\cache\c.bin"), "an entry only the older folder holds moves")
		Assert(!DirExist(Local_ . "\" . Newest) && !DirExist(Local_ . "\" . Oldest), "both old roots are removed")
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length, "a clash is not a failure")
	}
}
Test("legacy folder migration: the newer of two old folders wins, the older goes to the backup (legacy-folder-migration-newer-wins)",
	_LFM_NewerFolderWinsOverTheOlderOne)

; Decided by the agent, 2026-12-16: a custom LogsDirPath is the user's, even
; when its last name is a former folder name; nothing moves or rewrites it, and
; the logs resolver uses it as it is.
_LFM_CustomLogsFolderIsLeftAlone() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Custom := EnvGet("USERPROFILE") . "\Logs\" . _LFM_Newest()
		_LFM_Put(Custom . "\today.log", "LOG")
		Text := AppDirsLogsOverrideKey() . ' = "' . StrReplace(Custom, "\", "/") . '"`n'
		_LFM_Put(AppFoldersPathsFile(), Text)
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		AssertEqual(Text, FileRead(AppFoldersPathsFile(), "UTF-8"), "LogsDirPath is untouched")
		AssertEqual("LOG", FileRead(Custom . "\today.log"), "the custom folder keeps its logs")
		AssertEqual(0, Report["moved"].Length, "nothing moved")
		AssertEqual(Custom . "\", LoggerResolveLogsDir(Custom, LoggerDefaultLogsDir()),
			"the resolver uses it as it is, without a nested folder")
	}
}
Test("legacy folder migration: a custom logs folder named like a former folder is left alone (legacy-folder-custom-logs)",
	_LFM_CustomLogsFolderIsLeftAlone)

; Fail fast (maintainer decision, 2026-12-16): a refused move is a failure that
; stops the boot with a localized message naming it; the old data stays.
_LFM_RefusedMoveStopsTheBoot() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := Local_ . "\" . _LFM_Newest()
		_LFM_Put(Old . "\logs\day.log", "LOG")
		Lock := FileOpen(Old . "\logs\day.log", "r -rwd")
		try {
			Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		} finally {
			Lock.Close()
		}
		Failures := LegacyFolderMigrationFailures(Report)
		AssertEqual(1, Failures.Length, "the refused move is a failure")
		AssertEqual("rename_failed", Failures[1]["reason"])
		Assert(FileExist(Old . "\logs\day.log"), "the data stays in the old folder")
		Shown := []
		AssertTrue(LegacyFolderMigrationStopOnFailure(Report, (Title, Text) => Shown.Push(Title, Text)), "boot stops")
		AssertEqual(2, Shown.Length, "one message")
		AssertTrue(Shown[1] != "" && Shown[1] != "launcher.fatal.title", "the title is a translation, not the key")
		AssertTrue(InStr(Shown[2], Old . "\logs") > 0, "the message names the folder that did not move")
		AssertFalse(InStr(Shown[2], "startup.folder_migration_failed") > 0, "the body is a translation")
		; A taken backup slot is a warning, never a failure.
		AssertEqual(0, LegacyFolderMigrationFailures(Map("kept", [Map("from", "a", "to", "b", "reason", "backup_exists"),
			Map("from", "c", "to", "c", "reason", "remove_failed")])).Length)
	}
}
Test("legacy folder migration: a refused move stops the boot with a localized message (legacy-folder-migration-fail-fast)",
	_LFM_RefusedMoveStopsTheBoot)

; A clone of an old name: its profile under the old root and its Start Menu
; shortcut under the old name's folder, whose command line names the profile.
; @returns {Map} profiles (folder name), old_profile, shortcut, menu.
_LFM_SeedClone(Local_, Name, Id) {
	Profiles := AppCloner_LoadFamilies(_SharedDir)["profile_folder"]
	OldProfile := Local_ . "\" . Name . "\" . Profiles . "\" . Id . "\profile"
	_LFM_Put(OldProfile . "\Prefs", "P")
	Menu := LegacyFolderProgramsDir() . "\" . Name
	DirCreate(Menu)
	Shortcut := Menu . "\" . Id . ".lnk"
	FileCreateShortcut(A_WinDir . "\notepad.exe", Shortcut, A_WinDir, '--user-data-dir="' . OldProfile . '" --flag')
	return Map("profiles", Profiles, "old_profile", OldProfile, "shortcut", Shortcut, "menu", Menu)
}

; Maintainer decision 2026-12-17: the clones move with the rest. The profile
; joins the application root under the same relative path, the shortcut moves
; to the application's Start Menu folder and names the moved profile, and no
; old folder is left behind.
_LFM_ClonesMoveWithTheirShortcuts() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest()
		Clone := _LFM_SeedClone(Local_, Name, "work")
		Assert(InStr(Clone["menu"], Roaming) == 1, "the test's Start Menu is inside its private profile")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		NewProfile := RTrim(AppFoldersRoot(), "\") . "\" . Clone["profiles"] . "\work\profile"
		Detail := Report["warnings"].Length ? Report["warnings"][1]["detail"] : ""
		Assert(FileExist(NewProfile . "\Prefs"), "the profile moved into the application root " . Detail)
		AssertEqual("P", FileRead(NewProfile . "\Prefs"))
		NewShortcut := LegacyFolderProgramsDir() . "\" . AppDirsFolderName() . "\work.lnk"
		Assert(FileExist(NewShortcut), "the shortcut moved to the application's Start Menu folder " . Detail)
		FileGetShortcut(NewShortcut, &Target, , &Arguments)
		AssertEqual('--user-data-dir="' . NewProfile . '" --flag', Arguments, "the shortcut names the moved profile")
		Assert(Target = A_WinDir . "\notepad.exe", "the shortcut keeps its program: " . Target)
		Assert(!DirExist(Clone["menu"]), "the old Start Menu folder is gone")
		Assert(!DirExist(Local_ . "\" . Name), "the old root is gone")
		AssertEqual(0, Report["warnings"].Length)
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length)
	}
}
Test("legacy folder migration: an App Cloner clone moves with its shortcut retargeted (legacy-folder-migration-cloner)",
	_LFM_ClonesMoveWithTheirShortcuts)

; A shortcut that cannot be rewritten keeps its clone working where it is: the
; profile and the old shortcut stay, a warning row names it, and the localized
; warning is shown; boot goes on (no failure).
_LFM_UnrewritableShortcutKeepsItsClone() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest()
		Clone := _LFM_SeedClone(Local_, Name, "stuck")
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [])
		Refuse(Path, Fields) {
			throw OSError(5, -1, "refused by the test")
		}
		LegacyFolderMigrateClones(Name, Local_, RTrim(AppFoldersRoot(), "\"), LegacyFolderProgramsDir(), Report,
			Map("write_shortcut", Refuse))
		AssertEqual("P", FileRead(Clone["old_profile"] . "\Prefs"), "the profile stays where the shortcut names it")
		Assert(FileExist(Clone["shortcut"]), "the old shortcut stays")
		FileGetShortcut(Clone["shortcut"], , , &Arguments)
		Assert(InStr(Arguments, Clone["old_profile"]), "and still names the profile")
		AssertEqual(1, Report["warnings"].Length, "one warning row")
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length, "a kept clone is no failure")
		Shown := []
		AssertTrue(LegacyFolderMigrationWarnClones(Report, (Body) => Shown.Push(Body)))
		AssertEqual(1, Shown.Length, "one localized warning")
		; The migration lists the Start Menu folder, which yields long paths, while
		; a CI temp folder may be an 8.3 short path: compare the long form.
		LongShortcut := ""
		loop files Clone["shortcut"], "F"
			LongShortcut := A_LoopFileFullPath
		Assert(LongShortcut != "" && InStr(Shown[1], LongShortcut)
			&& !InStr(Shown[1], "apps.cloner.migration_shortcut_kept"),
			"it names the shortcut, translated: " . Shown[1])
		AssertFalse(LegacyFolderMigrationWarnClones(Map("warnings", [])), "no warning without a kept clone")
	}
}
Test("legacy folder migration: a clone whose shortcut cannot be rewritten stays, with a warning (legacy-folder-migration-cloner-kept)",
	_LFM_UnrewritableShortcutKeepsItsClone)

; Maintainer decision 2026-12-17: the registry store of a former name moves to
; the application's key: values copied without replacing a newer one, the old
; key deleted with its emptied application key.
_LFM_RegistryStoreMoves() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Parent := LEGACY_FOLDER_REGISTRY_PARENT
		Old := Parent . "\" . _LFM_Newest() . "\Storage"
		Current := Parent . "\" . AppDirsFolderName() . "\Storage"
		RegWrite("old-a", "REG_SZ", Old, "a")
		RegWrite("old-b", "REG_SZ", Old, "b")
		RegWrite(7, "REG_DWORD", Old . "\nested", "n")
		RegWrite("new-b", "REG_SZ", Current, "b")
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [])
		LegacyFolderMigrateRegistry(Report)
		AssertEqual("old-a", RegRead(Current, "a"), "a value the current key lacks is copied")
		AssertEqual("new-b", RegRead(Current, "b"), "a newer value is kept")
		AssertEqual(7, RegRead(Current . "\nested", "n"), "subkeys follow")
		AssertFalse(Reg_KeyExists(Old), "the old key is gone")
		AssertFalse(Reg_KeyExists(Parent . "\" . _LFM_Newest()), "with its emptied application key")
		AssertEqual(1, Report["moved"].Length)
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length)
	}
}
Test("legacy folder migration: the registry store of a former name moves to the application key (legacy-folder-migration-registry)",
	_LFM_RegistryStoreMoves)

; A copy the system refuses keeps the old key and is a failure that stops the
; boot, like a refused folder move.
_LFM_RefusedRegistryCopyStopsTheBoot() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := LEGACY_FOLDER_REGISTRY_PARENT . "\" . _LFM_Newest() . "\Storage"
		RegWrite("keep", "REG_SZ", Old, "a")
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [])
		Refuse(From, To) {
			throw OSError(5, -1, "refused by the test")
		}
		LegacyFolderMigrateRegistry(Report, Refuse)
		AssertEqual("keep", RegRead(Old, "a"), "the old key keeps the user's store")
		AssertEqual(1, LegacyFolderMigrationFailures(Report).Length, "a refused copy stops the boot")
	}
}
Test("legacy folder migration: a refused registry copy keeps the old key and stops the boot (legacy-folder-migration-registry-refused)",
	_LFM_RefusedRegistryCopyStopsTheBoot)

; The store key is named after the application, as its folders are.
_LFM_StoreKeyIsTheApplications() {
	AssertEqual("HKCU\Software\" . AppDirsFolderName() . "\Storage", STORAGE_REG_BASE)
}
Test("storage: the registry store is named after the application (legacy-folder-migration-registry-name)",
	_LFM_StoreKeyIsTheApplications)

; The builds before the single folder wrote bootstrap.log beside the Roaming
; paths.toml. Only paths.toml moved, so on the maintainer's PC (2026-11-16) the
; old Roaming folder kept that log and was never removed, even once paths.toml
; had left at an earlier boot. The log joins the default logs folder, or the
; backup when that folder already holds one, and the old folder goes.
_LFM_StrayBootstrapLogEmptiesTheRoamingFolder() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		OldDir := Roaming . "\" . _LFM_Newest()
		_LFM_Put(OldDir . "\" . AppDirsLogBootstrapName(), "OLD")
		NewLog := LoggerDefaultLogsDir() . AppDirsLogBootstrapName()
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		AssertEqual("OLD", FileRead(NewLog), "the stray log joined the default logs folder")
		Assert(!FileExist(OldDir), "the old Roaming folder is removed once paths.toml already left")
		AssertEqual(0, Report["kept"].Length, "nothing left behind")
		; A second stray log, the logs folder already holding one: it goes to the
		; backup, the current log stays, and the old folder still goes.
		_LFM_Put(OldDir . "\" . AppDirsLogBootstrapName(), "OLDER")
		Again := LegacyFolderMigrationRun(AppFoldersPathsFile())
		Backup := RTrim(AppFoldersRoot(), "\") . "\" . AppDirsMigrationBackupFolder() . "\"
			. AppDirsMigrationWindowsLegacyPathsFileBaseEnv() . "\" . _LFM_Newest() . "\" . AppDirsLogBootstrapName()
		AssertEqual("OLD", FileRead(NewLog), "the current log is never replaced")
		AssertEqual("OLDER", FileRead(Backup), "the stray log went to the backup")
		Assert(!FileExist(OldDir), "the old Roaming folder is removed")
		AssertEqual(1, Again["backed_up"].Length, "the backup is reported")
	}
}
Test("legacy folder migration: a stray bootstrap.log leaves the old Roaming folder (legacy-folder-migration-bootstrap-log)",
	_LFM_StrayBootstrapLogEmptiesTheRoamingFolder)

; Runs Body(OldConfig) on a private profile holding an old Roaming paths.toml
; that names the old configuration folder (or the folder Chosen below it).
_LFM_WithOldConfigProfile(Body, Chosen := "") {
	_LFM_WithProfile(Inner)
	Inner(Local_, Roaming, Home) {
		OldConfig := Home . "\" . AppDirsMigrationWindowsLegacyConfigParent() . "\" . _LFM_Oldest()
		_LFM_Put(Roaming . "\" . _LFM_Newest() . "\paths.toml",
			'ConfigDirPath = "' . StrReplace(OldConfig . Chosen, "\", "/") . '/"`n')
		_LFM_Put(OldConfig . Chosen . "\config.toml", "PERSONAL")
		Body(OldConfig)
	}
}

; A refused configuration move keeps the data in the old folder: paths.toml
; must keep naming it instead of an empty new folder (WFM-001). An open file
; with no sharing makes Windows refuse the folder rename.
_LFM_RefusedConfigMoveKeepsTheLocator() {
	_LFM_WithOldConfigProfile(Body)
	Body(OldConfig) {
		Lock := FileOpen(OldConfig . "\config.toml", "r -rwd")
		try {
			Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
			Assert(FileExist(OldConfig . "\config.toml"), "the configuration stayed in the old folder")
			AssertEqual('ConfigDirPath = "' . StrReplace(OldConfig, "\", "/") . '/"`n', FileRead(AppFoldersPathsFile(), "UTF-8"),
				"paths.toml still names the folder that holds the data")
			AssertEqual("unchanged", Report["paths_file"], "not reported as rewritten")
			AssertEqual(1, LegacyFolderMigrationFailures(Report).Length, "and the boot stops on it")
		} finally {
			Lock.Close()
		}
	}
}
Test("legacy folder migration: a refused configuration move keeps paths.toml naming it (legacy-folder-migration-refused)",
	_LFM_RefusedConfigMoveKeepsTheLocator)

; When paths.toml cannot be rewritten after the configuration moved, the
; configuration moves back to the folder it still names, and the next boot
; completes (WFM-001). A folder at the private stage name refuses the write.
_LFM_UnpublishedLocatorMovesTheConfigBack() {
	_LFM_WithOldConfigProfile(Body)
	Body(OldConfig) {
		Text := 'ConfigDirPath = "' . StrReplace(OldConfig, "\", "/") . '/"`n'
		Stage := AppFoldersPathsFile() . LEGACY_FOLDER_STAGE_SUFFIX
		DirCreate(Stage)
		FileAppend("x", Stage . "\blocker")
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		AssertEqual("write_refused", Report["paths_file"], "the refused write is reported as such")
		AssertEqual(Text, FileRead(AppFoldersPathsFile(), "UTF-8"), "a refused write leaves paths.toml as it was")
		Assert(FileExist(OldConfig . "\config.toml"), "the configuration is back in the folder paths.toml names")
		AssertEqual(1, Report["restored"].Length, "the move back is reported")
		DirDelete(Stage, true)
		Again := LegacyFolderMigrationRun(AppFoldersPathsFile())
		AssertEqual("rewritten", Again["paths_file"], "the next boot completes, reusing the same backup")
		Assert(FileExist(RTrim(AppFoldersDefaultConfigDir(), "\") . "\config.toml"), "and the configuration follows")
	}
}
Test("legacy folder migration: the configuration moves back when paths.toml cannot follow (legacy-folder-migration-unpublished)",
	_LFM_UnpublishedLocatorMovesTheConfigBack)

; A configuration folder chosen below the old default one moves with it: the
; locator follows it below the new folder instead of naming the removed old
; path (WFM-002).
_LFM_ChosenDescendantFollowsItsAncestor() {
	_LFM_WithOldConfigProfile(Body, "\profiles\private")
	Body(OldConfig) {
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		NewChosen := RTrim(AppFoldersDefaultConfigDir(), "\") . "\profiles\private"
		Assert(FileExist(NewChosen . "\config.toml"), "the chosen folder moved with its ancestor")
		AssertEqual('ConfigDirPath = "' . StrReplace(NewChosen, "\", "/") . '/"`n', FileRead(AppFoldersPathsFile(), "UTF-8"),
			"paths.toml names it where it went")
		AssertEqual("rewritten", Report["paths_file"])
	}
}
Test("legacy folder migration: a folder chosen below the old configuration follows it (legacy-folder-migration-descendant)",
	_LFM_ChosenDescendantFollowsItsAncestor)

; A transition journal the old build left beside its paths.toml must be
; recovered there before paths.toml moves: afterwards boot recovery looks only
; beside the new one, and a quarantined journal became invisible (WFM-004).
; A malformed journal is quarantine, which refuses the boot before any move.
_LFM_OldTransitionJournalIsRecoveredFirst() {
	_LFM_WithOldConfigProfile(Body)
	Body(OldConfig) {
		global _DefaultLogsDir
		OldPaths := EnvGet("APPDATA") . "\" . _LFM_Newest() . "\paths.toml"
		FileAppend("not a journal", OldPaths . CONFIG_TRANSITION_WAL_SUFFIX, "UTF-8-RAW")
		SavedLogs := IsSet(_DefaultLogsDir) ? _DefaultLogsDir : ""
		_DefaultLogsDir := EnvGet("LOCALAPPDATA") . "\logs\"
		try {
			Refused := false
			try LegacyFolderMigrationRun(AppFoldersPathsFile())
			catch
				Refused := true
			Assert(Refused, "a quarantined old journal refuses the migration")
			Assert(FileExist(OldPaths), "the old paths.toml stays beside its journal")
			Assert(FileExist(OldConfig . "\config.toml"), "the configuration it names stays")
			Assert(!FileExist(AppFoldersPathsFile()), "nothing moved")
		} finally {
			_DefaultLogsDir := SavedLogs
		}
	}
}
Test("legacy folder migration: an old transition journal is recovered before paths.toml moves (legacy-folder-migration-journal)",
	_LFM_OldTransitionJournalIsRecoveredFirst)
