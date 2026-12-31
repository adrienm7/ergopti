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

global Purges := 0
KL_MetricsPurgeGeneration() => Purges
Bump() {
	global Purges += 1
}
KL_CaptureHeld() => false
KL_AppendLog(Row, *) => Called("row", Row["type"], Row.Get("trigger", ""), Row.Get("days_since_use", ""))
TickElapsed64(Since, Now) => Child.answers["elapsed"]
KL_TimerGroupStart(Owner, Timers, TimerFn, Label) => Called("start", Timers[1]["property"], Label)
KL_TimerGroupStop(Owner, Properties, TimerFn, Label) => Called("stop", Properties[1], Label)

Reset() {
	Keystats.initialized := true
	KLRoi.word_counts := Map(), KLRoi.session_saved_chars := 0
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

; Nothing typed or used before the history was deleted counts after it.
Case_HistoryDeleted() {
	Type_(Times) {
		loop Times
			KL_Roi_OnChar("window ")
	}
	Child.answers["elapsed"] := 31 * 24 * 60 * 60 * 1000
	Type_(4), KL_Roi_OnHotstring("abc", 5), KL_Roi_OnChar("win")
	KL_Roi_Forget()
	KL_Roi_OnChar("dow "), Type_(4)
	KL_Roi_HalflifeTick()
	Same("", Calls(), "neither the four words, nor the one begun, nor the trigger")
	Same("0 0", KLRoi.session_saved_chars . " " . KLRoi.session_fired_count, "nor what they saved")
	Type_(1), KL_Roi_OnHotstring("xyz", 5), KL_Roi_HalflifeTick()
	Same("row new_trigger_candidate  , row trigger_halflife xyz 31.0", Calls(), "what comes after it counts")
	; It is deleted while the unused triggers are being written
	KLRoi.trigger_last_use := Map("abc", 0, "def", 0)
	Child.answers["row"] := (*) => (Bump(), KL_Roi_Forget(), 1)
	KL_Roi_HalflifeTick()
	Same("row trigger_halflife abc 31.0", Calls(), "the next one is not named")
}

; Answers whether the statistics are ready through Read, which can act before it does.
Savings_While(Read) {
	Keystats.DefineProp("initialized", {Get: (*) => Read.Call()})
	try KL_Roi_OnHotstring("abc", 3)
	finally {
		Suspend(false)
		Keystats.DefineProp("initialized", {Value: true})
	}
	return KLRoi.session_saved_chars . " " . KLRoi.session_fired_count . " " . KLRoi.trigger_last_use.Count
}

Case_Paused() {
	Asked := 0
	Ready() {
		Asked += 1
		return true
	}
	Suspend(true)
	Same("0 0 0", Savings_While(Ready), "a paused driver counts nothing")
	Same(0, Asked, "and looks at nothing more")
	Same("3 1 1", Savings_While(Ready), "the resume counts again")
}

Case_PausedMeanwhile() {
	Same("0 0 0", Savings_While(() => (Suspend(true), true)), "a pause that lands during the call counts nothing either")
}

Child_RunCases(Reset, Case_HistoryDeleted, Case_Unused, Case_ThisInstant, Case_NotReady, Case_Timer, Case_Paused, Case_PausedMeanwhile)
