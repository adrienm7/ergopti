; tests/unit/menu/builder/test_menu_rebuild_superseded_retry.ahk

; ==============================================================================
; MODULE: Menu Rebuild Superseded Retry Test
; DESCRIPTION:
; A build of the tray root that must be retried later gives way to a request
; accepted while it ran: the newer menu is built at once, and the caller is not
; told to come back. The worker is the root coordinator tests' own.
; ==============================================================================

#Requires AutoHotkey v2.0

_MRSR_NewerRequestReplacesTheRetry() {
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
	_MRSR_NewerRequestReplacesTheRetry)
