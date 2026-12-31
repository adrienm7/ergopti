; tests/unit/settings/engine/migration/test_migrate_run_outcomes.ahk

; ==============================================================================
; MODULE: Config Migration Run Outcome Tests
; DESCRIPTION:
; Boot runs the migration on the user's own config.toml. Every outcome says what
; happened, keeps or replaces exact bytes, names its backup and, when it refuses
; the file, refuses every later write of the session.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Fixtures ============
; ================================
; ================================

_CMU_Registry(Current := 2) {
	return ConfigMigrateValidateRegistry(_ConfigMigrateParse(
		"[registry]`ncurrent_version = 2`nunstamped_version = 1`n`n"
		. '[steps.v1_to_v2]`nfrom = 1`nto = 2`ndrivers = ["ahk"]`nreason = "r"`n'
		. 'ops = [{ op = "rename", section = "a", key = "old", to_key = "new" }]`n', "the run registry"))
}

; Runs Body(Path) on a private config.toml holding Source (none when absent).
_CMU_With(Source, Body) {
	Dir := _CMG_NewDir(), Path := Dir . "\config.toml"
	try {
		if Source != "absent"
			AssertTrue(FSWriteDurable(Path, Source))
		Body(Path, Dir)
	} finally {
		if _TOML_WriteRefusals().Has(_TOML_WriteRefusalKey(Path))
			_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
		DirDelete(Dir, true)
	}
}





; =================================
; =================================
; ======= 2/ Outcomes =============
; =================================
; =================================

_CMU_Migrates() {
	Source := "[a]`nold = 1`n"
	_CMU_With(Source, Body)
	Body(Path, Dir) {
		Result := ConfigMigrateRun(Path, _CMU_Registry(), "stamp-1")
		AssertEqual("migrated", Result["status"], Result["detail"])
		AssertEqual(0, Result["read_only"])
		AssertEqual(1, Result["from"])
		AssertEqual(2, Result["to"])
		AssertEqual(Dir . "\config.pre-v2-stamp-1.toml", Result["backup"])
		AssertEqual(Source, FSReadUtf8Exact(Result["backup"]), "the backup is the exact source")
		Parsed := TOML_ParseFreshFile(Path)
		AssertEqual(1, Parsed["a"]["new"])
		AssertFalse(Parsed["a"].Has("old"))
		AssertEqual(2, Parsed["_meta"]["schema_version"])
		AssertEqual("", TOML_WriteRefusal(Path))
		Again := ConfigMigrateRun(Path, _CMU_Registry(), "stamp-2")
		AssertEqual("current", Again["status"])
		AssertEqual("", Again["backup"])
		AssertEqual(2, Again["from"])
		AssertFalse(FileExist(Dir . "\config.pre-v2-stamp-2.toml"), "a current file is not backed up")
		; The lease is free again for the next writer.
		AssertTrue(TOML_BatchWrite(Path, [{ Section: "a", Key: "n", Value: 3 }]))
	}
}
Test("config migrate run: a migration backs up, publishes and then reads current (config-migrate-run-migrated)",
	_CMU_Migrates)

_CMU_Absent() {
	_CMU_With("absent", (Path, Dir) => (
		Result := ConfigMigrateRun(Path, _CMU_Registry()),
		AssertEqual("absent", Result["status"]),
		AssertEqual(2, Result["to"]),
		AssertEqual(0, Result["read_only"]),
		AssertFalse(FileExist(Path))))
}
Test("config migrate run: no file is nothing to migrate (config-migrate-run-absent)", _CMU_Absent)

_CMU_Refusals() {
	for Sample in [["[_meta]`nschema_version = 3`n", "newer", "newer than this build's v2", 3],
		['[_meta]`nschema_version = "2"`n', "invalid", "not a positive integer", "2"],
		["[_meta]`nschema_version = 0`n", "invalid", "not a positive integer", 0],
		["[a]`nbad = [`n", "failed", "unterminated array", ""]] {
		_CMU_With(Sample[1], Body.Bind(Sample))
	}
	Body(Sample, Path, Dir) {
		Result := ConfigMigrateRun(Path, _CMU_Registry(), "s")
		AssertEqual(Sample[2], Result["status"], Sample[1])
		AssertContains(Result["detail"], Sample[3])
		AssertEqual(1, Result["read_only"])
		AssertEqual(Sample[1], FSReadUtf8Exact(Path), "a refused file keeps its bytes")
		AssertContains(TOML_WriteRefusal(Path), Sample[3])
		AssertFalse(TOML_BatchWrite(Path, [{ Section: "a", Key: "n", Value: 3 }]))
		AssertEqual(Sample[1], FSReadUtf8Exact(Path))
	}
}
Test("config migrate run: an unusable version refuses the file for the session (config-migrate-run-refused)",
	_CMU_Refusals)

