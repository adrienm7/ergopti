; tests/unit/settings/engine/migration/test_native_write.ahk

; ==============================================================================
; MODULE: Migration Native Write Receipt Tests
; DESCRIPTION: Reject buffered acceptance when Windows refuses a staging write.
; ==============================================================================

#Requires AutoHotkey v2.0

_MNW_Outcome(Locked) {
	SavedFile := KLMigration.writeFh
	SavedBytes := KLMigration.stageBytesWritten
	Path := _FSWL_Path()
	Lock := _FSWL_Lock()
	File := 0
	Content := "étoile😀`nline"
	try {
		File := Locked ? Lock.Open(Path, "w", "UTF-8-RAW") : FSOpenWrite(Path)
		AssertTrue(IsObject(File))
		KLMigration.writeFh := File
		KLMigration.stageBytesWritten := 0
		Accepted := _KL_Mig_WriteStage(Content)
		; Close while the lock still denies writes, exposing any buffered loss.
		File.Close()
		File := 0
		Lock.Release()
		AssertEqual(Locked, Lock.Acquired, "the refusal must come from a real Windows lock")
		AssertEqual(!Locked, Accepted, "stage acceptance must require a successful native write")
		Expected := Locked ? "" : Content
		AssertEqual(StrPut(Expected, "UTF-8") - 1, KLMigration.stageBytesWritten,
			"refused bytes must not enter the migration publication receipt")
		AssertEqual(Expected, FileRead(Path, "UTF-8-RAW"))
		AssertEqual(StrPut(Expected, "UTF-8") - 1, FileGetSize(Path))
	} finally {
		if IsObject(File)
			File.Close()
		Lock.Release()
		KLMigration.writeFh := SavedFile
		KLMigration.stageBytesWritten := SavedBytes
		if FileExist(Path)
			FileDelete(Path)
	}
}

for Locked in [true, false]
	Test("migration: native stage write locked=" . Locked . " (migration-native-write)", _MNW_Outcome.Bind(Locked))

_MNW_AbortAndRetry() {
	_KLMig_Reset()
	Original := _KLMig_WriteLedger(["synthetic migration payload"])
	Lock := _FSWL_Lock()
	OpenVault_Attach()
	try {
		AssertTrue(KL_Mig_Start(false))
		Stage := KLMigration.stagePath
		KLMigration.writeFh.Close()
		KLMigration.writeFh := Lock.Open(Stage, "w", "UTF-8-RAW")
		AssertFalse(KL_Mig_Slice(), "the first refused native write must stop the active slice")
		AssertTrue(Lock.Acquired)
		AssertFalse(KLMigration.active)
		AssertEqual(0, KLMigration.scanned, "a refused first statement must not count as migrated")
		AssertEqual(0, KLMigration.stageBytesWritten)
		AssertFalse(IsObject(KLMigration.writeFh), "abort must release the refused writer")
		AssertEqual(Original, FileRead(Keystats.data_sql_path, "UTF-8"))
		Lock.Release()
		AssertFalse(FileExist(Stage), "abort must retire only its incomplete stage")
		AssertTrue(KL_Mig_Start(false))
		_KLMig_Drain()
		AssertFalse(KLMigration.active)
		AssertEqual("vault:" . KL_VAULT_FolderId, KL_Mig_ReadMarker())
		AssertEqual("synthetic migration payload",
			KL_Enc_Decrypt(_KLMig_FieldOf(FileRead(Keystats.data_sql_path, "UTF-8"), 1, "text")),
			"an unlocked retry must preserve the stored value")
	} finally {
		Lock.Release()
		KL_Mig_Cancel()
		OpenVault_Detach()
	}
}
Test("migration: native refusal aborts immediately and permits retry (migration-native-write)", _MNW_AbortAndRetry)
