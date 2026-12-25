; tests/support/core/timers_due.ahk

; ==============================================================================
; MODULE: Timers Due
; DESCRIPTION:
; Waits for the timers a scenario armed, by an event instead of a pause: a timer
; armed after them with a longer delay is served after them, however busy the host.
; ==============================================================================

#Requires AutoHotkey v2.0

; Returns once every timer due within Ms was served, even under a scenario's Critical.
; What a cancelled timer must not do has then had its chance to happen.
; @param {Integer} Ms A delay longer than the one of the timers waited for.
TestTimersDue(Ms) {
	State := {Served: false}
	Previous := Critical("Off")
	try {
		SetTimer((*) => State.Served := true, -Ms)
		while !State.Served
			Sleep(1)
	} finally Critical(Previous)
}
