; tests/fixtures/metrics/journal/child_limit.ahk

; ==============================================================================
; MODULE: Child Limit
; DESCRIPTION:
; The one clock that ends a child script of the metrics a change made endless.
; ==============================================================================

#Requires AutoHotkey v2.0

; Ends a child that a change made endless: one that got through no check in STILL_MS of
; the time it had. That time is what it computed, and what it let pass while a core was
; free. The clock alone counts what the other programs took as well: where every core had
; other work, the two children that write whole histories were ended while they advanced.
class ChildLimit {
	static STILL_MS := 30000
	static LOOK_MS := 1000
	static had := 0
	static seen := {wall: 0, own: 0, free: 0}
	; Both are stood in for by the case that reads this clock.
	static read := ChildLimit_Read
	static end := () => ExitApp(3)

	; The system's own timer: a body may stand in for SetTimer.
	static Start() {
		this.seen := (this.read)()
		DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", this.LOOK_MS, "Ptr", CallbackCreate((*) => ChildLimit.Look(), , 4))
	}
	static Step() => this.had := 0
	static Look() {
		Now := (this.read)(), Then := this.seen, this.seen := Now
		this.had += Min(Now.wall - Then.wall, Now.own - Then.own + Now.free - Then.free)
		if this.had >= this.STILL_MS
			(this.end)()
	}
}

; @returns {Object} Milliseconds: the clock, what this process computed, and what the
;   cores together were left without work.
ChildLimit_Read() {
	static TICKS_PER_MS := 10000
	if !DllCall("GetProcessTimes", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "Int64*", &Born := 0, "Int64*", &Gone := 0,
		"Int64*", &Kernel := 0, "Int64*", &User := 0)
		throw OSError()
	if !DllCall("GetSystemTimes", "Int64*", &Free := 0, "Ptr", 0, "Ptr", 0)
		throw OSError()
	return {wall: DllCall("GetTickCount64", "Int64"), own: (Kernel + User) / TICKS_PER_MS, free: Free / TICKS_PER_MS}
}
