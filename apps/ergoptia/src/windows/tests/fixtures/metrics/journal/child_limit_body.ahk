; tests/fixtures/metrics/journal/child_limit_body.ahk

; ==============================================================================
; MODULE: Child Limit Cases
; DESCRIPTION:
; When a journal child is ended as endless: after half a minute of its own time without
; one check done, however long it has run. "endless" as the second
; argument is one, and in "broken" a timer meets an error.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; Runs Body on a clock of its own, told {wall, own, free} as they pass; answers how often
; the child was ended.
Limited(Body) {
	Kept := [ChildLimit.read, ChildLimit.end, ChildLimit.seen], Clock := {wall: 5000, own: 40, free: 900}, Ended := 0
	ChildLimit.read := () => Clock.Clone(), ChildLimit.end := () => Ended += 1
	ChildLimit.seen := Clock.Clone(), ChildLimit.Step()
	Pass(Wall, Own, Free) {
		Clock.wall += Wall, Clock.own += Own, Clock.free += Free
		ChildLimit.Look()
	}
	try Body.Call(Pass)
	finally ChildLimit.read := Kept[1], ChildLimit.end := Kept[2], ChildLimit.seen := Kept[3], ChildLimit.Step()
	return Ended
}

; Hours, with a check done now and then.
Case_SlowIsNotEndless() {
	Same(0, Limited(Slow))
	Slow(Pass) {
		loop 100
			Pass(ChildLimit.STILL_MS - 1, ChildLimit.STILL_MS - 1, 0), Same(1, 1)
	}
}

; One long check, while the other programs hold every core.
Case_StarvedIsNotEndless() {
	Same(0, Limited((Pass) => Pass(ChildLimit.STILL_MS * 10, ChildLimit.STILL_MS - 1, 0)))
}

; It computes, or it waits though a core is free: four free cores are no faster clock.
Case_Endless() {
	Still := ChildLimit.STILL_MS
	Same(1, Limited((Pass) => Pass(Still, Still, 0)))
	Same(1, Limited((Pass) => Pass(Still, 0, Still * 4)))
	Same(0, Limited((Pass) => Pass(Still - 1, 0, Still * 4)))
	Same(1, Limited((Pass) => (Pass(Still / 2, 0, Still), Pass(Still / 2, Still / 2, 0))))
}

if A_Args.Length > 1 && A_Args[2] == "endless" {
	ChildLimit.STILL_MS := 1
	loop
		Sleep(10) ; host-bound: the child's own limit ends it
}

if A_Args.Length > 1 && A_Args[2] == "broken" {
	SetTimer(() => Same(1, 2, "from a timer"), -1)
	loop
		Sleep(10) ; host-bound: the error ends it
}

Child_Main([Case_SlowIsNotEndless, Case_StarvedIsNotEndless, Case_Endless])
ExitApp(0)
