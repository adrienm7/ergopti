; tests/unit/keyboard/engine/tap_hold/test_migration_boot.ahk

; ==============================================================================
; MODULE: What stops the tap-hold migration at boot (Windows)
; DESCRIPTION:
; Every reason the boot leaves tap_hold.toml alone is given whole, in the answer,
; in the session's write refusal and in the log, and the file keeps its bytes.
; The writers that start from the file or replace it get their own reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The registry is read once per process, so an installation without it can only be
; tried here, as this file loads, before any test has read the shipped one.
_THMG_WithoutRegistry() {
	global _SharedDir
	Path := A_Temp . "\ergopti_thmg_no_registry\tap_hold.toml"
	Kept := _SharedDir
	_SharedDir := A_Temp . "\ergopti_thmg_no_registry"
	Seen := Map("shared", _SharedDir)
	Attempt() {
		Seen["result"] := TapHoldMigrateFile(Path, "")
		TapHoldMigrationReadAsCurrent(Map(), "")
	}
	try Seen["log"] := _THMG_Logged(Attempt)
	finally _SharedDir := Kept
	return Seen
}
global _THMG_NoRegistry := _THMG_WithoutRegistry()

; Fails unless Result, the write refusal of Path and the log all give Detail.
_THMG_AssertRefused(Path, Result, Lines, Status, Detail) {
	AssertEqual(Status, Result["status"], Detail)
	AssertEqual(Detail, Result["detail"])
	AssertEqual(Detail, TOML_WriteRefusal(Path), "the session's writers are refused for the same reason")
	_THMG_AssertLogged(Lines, "[ERROR] [TapHoldMigration] '" . Path . "' cannot be migrated (" . Status . "): " . Detail
		. ". It is left untouched and this session will not write it.")
}

; Migrates Path and hands back the result and the log.
_THMG_Migrate(Path, &Lines, Args*) {
	Answer := { Result: 0 }
	Run() {
		Answer.Result := TapHoldMigrateFile(Path, _THM_Defaults(), Args*)
	}
	Lines := _THMG_Logged(Run)
	return Answer.Result
}

; Writes bytes that are not UTF-8.
_THMG_WriteLatin1(Path) {
	Bytes := Buffer(3, 0xE9)
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.RawWrite(Bytes)
	File.Close()
}





; ==============================================
; ==============================================
; ======= 2/ Nothing to do, and the work =======
; ==============================================
; ==============================================

_THMG_AbsentSaysSo() {
	_THM_WithFile("", _THMG_AbsentBody)
}
_THMG_AbsentBody(Path) {
	Result := _THMG_Migrate(Path, &Lines)
	AssertEqual(5, Result.Count, "status, from, to, backup and detail")
	AssertEqual("absent", Result["status"])
	AssertEqual("", Result["from"])
	AssertEqual(1, Result["to"])
	AssertEqual("", Result["backup"])
	AssertEqual("", Result["detail"])
	_THMG_AssertLogged(Lines, "[START] [TapHoldMigration] Checking the tap-hold file version of '" . Path . "'…")
	_THMG_AssertLogged(Lines, "[SUCCESS] [TapHoldMigration] No tap-hold file at '" . Path . "' yet; nothing to migrate.")
}
Test("tap-hold migration at boot: an absent file is told as nothing to do", _THMG_AbsentSaysSo)

_THMG_CurrentSaysSo() {
	_THM_WithFile("[_meta]`nschema_version = 1`n", _THMG_CurrentBody)
}
_THMG_CurrentBody(Path) {
	Result := _THMG_Migrate(Path, &Lines)
	AssertEqual("current", Result["status"])
	AssertEqual(1, Result["from"])
	AssertEqual("", Result["backup"], "no backup of a file that is not changed")
	_THMG_AssertLogged(Lines, "[SUCCESS] [TapHoldMigration] '" . Path . "' is at schema v1; nothing to migrate.")
	AssertEqual("", TapHoldMigrationWriteRefusal(Path), "a current file may be rewritten")
	Owner := _ConfigWriteLeaseTryAcquire(Path, "thmg-after")
	Assert(Owner is Object, "the file is free again")
	_ConfigWriteLeaseRelease(Owner)
}
Test("tap-hold migration at boot: a current file is told as nothing to do", _THMG_CurrentSaysSo)

