; tests/unit/metrics/engine/view_edges/test_window_lookup.ahk

; ==============================================================================
; MODULE: Open Window Lookup Tests
; DESCRIPTION:
; Whether a dashboard is still the one a callback was made for, asked while its window
; closes between two steps of the question.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_VWL_Closing(Home) {
	Dashboard_Window(Home, "apps", 4)
	Plain := KLWV.windows
	for Epoch in [0, 4] {
		; The window closes right after the first look at the table that can be interrupted
		Watched := Dashboard_Watch(Plain)
		Watched.Told := (*) => A_IsCritical ? 0 : (KLWV.windows := Map(), Watched.Clear())
		KLWV.windows := Watched
		try Failure := "", KLWV_IsCurrent("apps", Epoch)
		catch Error as Err
			Failure := Type(Err) . ": " . Err.Message
		AssertEqual("", Failure, "epoch " . Epoch)
		KLWV.windows := Map()
		AssertFalse(KLWV_IsCurrent("apps", Epoch), "it is closed")
	}
}
Test("Open window: one that closes while it is looked for (window-lookup)", Dashboard_Run.Bind(_VWL_Closing))
