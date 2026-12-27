; tests/unit/gestures/engine/test_gesture_watch_after_exit.ahk

; ==============================================================================
; MODULE: Gesture Menu Watch After Exit
; DESCRIPTION:
; Once the exit teardown removed the menu watch, a submenu built by a late
; rebuild is not watched again: no handler may run while the driver frees its
; variables. And an available slot, having no reason, asks for no translation.
; The doors are those of test_gesture_system_watch.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_GWX_LateBuildInner(State) {
	First := Menu(), Late := Menu()
	First.Add("row", (*) => 0), Late.Add("row", (*) => 0)
	try {
		GestureSystemWatchMenu(First)
		GestureSystemUnwatchMenu()
		GestureSystemWatchMenu(Late)
		_GMNU_PublishStale(State, Late.Handle)
		AssertEqual(0, _GMNU_RebuildRequests(() => (_GMNU_SendPopup(Late.Handle), _GMNU_AwaitLaterTimer())),
			"opening the late submenu runs nothing")
	} finally {
		OnMessage(0x117, GestureSystemOnInitPopup)
		First.Delete(), Late.Delete()
	}
}
Test("Gestures availability: a submenu built after the exit teardown is not watched",
	() => _GMNU_WithState(_GWX_LateBuildInner))

_GWX_AvailableInner(State) {
	global _I18nMissWarned
	State["slots"] := Map("tap_3", true), State["ready"] := true
	Saved := _I18nMissWarned
	_I18nMissWarned := Map()
	try {
		Reason := ""
		Log := _GMNU_Logged(() => Reason := GestureSystemUnavailableReason("tap_3"))
		AssertEqual("", Reason, "an available slot has no reason")
		AssertFalse(InStr(Log, "No translation"), "and nothing is looked up for it")
	} finally _I18nMissWarned := Saved
}
Test("Gestures availability: an available slot gives no reason and logs no miss",
	() => _GMNU_WithState(_GWX_AvailableInner))
