; tests/unit/settings/engine/migration/journal/test_transition_runtime_custom_port.ahk

; ==============================================================================
; MODULE: Configuration Transition Runtime Over A Custom Port
; DESCRIPTION:
; What each public entry of the transition runtime answers over an in-memory
; port: which files end on which side, which owner is kept or given back, and
; the exact status, kind, detail and record of every refusal.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

_TRC_Why(Result) {
	return Result["status"] . "/" . Result["kind"]
}

; Status, kind and detail of one refusal.
_TRC_Told(Result) {
	return _TRC_Why(Result) . "/" . Result["detail"]
}

_TRC_TxId(Result) {
	return Result["record"] is Map ? Result["record"]["tx_id"] : "no record"
}

; The four files of the shared journal fixture, whose locator is also a target.
_TRC_Targets() {
	return [_TJF_Path("rewrite"), _TJF_Path("born"), _TJF_Path("gone"), _TJF_Locator()]
}

; Runs Body(Bundle) while a terminal bundle owns Paths, then forgets it.
_TRC_Owning(Paths, Body) {
	global _ConfigTransitionRetainedBarrier
	Prior := _ConfigTransitionRetainedBarrier
	Bundle := _ConfigWriteTerminalTryAcquire(Paths)
	AssertTrue(Bundle is Object)
	try Body(Bundle)
	finally {
		_ConfigTransitionRetainedBarrier := Prior
		_ConfigWriteTerminalRelease(Bundle)
	}
}

; A committed journal whose first target was then changed by someone else.
_TRC_Conflicted() {
	Store := _TJF_Interrupted("phase:committed_new")
	_CTT_SetFile(Store, _TJF_Path("rewrite"), "foreign")
	return Store
}

; A store whose files are still old and which has no journal.
_TRC_Fresh() {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	return Store
}





; ================================
; ================================
; ======= 2/ Boot recovery =======
; ================================
; ================================

_TRC_BootFinishesAnInterruptedRun() {
	for Point, Side in Map("target:new:2", "old", "phase:committed_new", "new") {
		Store := _TJF_Interrupted(Point)
		Result := ConfigTransitionRecoverAtBoot(_TJF_Locator(), _CTT_Port(Store))
		AssertEqual("ok/recovered_" . Side, _TRC_Why(Result), Point)
		AssertEqual(Side, _TJF_Side(Store), Point)
		AssertFalse(_ConfigWriteTerminalIsActive(), "the boot gives the files back")
		Store := _TJF_Interrupted(Point)
		AssertEqual(1, ConfigTransitionRecoverAtBootOrThrow(_TJF_Locator(), _CTT_Port(Store)), Point)
		AssertEqual(Side, _TJF_Side(Store), Point)
	}
}
Test("transition boot: an interrupted change ends on one whole side (transition-custom-boot-recovers)",
	_TRC_BootFinishesAnInterruptedRun)

_TRC_BootRefusalsAreTold() {
	AssertEqual("fatal/invalid_arguments/",
		_TRC_Told(ConfigTransitionRecoverAtBoot("relative", _CTT_Port(_CTT_NewStore()))))
	Store := _TJF_Interrupted("target:new:2")
	Held := _ConfigWriteLeaseTryAcquire("E:\other\sibling.toml")
	try {
		Result := ConfigTransitionRecoverAtBoot(_TJF_Locator(), _CTT_Port(Store))
		AssertEqual("retry/terminal_barrier_busy/Boot recovery could not acquire every recorded target.",
			_TRC_Told(Result))
		AssertEqual("tjf", _TRC_TxId(Result), "the refusal names its journal")
	} finally _ConfigWriteLeaseRelease(Held)
}
Test("transition boot: a refused recovery says why and names its journal (transition-custom-boot-refusals)",
	_TRC_BootRefusalsAreTold)

