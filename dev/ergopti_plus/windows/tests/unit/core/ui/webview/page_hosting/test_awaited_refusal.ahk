; tests/unit/core/ui/webview/page_hosting/test_awaited_refusal.ahk

; ==============================================================================
; MODULE: Awaited Refusal Tests
; DESCRIPTION:
; A page closed while its browser still answers refuses the pending request. The
; caller waiting for it handles the refusal; it must not be thrown a second time from
; the promise's own timer, where nobody listens: during the start-up that second one
; ended the driver (live check keycombo-picker, run 51845872210).
; ==============================================================================

#Requires AutoHotkey v2.0

; Refuses a promise from a timer, and lets the promise's own timer run before the wait
; that this timer interrupted resumes.
_UAR_Refusal(Wait) {
	Unheard := []
	Listener := (Thrown, Mode) => (Unheard.Push(Thrown), 1)
	Refuse := 0
	Pending := Promise((Resolve, Reject) => Refuse := Reject)
	Heard := ""
	OnError(Listener)
	; The wait gives this up once it listens: the timer cannot refuse before it.
	PreviousCritical := Critical("On")
	try {
		SetTimer(() => (Refuse(Error("the page is gone")), TestTimersDue(10)), -1)
		try Wait.Call(Pending)
		catch Error as Err
			Heard := Err.Message
		Critical("Off")
		TestTimersDue(10)
	} finally {
		Critical(PreviousCritical)
		OnError(Listener, 0)
	}
	AssertEqual("the page is gone", Heard, "the waiting caller hears it")
	AssertEqual(0, Unheard.Length, "and nobody else")
}
Test("browser answers: a refusal is told to the caller waiting for it alone (awaited-refusal)",
	() => _UAR_Refusal((Pending) => Pending.await(TEST_NATIVE_SETTLE_TIMEOUT_MS)))
Test("browser answers: so is one waited for in steps (awaited-refusal)",
	() => _UAR_Refusal((Pending) => Pending.await2(TEST_NATIVE_SETTLE_TIMEOUT_MS)))
