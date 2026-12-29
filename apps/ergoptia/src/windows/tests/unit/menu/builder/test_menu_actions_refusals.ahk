; tests/unit/menu/builder/test_menu_actions_refusals.ahk

; ==============================================================================
; MODULE: Tray Log Rows That Refuse
; DESCRIPTION:
; The « today's log » row of the Debug menu answers false when the log cannot
; hold every queued line: the row's own answer, not only the opener's, is what
; the menu dispatcher reads to tell the user nothing opened.
;
; FEATURES & RATIONALE:
; 1. The logs folder sits below a file, so no write can land: the queued line
;    stays queued, the flush refuses, and nothing is launched.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMAR_TodayLogRefuses() {
	global _LogsDir, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	Saved := IsSet(_LogsDir) ? _LogsDir : ""
	SavedPending := _LOGGER_PENDING, SavedErrors := _LOGGER_PENDING_ERRORS
	Fixture := _ScopeOwnerFixture()
	try {
		FileAppend("x", Fixture.directory . "\file")
		_LogsDir := Fixture.directory . "\file\sub"
		_LOGGER_PENDING := ["a line the folder cannot take"], _LOGGER_PENDING_ERRORS := []
		AssertFalse(LoggerFlushForRead(), "the fixture must hold a line no flush can write")
		AssertEqual(false, OpenTodayLog(), "a log missing its last line is not opened, and the row says so")
	} finally {
		_LogsDir := Saved
		_LOGGER_PENDING := SavedPending, _LOGGER_PENDING_ERRORS := SavedErrors
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("tray actions: today's log row answers false when the log cannot be made current", _TMAR_TodayLogRefuses)
