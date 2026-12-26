; tests/unit/updater/engine/test_menu_redraw_between_tests.ahk

; ==============================================================================
; MODULE: Menu Redraw Between Tests
; DESCRIPTION:
; An update that ends redraws the tray menu a moment later. When the test that
; ended it is over by then, the redraw ran inside the next test and wrote into its
; log. Each pair below asks for one at the very end of a test, then looks for it
; in the next one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\core\timers_due.ahk

_TMRB_Nothing() {
	Redrawn := 0
	; Longer than every delay of a redraw.
	UpdaterDoubles_With([[RebuildTrayMenu, (*) => (Redrawn += 1, true)]], () => TestTimersDue(150))
	AssertEqual(0, Redrawn, "the redraw of the test before is not this one's")
}

_TMRB_Asked(Ask) {
	global UPDATER_REQUEST_ORIGIN_MANUAL, _UpdaterPauseGeneration
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "main")
	Ask(Request, _UpdaterPauseGeneration)
}

for Name, Ask in Map("a check", (Request, *) => _Updater_ScheduleMenuRebuildForRequest(Request),
	"a pause", (Request, Generation) => _Updater_ScheduleMenuRebuildForGeneration(Generation),
	"a download", (*) => _Updater_RebuildMenuSoon(), "a new rhythm", (*) => _Updater_ScheduleCheckIntervalMenu()) {
	Test("menu redraw: " . Name . " asks for one as its test ends (test-menu-redraw)", _TMRB_Asked.Bind(Ask))
	Test("menu redraw: the test after " . Name . " does not see it (test-menu-redraw)", _TMRB_Nothing)
}