; What a stopped boot says and writes for one recovery answer.
_TRC_StoppedBoot(Answer) {
	Lines := [], Message := ""
	_ConfigTransitionRecoverAtBootNonCritical.DefineProp("Call", { Call: (*) => Answer })
	LoggerAppendBootstrapLine.DefineProp("Call", { Call: (This, Args*) => Lines.Push(Args*) })
	try ConfigTransitionRecoverAtBootOrThrow(_TJF_Locator())
	catch as Err
		Message := Type(Err) . "|" . Err.Message
	finally {
		_ConfigTransitionRecoverAtBootNonCritical.DeleteProp("Call")
		LoggerAppendBootstrapLine.DeleteProp("Call")
	}
	AssertEqual(3, Lines.Length, "one line is written before the boot stops")
	AssertEqual("ERROR|ConfigTransition", Lines[1] . "|" . Lines[2])
	AssertEqual("Error|" . Lines[3], Message, "the log and the error say the same")
	return Lines[3]
}

_TRC_AStoppedBootSaysWhy() {
	Head := "Configuration transition recovery refused before paths.toml read "
	AssertEqual(Head . "(retry/busy): why-text",
		_TRC_StoppedBoot(Map("status", "retry", "kind", "busy", "detail", "why-text")))
	AssertEqual(Head . "(malformed/malformed_result): ", _TRC_StoppedBoot("junk"))
	AssertEqual(Head . "(malformed/malformed_result): ", _TRC_StoppedBoot(Map()))
}
Test("transition boot: a stopped boot logs and throws the same reason (transition-custom-boot-stopped)",
	_TRC_AStoppedBootSaysWhy)





; =================================
; =================================
; ======= 3/ Owned recovery =======
; =================================
; =================================

_TRC_RecoveryNeedsEveryOwner() {
	Store := _TJF_Interrupted("target:new:2")
	Before := Store["mutation_count"], Port := _CTT_Port(Store), Locator := _TJF_Locator()
	_TRC_Owning([Locator], Body)
	Body(Bundle) {
		AssertEqual("fatal/invalid_arguments/", _TRC_Told(ConfigTransitionRecoverOwned("relative", Bundle, Port)))
		AssertEqual("fatal/locator_owner_missing/The terminal bundle does not own the stable locator.",
			_TRC_Told(ConfigTransitionRecoverOwned("C:\other\paths.toml", Bundle, Port)))
		Result := ConfigTransitionRecoverOwned(Locator, Bundle, Port)
		AssertEqual("fatal/target_owner_missing/The terminal bundle does not own recorded target '"
			. _TJF_Path("rewrite") . "'.", _TRC_Told(Result))
		AssertEqual("tjf", _TRC_TxId(Result))
		AssertEqual("fatal/invalid_arguments/", _TRC_Told(ConfigTransitionRollbackOwned("relative", Bundle, Port)))
		AssertEqual("fatal/locator_owner_missing/",
			_TRC_Told(ConfigTransitionRollbackOwned("C:\other\paths.toml", Bundle, Port)))
		Result := ConfigTransitionRollbackOwned(Locator, Bundle, Port)
		AssertEqual("fatal/target_owner_missing/", _TRC_Told(Result))
		AssertEqual("tjf", _TRC_TxId(Result))
		AssertEqual(Before, Store["mutation_count"], "a refused recovery changes no file")
	}
}
Test("transition owner: recovery and rollback need every recorded file (transition-custom-owners)",
	_TRC_RecoveryNeedsEveryOwner)

_TRC_RecoveryAndRollbackFinish() {
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		for Point, Side in Map("target:new:2", "old", "phase:committed_new", "new") {
			Store := _TJF_Interrupted(Point)
			AssertEqual("ok/recovered_" . Side,
				_TRC_Why(ConfigTransitionRecoverOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))), Point)
			AssertEqual(Side, _TJF_Side(Store), Point)
		}
		for Point in ["phase:applying", "phase:committed_new"] {
			Store := _TJF_Interrupted(Point), Points := []
			AssertEqual("ok/recovered_old", _TRC_Why(ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle,
				_CTT_Port(Store), (Name) => Points.Push(Name))), Point)
			AssertEqual("old", _TJF_Side(Store), Point)
			AssertEqual(Point == "phase:committed_new" ? "phase:rollback_applying" : "phase:committed_old", Points[1],
				"only a committed journal is demoted first")
		}
		Store := _TJF_Interrupted("phase:committed_new")
		AssertEqual("ok/recovered_old",
			_TRC_Why(ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))))
		AssertEqual("ok/absent", _TRC_Why(ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))))
	}
}
Test("transition owner: recovery follows the journal, rollback always goes back (transition-custom-finish)",
	_TRC_RecoveryAndRollbackFinish)

