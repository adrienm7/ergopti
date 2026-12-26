; tests/unit/core/network/refusals/test_send_never_started.ahk

; ==============================================================================
; MODULE: A Request That Never Started
; DESCRIPTION:
; Send answered 1 for a request it had given up before starting its child, so a
; caller that reads the answer went on waiting for a request nobody sent.
; ==============================================================================

#Requires AutoHotkey v2.0

_SendNever_Check(Worker) {
	Late := _ReqEx_New(Worker), Late.SetDeadline(A_TickCount - 100, 100)
	AssertEqual(0, Late.Send(), "a deadline already spent")
	AssertTrue(Late.Aborted && Late.Completed, "the late request is over")

	Unwanted := _ReqEx_New(Worker), Unwanted.ManagedOwnerCurrent := (*) => false
	AssertEqual(0, Unwanted.Send(), "an owner already gone")
	AssertTrue(Unwanted.Aborted && Unwanted.Completed, "the unwanted request is over")
	AssertEqual(0, Worker.Spawns, "no child was started for either")
}
Test("managed request: a request given up before its child starts is not said to be sent (send-never-started)", () => _ReqEx_In(_SendNever_Check))
