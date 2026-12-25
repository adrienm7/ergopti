; tests/fixtures/metrics/private/filters_steps_body.ahk

; ==============================================================================
; MODULE: Privacy Filter Steps Child
; DESCRIPTION:
; Who owns the timer that follows the window in front: no other thread may come
; between the look at its owner and the change, or two of them would run, or none.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include filters_doubles.ahk

; Everything the start asks of Windows, as a computer that answers.
Answering() {
	Child.answers["capture"] := Front()
}

Case_Owner() {
	Answering()
	Same(true, InOneStep(MetricsFocusCache, "timer_fn", MF_StartFocusRefresh), "started")
	Same(true, IsObject(MetricsFocusCache.timer_fn))
	Same(true, InOneStep(MetricsFocusCache, "timer_fn", () => MF_StopFocusRefresh((*) => 0)), "stopped")
	Same(0, MetricsFocusCache.timer_fn)
	Child.answers["timer"] := Refuse
	Same(true, InOneStep(MetricsFocusCache, "timer_fn", MF_StartFocusRefresh), "refused")
	Same("0 0", MetricsFocusCache.running . " " . MetricsFocusCache.timer_fn)
}

Case_KeepsCritical() {
	Answering()
	for Answer in [1, Refuse] {
		Child.answers["timer"] := Answer
		KeepsCritical(MF_StartFocusRefresh)
		KeepsCritical(() => MF_StopFocusRefresh((*) => 0))
	}
}

Child_RunCases(Reset, Case_Owner, Case_KeepsCritical)
