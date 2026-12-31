; tests/support/core/whole_budget.ahk

; ==============================================================================
; MODULE: A Budget Not Yet Begun
; DESCRIPTION:
; A case about a deadline first checks what comes before it. A slow host spent the
; whole budget during those checks, and the deadline was over too early.
; ==============================================================================

#Requires AutoHotkey v2.0

; While it is held, the driver reads every network budget as whole, and a deadline that
; comes due waits its full delay again. The real clock is read as soon as it is released.
class TestWholeBudget {
	__New() {
		this.Doubled := []
		this.Double(_HTTP_CurlRemaining, (This, Start, TimeoutMs, *) => TimeoutMs)
		this.Double(_LLM_DeadlineExpired, (*) => false)
	}

	Double(Fn, Answer) {
		AssertFalse(Fn.HasOwnProp("Call"), "another observer already holds " . Fn.Name)
		Fn.DefineProp("Call", {Call: Answer})
		this.Doubled.Push(Fn)
	}

	Release() {
		while this.Doubled.Length
			this.Doubled.Pop().DeleteProp("Call")
	}
}
