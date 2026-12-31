; tests/unit/settings/engine/migration/boot/test_boot_outcomes.ahk

; ==============================================================================
; MODULE: Config Boot Outcomes
; DESCRIPTION:
; How a boot ends for config.toml when it does not simply succeed: what it
; returns, what it logs, what stays on disk, and why later writes are refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

_MBO_VERSION_DETAIL() => "the original native source classification remains refused for this session"

; Runs Body(Path, Dir, Seams, Lines) with the logger captured.
_MBO_With(Source, Body) {
	_MJM_With(Source, Inner)
	Inner(Path, Dir) {
		Seams := _TXM_Seams(), Lines := []
		try {
			Seams.Logs(Lines)
			Body(Path, Dir, Seams, Lines)
		} finally {
			Seams.Restore(), _MBS_RegistryChanged(false)
		}
	}
}

; A refused boot answers with these six fields, refuses later writes for Refusal,
; keeps the file, and is not run again in this session.
_MBO_Refused(Path, Result, Source, Status, To, Detail, Refusal := Detail) {
	AssertEqual(6, Result.Count)
	AssertEqual(Status . "|1||" . To . "||" . Detail, Result["status"] . "|" . Result["read_only"] . "|"
		. Result["from"] . "|" . Result["to"] . "|" . Result["backup"] . "|" . Result["detail"])
	_MBO_Closed(Path, Refusal)
	AssertTrue(FSUtf8ExactMatches(Path, Source), "the file is left untouched")
}

_MBO_Closed(Path, Refusal) {
	AssertEqual(Refusal, TOML_WriteRefusal(Path))
	AssertEqual(0, ConfigMigrateBoot(Path, "check_write"), "no write is admitted")
	_RCA_Refuses(() => ConfigMigrateBoot(Path), "Configuration boot requires its exact prepared source")
	AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_read"), "Call"), "the file stays readable")
}

_MBO_RefusedSchemas() {
	Oldest := ConfigMigrateShippedRegistry()["oldest"]
	for Row in [["newer", 99999], ["invalid", '"x"'], ["unsupported", Oldest - 1]] {
		Status := Row[1], Source := "[_meta]`nschema_version = " . Row[2] . "`n"
		_MBO_With(Source, Body)
	}
	Body(Path, Dir, Seams, Lines) {
		_MBO_Refused(Path, ConfigMigrateBoot(Path), Source, Status, ConfigMigrateCurrentVersion(), _MBO_VERSION_DETAIL())
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "ERROR|ConfigMigrate|Config migration of '" . Path . "' refused (" . Status . "): ")
	}
}
Test("config boot outcomes: a newer, invalid or too old file is refused whole (boot-outcome-schema)",
	_MBO_RefusedSchemas)

; The refusal is still logged when its version cannot be read a second time.
_MBO_RefusalLoggedWithoutItsVersion() {
	Source := "[_meta]`nschema_version = 99999`n"
	_MBO_With(Source, Body)
	Body(Path, Dir, Seams, Lines) {
		ConfigMigrateBoot(Path, "prepare")
		Seams.Stub(ConfigMigrateClassify, _TXM_Thrower("no second reading"))
		_MBO_Refused(Path, ConfigMigrateBoot(Path), Source, "newer", ConfigMigrateCurrentVersion(), _MBO_VERSION_DETAIL())
		AssertEqual("ERROR|ConfigMigrate|Config migration of '" . Path . "' refused (newer): the prepared classification "
			. "could not be read again: no second reading. The file is left untouched and this session will not write it.",
			Lines[1])
	}
}
Test("config boot outcomes: a refusal is logged even if its version cannot be read again (boot-outcome-log)",
	_MBO_RefusalLoggedWithoutItsVersion)

_MBO_RegistryChangedBeforeTheBoot() {
	Source := "[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n"
	_MBO_With(Source, Body)
	Body(Path, Dir, Seams, Lines) {
		ConfigMigrateBoot(Path, "prepare")
		_MBS_RegistryChanged()
		Result := ConfigMigrateBoot(Path)
		_MBS_RegistryChanged(false)
		_MBO_Refused(Path, Result, Source, "failed", "", "the actual registry owner changed before native boot migration")
	}
}
Test("config boot outcomes: a registry changed before the boot migrates nothing (boot-outcome-registry)",
	_MBO_RegistryChangedBeforeTheBoot)

