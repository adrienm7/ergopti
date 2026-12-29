; tests/unit/settings/engine/migration/rules/test_migrate_run_refusals.ahk

; ==============================================================================
; MODULE: Config Migration Run Refusals
; DESCRIPTION:
; The boot stops at the first proof it loses, in the order of its effects. The
; reason it gives is what the log and the tray show, and what it had already
; written, a backup or a stage, is exactly what the reason implies.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _MRF_SOURCE := "[a]`nold = 1`n"

; Runs Body(Path, Dir, Seams) on a private config.toml, then forgets its refusal.
_MRF_With(Source, Body) {
	_CMU_With(Source, Run)
	Run(Path, Dir) {
		Seams := _TXM_Seams()
		try Body(Path, Dir, Seams)
		finally Seams.Restore()
	}
}

_MRF_Refused(Result, Detail, Path, Source, Status := "failed") {
	AssertEqual(Detail, Result["detail"])
	AssertEqual(Status, Result["status"], Detail)
	AssertEqual(1, Result["read_only"], Detail)
	AssertEqual(6, Result.Count, "a result holds its six documented fields: " . Detail)
	AssertEqual(Detail, TOML_WriteRefusal(Path), "the session refuses the file for the same reason")
	if Source is String
		AssertEqual(Source, FSReadUtf8Exact(Path), "a refused file keeps its bytes: " . Detail)
	_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
}

; Writes Text with one byte that no UTF-8 text holds, inside a last comment.
_MRF_WriteBadUtf8(Path, Text) {
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Write(Text . "# ")
	File.RawWrite(Buffer(1, 0xFF))
	File.Write("`n")
	File.Close()
}





; =================================
; =================================
; ======= 2/ Before effects =======
; =================================
; =================================

_MRF_AdmissionLostOnTheWay() {
	for Admitted, Words in Map(1, "the migration source/lease lost registry admission",
			2, "the migration source/lease lost registry admission before backup",
			3, "the migration source/lease lost registry admission after backup") {
		_MRF_With(_MRF_SOURCE, Body.Bind(Admitted, Words))
	}
	Body(Admitted, Words, Path, Dir, Seams) {
		Asked := 0
		Admit() {
			Asked += 1
			return Asked <= Admitted ? 1 : 0
		}
		Result := ConfigMigrateRun(Path, _CMU_Registry(), "s", 0, 0, 0, Admit)
		_MRF_Refused(Result, Words, Path, _MRF_SOURCE)
		AssertEqual(Admitted == 3, FileExist(Dir . "\config.pre-v2-s.toml") != "",
			"a backup exists only once the run got that far: " . Words)
	}
}
Test("config migrate refusals: a run stops where its owner withdrew (config-migrate-refusal-admission)",
	_MRF_AdmissionLostOnTheWay)

_MRF_UnreadableFiles() {
	_MRF_With(_MRF_SOURCE, Locked)
	Locked(Path, Dir, Seams) {
		Lock := FileOpen(Path, "r-rwd")
		try Result := ConfigMigrateRun(Path, _CMU_Registry(), "s")
		finally Lock.Close()
		_MRF_Refused(Result, "the file could not be read", Path, _MRF_SOURCE)
	}
	_MRF_With("[a]`nold = [1,`n", OpenArray)
	OpenArray(Path, Dir, Seams) {
		Result := ConfigMigrateRun(Path, _CMU_Registry(), "s")
		_MRF_Refused(Result, "the file has 1 unterminated array(s)", Path, "[a]`nold = [1,`n")
	}
	_MRF_With("absent", BadBytes)
	BadBytes(Path, Dir, Seams) {
		_MRF_WriteBadUtf8(Path, _MRF_SOURCE)
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"),
			"the file is not exact UTF-8, so it cannot be backed up byte for byte", Path, 0)
		; A dotted stamp is refused for itself, before the bytes are read again.
		_MRF_WriteBadUtf8(Path, "_meta.schema_version = 1`n" . _MRF_SOURCE)
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"),
			"legacy metadata is not addressable by this migration owner", Path, 0)
	}
}
Test("config migrate refusals: a file that cannot be read exactly is left alone (config-migrate-refusal-unreadable)",
	_MRF_UnreadableFiles)