_THMG_BackupIsNamedByTheTime() {
	_THM_WithFile(_THM_OldFile(), _THMG_BackupNameBody)
}
_THMG_BackupNameBody(Path) {
	Before := FormatTime(A_Now, "yyyyMMdd-HHmmss")
	Result := _THMG_Migrate(Path, &Lines)
	After := FormatTime(A_Now, "yyyyMMdd-HHmmss")
	AssertEqual("migrated", Result["status"])
	SplitPath(Result["backup"], &Name)
	Assert(RegExMatch(Name, "^tap_hold\.pre-v1-(\d{8}-\d{6})\.toml$", &Found), "named by version and time: " . Name)
	Assert(StrCompare(Before, Found[1]) <= 0 && StrCompare(Found[1], After) <= 0, "the time of this start: " . Name)
	_THMG_AssertLogged(Lines, "[SUCCESS] [TapHoldMigration] Migrated '" . Path . "' from schema v0 to v1; backup at '"
		. Result["backup"] . "'.")
}
Test("tap-hold migration at boot: the backup is named by the version and the time", _THMG_BackupIsNamedByTheTime)





; ================================
; ================================
; ======= 3/ What stops it =======
; ================================
; ================================

_THMG_NoRegistryRefuses() {
	global _THMG_NoRegistry
	Shared := _THMG_NoRegistry["shared"]
	Detail := "Cannot read the tap-hold migration registry '" . Shared . "\tap_hold\data\migrations.toml'."
	Result := _THMG_NoRegistry["result"]
	AssertEqual("failed", Result["status"])
	AssertEqual(Detail, Result["detail"])
	AssertEqual("", Result["to"], "no version is known without the registry")
	_THMG_AssertLogged(_THMG_NoRegistry["log"], "[ERROR] [TapHoldMigration] Cannot read the tap-hold file as its current version: "
		. Detail . ".")
}
Test("tap-hold migration at boot: an installation without the registry refuses the file", _THMG_NoRegistryRefuses)

_THMG_VersionRefusalsAreWhole() {
	for Row in [
		["[_meta]`nschema_version = 7`n", "newer", "the file declares schema v7, newer than this build's v1", 7],
		["_meta = 3`n", "invalid", "[_meta] is not a table", ""],
	]
		_THM_WithFile(Row[1], _THMG_VersionRefusalBody.Bind(, Row))
}
_THMG_VersionRefusalBody(Path, Row) {
	Result := _THMG_Migrate(Path, &Lines)
	_THMG_AssertRefused(Path, Result, Lines, Row[2], Row[3])
	AssertEqual(Row[4], Result["from"])
	AssertEqual(1, Result["to"])
	AssertTrue(FSUtf8ExactMatches(Path, Row[1]), "untouched")
}
Test("tap-hold migration at boot: a newer or unusable version is refused with its reason", _THMG_VersionRefusalsAreWhole)

_THMG_AnotherOwnerRefuses() {
	_THM_WithFile(_THM_OldFile(), _THMG_AnotherOwnerBody)
}
_THMG_AnotherOwnerBody(Path) {
	Owner := _ConfigWriteLeaseTryAcquire(Path, "thmg-other")
	Assert(Owner is Object)
	try {
		Result := _THMG_Migrate(Path, &Lines)
		_THMG_AssertRefused(Path, Result, Lines, "failed", "another configuration transaction owns the file")
		AssertTrue(_ConfigWriteLeaseOwns(Owner, Path), "the other transaction still owns the file")
	} finally _ConfigWriteLeaseRelease(Owner)
	AssertTrue(FSUtf8ExactMatches(Path, _THM_OldFile()), "untouched")
}
Test("tap-hold migration at boot: a file another transaction owns is left to it", _THMG_AnotherOwnerRefuses)

_THMG_NotUtf8Refuses() {
	_THM_WithFile("", _THMG_NotUtf8Body)
}
_THMG_NotUtf8Body(Path) {
	_THMG_WriteLatin1(Path)
	AssertEqual("the file is not exact UTF-8", TapHoldMigrationWriteRefusal(Path), "no writer replaces it")
	Result := _THMG_Migrate(Path, &Lines)
	_THMG_AssertRefused(Path, Result, Lines, "failed",
		"the file is not exact UTF-8, so it cannot be backed up byte for byte")
	AssertEqual(3, FileGetSize(Path), "untouched")
}
Test("tap-hold migration at boot: a file that is not UTF-8 is left untouched", _THMG_NotUtf8Refuses)

