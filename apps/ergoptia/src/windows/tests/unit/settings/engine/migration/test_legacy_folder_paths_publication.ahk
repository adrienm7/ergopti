; tests/unit/settings/engine/migration/test_legacy_folder_paths_publication.ahk

; ==============================================================================
; MODULE: Legacy Folder paths.toml Publication (Windows)
; DESCRIPTION:
; A refused paths.toml rewrite leaves the file byte for byte as it was, never
; overwrites an earlier backup, and moves the configuration back to the folder
; the file still names; the report and the log say so.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk

; Runs Body(Root) on a private folder.
_LFU_WithDir(Body) {
	static Seq := 0
	Seq += 1
	Root := TestLongTemp() . "\driver_test_legacy_publication_" . A_TickCount . "_" . Seq
	DirCreate(Root)
	SavedGate := FSWriteGate.Fn
	try Body(Root)
	finally {
		FSWriteGate.Fn := SavedGate
		DirDelete(Root, true)
	}
}

_LFU_Read(Path) {
	return FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "<absent>"
}

_LFU_Put(Path, Text) {
	SplitPath(Path, , &Dir)
	DirCreate(Dir)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_LFU_Rules() {
	return [Map("key", "ConfigDirPath", "old", ["C:\old"], "new", "C:\new")]
}





; ===================================
; ===================================
; ======= 1/ File publication =======
; ===================================
; ===================================

_LFU_RewritesAndLeavesNoStage() {
	_LFU_WithDir(Body)
	Body(Root) {
		Path := Root . "\paths.toml", Backup := Path . AppDirsMigrationBackupSuffix()
		Text := "# é`r`nConfigDirPath = 'C:\old'`r`n"
		_LFU_Put(Path, Text)
		; Stages an interrupted boot left behind are replaced.
		_LFU_Put(Path . LEGACY_FOLDER_STAGE_SUFFIX, "stale")
		_LFU_Put(Backup . LEGACY_FOLDER_STAGE_SUFFIX, "stale")
		AssertEqual("rewritten", LegacyFolderRewritePathsFile(Path, _LFU_Rules()))
		AssertEqual("# é`r`nConfigDirPath = 'C:\new'`r`n", _LFU_Read(Path))
		AssertEqual(Text, _LFU_Read(Backup))
		AssertFalse(FileExist(Path . LEGACY_FOLDER_STAGE_SUFFIX))
		AssertFalse(FileExist(Backup . LEGACY_FOLDER_STAGE_SUFFIX))
		AssertEqual("unchanged", LegacyFolderRewritePathsFile(Path, _LFU_Rules()))
		AssertEqual(Text, _LFU_Read(Backup), "a file needing nothing leaves the backup alone")
	}
}
Test("legacy paths.toml: a rewrite keeps the previous bytes and leaves no stage", _LFU_RewritesAndLeavesNoStage)

_LFU_UnchangedFileGetsNoBackup() {
	_LFU_WithDir(Body)
	Body(Root) {
		Path := Root . "\paths.toml"
		_LFU_Put(Path, "ConfigDirPath = 'C:\mine'`n")
		AssertEqual("unchanged", LegacyFolderRewritePathsFile(Path, _LFU_Rules()))
		AssertFalse(FileExist(Path . AppDirsMigrationBackupSuffix()))
		AssertEqual("absent", LegacyFolderRewritePathsFile(Root . "\none", _LFU_Rules()))
		AssertFalse(FileExist(Root . "\none"), "an absent file is not created")
		; A folder under the file's name cannot be read as text.
		DirCreate(Root . "\folder.toml")
		AssertEqual("read_failed", LegacyFolderRewritePathsFile(Root . "\folder.toml", _LFU_Rules()))
		AssertTrue(DirExist(Root . "\folder.toml"))
	}
}
Test("legacy paths.toml: a file that needs no change is left without a backup", _LFU_UnchangedFileGetsNoBackup)

_LFU_RefusalsLeaveTheFileAsItWas() {
	_LFU_WithDir(Body)
	Body(Root) {
		Text := "ConfigDirPath = 'C:\old'`n"
		Path := Root . "\taken.toml"
		_LFU_Put(Path, Text)
		DirCreate(Path . AppDirsMigrationBackupSuffix())
		AssertEqual("backup_taken", LegacyFolderRewritePathsFile(Path, _LFU_Rules()), "an unreadable backup name")
		AssertEqual(Text, _LFU_Read(Path))
		Path := Root . "\other.toml"
		_LFU_Put(Path, Text)
		_LFU_Put(Path . AppDirsMigrationBackupSuffix(), "configDirPath = 'C:\old'`n")
		AssertEqual("backup_taken", LegacyFolderRewritePathsFile(Path, _LFU_Rules()), "other text, case included")
		AssertEqual(Text, _LFU_Read(Path))
		AssertEqual("configDirPath = 'C:\old'`n", _LFU_Read(Path . AppDirsMigrationBackupSuffix()))
		Path := Root . "\refused.toml"
		_LFU_Put(Path, Text)
		_LFU_Put(Path . AppDirsMigrationBackupSuffix() . LEGACY_FOLDER_STAGE_SUFFIX . "\x", "x")
		AssertEqual("backup_refused", LegacyFolderRewritePathsFile(Path, _LFU_Rules()))
		AssertEqual(Text, _LFU_Read(Path))
		AssertFalse(FileExist(Path . AppDirsMigrationBackupSuffix()), "no partial backup")
		Path := Root . "\write.toml"
		_LFU_Put(Path, Text)
		_LFU_Put(Path . LEGACY_FOLDER_STAGE_SUFFIX . "\x", "x")
		AssertEqual("write_refused", LegacyFolderRewritePathsFile(Path, _LFU_Rules()))
		AssertEqual(Text, _LFU_Read(Path))
		AssertEqual(Text, _LFU_Read(Path . AppDirsMigrationBackupSuffix()))
	}
}
Test("legacy paths.toml: every refusal leaves the file byte for byte", _LFU_RefusalsLeaveTheFileAsItWas)





; =======================================
; =======================================
; ======= 2/ Moving the data back =======
; =======================================
; =======================================

; Two moved folders (one restorable, one backed up and restorable), one that
; only follows, and a paths.toml whose rewrite is refused.
_LFU_Scenario(Root) {
	Scene := Map("paths", Root . "\paths.toml")
	DirCreate(Scene["paths"])
	Rules := [], Report := Map("moved", [], "backed_up", [], "kept", [], "restored", [])
	for Name, Outcome in Map("config", "moved", "second", "backed_up", "logs", "moved", "stayed", "kept") {
		_LFU_Put(Root . "\new\" . Name . "\data", Name)
		Row := Map("from", Root . "\old\" . Name, "to", Root . "\new\" . Name)
		; Every kept row of a real report says why the entry stayed.
		if (Outcome == "kept")
			Row["reason"] := "rename_failed"
		Report[Outcome].Push(Row)
		Rule := Map("key", "K", "old", [Root . "\old\" . Name], "new", Root . "\n", "source", Root . "\old\" . Name)
		if (Name != "logs")
			Rule["restorable"] := true
		Rules.Push(Rule)
	}
	Rules.Push(Map("key", "K", "old", [Root . "\old\absent"], "new", Root . "\n", "source", Root . "\old\absent",
		"restorable", true))
	Scene["rules"] := Rules, Scene["report"] := Report
	return Scene
}

_LFU_RefusedRewriteMovesRestorableFoldersBack() {
	_LFU_WithDir(Body)
	Body(Root) {
		Scene := _LFU_Scenario(Root), Report := Scene["report"]
		LegacyFolderPublishPathsFile(Scene["paths"], Scene["rules"], Report)
		AssertEqual("read_failed", Report["paths_file"])
		AssertEqual("config", _LFU_Read(Root . "\old\config\data"))
		AssertEqual("second", _LFU_Read(Root . "\old\second\data"), "a backed-up folder comes back too")
		AssertEqual("logs", _LFU_Read(Root . "\new\logs\data"), "a folder that only follows stays moved")
		AssertEqual("stayed", _LFU_Read(Root . "\new\stayed\data"), "a kept row is not moved")
		AssertEqual(2, Report["restored"].Length)
		AssertEqual(1, Report["kept"].Length, "no new refusal")
		for Row in Report["restored"]
			AssertEqual(StrReplace(Row["from"], "\new\", "\old\"), Row["to"])
	}
}
Test("legacy paths.toml: a refused rewrite moves the restorable folders back", _LFU_RefusedRewriteMovesRestorableFoldersBack)

_LFU_RefusedMoveBackIsAFailure() {
	_LFU_WithDir(Body)
	Body(Root) {
		_LFU_Put(Root . "\new\config\data", "D")
		_LFU_Put(Root . "\old\config", "IN THE WAY")
		DirCreate(Root . "\paths.toml")
		Report := Map("moved", [Map("from", Root . "\old\config", "to", Root . "\new\config")], "backed_up", [],
			"kept", [], "restored", [])
		Rules := [Map("key", "K", "old", ["C:\o"], "new", "C:\n", "source", Root . "\old\config", "restorable", true)]
		LegacyFolderPublishPathsFile(Root . "\paths.toml", Rules, Report)
		AssertEqual(0, Report["restored"].Length)
		AssertEqual(1, Report["kept"].Length)
		Row := Report["kept"][1]
		AssertEqual("restore_failed", Row["reason"])
		AssertEqual(Root . "\new\config", Row["from"], "the data is still there")
		AssertEqual(Root . "\old\config", Row["to"])
		AssertTrue(Row["detail"] != "")
		AssertEqual("D", _LFU_Read(Root . "\new\config\data"))
		AssertEqual("IN THE WAY", _LFU_Read(Root . "\old\config"))
		AssertEqual(1, LegacyFolderMigrationFailures(Report).Length, "and the boot stops")
	}
}
Test("legacy paths.toml: a folder that cannot move back stops the boot", _LFU_RefusedMoveBackIsAFailure)

_LFU_WrittenFileMovesNothingBack() {
	_LFU_WithDir(Body)
	Body(Root) {
		_LFU_Put(Root . "\new\config\data", "D")
		_LFU_Put(Root . "\paths.toml", "K = 'C:\o'`n")
		Report := Map("moved", [Map("from", Root . "\old\config", "to", Root . "\new\config")], "backed_up", [],
			"kept", [], "restored", [])
		Rules := [Map("key", "K", "old", ["C:\o"], "new", "C:\n", "source", Root . "\old\config", "restorable", true)]
		LegacyFolderPublishPathsFile(Root . "\paths.toml", Rules, Report)
		AssertEqual("rewritten", Report["paths_file"])
		AssertEqual("K = 'C:\n'`n", _LFU_Read(Root . "\paths.toml"))
		AssertEqual("D", _LFU_Read(Root . "\new\config\data"))
		AssertEqual(0, Report["restored"].Length)
	}
}
Test("legacy paths.toml: a rewritten file keeps the folders moved", _LFU_WrittenFileMovesNothingBack)

; A configuration folder the system refused to move stays where paths.toml names
; it: the rule of its parent, which did move, must not rename it all the same.
_LFU_KeptEntriesStayNamed() {
	_LFU_WithDir(Body)
	Body(Root) {
		Path := Root . "\paths.toml"
		Text := "ConfigDirPath = 'C:/old/config/'`nLogsDirPath = 'C:\old\mine\logs'`n"
		_LFU_Put(Path, Text)
		Rules := [Map("key", "ConfigDirPath", "old", ["C:\old\config"], "new", "C:\new\config",
				"source", "C:\old\config", "restorable", true),
			Map("key", "ConfigDirPath", "old", ["C:\old"], "new", "C:\new"),
			Map("key", "LogsDirPath", "old", ["C:\old"], "new", "C:\new")]
		for Reason in ["rename_failed", "backup_exists"] {
			Report := Map("moved", [], "backed_up", [], "restored", [], "paths_file", "",
				"kept", [Map("from", "C:\old\config", "to", "C:\new\config", "reason", Reason),
					Map("from", "C:\OLD\mine", "to", "C:\new\mine", "reason", Reason)])
			LegacyFolderPublishPathsFile(Path, Rules, Report)
			AssertEqual("unchanged", Report["paths_file"], Reason)
			AssertEqual(Text, _LFU_Read(Path), Reason)
		}
		; An emptied folder that could not be removed holds nothing: its value moves.
		Report := Map("moved", [], "backed_up", [], "restored", [], "paths_file", "",
			"kept", [Map("from", "C:\old\mine", "to", "C:\new\mine", "reason", "remove_failed")])
		LegacyFolderPublishPathsFile(Path, Rules, Report)
		AssertEqual("ConfigDirPath = 'C:/new/config/'`nLogsDirPath = 'C:\new\mine\logs'`n", _LFU_Read(Path))
	}
}
Test("legacy paths.toml: an entry that stayed keeps the name the file gives it", _LFU_KeptEntriesStayNamed)

; The rule of the folder itself: emptied, it holds nothing the file could still name.
_LFU_EmptiedFolderLeavesTheFile() {
	Rule := Map("key", "K", "old", ["C:\old"], "new", "C:\new", "source", "C:\old")
	for Reason, Count in Map("remove_failed", 1, "list_failed", 0, "rename_failed", 0) {
		Report := Map("moved", [], "backed_up", [], "kept", [Map("from", "C:\OLD", "to", "C:\old", "reason", Reason)])
		AssertEqual(Count, LegacyFolderSettleRewrites([Rule], Report).Length, Reason)
	}
}
Test("legacy paths.toml: an emptied folder that could not be removed leaves the file", _LFU_EmptiedFolderLeavesTheFile)





; =============================
; =============================
; ======= 3/ Log lines ========
; =============================
; =============================

; The log lines LegacyFolderLogReport adds for Report, one string. A sink, not
; the ring: once the ring is full its length no longer grows.
_LFU_Logged(Report) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try LegacyFolderLogReport(Report)
	finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_LFU_EveryReportRowIsLogged() {
	Report := Map("moved", [Map("from", "m-from", "to", "m-to")],
		"backed_up", [Map("from", "b-from", "to", "b-to", "taken", "b-taken")], "kept", [], "removed", ["gone-dir"],
		"restored", [Map("from", "r-from", "to", "r-to")], "paths_file", "rewritten")
	Phrases := Map("backup_exists", "a backup already exists", "list_failed", "its folder could not be listed",
		"remove_failed", "its emptied folder could not be removed",
		"restore_failed", "it could not be moved back to the folder paths.toml names",
		"rename_failed", "the system refused the move", "parent_unavailable", "its new parent folder could not be created",
		"refused", "the setting naming it could not be stored", "unheard_of", "it could not be moved")
	for Reason, Phrase in Phrases
		Report["kept"].Push(Map("from", "k-" . Reason, "to", "kt-" . Reason, "reason", Reason))
	Report["kept"].Push(Map("from", "k-detail", "to", "kt-detail", "reason", "rename_failed", "detail", "WHY-TEXT"))
	Text := _LFU_Logged(Report)
	AssertContains(Text, "Moved legacy folder entry 'm-from' to 'm-to'.")
	AssertContains(Text, "Moved legacy folder entry 'b-from' to the backup 'b-to': 'b-taken' is already taken.")
	for Reason, Phrase in Phrases
		AssertContains(Text, "Kept legacy folder entry 'k-" . Reason . "': " . Phrase . " at 'kt-" . Reason . "' ("
			. Reason . ").")
	AssertContains(Text, "'k-detail': the system refused the move at 'kt-detail' (WHY-TEXT).")
	AssertContains(Text, "Removed the emptied legacy folder 'gone-dir'.")
	AssertContains(Text, "paths.toml now names the new default folders")
	AssertContains(Text, "Moved 'r-from' back to 'r-to'")
	AssertFalse(InStr(Text, "still names an old default folder"))
}
Test("legacy folder migration: every report row reaches the log with its reason", _LFU_EveryReportRowIsLogged)

_LFU_EveryPathsRefusalIsLogged() {
	Empty := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "paths_file", "")
	for Status, Phrase in Map("read_failed", "it could not be read", "backup_taken", "its backup name already holds other text",
		"backup_refused", "its backup could not be written",
		"write_refused", "its new text could not be written (the backup beside it holds the previous text)") {
		Empty["paths_file"] := Status
		Text := _LFU_Logged(Empty)
		AssertContains(Text, "paths.toml still names an old default folder: " . Phrase . ".")
		AssertFalse(InStr(Text, "now names the new default folders"), Status)
	}
	for Status in ["absent", "unchanged"] {
		Empty["paths_file"] := Status
		AssertEqual("", _LFU_Logged(Empty), "nothing to say for " . Status)
	}
}
Test("legacy folder migration: the log says why paths.toml could not follow", _LFU_EveryPathsRefusalIsLogged)