_MRF_ChangedUnderneath() {
	_MRF_With(_MRF_SOURCE, Body)
	Body(Path, Dir, Seams) {
		Seams.Stub(FSReadStrict, _TXM_Spy([], "read", "[a]`nold = 2`n"))
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"),
			"the file changed while its physical version ownership was checked", Path, _MRF_SOURCE)
		Seams.Restore()
		for Plan in [Map("outcome", "invalid", "detail", ""), Map("outcome", "current", "detail", "")] {
			Seams.Stub(ConfigMigratePlan, _TXM_Spy([], "plan", Plan))
			_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"),
				"the file changed while it was classified", Path, _MRF_SOURCE)
		}
		; Only the two typed refusals name the file invalid; any other keeps its words.
		Seams.Stub(ConfigMigratePlan, _TXM_Spy([], "plan", Map("outcome", "invalid", "detail", "another reason")))
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"), "another reason", Path, _MRF_SOURCE)
		Typed := "Ergopti variant migration refused: x"
		Seams.Stub(ConfigMigratePlan, _TXM_Spy([], "plan", Map("outcome", "invalid", "detail", Typed)))
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "s"), Typed, Path, _MRF_SOURCE, "invalid")
	}
}
Test("config migrate refusals: a file edited meanwhile is not migrated (config-migrate-refusal-changed)",
	_MRF_ChangedUnderneath)

_MRF_UnusableVersions() {
	Registry := ConfigMigrateValidateRegistry(_MRG_Sections(_MRG_Head(3, 1, 2), "steps.v2_to_v3", _MRG_Step(2)))
	for Row in [["1", "unsupported", "no migration path from schema v1: the oldest this build migrates is v2"],
		["9", "newer", "the file declares schema v9, newer than this build's v3"],
		['"2"', "invalid", "[_meta] schema_version is not a positive integer"]] {
		Source := "[_meta]`nschema_version = " . Row[1] . "`n"
		_MRF_With(Source, Body.Bind(Row, Source))
	}
	Body(Row, Source, Path, Dir, Seams) {
		_MRF_Refused(ConfigMigrateRun(Path, Registry, "s"), Row[3], Path, Source, Row[2])
	}
}
Test("config migrate refusals: a version no step reaches is named (config-migrate-refusal-version)",
	_MRF_UnusableVersions)

_MRF_BrokenBuild() {
	_MRF_With(_MRF_SOURCE, Body)
	Body(Path, Dir, Seams) {
		Seams.Stub(ConfigMigrateShippedRegistry, _TXM_Thrower("the chain has a gap at v7"))
		_MRF_Refused(ConfigMigrateRun(Path), "the chain has a gap at v7", Path, _MRF_SOURCE)
	}
}
Test("config migrate refusals: a build with a broken registry migrates nothing (config-migrate-refusal-build)",
	_MRF_BrokenBuild)

_MRF_Backups() {
	_MRF_With(_MRF_SOURCE, Body)
	Body(Path, Dir, Seams) {
		Kinds := []
		; The right bytes, without the exact receipt that they are durable.
		Unacknowledged(BackupPath, Content) {
			for , Owner in _ConfigWriteLeaseState().owners
				Kinds.Push(Owner.kind)
			FSWriteCreateDurable(BackupPath, Content)
			return 2
		}
		_MRF_Refused(ConfigMigrateRun(Path, _CMU_Registry(), "two", Unacknowledged),
			"the backup '" . Dir . "\config.pre-v2-two.toml' could not be written and verified", Path, _MRF_SOURCE)
		AssertEqual(1, Kinds.Length)
		AssertEqual("migration", Kinds[1], "the write lease says who holds the file")
		Result := ConfigMigrateRun(Path, _CMU_Registry())
		AssertEqual("migrated", Result["status"], Result["detail"])
		AssertEqual("", Result["detail"], "a migration that worked has nothing to explain")
		AssertEqual(6, Result.Count)
		AssertTrue(RegExMatch(Result["backup"], "\\config\.pre-v2-\d{8}-\d{6}\.toml$") > 0,
			"the backup is dated: " . Result["backup"])
	}
}
Test("config migrate refusals: a backup is dated and acknowledged (config-migrate-refusal-backup)", _MRF_Backups)

