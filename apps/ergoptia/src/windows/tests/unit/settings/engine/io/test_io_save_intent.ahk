; tests/unit/settings/engine/io/test_io_save_intent.ahk

; ==============================================================================
; MODULE: Full-save intent and terminal drain
; DESCRIPTION:
; What one accepted save request may still ask of the coordinator once the
; queue moved, was settled or was rebuilt, and which refusal the log names.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Taken while the suite loads, before any test has asked for a save: the only
; moment the coordinator still holds what the driver boots with.
global _TIOI_BootState := _ConfigFullSaveCoordinator().Clone()

_TIOI_Path(Name := "one") => TestLongTemp() . "\io_intent_" . A_TickCount . "_" . Name . ".toml"

; Runs Body on a private copy of the boot coordinator and restores everything.
_TIOI_With(Body) {
	global _TIOI_BootState, ConfigurationFile
	SavedPath := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Prior := _ConfigFullSaveCoordinator()
	State := _ConfigFullSaveCoordinator(_TIOI_BootState.Clone())
	try Body.Call(State)
	finally {
		_ConfigFullSaveCoordinator(Prior)
		ConfigurationFile := IsSet(SavedPath) ? SavedPath : unset
	}
}

_TIOI_Case(Name, Body) {
	Test("io save intent: " . Name, _TIOI_With.Bind(Body))
}





; ====================================
; ====================================
; ======= 2/ Accepted requests =======
; ====================================
; ====================================

_TIOI_FirstFailureIsAnnounced(State) {
	Notices := []
	AssertEqual(1, _ConfigFullSaveRequest(true, _TIOI_Path()))
	_ConfigReportDeferredFullSaveFailure((Message, *) => Notices.Push(Message))
	AssertEqual(1, Notices.Length, "the very first request of a session is reported when it fails")
}
_TIOI_Case("the first failed save of a session reaches the user", _TIOI_FirstFailureIsAnnounced)

_TIOI_StaleGenerationGetsNoAuthority(State) {
	Generation := _ConfigFullSaveRequest(true, _TIOI_Path())
	AssertTrue(_ConfigFullSaveRequest(false, Generation, State, 3) is Object)
	State.requested_generation += 1
	AssertEqual(0, _ConfigFullSaveRequest(false, Generation, State, 3), "the queue moved past this request")
	State.requested_generation := Generation
	State.bound_path_key := "another file"
	AssertEqual(0, _ConfigFullSaveRequest(false, Generation, State, 3), "the queue is bound elsewhere")
}
_TIOI_Case("a request the queue moved past gets no boot authority", _TIOI_StaleGenerationGetsNoAuthority)

_TIOI_SettledRequirementIsForgotten(State) {
	global ConfigurationFile
	ConfigurationFile := _TIOI_Path()
	AssertEqual(1, _ConfigFullSaveRequest(true))
	AssertTrue(_ConfigFullSaveAcknowledge(1))
	Generation := _ConfigFullSaveRequest(false)
	AssertEqual(2, Generation)
	AssertTrue(_ConfigFullSaveRequest(false, Generation, State, 3).optional,
		"a boot-optional save does not inherit a requirement already written")
}
_TIOI_Case("an acknowledged requirement does not make the next save mandatory", _TIOI_SettledRequirementIsForgotten)

_TIOI_TerminalNamesTheMovedPath(State) {
	global ConfigurationFile
	AssertEqual(1, _ConfigFullSaveRequest(true, _TIOI_Path()))
	ConfigurationFile := _TIOI_Path("moved")
	Log := _TIOC_Logged(() => AssertFalse(_ConfigFullSaveSettleTerminal(0)))
	AssertContains(Log, "the active configuration path no longer matches the accepted generation path")
	AssertTrue(_ConfigFullSaveHasPending())
}
_TIOI_Case("a shutdown after a moved configuration says why it refused", _TIOI_TerminalNamesTheMovedPath)

; A pending generation this process never accepted (a rebuilt coordinator) has
; no boot authority to read: the save waits for another turn instead of failing.
_TIOI_UnknownRequestIsRetried(State) {
	global _CFGFS_TimerCalls
	Runtime := _CFGFS_CaptureRuntime()
	Path := _TIOI_Path("retry")
	try {
		_CFGFS_Prepare(Path)
		Rebuilt := _TIOI_BootState.Clone()
		Rebuilt.requested_generation := 1
		Rebuilt.bound_path := Path
		Rebuilt.bound_path_key := _ConfigWriteLeaseKey(Path)
		_ConfigFullSaveCoordinator(Rebuilt)
		Before := _CFGFS_TimerCalls
		AssertEqual(CONFIG_SAVE_DEFERRED, SaveFullConfig(0, _CFGFS_Timer, false))
		AssertEqual(Before + 1, _CFGFS_TimerCalls, "a retry is armed")
		AssertFalse(FSStrictExists(Path), "nothing was written without authority")
	} finally {
		_CFGFS_RestoreRuntime(Runtime)
		try FileDelete(Path)
	}
}
_TIOI_Case("a pending save without a known request is retried", _TIOI_UnknownRequestIsRetried)





; ============================================
; ============================================
; ======= 3/ Retained publication debt =======
; ============================================
; ============================================

_TIOI_DebtRefusesEveryOtherSave(Path) {
	AssertTrue(_ConfigFullSaveRequest(true, Path) > 0)
	_CFGFS_CreateActualDurableDebt(Path, [{ Section: "journal_debt_test", Key: "retained", Value: "native" }])
	Generation := _ConfigFullSaveCapture()
	Calls := []
	AssertEqual(CONFIG_SAVE_FAILED, SaveFullConfig(0, _CFGFS_Timer), "a new request is refused")
	AssertEqual(Generation, _ConfigFullSaveCapture(), "and is not even recorded")
	AssertEqual(CONFIG_SAVE_FAILED, SaveFullConfig((*) => (Calls.Push("writer"), true), _CFGFS_Timer, false),
		"a supplied writer alone cannot settle the debt")
	AssertEqual(CONFIG_SAVE_FAILED,
		SaveFullConfig(0, _CFGFS_Timer, false, 0, () => (Calls.Push("collector"), [])),
		"a supplied collector alone cannot either")
	AssertEqual(0, Calls.Length)
	AssertTrue(_ConfigPublicationHasRecoveryDebt(Path))
}
Test("io save intent: retained debt accepts only the genuine default drain",
	_CFGFS_DurableDebtFixture.Bind(_TIOI_DebtRefusesEveryOtherSave))
