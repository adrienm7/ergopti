; tests/unit/settings/engine/migration/journal_edges/test_migrate_boot_edges.ahk

; ==============================================================================
; MODULE: Config Boot Owner Edges
; DESCRIPTION:
; What the boot owner of config.toml answers and admits: its read receipts,
; settlements, guards and cold recovery.
; ==============================================================================

#Requires AutoHotkey v2.0

; A current-version file holding one setting.
_MJM_Current(Extra := "") {
	return "[_meta]`nschema_version = " . ConfigMigrateCurrentVersion() . "`n[llm]`nenabled = true`n" . Extra
}

; Runs Body(Path, Dir) on a private config.toml holding Source (none when "absent").
_MJM_With(Source, Body) {
	Dir := _CMG_NewDir(), Path := Dir . "\config.toml"
	try {
		if Source != "absent"
			AssertTrue(FSWriteDurable(Path, Source))
		Body(Path, Dir)
	} finally _CMJ_Cleanup(Dir, Path)
}

; As _MJM_With, with a real terminal bundle over the file and a locator beside it.
; Booted runs the genuine boot first: a boot cannot run under a held bundle.
_MJM_Owned(Source, Body, Booted := true) {
	_MJM_With(Source, Owned)
	Owned(Path, Dir) {
		Locator := Dir . "\paths.toml"
		if Booted
			AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		Bundle := _ConfigWriteTerminalTryAcquire([Path, Locator])
		AssertTrue(Bundle is Object)
		try Body(Path, Locator, Bundle)
		finally _ConfigWriteTerminalRelease(Bundle)
	}
}

; Every line the logger emits while Body runs; OnLine sees each first.
_MJM_Log(Body, OnLine := 0) {
	Lines := []
	Sink(Line) {
		Lines.Push(Line)
		if OnLine
			OnLine.Call(Line)
	}
	LoggerSetTestSink(Sink)
	try Body()
	finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}





; ===============================
; ===============================
; ======= 1/ Boot answers =======
; ===============================
; ===============================

_MJM_EveryRequestNameIsAdmitted() {
	for Request in ["boot", "prepare", "prepare_owned", "settle_owned", "capture_read", "capture_write",
		"capture_noop", "capture_reconcile_noop", "capture_transition", "capture_recovery", "known",
		"check_write", "consume_read_failure", "read_only_status", "close_boot_reads"]
		AssertEqual(0, ConfigMigrateBoot("", Request), Request)
	AssertThrows(() => ConfigMigrateBoot("", "forget"))
}
Test("config boot: every journal request is admitted by name (config-boot-requests)",
	_MJM_EveryRequestNameIsAdmitted)

_MJM_PreparationAnswers() {
	_MJM_With(_MJM_Current(), Good)
	Good(Path, Dir) {
		Result := ConfigSchemaPrepareSource(Path)
		AssertEqual("current", Result["status"])
		AssertEqual(1, Result["read_only"])
	}
	_MJM_With("[open`n", Bad)
	Bad(Path, Dir) {
		AssertEqual(0, ConfigSchemaPrepareSource(Path), "a file that cannot be classified is refused")
	}
}
Test("config boot: preparation is read-only and refuses a broken file (config-boot-prepare)",
	_MJM_PreparationAnswers)

_MJM_ChangedRegistryIsRefusedAtConstruction() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		Step := ConfigMigrateShippedRegistry()["steps"][1]
		Reason := Step["reason"]
		Step["reason"] := Reason . " changed"
		try AssertEqual(0, ConfigSchemaPrepareSource(Path))
		finally Step["reason"] := Reason
		AssertContains(TOML_WriteRefusal(Path), "differs from its native source")
	}
}
Test("config boot: a registry unlike its file is refused with that cause (config-boot-registry)",
	_MJM_ChangedRegistryIsRefusedAtConstruction)

