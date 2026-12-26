; tests/unit/settings/engine/migration/journal_edges/test_transition_owner_edges.ahk

; ==============================================================================
; MODULE: Config Transition Owner Edges
; DESCRIPTION:
; What the transition runtime answers when it does not own a file or cannot
; trust one, and what its guarded native port lets reach config.toml.
; ==============================================================================

#Requires AutoHotkey v2.0

_MJO_Why(Result) {
	return Result["status"] . "/" . Result["kind"]
}

; Runs Body(Bundle) while a real terminal bundle owns Paths.
_MJO_Owning(Paths, Body) {
	Bundle := _ConfigWriteTerminalTryAcquire(Paths)
	AssertTrue(Bundle is Object)
	try Body(Bundle)
	finally _ConfigWriteTerminalRelease(Bundle)
}

; The journal fixture's four files.
_MJO_Paths() {
	return [_TJF_Locator(), _TJF_Path("rewrite"), _TJF_Path("born"), _TJF_Path("gone")]
}

; Runs Body(Fixture, Bundle, NewSource) over a booted config.toml and its locator.
_MJO_Native(Body) {
	Fixture := _ScopeOwnerFixture('[llm]`nenabled = true`n')
	NewSource := _CMJFixtureCurrentSource('[llm]`nenabled = false`n')
	Bundle := _ConfigWriteTerminalTryAcquire([Fixture.path, Fixture.options["locator"]])
	try {
		AssertTrue(Bundle is Object)
		Body(Fixture, Bundle, NewSource)
	} finally {
		Refusals := _TOML_WriteRefusals(), Key := _TOML_WriteRefusalKey(Fixture.path)
		if Refusals.Has(Key)
			Refusals.Delete(Key)
		if Bundle is Object {
			ConfigTransitionRollbackOwned(Fixture.options["locator"], Bundle)
			_ConfigWriteTerminalRelease(Bundle)
		}
		_ScopeOwnerCleanup(Fixture)
	}
}

; The guarded production port of one transition of config.toml.
_MJO_Guarded(Fixture, Bundle, NewSource) {
	return _ConfigTransitionGuardedProductionPort(Fixture.options["locator"], Bundle,
		[ConfigTransitionPresentTarget(Fixture.path, NewSource)])
}

; Runs Body() after the live shipped registry was changed in place.
_MJO_WithChangedRegistry(Body) {
	Step := ConfigMigrateShippedRegistry()["steps"][1]
	Reason := Step["reason"]
	Step["reason"] := Reason . " changed"
	try Body()
	finally Step["reason"] := Reason
}





; =================================
; =================================
; ======= 1/ Named refusals =======
; =================================
; =================================

_MJO_OwnerErrorsAreWorded() {
	Message := ""
	try ConfigTransitionProductionPort(, "known")
	catch as Err
		Message := Err.Message
	AssertContains(Message, "native transition port owner is unavailable")
	Message := ""
	try ConfigTransitionSelectBootConfigDir(Map("ConfigDirPath", "rel"), "C:\def")
	catch as Err
		Message := Err.Message
	AssertContains(Message, "selected explicit configuration directory is invalid")
}
Test("transition owner: a refused port request and folder say why (transition-owner-messages)",
	_MJO_OwnerErrorsAreWorded)

_MJO_CommitRefusalsAreTyped() {
	Port := _CTT_Port(_CTT_NewStore())
	AssertEqual("fatal/locator_owner_missing",
		_MJO_Why(ConfigTransitionRecoverOwned(_TJF_Locator(), "nobody", Port)))
	_MJO_Owning([_TJF_Locator()], Body)
	Body(Bundle) {
		AssertEqual("fatal/target_schema_invalid",
			_MJO_Why(ConfigTransitionCommitOwned(_TJF_Locator(), [Map()], Bundle, Port)))
		AssertEqual("fatal/target_owner_missing",
			_MJO_Why(ConfigTransitionCommitOwned(_TJF_Locator(), _TJF_Specs(), Bundle, Port)))
	}
}
Test("transition owner: a commit it does not own is refused by name (transition-owner-refusals)",
	_MJO_CommitRefusalsAreTyped)

_MJO_CustomPortNeverRecoversTheSettingsFile() {
	Store := _CTT_NewStore(), Settings := "D:\config\config.toml"
	_CTT_SetFile(Store, Settings, "old")
	AssertEqual("prepared", ConfigTransitionPrepare(_TJF_Locator(),
		[ConfigTransitionPresentTarget(Settings, "new")], _CTT_Port(Store))["kind"])
	_MJO_Owning([_TJF_Locator(), Settings], Body)
	Body(Bundle) {
		AssertEqual("fatal/guarded_custom_recovery_port_unqualified",
			_MJO_Why(ConfigTransitionRecoverOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))))
		AssertEqual("old", _CTT_GetFile(Store, Settings))
	}
}
Test("transition owner: a custom port never recovers config.toml (transition-owner-custom-recovery)",
	_MJO_CustomPortNeverRecoversTheSettingsFile)

