; tests/support/core/thread_cycles.ahk

; ==============================================================================
; MODULE: Thread Cycles
; DESCRIPTION:
; Wine refuses to count the cycles of a thread, which the build of a deferred menu
; samples. The refusal, raised inside the message that opens a real menu, ended the
; process every other test file shared.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs a case that builds deferred menus and is not about what a thread costs: where the
; host counts no cycle, the performance counter answers for them. A case that already
; gives fixed numbers keeps them.
; @param {Func} Body
; @returns {Any} What Body returned.
TestWithThreadCycles(Body) {
	static ERROR_CALL_NOT_IMPLEMENTED := 120, CURRENT_THREAD := -2
	if ProcessThreadCycles.HasOwnProp("Call")
			|| DllCall("QueryThreadCycleTime", "Ptr", CURRENT_THREAD, "Int64*", &Unused := 0)
			|| A_LastError != ERROR_CALL_NOT_IMPLEMENTED
		return Body.Call()
	Ticks(*) {
		DllCall("QueryPerformanceCounter", "Int64*", &Now := 0)
		return Now
	}
	ProcessThreadCycles.DefineProp("Call", { Call: Ticks })
	ProcessProbeCounters.DefineProp("Call", { Call: (*) => [Ticks(), 0, 0, 0, 0, 0, 0] })
	try return Body.Call()
	finally {
		ProcessProbeCounters.DeleteProp("Call")
		ProcessThreadCycles.DeleteProp("Call")
	}
}