_MJM_BootBackupIsDated() {
	Old := "[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n[llm]`nenabled = true`n"
	_MJM_With(Old, Body)
	Body(Path, Dir) {
		Result := ConfigMigrateBoot(Path)
		AssertEqual("migrated", Result["status"], Result["detail"])
		AssertTrue(RegExMatch(Result["backup"], "\\config\.pre-v\d+-\d{8}-\d{6}\.toml$"), Result["backup"])
	}
}
Test("config boot: the migration backup carries its date (config-boot-backup-name)", _MJM_BootBackupIsDated)

_MJM_RaisedMigrationKeepsItsCause() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		_ConfigMigrateRecordScan.DefineProp("Call", {Call: (*) => Raise()})
		try Result := ConfigMigrateBoot(Path)
		finally _ConfigMigrateRecordScan.DeleteProp("Call")
		AssertEqual("failed", Result["status"])
		AssertEqual(1, Result["read_only"])
	}
	Raise() {
		throw Error("scan broke")
	}
}
Test("config boot: a migration that raises leaves the file read-only (config-boot-raised)",
	_MJM_RaisedMigrationKeepsItsCause)

_MJM_UncaughtMigrationFailureIsReported() {
	_MJM_With("[_meta]`nschema_version = " . ConfigMigrateShippedRegistry()["oldest"] . "`n", Body)
	Body(Path, Dir) {
		Raise(*) {
			throw Error("planner broke")
		}
		ConfigMigratePlan.DefineProp("Call", {Call: Raise})
		try Result := ConfigMigrateBoot(Path)
		finally ConfigMigratePlan.DeleteProp("Call")
		AssertEqual("failed", Result["status"])
		AssertEqual("||", Result["from"] . "|" . Result["to"] . "|" . Result["backup"])
		AssertEqual("the config migration raised: planner broke", Result["detail"],
			"the cause is kept, not replaced by the handoff message")
	}
}
Test("config boot: an unexpected failure answers with its cause and no versions (config-boot-uncaught)",
	_MJM_UncaughtMigrationFailureIsReported)

_MJM_FileLostAfterTheMigrationIsNotReady() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		Drop(Line) {
			if InStr(Line, "nothing to migrate") && FileExist(Path)
				FileDelete(Path)
		}
		Result := 0
		Boot() => Result := ConfigMigrateBoot(Path)
		_MJM_Log(Boot, Drop)
		AssertEqual("failed", Result["status"], "a file that vanished is not ready for writes")
		AssertContains(Result["detail"], "lost its exact boot source")
		AssertFalse(ConfigSchemaCanPrepareWrite(Path))
	}
}
Test("config boot: a file lost after the migration is not declared ready (config-boot-handoff)",
	_MJM_FileLostAfterTheMigrationIsNotReady)

_MJM_RefusedVariantStaysReadable() {
	_MJM_With("[layout]`n" . _MJM_VariantOp()["key"] . " = 5`n", Body)
	Body(Path, Dir) {
		AssertThrows(() => ConfigMigrateBoot(Path))
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_read"), "Call"),
			"the refused file can still be read for this session")
		AssertFalse(ConfigSchemaCanPrepareWrite(Path))
	}
}
Test("config boot: a refused variant file stays readable (config-boot-variant-read)",
	_MJM_RefusedVariantStaysReadable)





; ================================
; ================================
; ======= 2/ Read receipts =======
; ================================
; ================================

_MJM_BootReadStretchServesSnapshots() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		global ConfigMigrateRegistryDeepCompares
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		ConfigMigrateBootReadsOpen()
		try {
			ConfigMigrateBoot(Path, "capture_read")
			Before := ConfigMigrateRegistryDeepCompares
			ConfigMigrateBoot(Path, "capture_read")
			AssertEqual(Before, ConfigMigrateRegistryDeepCompares, "one comparison serves the boot's reads")
		} finally ConfigMigrateBootReadsClose(Path)
		ConfigMigrateDeepCompareOwnersTake()
		ConfigMigrateBoot(Path, "capture_read")
		for Owner in ConfigMigrateDeepCompareOwnersTake()
			AssertEqual(1, InStr(Owner, "capture_read:"), "the owner is the request then the caller: " . Owner)
	}
}
Test("config boot: the read stretch compares once and names who compared (config-boot-read-stretch)",
	_MJM_BootReadStretchServesSnapshots)