_MJO_RollbackReportsABadJournal() {
	Store := _CTT_NewStore()
	_CTT_SetFile(Store, ConfigTransitionWalPath(_TJF_Locator()), "junk")
	_MJO_Owning([_TJF_Locator()], Body)
	Body(Bundle) {
		AssertEqual("quarantine/wal_malformed",
			_MJO_Why(ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))))
	}
}
Test("transition owner: a rollback over a bad journal answers its quarantine (transition-owner-rollback-journal)",
	_MJO_RollbackReportsABadJournal)





; ====================================
; ====================================
; ======= 2/ Owned transitions =======
; ====================================
; ====================================

_MJO_CustomPortCommitsThenRollsBack() {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	_MJO_Owning(_MJO_Paths(), Body)
	Body(Bundle) {
		AssertEqual("ok/committed_new",
			_MJO_Why(ConfigTransitionCommitOwned(_TJF_Locator(), _TJF_Specs(), Bundle, _CTT_Port(Store))))
		AssertEqual("new", _TJF_Side(Store))
		Points := []
		AssertEqual("ok/recovered_old", _MJO_Why(ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle,
			_CTT_Port(Store), (Point) => Points.Push(Point))))
		AssertEqual("old", _TJF_Side(Store))
		AssertEqual("phase:rollback_applying", Points.Length ? Points[1] : "",
			"the demotion is its own durable point, a crash there rolls back at boot")
	}
}
Test("transition owner: a custom port commit can be rolled back (transition-owner-custom-commit)",
	_MJO_CustomPortCommitsThenRollsBack)

_MJO_AcquisitionRestoresAnInterruptedRun() {
	Store := _TJF_Interrupted("target:new:2")
	Paths := _MJO_Paths()
	Paths.RemoveAt(1)
	Result := ConfigTransitionAcquireLifecycleBundle(_TJF_Locator(), Paths, _CTT_Port(Store), , (*) => 1)
	try {
		AssertEqual("ok/bundle_acquired", _MJO_Why(Result))
		AssertEqual("recovered_old", Result["recovery_kind"])
		AssertEqual("old", _TJF_Side(Store))
	} finally {
		if Result.Has("bundle")
			_ConfigWriteTerminalRelease(Result["bundle"])
	}
}
Test("transition owner: an interrupted run is restored while the bundle is acquired (transition-owner-acquire-old)",
	_MJO_AcquisitionRestoresAnInterruptedRun)

_MJO_RefusedSettingsBlockRecoveryAndRollback() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		Locator := Fixture.options["locator"]
		AssertEqual("ok/committed_new", _MJO_Why(ConfigTransitionCommitOwned(Locator,
			[ConfigTransitionPresentTarget(Fixture.path, NewSource)], Bundle)))
		TOML_RefuseWrites(Fixture.path, "owner fixture refusal")
		Recovered := ConfigTransitionRecoverOwned(Locator, Bundle)
		AssertEqual("retry/recovery_source_schema_refused", _MJO_Why(Recovered))
		AssertTrue(Recovered["detail"] != "")
		AssertEqual("retry/rollback_source_schema_refused",
			_MJO_Why(ConfigTransitionRollbackOwned(Locator, Bundle)))
		AssertTrue(FSUtf8ExactMatches(Fixture.path, NewSource), "a refused file keeps its bytes")
	}
}
Test("transition owner: a refused config.toml answers retry for recovery and rollback (transition-owner-refused-source)",
	_MJO_RefusedSettingsBlockRecoveryAndRollback)





; ======================================
; ======================================
; ======= 3/ Guarded native port =======
; ======================================
; ======================================

_MJO_EachGuardBudgetsTwoComparisons() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		global ConfigTransitionGuardCompareBudget
		Before := ConfigTransitionGuardCompareBudget["capture_transition"]
		_MJO_Guarded(Fixture, Bundle, NewSource)
		AssertEqual(Before + 2, ConfigTransitionGuardCompareBudget["capture_transition"],
			"one admission and one first check for the single guarded file")
	}
}
Test("transition port: a guarded file budgets its admission and first check (transition-port-budget)",
	_MJO_EachGuardBudgetsTwoComparisons)

