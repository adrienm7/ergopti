; tests/fixtures/metrics/private/trigger_steps_body.ahk

; ==============================================================================
; MODULE: Trigger Savings Steps Child
; DESCRIPTION:
; The day a trigger counts as unused, to the millisecond, what a key does before the
; statistics are ready, and the names under which the timer and the refusals are
; logged. The clock's difference and the timer group are doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/text/engine/utils.ahk
#Include ../../../../metrics/engine/walker/walker_core.ahk
#Include ../../../../metrics/engine/privacy/roi_prune.ahk
#Include ../../../../metrics/engine/privacy/trigger_roi.ahk

class Keystats {
	static initialized := true
	static session_app := "editor.exe"
}

class MetricsFocusCache {
	static state := {valid: true, hwnd: 1, process_name: "editor.exe", title: "Letter"}
}

KL_CaptureHeld() => false
KL_AppendLog(Row, *) => Called("row", Row["type"], Row.Get("trigger", ""), Row.Get("days_since_use", ""))
TickElapsed64(Since, Now) => Child.answers["elapsed"]
KL_TimerGroupStart(Owner, Timers, TimerFn, Label) => Called("start", Timers[1]["property"], Label)
KL_TimerGroupStop(Owner, Properties, TimerFn, Label) => Called("stop", Properties[1], Label)

Reset() {
	Keystats.initialized := true
	KLRoi.trigger_last_use := Map(), KLRoi.current_word := "", KLRoi.session_fired_count := 0
	KLRoiConst.HALFLIFE_WARN_DAYS := 30
}

Case_Unused() {
	Day := 24 * 60 * 60 * 1000
	KLRoi.trigger_last_use := Map("abc", 0)
	for Elapsed, Expected in Map(30 * Day - 1, "", 30 * Day, "row trigger_halflife abc 30.0", 45 * Day, "row trigger_halflife abc 45.0") {
		Child.answers["elapsed"] := Elapsed
		KL_Roi_HalflifeTick()
		Same(Expected, Calls(), Elapsed . " ms")
	}
}

; A trigger that fires in the very instant of the check is known, not in the future.
Case_ThisInstant() {
	KLRoiConst.HALFLIFE_WARN_DAYS := 0, Child.answers["elapsed"] := 0
	KLRoi.trigger_last_use := Map("abc", A_TickCount)
	KL_Roi_HalflifeTick()
	Same("row trigger_halflife abc 0.0", Calls())
}

Case_NotReady() {
	KL_Roi_OnChar("word")
	Keystats.initialized := false
	KL_Roi_OnKey(0x08)
	Same("word", KLRoi.current_word, "a key does nothing before the statistics are ready")
	KL_Roi_HalflifeTick()
	Refused(Name) => "error KLRoi '" . Name . "' called before KL_Init() — keystats not initialized."
	Same(Refused("KL_Roi_OnKey") . ", " . Refused("KL_Roi_HalflifeTick"), Logs())
}

Case_Timer() {
	Same(1, KL_Roi_Start())
	Same(1, KL_Roi_Stop())
	Same("start halflife_fn trigger ROI, stop halflife_fn trigger ROI", Calls())
}

Child_RunCases(Reset, Case_Unused, Case_ThisInstant, Case_NotReady, Case_Timer)