_MBO_MigrationThatRaises() {
	Source := "[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n"
	_MBO_With(Source, Body)
	Body(Path, Dir, Seams, Lines) {
		Seams.Stub(ConfigMigratePlan, _TXM_Thrower("planner broke"))
		Detail := "the config migration raised: planner broke"
		_MBO_Refused(Path, ConfigMigrateBoot(Path), Source, "failed", "", Detail)
		AssertEqual(1, Lines.Length)
		AssertEqual("ERROR|ConfigMigrate|Config migration of '" . Path . "' refused (failed): " . Detail
			. ". The file is left untouched and this session will not write it.", Lines[1])
	}
}
Test("config boot outcomes: a migration that raises is logged and refuses writes (boot-outcome-raised)",
	_MBO_MigrationThatRaises)





; ============================
; ============================
; ======= 2/ Lost Ends =======
; ============================
; ============================

; Boots Source while Change(Path) runs at the very end of a migration that worked.
_MBO_LostAtTheEnd(Name, Source, Refusal, Migrated, Change) {
	_MBO_With(Source, Body)
	Body(Path, Dir, Seams, Lines) {
		_MBS_Once(Seams, LoggerSuccess, 1, () => Change(Path))
		Result := ConfigMigrateBoot(Path)
		AssertEqual("failed", Result["status"], Name)
		AssertEqual(1, Result["read_only"], Name)
		AssertEqual("the completed native migration lost its exact boot source/registry handoff", Result["detail"], Name)
		AssertEqual(Migrated, Result["backup"] != "" && FSUtf8ExactMatches(Result["backup"], Source), Name . ": backup")
		_MBO_Closed(Path, Refusal)
	}
}

_MBO_LostEndsAreFailures() {
	Lost := "the native boot source lost configuration admission", Newer := "[_meta]`nschema_version = 99999`n"
	Oldest := "[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n"
	_MBO_LostAtTheEnd("a refusal recorded meanwhile", _MJM_Current(), "refused meanwhile", false,
		(Path) => TOML_RefuseWrites(Path, "refused meanwhile"))
	_MBO_LostAtTheEnd("a file deleted meanwhile", _MJM_Current(), Lost, false, (Path) => (FileDelete(Path), 0))
	_MBO_LostAtTheEnd("a newer file where none was", "absent", Lost, false, (Path) => FSWriteDurable(Path, Newer))
	_MBO_LostAtTheEnd("a migrated file replaced by a newer one", Oldest, Lost, true,
		(Path) => FSWriteDurable(Path, Newer))
}
Test("config boot outcomes: a file lost as the migration ends is a failure (boot-outcome-lost-end)",
	_MBO_LostEndsAreFailures)

; The boot judges the file it read, not the one the first look saw.
_MBO_LaterFileReplacesTheFirstLook() {
	_MJM_With("absent", Body)
	Body(Path, Dir) {
		AssertEqual("fresh-missing", ConfigMigrateBoot(Path, "prepare")["status"])
		AssertTrue(FSWriteDurable(Path, _MJM_Current()))
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_noop"), "Call"))
		FileDelete(Path)
		AssertEqual(0, ConfigMigrateBoot(Path, "capture_noop"), "the booted file is gone, not still to be created")
	}
}
Test("config boot outcomes: a file created before the boot replaces its absence (boot-outcome-created)",
	_MBO_LaterFileReplacesTheFirstLook)





; ==================================
; ==================================
; ======= 3/ Layout Variants =======
; ==================================
; ==================================

; A layout choice no build knows stops the boot. Writes are refused for that
; cause, unless the file was already refused for its schema.
_MBO_UnknownVariantStopsTheBoot() {
	Unknown := "Ergopti variant migration refused: current variant ownership is not a recognized exact choice"
	Occupied := "Ergopti variant migration refused: historical or occupied variant ownership remains unadmitted"
	_MBO_With("[_meta]`nschema_version = " . ConfigMigrateCurrentVersion() . "`n[layout]`n"
		. ConfigLeaf.ERGOPTI_VARIANT . " = 5`n", Current)
	Current(Path, Dir, Seams, Lines) {
		_RCA_Refuses(() => ConfigMigrateBoot(Path), Unknown)
		_MBO_Closed(Path, Unknown)
	}
	_MBO_With("[_meta]`nschema_version = 99999`n[layout]`n" . _CMG_VariantOperation()["key"] . " = true`n", Newer)
	Newer(Path, Dir, Seams, Lines) {
		_RCA_Refuses(() => ConfigMigrateBoot(Path), Occupied)
		_MBO_Closed(Path, _MBO_VERSION_DETAIL())
	}
}
Test("config boot outcomes: an unknown layout variant stops the boot and names its cause (boot-outcome-variant)",
	_MBO_UnknownVariantStopsTheBoot)