_MRF_Lines() {
	_MRF_With("[_meta]`nschema_version = 9`n", Newer)
	Newer(Path, Dir, Seams) {
		Text := _MJM_Log(() => ConfigMigrateRun(Path, _CMU_Registry()))
		AssertContains(Text, "Checking the config schema version of '" . Path . "' (ahk driver)")
		AssertContains(Text, "Config migration of '" . Path . "' refused (newer): the file declares schema v9, newer than "
			. "this build's v2. The file is left untouched and this session will not write it.")
	}
	_MRF_With("absent", Absent)
	Absent(Path, Dir, Seams) {
		Result := 0
		Text := _MJM_Log(() => Result := ConfigMigrateRun(Path, _CMU_Registry()))
		AssertContains(Text, "No config file at '" . Path . "' yet; nothing to migrate.")
		AssertEqual("", Result["detail"])
	}
	Registry := Map("current", 7, "oldest", 4)
	AssertEqual("[_meta] schema_version is not a positive integer",
		ConfigMigrateVersionRefusalDetail("invalid", 0, Registry))
	AssertEqual("no migration path from schema v2: the oldest this build migrates is v4",
		ConfigMigrateVersionRefusalDetail("unsupported", 2, Registry))
	_RCA_Refuses(() => ConfigMigrateVersionRefusalDetail("current", 2, Registry), "'current' is not a version refusal")
}
Test("config migrate refusals: the log says what was checked and kept (config-migrate-refusal-log)", _MRF_Lines)





; ==============================
; ==============================
; ======= 3/ Publication =======
; ==============================
; ==============================

_MRF_StageIsHeldAndNumbered() {
	global _ParseTomlCache
	_MRF_With(_MRF_SOURCE, Body)
	Body(Path, Dir, Seams) {
		Stages := [], Readers := 0, Writers := 0
		Observe(Tag, Message, Args*) {
			Text := Format(Message, Args*)
			if !RegExMatch(Text, "^Verified durable migration stage '(.+-migration-(\d+)\.stage)' for '(.+)' before", &Named)
				return
			AssertEqual(Path, Named[3])
			Stages.Push(Integer(Named[2]))
			; Diagnostics may read the retained candidate, and nothing may change it.
			try Reader := FileOpen(Named[1], "r"), Readers += 1, Reader.Close()
			try Writer := FileOpen(Named[1], "rw"), Writers += 1, Writer.Close()
		}
		Seams.Stub(LoggerInfo, Observe)
		_ParseTomlCache[Path] := Map("a", Map("old", 1))
		AssertEqual("", _ConfigMigratePublish(Path, "[a]`nnew = 1`n", _MRF_SOURCE))
		AssertEqual("[a]`nnew = 1`n", FSReadUtf8Exact(Path))
		AssertFalse(_ParseTomlCache.Has(Path), "no reader is served the settings of the old file")
		AssertEqual("", _ConfigMigratePublish(Path, _MRF_SOURCE, "[a]`nnew = 1`n"))
		AssertEqual(2, Stages.Length)
		AssertEqual(Stages[1] + 1, Stages[2], "each publication numbers its own stage")
		AssertEqual(2, Readers, "the verified stage can be read")
		AssertEqual(0, Writers, "the verified stage cannot be changed")
	}
}
Test("config migrate publication: a verified stage is readable, frozen and its own (config-migrate-publish-stage)",
	_MRF_StageIsHeldAndNumbered)

_MRF_PublicationRefusals() {
	_MRF_With(_MRF_SOURCE, Body)
	Body(Path, Dir, Seams) {
		New := "[a]`nnew = 1`n"
		Preflight := "owned native publication was refused: owned text publication preflight refused"
		Publish := () => _ConfigMigratePublish(Path, New, _MRF_SOURCE)
		Seams.Stub(FSResolveAbsolutePath, _TXM_Thrower("no such drive"))
		AssertEqual("the native target could not be captured: no such drive", Publish())
		Seams.Restore()
		for Readback in ["[a]`nnew = 2`n", false] {
			; Only the stage reads back wrong: the target still holds the exact source.
			Reads := 0, Wrong := Readback
			Read(Args*) => ++Reads == 1 ? Wrong : Func.Prototype.Call.Call(_FSReadUtf8ExactHandle, Args*)
			Seams.Stub(_FSReadUtf8ExactHandle, Read)
			AssertEqual(Preflight, Publish(), "a stage that does not hold the candidate is not published")
			Seams.Restore()
			AssertEqual(_MRF_SOURCE, FSReadUtf8Exact(Path))
		}
		AssertEqual("the actual migration owner lost registry/lease admission before staging",
			_ConfigMigratePublish(Path, New, _MRF_SOURCE, () => 0))
		Seams.Stub(_FSFlushOwnedText, (Handle, Phase) => Phase == "published" ? 0 : 1)
		AssertEqual("the native stage was renamed but durable completion was not acknowledged: "
			. "published, but published text flush was not acknowledged", Publish())
		AssertEqual(New, FSReadUtf8Exact(Path), "the rename did happen")
	}
}
Test("config migrate publication: a refused publication says how far it went (config-migrate-publish-refused)",
	_MRF_PublicationRefusals)