_TRC_AFailedDemotionIsReported() {
	Store := _TJF_Interrupted("phase:committed_new"), Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_replace", ConfigTransitionWalPath(_TJF_Locator()), _TJF_Zero)
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		Result := ConfigTransitionRollbackOwned(_TJF_Locator(), Bundle, Port)
		AssertEqual("retry/wal_phase_publish_failed", _TRC_Why(Result))
		AssertEqual("new", _TJF_Side(Store), "the files stay whole on the committed side")
	}
}
Test("transition owner: a journal that cannot be demoted keeps the new files (transition-custom-demotion)",
	_TRC_AFailedDemotionIsReported)





; =========================
; =========================
; ======= 4/ Commit =======
; =========================
; =========================

_TRC_CommitRefusalsAreTold() {
	Store := _TRC_Fresh(), Port := _CTT_Port(Store), Locator := _TJF_Locator()
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		Commit(Given, Specs := 0, Through := Port) {
			return _TRC_Told(ConfigTransitionCommitOwned(Given, Specs || _TJF_Specs(), Bundle, Through))
		}
		AssertEqual("fatal/invalid_arguments/", Commit("relative"))
		AssertEqual("fatal/invalid_arguments/", Commit(Locator, "no list"))
		AssertEqual("fatal/locator_owner_missing/", Commit("C:\other\paths.toml"))
		for Bad in ["spec", Map("new_present", 1)]
			AssertEqual("fatal/target_schema_invalid/", Commit(Locator, [Bad]))
		for Path in ["relative", "D:\config\sibling.toml"]
			AssertEqual("fatal/target_owner_missing/", Commit(Locator, [ConfigTransitionPresentTarget(Path, "x")]))
		; Neither value is the integer 0, so neither may reach the real disk.
		for Bad in ["0", 5]
			AssertEqual("fatal/invalid_arguments/Config transition locator or port is invalid.",
				Commit(Locator, , Bad), "port " . Bad)
		AssertEqual("old", _TJF_Side(Store))
	}
}
Test("transition commit: a refused commit says why and writes nothing (transition-custom-commit-refusals)",
	_TRC_CommitRefusalsAreTold)

_TRC_SettingsNeverPassACustomPort() {
	Fixture := _ScopeOwnerFixture('[llm]`nenabled = true`n')
	Renamed := Fixture.directory . "\other-name.toml", Unknown := "D:\config\CONFIG.toml"
	try {
		AssertTrue(FSWriteDurable(Renamed, Fixture.source))
		AssertEqual("current", ConfigMigrateBoot(Renamed)["status"])
		_TRC_Owning([_TJF_Locator(), Renamed, Unknown], Body)
		Body(Bundle) {
			for Path in [Renamed, Unknown] {
				Store := _CTT_NewStore()
				AssertEqual("fatal/guarded_custom_port_unqualified/", _TRC_Told(ConfigTransitionCommitOwned(
					_TJF_Locator(), [ConfigTransitionPresentTarget(Path, "x")], Bundle, _CTT_Port(Store))), Path)
				AssertEqual(0, Store["mutation_count"], Path)
				AssertEqual("prepared", ConfigTransitionPrepare(_TJF_Locator(),
					[ConfigTransitionPresentTarget(Path, "x")], _CTT_Port(Store))["kind"])
				Before := Store["mutation_count"]
				AssertEqual("fatal/guarded_custom_recovery_port_unqualified/", _TRC_Told(
					ConfigTransitionRecoverOwned(_TJF_Locator(), Bundle, _CTT_Port(Store))), Path)
				AssertEqual(Before, Store["mutation_count"], Path)
			}
		}
	} finally _ScopeOwnerCleanup(Fixture)
}
Test("transition commit: a settings file never passes a custom port, whatever its name (transition-custom-settings)",
	_TRC_SettingsNeverPassACustomPort)