_MJO_ChangedRegistryStopsEveryDurableEffect() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		Port := _MJO_Guarded(Fixture, Bundle, NewSource).port
		Stage := Fixture.directory . "\stage.tmp", Moved := Fixture.directory . "\moved.tmp"
		Born := Fixture.directory . "\born.tmp"
		AssertTrue(FSWriteDurable(Stage, "stage"))
		AssertEqual(Fixture.source, Port["read"].Call(Fixture.path))
		Changed() {
			AssertEqual(0, Port["move_create"].Call(Stage, Moved))
			AssertFalse(FileExist(Moved), "nothing is moved once the registry changed")
			AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		}
		_MJO_WithChangedRegistry(Changed)
		AssertEqual(Fixture.source, Port["read"].Call(Fixture.path))
		Refused() {
			AssertThrows(() => Port["write_create_durable"].Call(Born, "bytes"))
			AssertFalse(FileExist(Born), "nothing is written once the registry changed")
		}
		_MJO_WithChangedRegistry(Refused)
	}
}
Test("transition port: a registry changed after a read stops the next write (transition-port-registry)",
	_MJO_ChangedRegistryStopsEveryDurableEffect)

_MJO_EachDurableEffectComparesTwice() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		global ConfigMigrateRegistryDeepCompares
		Port := _MJO_Guarded(Fixture, Bundle, NewSource).port
		AssertEqual(Fixture.source, Port["read"].Call(Fixture.path))
		Before := ConfigMigrateRegistryDeepCompares
		AssertEqual(Fixture.source, Port["read"].Call(Fixture.path))
		AssertEqual(Before, ConfigMigrateRegistryDeepCompares, "a read reuses the standing proof")
		AssertEqual(1, Port["write_create_durable"].Call(Fixture.directory . "\born.tmp", "bytes"))
		AssertEqual(Before + 2, ConfigMigrateRegistryDeepCompares,
			"a write proves the registry again before and after the native call")
	}
}
Test("transition port: each write is proved before and after (transition-port-two-proofs)",
	_MJO_EachDurableEffectComparesTwice)

_MJO_OnlyAdmittedImagesReachTheSettingsFile() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		Native := _MJO_Guarded(Fixture, Bundle, NewSource)
		Port := Native.port, Stage := Fixture.directory . "\stage.tmp"
		Foreign := _CMJFixtureCurrentSource('[llm]`nenabled = true`n[private]`nforeign = 1`n')
		AssertTrue(FSWriteDurable(Stage, Foreign))
		AssertEqual(0, Port["move_replace"].Call(Stage, Fixture.path), "an unplanned image is never published")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		AssertEqual(0, Port["delete"].Call(Fixture.path), "a file the plan keeps is never deleted")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		AssertTrue(FSWriteDurable(Fixture.path, Foreign))
		AssertEqual(0, Native.noop.Call(Fixture.path, Foreign, 1), "a foreign image is not acknowledged as settled")
	}
}
Test("transition port: only the planned images of config.toml pass (transition-port-images)",
	_MJO_OnlyAdmittedImagesReachTheSettingsFile)





; ==================================
; ==================================
; ======= 4/ Recovery images =======
; ==================================
; ==================================

_MJO_WithdrawnOwnerGivesNoImages() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		Locator := Fixture.options["locator"]
		AssertEqual("prepared", ConfigTransitionPrepare(Locator,
			[ConfigTransitionPresentTarget(Fixture.path, NewSource)], ConfigTransitionProductionPort())["kind"])
		AssertTrue(_ConfigTransitionNativeRecoveryImages(Locator, Fixture.path, Bundle) is Object)
		_ConfigTransitionReadArtifact.DefineProp("Call", {Call: (*) => false})
		try Images := _ConfigTransitionNativeRecoveryImages(Locator, Fixture.path, Bundle)
		finally _ConfigTransitionReadArtifact.DeleteProp("Call")
		AssertEqual(0, Images, "a replaced reader cannot supply the images recovery trusts")
	}
}
Test("transition recovery: a replaced native reader yields no images (transition-recovery-owner)",
	_MJO_WithdrawnOwnerGivesNoImages)

_MJO_AnAbsentSideIsAnEmptyImage() {
	_MJO_Native(Body)
	Body(Fixture, Bundle, NewSource) {
		Born := Fixture.directory . "\born.toml", Locator := Fixture.options["locator"]
		_ConfigWriteTerminalRelease(Bundle)
		Own := _ConfigWriteTerminalTryAcquire([Born, Locator])
		try {
			AssertEqual("prepared", ConfigTransitionPrepare(Locator,
				[ConfigTransitionPresentTarget(Born, NewSource)], ConfigTransitionProductionPort())["kind"])
			Images := _ConfigTransitionNativeRecoveryImages(Locator, Born, Own)
			AssertTrue(Images is Object, "a file the transition creates can still be recovered")
			AssertEqual(0, Images.old.present)
			AssertEqual(NewSource, Images.new.source)
		} finally {
			ConfigTransitionRollbackOwned(Locator, Own)
			_ConfigWriteTerminalRelease(Own)
		}
	}
}
Test("transition recovery: a file the transition creates has an empty old image (transition-recovery-absent)",
	_MJO_AnAbsentSideIsAnEmptyImage)