_THMG_BackupMustBeVerified() {
	WritesOther(BackupPath, Content) {
		FSWriteDurable(BackupPath, Content . "#")
		return 1
	}
	WritesButSaysTwo(BackupPath, Content) {
		FSWriteDurable(BackupPath, Content)
		return 2
	}
	for BackupFn in [(*) => 1, WritesOther, WritesButSaysTwo]
		_THM_WithFile(_THM_OldFile(), _THMG_BackupBody.Bind(, BackupFn))
}
_THMG_BackupBody(Path, BackupFn) {
	Result := _THMG_Migrate(Path, &Lines, "20261030-000009", BackupFn)
	SplitPath(Path, , &Dir)
	Backup := Dir . "\tap_hold.pre-v1-20261030-000009.toml"
	AssertEqual(Backup, Result["backup"])
	_THMG_AssertRefused(Path, Result, Lines, "failed", "the backup '" . Backup . "' could not be written and verified")
	AssertTrue(FSUtf8ExactMatches(Path, _THM_OldFile()), "no verified backup, no publication")
}
Test("tap-hold migration at boot: a backup that is not there, differs or was refused stops it",
	_THMG_BackupMustBeVerified)

_THMG_PublicationFailureRefuses() {
	_THM_WithFile(_THM_OldFile(), _THMG_PublicationBody)
}
_THMG_PublicationBody(Path) {
	Seen := Map()
	Publish(Target, Candidate, Source) {
		Seen["target"] := Target, Seen["candidate"] := Candidate, Seen["source"] := Source
		for , Owner in _ConfigWriteLeaseOwners()
			Seen["owner"] := Owner.kind
		return "the disk is full"
	}
	Result := _THMG_Migrate(Path, &Lines, "20261030-000010", 0, Publish)
	_THMG_AssertRefused(Path, Result, Lines, "failed", "publication failed: the disk is full")
	AssertEqual(Path, Seen["target"])
	AssertEqual(_THM_OldFile(), Seen["source"], "it replaces the bytes that were read")
	AssertEqual(TapHoldMigrateSource(_THM_OldFile(), _THM_Defaults()), Seen["candidate"])
	AssertEqual("tap-hold-migration", Seen["owner"], "the transaction says whose it is")
	AssertTrue(FSUtf8ExactMatches(Path, _THM_OldFile()), "untouched")
	AssertTrue(FSUtf8ExactMatches(Result["backup"], _THM_OldFile()), "the backup made before stays")
}
Test("tap-hold migration at boot: a publication that fails says why and leaves the file", _THMG_PublicationFailureRefuses)





; ==============================
; ==============================
; ======= 4/ The writers =======
; ==============================
; ==============================

_THMG_WriterStartsFromTheCurrentVersion() {
	Current := "[_meta]`nschema_version = 1`n"
	AssertEqual(Current, TapHoldMigrateSource(Current, _THM_Defaults()), "a current file is taken as it is")
	for Row in [
		["[_meta]`nschema_version = 7`n", "the file was saved by a newer build (schema v7); update before changing it"],
		["_meta = 3`n", "[_meta] is not a table"],
	]
		AssertEqual(Row[2], _THMG_Refusal(TapHoldMigrateSource.Bind(Row[1], _THM_Defaults())), Row[1])
}
Test("tap-hold migration: a writer is told why it cannot start from a file", _THMG_WriterStartsFromTheCurrentVersion)

_THMG_RewriteRefusalsAreWhole() {
	for Row in [
		["[_meta]`nschema_version = 7`n", "the file was saved by a newer build (schema v7)"],
		["_meta = 3`n", "[_meta] is not a table"],
		[_THM_OldFile(), ""],
		["", ""],
	]
		_THM_WithFile(Row[1], _THMG_RewriteRefusalBody.Bind(, Row[2]))
	_THM_WithFile("[tap_hold`n", _THMG_MalformedRewriteBody)
	_THM_WithFile("[_meta]`nschema_version = 1`n", _THMG_SessionRefusalBody)
}
_THMG_RewriteRefusalBody(Path, Refusal) {
	AssertEqual(Refusal, TapHoldMigrationWriteRefusal(Path))
}
_THMG_MalformedRewriteBody(Path) {
	Reason := _THMG_Refusal(TOML_ParseDocument.Bind("[tap_hold`n"))
	AssertEqual("the file is not valid TOML: " . Reason, TapHoldMigrationWriteRefusal(Path))
}
_THMG_SessionRefusalBody(Path) {
	TOML_RefuseWrites(Path, "refused earlier in this session")
	AssertEqual("refused earlier in this session", TapHoldMigrationWriteRefusal(Path),
		"a refusal of this session holds even for a file that reads well now")
}
Test("tap-hold migration: a whole-file rewrite is refused with its reason", _THMG_RewriteRefusalsAreWhole)