_TRC_CommitSettlesThePreviousJournalFirst() {
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		Ids := Map()
		for Point in ["target:new:2", "phase:committed_new"] {
			Store := _TJF_Interrupted(Point)
			Result := ConfigTransitionCommitOwned(_TJF_Locator(), _TJF_Specs(), Bundle, _CTT_Port(Store))
			AssertEqual("ok/committed_new", _TRC_Why(Result), Point)
			AssertEqual("new", _TJF_Side(Store), Point)
			Ids[_TRC_TxId(Result)] := true
		}
		AssertEqual(2, Ids.Count, "each commit has its own identifier")
		Store := _TRC_Conflicted()
		Result := ConfigTransitionCommitOwned(_TJF_Locator(), _TJF_Specs(), Bundle, _CTT_Port(Store))
		AssertEqual("fatal/target_conflict", _TRC_Why(Result), "an unresolved journal stops the next commit")
		AssertEqual("target_conflict", Result["rollback"]["kind"])
		AssertEqual(1, Result["barrier_retained"])
		AssertTrue(Result["bundle"] == Bundle && ConfigTransitionRetainedBarrier() == Bundle)
	}
}
Test("transition commit: the previous journal is settled first (transition-custom-commit-settles)",
	_TRC_CommitSettlesThePreviousJournalFirst)

_TRC_AFailedCommitGoesBack() {
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		for Row in [["write_create_durable", 2, "retry/artifact_write_failed"],
			["move_replace", 2, "retry/target_replace_failed"]] {
			Store := _TRC_Fresh(), Port := _CTT_Port(Store)
			_TJF_Arm(Port, Row[1], "", _TJF_Zero, Row[2])
			Result := ConfigTransitionCommitOwned(_TJF_Locator(), _TJF_Specs(), Bundle, Port)
			AssertEqual(Row[3], _TRC_Why(Result))
			AssertEqual("ok/recovered_old", _TRC_Why(Result["rollback"]), Row[3])
			AssertFalse(Result.Has("barrier_retained"), "the old files are back: " . Row[3])
			AssertEqual("old", _TJF_Side(Store), Row[3])
		}
	}
}
Test("transition commit: a commit that fails half way gives the old files back (transition-custom-commit-fails)",
	_TRC_AFailedCommitGoesBack)

_TRC_AnUnchangedFileIsAccepted() {
	Store := _TRC_Fresh(), Path := _TJF_Path("rewrite")
	_TRC_Owning(_TRC_Targets(), Body)
	Body(Bundle) {
		AssertEqual("ok/committed_new", _TRC_Why(ConfigTransitionCommitOwned(_TJF_Locator(),
			[ConfigTransitionPresentTarget(Path, "rewrite-old")], Bundle, _CTT_Port(Store))))
		AssertEqual("ok/recovered_new", _TRC_Why(ConfigTransitionRecoverOwned(_TJF_Locator(), Bundle,
			_CTT_Port(Store))))
		AssertEqual("rewrite-old", _CTT_GetFile(Store, Path))
	}
}
Test("transition commit: a file already holding its new content is accepted (transition-custom-commit-noop)",
	_TRC_AnUnchangedFileIsAccepted)





; ==============================
; ==============================
; ======= 5/ Acquisition =======
; ==============================
; ==============================

