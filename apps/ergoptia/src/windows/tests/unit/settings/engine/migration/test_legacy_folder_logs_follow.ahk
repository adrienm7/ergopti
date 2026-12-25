; tests/unit/settings/engine/migration/test_legacy_folder_logs_follow.ahk

; ==============================================================================
; MODULE: Legacy Folder Chosen Logs
; DESCRIPTION:
; A logs folder chosen inside the former root moves with that root. LogsDirPath
; followed only the former default folder, so any other choice inside the root
; kept naming the place the migration had just emptied.
; ==============================================================================

#Requires AutoHotkey v2.0

_LFLF_LogsFolderInsideTheFormerRootFollows() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Old := Local_ . "\" . _LFM_Newest()
		_LFM_Put(Old . "\mylogs\today.log", "LOG")
		_LFM_Put(AppFoldersPathsFile(),
			AppDirsLogsOverrideKey() . ' = "' . StrReplace(Old . "\mylogs", "\", "/") . '"`n')
		Report := LegacyFolderMigrationRun(AppFoldersPathsFile())
		New := RTrim(AppFoldersRoot(), "\") . "\mylogs"
		AssertEqual("LOG", FileRead(New . "\today.log"), "the chosen folder moved with the root")
		Text := StrReplace(FileRead(AppFoldersPathsFile(), "UTF-8"), "/", "\")
		Assert(InStr(Text, New), "LogsDirPath follows it: " . Text)
		AssertFalse(InStr(Text, Old . "\mylogs"), "the emptied place is named no more")
		AssertEqual(0, LegacyFolderMigrationFailures(Report).Length)
	}
}
Test("legacy folder migration: a logs folder chosen inside the former root follows it (legacy-folder-logs-follow)",
	_LFLF_LogsFolderInsideTheFormerRootFollows)
