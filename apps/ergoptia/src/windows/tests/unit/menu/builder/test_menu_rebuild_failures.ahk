; tests/unit/menu/builder/test_menu_rebuild_failures.ahk

; ==============================================================================
; MODULE: A Tray Root Rebuild That Fails
; DESCRIPTION:
; A failed rebuild releases the root's owner and says it stays pending; an
; automatic retry counts its failures per generation and stays quiet until the
; last one, which acknowledges that generation, keeps the known-good root and
; says it was retired; a newer request keeps the owner for the drain loop.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRBF_Set(Requested, Published, RetryGeneration, RetryCount) {
	global _TrayRootRequestedGeneration, _TrayRootPublishedGeneration, _TrayRootActive
	global _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount
	_TrayRootRequestedGeneration := Requested, _TrayRootPublishedGeneration := Published, _TrayRootActive := true
	_TrayRootRetryGeneration := RetryGeneration, _TrayRootAutomaticRetryCount := RetryCount
}

_TMRBF_Ordinary() {
	global _TrayRootActive
	_TMRBF_Set(5, 4, 5, 0)
	Outcome := ""
	Seen := _TMCR_Observe(() => Outcome := _TrayRootFinishReportableFailure(5, false, "probe failure"))
	AssertEqual(1, Outcome, "the failure stays pending")
	AssertFalse(_TrayRootActive, "and releases the owner")
	AssertContains(Seen.log, "Tray-root reconstruction failed and remains pending: probe failure")
	_TMRBF_Set(6, 4, 5, 0)
	AssertEqual(0, _TrayRootFinishReportableFailure(5, false, "probe failure"), "a newer request keeps the owner")
	AssertTrue(_TrayRootActive, "for the drain loop to rebuild it")
}
Test("tray root: a failed rebuild stays pending, a newer request keeps the owner", _TMRB_Idle.Bind(_TMRBF_Ordinary))

_TMRBF_Automatic() {
	global _TrayRootActive, _TrayRootPublishedGeneration, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount
	global _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT
	_TMRBF_Set(5, 4, 3, 7)
	Outcome := ""
	Seen := _TMCR_Observe(() => Outcome := _TrayRootFinishReportableFailure(5, true, "probe failure"))
	AssertEqual(1, Outcome, "a first automatic failure is retried")
	AssertEqual(5, _TrayRootRetryGeneration, "its count belongs to this generation")
	AssertEqual(1, _TrayRootAutomaticRetryCount, "and starts again from one")
	AssertFalse(_TrayRootActive)
	AssertFalse(InStr(Seen.log, "Tray-root"), "an automatic retry is quiet")
	Logged := []
	loop _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT - 2 {
		_TrayRootActive := true
		AssertEqual(1, _TrayRootFinishReportableFailure(5, true, "probe failure", (Args*) => Logged.Push(Args)))
	}
	_TrayRootActive := true
	AssertEqual(2, _TrayRootFinishReportableFailure(5, true, "probe failure", (Args*) => Logged.Push(Args)),
		"the last automatic failure retires the generation")
	AssertEqual(5, _TrayRootPublishedGeneration, "which is acknowledged, so the watchdog stops asking")
	AssertFalse(_TrayRootActive)
	AssertEqual(1, Logged.Length, "and reported once")
	AssertEqual("5 " . _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT . " probe failure",
		Logged[1][1] . " " . Logged[1][2] . " " . Logged[1][3])
	_TMRBF_Set(7, 4, 7, _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT - 1)
	Seen := _TMCR_Observe(() => _TrayRootFinishReportableFailure(7, true, "probe failure"))
	AssertContains(Seen.log, "Tray-root generation 7 retired after " . _TRAY_ROOT_AUTOMATIC_RETRY_LIMIT
		. " automatic retries: probe failure", "without a port the log says it")
	AssertEqual(7, _TrayRootPublishedGeneration, "a newer generation is acknowledged over an older one")
}
Test("tray root: automatic retries are counted per generation, then retired once", _TMRB_Idle.Bind(_TMRBF_Automatic))

; A build to retry later gives way to a request accepted while it ran.
_TMRBF_NewerRequestReplacesTheRetry() {
	global _TrayRootRequestedGeneration, _TrayRootPublishedGeneration, _TrayRootActive
	global _TRC_Builds, _TRC_FailureMode, _TRC_ExpectedError
	Saved := _TRC_SaveState()
	try {
		_TRC_ResetState()
		_TRC_FailureMode := "throw"
		_TRC_ExpectedError := TrayRootRetryPendingError("injected retained root")
		Answer := "", Raised := 0
		try Answer := RebuildTrayMenu(0, _TRC_FailingWorker, false)
		catch as Err
			Raised := Err
		AssertEqual(0, Raised, "the retry of a build nobody waits for any more is not raised")
		AssertTrue(Answer, "the newer request is published by the same call")
		AssertEqual(2, _TRC_Builds.Length, "the newer request is built once")
		AssertEqual(2, _TrayRootRequestedGeneration)
		AssertEqual(2, _TrayRootPublishedGeneration)
		AssertFalse(_TrayRootActive, "the next request can build in its turn")
	} finally _TRC_RestoreState(Saved)
}
Test("tray root: a newer request replaces a build to retry (tray-root-superseded-retry)",
	_TMRBF_NewerRequestReplacesTheRetry)
