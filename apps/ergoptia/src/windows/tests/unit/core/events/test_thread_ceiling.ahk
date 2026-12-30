; tests/unit/core/events/test_thread_ceiling.ahk

; ==============================================================================
; MODULE: The Threads The Suite May Nest, Test
; DESCRIPTION:
; AutoHotkey drops the callback that needs one thread more than #MaxThreads allows. At
; the default of 10, a word typed while the callbacks of its first keys waited for one
; another reached the tests as its first letters only: « private_ » for
; « private_context_a_canary » on a loaded machine. The driver nests up to 64.
; ==============================================================================

#Requires AutoHotkey v2.0

_TTC_MoreThanTheDefault() {
	DefaultCeiling := 10
	State := {Open: 0, Deepest: 0, Wanted: DefaultCeiling + 2}
	_TTC_Nest(State)
	AssertEqual(State.Wanted, State.Deepest, "a callback had to wait for a thread: the ceiling is AutoHotkey's own")
}
Test("thread ceiling: the suite nests as deep as the driver (thread-ceiling)", _TTC_MoreThanTheDefault)

; Each call stays open until the one it asked for has opened, in a thread of its own.
; At the default ceiling AutoHotkey never comes back from the last wait, and the run says
; that the test made no progress.
_TTC_Nest(State) {
	State.Open += 1
	State.Deepest := Max(State.Deepest, State.Open)
	Reached := State.Open, Started := A_TickCount
	if Reached < State.Wanted {
		SetTimer(() => _TTC_Nest(State), -1)
		while State.Deepest == Reached && !TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS)
			Sleep(5)
	}
	State.Open -= 1
}
