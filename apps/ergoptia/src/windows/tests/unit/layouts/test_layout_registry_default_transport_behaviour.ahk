; tests/unit/layouts/test_layout_registry_default_transport_behaviour.ahk

; ==============================================================================
; MODULE: Layout Registry Default Transport Behaviour
; DESCRIPTION:
; What a download uses when its caller names no transport: the managed native
; request, a fresh one per download, and a scheduler that runs its callback
; once after the delay.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The default =======
; ==============================
; ==============================

_LRDT_Request() {
	Transport := _LayoutRegistryDefaultTransport()
	AssertTrue(Transport["managed"], "the download runs under the managed policy")
	First := Transport["request"].Call()
	AssertTrue(First.HasMethod("Open"), "a native request can be opened")
	AssertTrue(First.HasMethod("Send"), "and sent")
	AssertTrue(ObjPtr(First) != ObjPtr(Transport["request"].Call()), "each download gets its own request")
}
Test("layout registry: the default transport hands out managed native requests", _LRDT_Request)

_LRDT_Schedule() {
	Calls := []
	Tick := () => Calls.Push(A_TickCount)
	Transport := _LayoutRegistryDefaultTransport()
	Start := A_TickCount
	try {
		Transport["schedule"].Call(Tick, 60)
		AssertEqual(0, Calls.Length, "the callback does not run on the calling thread")
		Deadline := Start + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Calls.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Calls.Length, "it runs after the delay")
		; Several further periods: a repeating timer would have fired again.
		Sleep(300)
		AssertEqual(1, Calls.Length, "and only once")
	} finally {
		SetTimer(Tick, 0)
	}
}
Test("layout registry: the default scheduler runs its callback once", _LRDT_Schedule)
