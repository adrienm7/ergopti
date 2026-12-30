; tests/unit/settings/engine/migration/test_legacy_folder_clone_rollback.ahk

; ==============================================================================
; MODULE: Legacy Folder Clone Rollback
; DESCRIPTION:
; A clone whose shortcut cannot be rewritten moves back. A move back that is
; refused was ignored: the report said the clone stayed, while its profile was
; in the new folder and its shortcut named an empty place.
; ==============================================================================

#Requires AutoHotkey v2.0

_LFCR_RefusedMoveBackIsAFailure() {
	_LFM_WithProfile(Body)
	Body(Local_, Roaming, Home) {
		Name := _LFM_Newest()
		Clone := _LFM_SeedClone(Local_, Name, "stuck")
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [])
		SplitPath(Clone["old_profile"], , &OldFolder)
		Refuse(Path, Fields) {
			; Something takes the old place back before the rewrite fails.
			DirCreate(OldFolder)
			throw OSError(5, -1, "refused by the test")
		}
		LegacyFolderMigrateClones(Name, Local_, RTrim(AppFoldersRoot(), "\"), LegacyFolderProgramsDir(), Report,
			Map("write_shortcut", Refuse))
		NewFolder := RTrim(AppFoldersRoot(), "\") . "\" . Clone["profiles"] . "\stuck"
		AssertEqual("P", FileRead(NewFolder . "\profile\Prefs"), "the profile is still in the new folder")
		Failures := LegacyFolderMigrationFailures(Report)
		AssertEqual(1, Failures.Length, "a clone left away from its shortcut stops the start")
		AssertEqual("restore_failed", Failures[1]["reason"])
		AssertEqual(NewFolder, Failures[1]["from"], "it names where the clone really is")
		AssertEqual(OldFolder, Failures[1]["to"])
		AssertEqual(0, Report["warnings"].Length, "it is not announced as a clone that stayed")
	}
}
Test("legacy folder migration: a refused clone move back is a failure naming the clone (legacy-folder-clone-rollback)",
	_LFCR_RefusedMoveBackIsAFailure)