_MJM_LockedFileLeavesOneExactReceipt() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		Lock := FileOpen(Path, "r-rwd")
		try {
			AssertEqual(0, ConfigMigrateBoot(Path, "capture_noop"))
			AssertEqual(0, ConfigMigrateBoot(Path, "consume_read_failure"), "only a read request leaves a receipt")
			AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"))
			AssertEqual(0, ConfigMigrateBoot(StrUpper(Path), "consume_read_failure"), "the receipt names its exact path")
			AssertEqual(0, ConfigMigrateBoot(Path, "capture_read"))
			AssertEqual(2, ConfigMigrateBoot(Path, "consume_read_failure"), "a present file that could not be read")
			AssertEqual(0, ConfigMigrateBoot(Path, "consume_read_failure"), "a receipt is consumed once")
		} finally Lock.Close()
	}
}
Test("config boot: a locked config.toml is reported once, for the path read (config-boot-read-receipt)",
	_MJM_LockedFileLeavesOneExactReceipt)





; ================================
; ================================
; ======= 3/ Owned sources =======
; ================================
; ================================

_MJM_OwnedSourceSettles() {
	_MJM_Owned(_MJM_Current(), Body)
	Body(Path, Locator, Bundle) {
		for Bounds in [0, Map("present", 1, "hash", CryptoSha256(_MJM_Current()))] {
			Answer := ConfigMigrateBoot(Path, "prepare_owned", , Bundle)
			AssertEqual("current", Answer["status"])
			AssertFalse(ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "sideways", Bounds))
			AssertFalse(ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "new", Bounds), "nothing new was staged")
			AssertEqual(1, ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "old", Bounds))
		}
		AssertTrue(ConfigSchemaPrepareOwnedSource(Path, Bundle))
		AssertFalse(ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "old",
			Map("present", 1, "hash", CryptoSha256("other"))), "bytes outside the journal's hash")
	}
}
Test("config boot: an owned source settles back only to the image it recorded (config-boot-settle)",
	_MJM_OwnedSourceSettles)

_MJM_SettleRefusesMalformedRequests() {
	_MJM_Owned(_MJM_Current(), Body)
	Body(Path, Locator, Bundle) {
		Owned := Map("locator", Locator, "side", "old")
		Owned.extra := 1
		AssertEqual(0, ConfigMigrateBoot(Path, "settle_owned", Owned, Bundle), "a decorated request")
		for Candidate in [Map("locator", Locator, "side", "old", "more", 1),
			Map("locator", Locator, "side", "old", "expected_present", 1, "more", 1),
			Map("locator", Locator, "side", "old", "expected_hash", "-", "more", 1), ["locator", "side"]]
			AssertEqual(0, ConfigMigrateBoot(Path, "settle_owned", Candidate, Bundle))
	}
}
Test("config boot: a settlement request of another shape is refused (config-boot-settle-shape)",
	_MJM_SettleRefusesMalformedRequests)

_MJM_UnmanagedRefusedFileDoesNotSettle() {
	_MJM_Owned(_MJM_Current(), Body, false)
	Body(Path, Locator, Bundle) {
		AssertEqual(1, ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "old"), "an unmanaged file is a no-op")
		TOML_RefuseWrites(Path, "fixture refusal")
		AssertFalse(ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "old"))
	}
}
Test("config boot: a refused file is never settled, even unmanaged (config-boot-settle-unmanaged)",
	_MJM_UnmanagedRefusedFileDoesNotSettle)

