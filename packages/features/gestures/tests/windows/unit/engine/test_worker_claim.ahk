; tests/unit/gestures/engine/test_worker_claim.ahk

; ==============================================================================
; MODULE: Gesture Worker Claim
; DESCRIPTION:
; A finished touchpad restart or gesture setup is reported once, by the poll
; armed for it: a late poll of an earlier job leaves the running one alone, and a
; second poll of the same job finds nothing left to report.
; ==============================================================================

#Requires AutoHotkey v2.0

; A job whose worker runs, with a callback that can be told apart.
_GWC_Job() => Map("epoch", 7, "pid", 4242, "done", "the callback")

_GWC_Once() {
	Job := _GWC_Job()
	AssertTrue(GestureWorkerClaim(Job, 7, &First), "the poll of the job completes it")
	AssertEqual("the callback", First, "and receives its callback")
	AssertEqual(0, Job["pid"], "the worker is no longer running")
	AssertEqual(0, Job["done"], "its callback is given once")
	AssertFalse(GestureWorkerClaim(Job, 7, &Second), "a second poll of the same job reports nothing")
}
Test("gesture worker claim: a finished worker is reported by one poll only (gesture-worker-claim)", _GWC_Once)

_GWC_Stale() {
	Job := _GWC_Job()
	AssertFalse(GestureWorkerClaim(Job, 6, &Done), "the poll of an earlier job completes nothing")
	AssertEqual(4242, Job["pid"], "the running worker is still followed")
	AssertEqual("the callback", Job["done"], "and will still report its result")
	AssertTrue(GestureWorkerClaim(Job, 7, &Done), "its own poll completes it")
}
Test("gesture worker claim: a late poll of an earlier job leaves the running one alone (gesture-worker-claim)",
	_GWC_Stale)