_CMU_OwnedOrNotAdmitted() {
	Source := "[a]`nold = 1`n"
	_CMU_With(Source, Body)
	Body(Path, Dir) {
		Owner := _ConfigWriteLeaseTryAcquire(Path, "another")
		try {
			Result := ConfigMigrateRun(Path, _CMU_Registry(), "s")
			AssertEqual("failed", Result["status"])
			AssertContains(Result["detail"], "another configuration transaction owns the file")
		} finally _ConfigWriteLeaseRelease(Owner)
		_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
		Refused := ConfigMigrateRun(Path, _CMU_Registry(), "s", 0, 0, 0, () => false)
		AssertEqual("failed", Refused["status"])
		AssertEqual(1, Refused["read_only"])
		AssertContains(Refused["detail"], "registry owner refused before migration effects")
		AssertEqual(Source, FSReadUtf8Exact(Path))
	}
}
Test("config migrate run: an owned or withdrawn file is left alone (config-migrate-run-owned)",
	_CMU_OwnedOrNotAdmitted)

_CMU_BackupAndPublishFailures() {
	Source := "[a]`nold = 1`n"
	_CMU_With(Source, Body)
	Body(Path, Dir) {
		Lying(BackupPath, Content) {
			FSWriteCreateDurable(BackupPath, Content . "#")
			return 1
		}
		Result := ConfigMigrateRun(Path, _CMU_Registry(), "lie", Lying)
		AssertEqual("failed", Result["status"], "a backup that differs from the source is no backup")
		AssertContains(Result["detail"], "could not be written and verified")
		AssertContains(Result["detail"], "config.pre-v2-lie.toml")
		AssertEqual(Source, FSReadUtf8Exact(Path))
		_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
		Seen := []
		Publish(FilePath, Candidate, Original) {
			Seen.Push([FilePath, Candidate, Original])
			return "disk full"
		}
		Refused := ConfigMigrateRun(Path, _CMU_Registry(), "pub", 0, Publish)
		AssertEqual("failed", Refused["status"])
		AssertContains(Refused["detail"], "publication failed: disk full")
		AssertEqual(Source, FSReadUtf8Exact(Path))
		AssertEqual(Source, Seen[1][3], "the publisher is handed the exact source it replaces")
		AssertContains(Seen[1][2], "new = 1")
		AssertEqual(Source, FSReadUtf8Exact(Dir . "\config.pre-v2-pub.toml"), "the backup stays")
	}
}
Test("config migrate run: an unverified backup or a failed publication changes nothing (config-migrate-run-failed)",
	_CMU_BackupAndPublishFailures)

_CMU_BackupNames() {
	AssertEqual("C:\u\config.pre-v5-x.toml", ConfigMigrateBackupPath("C:\u\config.toml", 5, "x"))
	AssertEqual("C:\u\config.pre-v5-x", ConfigMigrateBackupPath("C:\u\config", 5, "x"))
	AssertEqual("C:\u\.toml.pre-v5-x", ConfigMigrateBackupPath("C:\u\.toml", 5, "x"), "as macOS and Linux name it")
	AssertEqual("C:\u\.pre-v5-x", ConfigMigrateBackupPath("C:\u\", 5, "x"))
}
Test("config migrate run: the backup sits beside the file it saves (config-migrate-run-backup-name)", _CMU_BackupNames)

_CMU_RefusalWords() {
	Registry := Map("current", 7, "oldest", 4)
	AssertEqual("the file declares schema v9, newer than this build's v7",
		ConfigMigrateVersionRefusalDetail("newer", 9, Registry))
	AssertEqual("[_meta] schema_version is not a positive integer",
		ConfigMigrateVersionRefusalDetail("invalid", "x", Registry))
	AssertEqual("no migration path from schema v2: the oldest this build migrates is v4",
		ConfigMigrateVersionRefusalDetail("unsupported", 2, Registry))
	AssertThrows(ConfigMigrateVersionRefusalDetail.Bind("current", 7, Registry),
		"a status that refuses nothing has no refusal words")
}
Test("config migrate run: a version refusal says which version and why (config-migrate-run-words)",
	_CMU_RefusalWords)