; Acquires over Store and always gives the bundle back; Asked receives the paths.
_TRC_Acquire(Store, Asked, Check, AcquireFn := 0, SettleFn := 0) {
	global _ConfigTransitionRetainedBarrier
	Prior := _ConfigTransitionRetainedBarrier
	Acquire(Paths) {
		Asked.Push(Paths*)
		return _ConfigWriteTerminalTryAcquire(Paths)
	}
	Result := ConfigTransitionAcquireLifecycleBundle(_TJF_Locator(), [], _CTT_Port(Store),
		AcquireFn || Acquire, SettleFn || ((*) => 1))
	try Check(Result)
	finally {
		_ConfigTransitionRetainedBarrier := Prior
		if Result.Has("bundle")
			_ConfigWriteTerminalRelease(Result["bundle"])
	}
}

_TRC_AcquisitionOwnsAndSettlesTheJournal() {
	for Point, Side in Map("target:new:2", "old", "phase:committed_new", "new") {
		Store := _TJF_Interrupted(Point), Asked := []
		_TRC_Acquire(Store, Asked, Check.Bind(Point, Side, Store, Asked))
	}
	Check(Point, Side, Store, Asked, Result) {
		AssertEqual("ok/bundle_acquired/", _TRC_Told(Result), Point)
		AssertEqual("recovered_" . Side, Result["recovery_kind"], Point)
		AssertEqual("tjf", _TRC_TxId(Result), Point)
		AssertEqual(Side, _TJF_Side(Store), Point)
		AssertTrue(_ConfigWriteTerminalOwnsExact(Result["bundle"], _TJF_Locator()))
		Text := ""
		for Path in Asked
			Text .= Path . "|"
		AssertEqual(_TJF_Locator() . "|" . _TJF_Path("rewrite") . "|" . _TJF_Path("born") . "|"
			. _TJF_Path("gone") . "|" . _TJF_Locator() . "|", Text, "every recorded file is owned")
	}
}
Test("transition acquisition: the files of a journal are owned, then settled (transition-custom-acquire)",
	_TRC_AcquisitionOwnsAndSettlesTheJournal)

_TRC_AcquisitionRefusalsAreTold() {
	Store := _CTT_NewStore(), Asked := []
	_CTT_SetFile(Store, ConfigTransitionWalPath(_TJF_Locator()), "junk")
	_TRC_Acquire(Store, Asked, Unreadable)
	Unreadable(Result) {
		AssertEqual("quarantine/wal_malformed", _TRC_Why(Result))
		AssertEqual(0, Asked.Length, "nothing is owned for a journal nobody can read")
		AssertFalse(Result.Has("bundle"))
	}
	_TRC_Acquire(_TRC_Conflicted(), Asked, Conflict)
	Conflict(Result) {
		AssertEqual("fatal/target_conflict", _TRC_Why(Result))
		AssertEqual("target_conflict", Result["rollback"]["kind"])
		AssertEqual(1, Result["barrier_retained"], "an unresolved change keeps every writer out")
		AssertTrue(_ConfigWriteTerminalIsActive())
	}
	Broken(*) {
		throw Error("acquire broke")
	}
	_TRC_Acquire(_CTT_NewStore(), Asked, Thrown, Broken)
	Thrown(Result) => AssertEqual("retry/terminal_barrier_failed/Terminal bundle acquisition threw: acquire broke",
		_TRC_Told(Result))
	_TRC_Acquire(_CTT_NewStore(), Asked, Busy, (*) => 0)
	Busy(Result) => AssertEqual("retry/terminal_barrier_busy/"
		. "Another configuration transaction owns the process-wide barrier.", _TRC_Told(Result))
	for Answer in ["1", 0, 2] {
		_TRC_Acquire(_CTT_NewStore(), Asked, Unsettled, , ((Given, *) => Given).Bind(Answer))
		Unsettled(Result) {
			AssertEqual("retry/pending_save_unsettled/An accepted full configuration save remains non-durable.",
				_TRC_Told(Result))
			AssertFalse(_ConfigWriteTerminalIsActive(), "the barrier is given back")
		}
	}
}
Test("transition acquisition: each refusal says why and what it keeps (transition-custom-acquire-refusals)",
	_TRC_AcquisitionRefusalsAreTold)