_MJM_EarlierOwnerCannotBeSettledByAnother() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		Locator := Dir . "\paths.toml"
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		First := _ConfigWriteTerminalTryAcquire([Path, Locator])
		try AssertTrue(ConfigSchemaPrepareOwnedSource(Path, First))
		finally _ConfigWriteTerminalRelease(First)
		Second := _ConfigWriteTerminalTryAcquire([Path, Locator])
		try {
			AssertFalse(ConfigSchemaSettleOwnedSource(Path, Locator, Second, "old"),
				"the image another owner recorded is not this one's to restore")
			AssertFalse(ConfigSchemaPrepareOwnedSource(Path, Second))
		} finally _ConfigWriteTerminalRelease(Second)
	}
}
Test("config boot: a later owner cannot settle an earlier owner's source (config-boot-foreign-owner)",
	_MJM_EarlierOwnerCannotBeSettledByAnother)

_MJM_RefusedRowIsNeverReowned() {
	_MJM_Owned("[_meta]`nschema_version = 99999`n", Body, false)
	Body(Path, Locator, Bundle) {
		AssertEqual("newer", ConfigMigrateBoot(Path)["status"])
		AssertTrue(FSWriteDurable(Path, _MJM_Current()))
		Refusals := _TOML_WriteRefusals()
		Refusals.Delete(_TOML_WriteRefusalKey(Path))
		AssertFalse(ConfigSchemaPrepareOwnedSource(Path, Bundle), "the session's refusal is kept")
	}
}
Test("config boot: a refused file is not owned again in the same session (config-boot-refused-row)",
	_MJM_RefusedRowIsNeverReowned)

_MJM_OwnedNoopAndTransitionGuards() {
	_MJM_Owned(_MJM_Current(), Body)
	Body(Path, Locator, Bundle) {
		Source := _MJM_Current(), Next := _MJM_Current("extra = 1`n")
		AssertTrue(ConfigSchemaPrepareOwnedSource(Path, Bundle))
		Noop := ConfigMigrateBoot(Path, "capture_noop")
		AssertTrue(Noop.Call(Source, 1), "the owned source acknowledges its own image")
		AssertFalse(Noop.Call(Next, 1))
		for Candidate in [Map("present", 1, "content", Next, "more", 1), Map("present", 2, "content", Next),
			Map("present", 1, "content", 5), Map("present", 0, "content", Next), Map("present", 1, "more", 1),
			Map("present", 1, "content", "[_meta]`nschema_version = 99999`n")]
			AssertEqual(0, ConfigMigrateBoot(Path, "capture_transition", Candidate, Bundle))
		Guard := ConfigMigrateBoot(Path, "capture_transition", Map("present", 1, "content", Next), Bundle)
		AssertTrue(Guard.Call(Source, 1, Next, 1))
		AssertTrue(Guard.Call(Next, 1, Source, 1))
		AssertFalse(Guard.Call(Source . "x", 1, Next, 1))
		AssertFalse(Guard.Call(Source, 1, Next . "x", 1))
		Removal := ConfigMigrateBoot(Path, "capture_transition", Map("present", 0, "content", ""), Bundle)
		AssertTrue(Removal.Call(Source, 1, "", 0))
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_transition", Map("present", 1, "content", Next), Bundle), "Call"))
		AssertTrue(FSWriteDurable(Path, Next))
		AssertEqual(1, ConfigSchemaSettleOwnedSource(Path, Locator, Bundle, "new"), "the staged image settles as new")
		AssertTrue(FSUtf8ExactMatches(Path, Next))
	}
}
Test("config boot: owned guards admit exactly the old and planned images (config-boot-owned-guards)",
	_MJM_OwnedNoopAndTransitionGuards)

_MJM_NoopNeedsItsAdmission() {
	_MJM_With("absent", Body)
	Body(Path, Dir) {
		AssertEqual(0, ConfigSchemaAcknowledgeNoop(Path, 0))
		Seen := []
		Admit(Source, Present) {
			Seen.Push(Present . "|" . Source)
			return 1
		}
		AssertTrue(ConfigSchemaAcknowledgeNoop(Path, Admit))
		AssertEqual("0|", Seen[1], "an absent file is an empty image")
	}
}
Test("config boot: a no-op is acknowledged only through its admission (config-boot-noop)",
	_MJM_NoopNeedsItsAdmission)





; ================================
; ================================
; ======= 4/ Cold recovery =======
; ================================
; ================================

