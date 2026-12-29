; tests/support/core/timers_due.ahk

; ==============================================================================
; MODULE: Timers Due
; DESCRIPTION:
; Waits for the timers a scenario armed, by an event instead of a pause: a timer
; armed after them with a longer delay is served after them, however busy the host.
; Holds back every timer while a scenario stands for SetTimer.
; ==============================================================================

#Requires AutoHotkey v2.0

; Returns once every timer due within Ms was served, even under a scenario's Critical.
; What a cancelled timer must not do has then had its chance to happen.
; @param {Integer} Ms A delay longer than the one of the timers waited for.
TestTimersDue(Ms) {
	State := {Served: false}
	Served() {
		while !State.Served
			Sleep(1)
	}
	Previous := Critical("Off")
	try {
		SetTimer((*) => State.Served := true, -Ms)
		TestTimersAwait(Served)
	} finally Critical(Previous)
}

; Holds back the timers of every module while a scenario answers in place of Fn, when
; Fn is SetTimer. One coming due in the middle armed itself again through the
; scenario, which read it as its own, and its module never heard of it again.
; A wait for a timer (TestTimersAwait) lets them run until it ends.
; Called with true before the scenario and with false after it; scenarios may nest.
; @param {Func} Fn The replaced function.
; @param {Boolean} Hold Whether the scenario begins.
TestTimersHold(Fn, Hold) {
	global TEST_TIMERS_HELD
	if Fn != SetTimer
		return
	TEST_TIMERS_HELD += Hold ? 1 : -1
	Assert(TEST_TIMERS_HELD >= 0, "timers were released more often than held")
	Thread("NoTimers", TEST_TIMERS_HELD > 0)
}
