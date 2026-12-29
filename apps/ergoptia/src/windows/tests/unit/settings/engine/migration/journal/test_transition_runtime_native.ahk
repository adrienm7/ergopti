; tests/unit/settings/engine/migration/journal/test_transition_runtime_native.ahk

; ==============================================================================
; MODULE: Configuration Transition Runtime On Disk
; DESCRIPTION:
; What the public transition entries do with real files when their native port
; is renewed half way, when a step fails after files were written, and when the
; settings schema changes between two steps of a recovery.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Renewed port =======
; ===============================
; ===============================

; Retires the session's native port, so that whoever kept it is refused.
_TRO_Retire(*) {
	AssertEqual(1, ConfigTransitionProductionPort(ConfigTransitionProductionPort(), "retire"))
}

; Runs Body() with Owner retiring the native port once, at its first call.
_TRO_RetiringAt(Owner, Body) {
	Retired := { count: 0 }
	Answer(This, Args*) {
		Owner.DeleteProp("Call")
		Retired.count += 1
		_TRO_Retire()
		return Owner(Args*)
	}
	Owner.DefineProp("Call", { Call: Answer })
	try Result := Body()
	finally Owner.DeleteProp("Call")
	AssertEqual(1, Retired.count, "the port was retired half way")
	return Result
}

_TRO_EachEntryAsksForAFreshPort() {
	_TRS_InFolder(Body)
	Body(Fix) {
		_ConfigWriteTerminalRelease(Fix.bundle)
		Acquire(Paths) {
			_TRO_Retire()
			return _ConfigWriteTerminalTryAcquire(Paths)
		}
		Acquired := ConfigTransitionAcquireLifecycleBundle(Fix.locator, [Fix.first, Fix.second, Fix.other], ,
			Acquire, (*) => 1)
		AssertEqual("ok/bundle_acquired", _TRS_Why(Acquired))
		Fix.bundle := Acquired["bundle"]
		_TRS_Commit(Fix, Fix.first)
		AssertEqual("ok/recovered_old", _TRS_Why(ConfigTransitionRollbackOwned(Fix.locator, Fix.bundle, ,
			(Point) => Point == "phase:rollback_applying" ? _TRO_Retire() : 0)))
		AssertEqual("old first", FSReadUtf8Exact(Fix.first))
		AssertEqual("ok/prepared", _TRS_Why(ConfigTransitionPrepare(Fix.locator,
			[ConfigTransitionPresentTarget(Fix.first, "never applied")], ConfigTransitionProductionPort())))
		_ConfigWriteTerminalRelease(Fix.bundle)
		AssertEqual("ok/recovered_old", _TRS_Why(_TRO_RetiringAt(_ConfigWriteTerminalTryAcquire,
			() => ConfigTransitionRecoverAtBoot(Fix.locator))))
		AssertEqual("old first", FSReadUtf8Exact(Fix.first))
		AssertEqual(1, ConfigTransitionRecoverAtBootOrThrow(Fix.locator), "nothing is left to recover")
	}
}
Test("transition on disk: a native port renewed half way changes no answer (transition-disk-renewed)",
	_TRO_EachEntryAsksForAFreshPort)





; =================================
; =================================
; ======= 2/ Failed commits =======
; =================================
; =================================

_TRO_AFailedCommitGoesBack() {
	_TRS_InFolder(Body)
	Body(Fix) {
		Commit(Path, Expected := 0) => ConfigTransitionCommitOwned(Fix.locator,
			[ConfigTransitionPresentTarget(Path, "new content", Expected)], Fix.bundle)
		Settled(Result, Primary, Rollback) {
			AssertEqual(Primary . " then " . Rollback, _TRS_Why(Result) . " then " . _TRS_Why(Result["rollback"]))
			AssertFalse(Result.Has("barrier_retained"), "the old files are back: " . Primary)
			AssertEqual("old first", FSReadUtf8Exact(Fix.first))
		}
		Settled(Commit(Fix.first, ConfigTransitionExpectedOld(1, "someone else's")),
			"retry/expected_old_conflict", "ok/absent")
		Failed := (*) => _ConfigTransitionResult("fatal", "verification_failed")
		Settled(_TRS_While(_ConfigTransitionVerifySide, _TRO_OnlySide.Bind("new", Failed), () => Commit(Fix.first)),
			"fatal/verification_failed", "ok/recovered_old")
	}
}
Test("transition on disk: a commit that fails gives the old files back (transition-disk-commit-fails)",
	_TRO_AFailedCommitGoesBack)