_MJM_ColdRecoveryOfAnUnseenFile() {
	_MJM_Owned(_MJM_Current(), Body, false)
	Body(Path, Locator, Bundle) {
		Source := _MJM_Current(), Next := _MJM_Current("extra = 1`n")
		AssertEqual("prepared", ConfigTransitionPrepare(Locator, [ConfigTransitionPresentTarget(Path, Next)],
			ConfigTransitionProductionPort())["kind"])
		Guard := ConfigMigrateBoot(Path, "capture_recovery", Locator, Bundle)
		AssertTrue(HasMethod(Guard, "Call"), "a file first seen during recovery is admitted")
		AssertTrue(Guard.Call(Source, 1, Source, 1))
		AssertTrue(Guard.Call(Source, 1, Next, 1))
		AssertFalse(Guard.Call("foreign", 1, Source, 1))
		AssertFalse(Guard.Call(Source, 1, "foreign", 1))
		AssertEqual("ok/recovered_old", _MJM_Why(ConfigTransitionRecoverOwned(Locator, Bundle)))
		AssertTrue(_ConfigWriteTerminalRelease(Bundle))
		AssertEqual("current", ConfigSchemaPrepareSource(Path)["status"], "boot prepares once after recovery")
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		AssertTrue(FSUtf8ExactMatches(Path, Source))
	}
}
_MJM_Why(Result) {
	return Result["status"] . "/" . Result["kind"]
}
Test("config boot: an unfinished save of an unseen config.toml is rolled back (config-boot-cold-recovery)",
	_MJM_ColdRecoveryOfAnUnseenFile)

_MJM_OwnedFileStillAdmitsRecovery() {
	_MJM_Owned(_MJM_Current(), Body)
	Body(Path, Locator, Bundle) {
		AssertTrue(ConfigSchemaPrepareOwnedSource(Path, Bundle))
		AssertEqual("prepared", ConfigTransitionPrepare(Locator,
			[ConfigTransitionPresentTarget(Path, _MJM_Current("extra = 1`n"))], ConfigTransitionProductionPort())["kind"])
		AssertTrue(HasMethod(ConfigMigrateBoot(Path, "capture_recovery", Locator, Bundle), "Call"),
			"a file already owned can still be recovered")
		AssertTrue(FSWriteDurable(Path, _MJM_Current("foreign = 1`n")))
		AssertEqual(0, ConfigMigrateBoot(Path, "capture_recovery", Locator, Bundle),
			"bytes that are neither the old nor the new image are not recovered over")
	}
}
Test("config boot: an owned file admits recovery only over its own images (config-boot-owned-recovery)",
	_MJM_OwnedFileStillAdmitsRecovery)

_MJM_FailedPermissionCheckIsARefusal() {
	_MJM_With(_MJM_Current(), Body)
	Body(Path, Dir) {
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		Raise(*) {
			throw Error("counter broke")
		}
		PerfCount.DefineProp("Call", {Call: Raise})
		try Answer := ConfigSchemaCanPrepareWrite(Path)
		finally PerfCount.DeleteProp("Call")
		AssertEqual(0, Answer, "a check that cannot run never grants a write")
	}
}
Test("config boot: a permission check that raises answers no (config-boot-check-raise)",
	_MJM_FailedPermissionCheckIsARefusal)

_MJM_RefusedFileAdmitsNoRecovery() {
	_MJM_Owned(_MJM_Current(), Body)
	Body(Path, Locator, Bundle) {
		AssertEqual("prepared", ConfigTransitionPrepare(Locator,
			[ConfigTransitionPresentTarget(Path, _MJM_Current("extra = 1`n"))], ConfigTransitionProductionPort())["kind"])
		TOML_RefuseWrites(Path, "fixture refusal")
		AssertEqual(0, ConfigMigrateBoot(Path, "capture_recovery", Locator, Bundle))
	}
}
Test("config boot: a refused file admits no recovery (config-boot-refused-recovery)",
	_MJM_RefusedFileAdmitsNoRecovery)