; Fails the verification of one side and really verifies the other.
_TRO_OnlySide(Side, Failed, This, Record, Port, Asked) {
	return Asked == Side ? Failed() : _TRS_Real(This, Record, Port, Asked)
}

_TRO_AJournalWrittenBesideARefusalIsRecovered() {
	_TGP_Over(Body)
	Body(Rig) {
		Beside(This, Args*) {
			AssertEqual("ok/prepared", _TRS_Why(ConfigTransitionPrepare(Rig.locator,
				[ConfigTransitionPresentTarget(Rig.locator, "never applied")], ConfigTransitionProductionPort())))
			return false
		}
		Result := _TRS_While(ConfigSchemaPrepareOwnedSource, Beside, () => ConfigTransitionCommitOwned(Rig.locator,
			[ConfigTransitionPresentTarget(Rig.path, Rig.planned)], Rig.bundle))
		AssertEqual("retry/source_schema_admission_refused", _TRS_Why(Result))
		AssertEqual("ok/recovered_old", _TRS_Why(Result["rollback"]))
		AssertFalse(FileExist(ConfigTransitionWalPath(Rig.locator)))
	}
}
Test("transition on disk: a journal found after a refusal is recovered (transition-disk-beside)",
	_TRO_AJournalWrittenBesideARefusalIsRecovered)





; =====================================
; =====================================
; ======= 3/ Schema of settings =======
; =====================================
; =====================================

; Runs Body() with the shipped registry changed by the first call of Owner.
_TRO_ChangedAt(Owner, Body) {
	Registry := ConfigMigrateShippedRegistry(), Version := Registry["current"]
	Change(This, Args*) {
		Registry["current"] := Version + 1
		return _TRS_Real(This, Args*)
	}
	try return _TRS_While(Owner, Change, Body)
	finally Registry["current"] := Version
}

_TRO_AChangedSchemaStopsTheRecovery() {
	global _ConfigTransitionRetainedBarrier
	Prior := _ConfigTransitionRetainedBarrier
	_TGP_Over(Body)
	Body(Rig) {
		Wal := ConfigTransitionWalPath(Rig.locator)
		AssertEqual("ok/committed_new", _TRS_Why(ConfigTransitionCommitOwned(Rig.locator,
			[ConfigTransitionPresentTarget(Rig.path, Rig.planned)], Rig.bundle)))
		Journal := FSReadUtf8Exact(Wal)
		Result := _TRO_ChangedAt(_ConfigTransitionPublishWalReplace,
			() => ConfigTransitionRollbackOwned(Rig.locator, Rig.bundle))
		AssertEqual("retry/hash_refused", _TRS_Why(Result), "the demotion itself is refused")
		AssertEqual(Journal, FSReadUtf8Exact(Wal), "a journal is demoted only by the guarded port")
		Result := _TRO_ChangedAt(_ConfigTransitionCleanup, () => ConfigTransitionRecoverOwned(Rig.locator, Rig.bundle))
		AssertEqual("retry", Result["status"])
		AssertEqual(Journal, FSReadUtf8Exact(Wal), "a journal is removed only by the guarded port")
		Points := []
		AssertEqual("ok/recovered_new", _TRS_Why(ConfigTransitionRecoverOwned(Rig.locator, Rig.bundle, ,
			(Point) => Points.Push(Point))))
		AssertEqual("noop:new:1", Points[1], "the file already in place is acknowledged, not trusted")
		AssertEqual(Rig.planned, FSReadUtf8Exact(Rig.path))
	}
	_ConfigTransitionRetainedBarrier := Prior
}
Test("transition on disk: a schema changed during a recovery keeps the journal (transition-disk-schema)",
	_TRO_AChangedSchemaStopsTheRecovery)

_TRO_ARollbackWithoutAJournalStillSettles() {
	_TRS_InFolder(Body)
	Body(Fix) {
		Calls := [], Refuse := (This, Path, Args*) => (Calls.Push(Path), false)
		AssertEqual("retry/source_schema_settlement_refused", _TRS_Why(_TRS_While(ConfigSchemaSettleOwnedSource,
			Refuse, () => ConfigTransitionRollbackOwned(Fix.locator, Fix.bundle))))
		AssertEqual(1, Calls.Length, "the first refusal is enough")
		AssertEqual("ok/absent", _TRS_Why(_TRO_RetiringAt(ConfigTransitionWalPath,
			() => ConfigTransitionRollbackOwned(Fix.locator, Fix.bundle))))
	}
}
Test("transition on disk: a rollback without a journal still settles the files (transition-disk-absent)",
	_TRO_ARollbackWithoutAJournalStillSettles)
