; tests/unit/diagnostics/engine/test_test_progress_refusals.ahk

; ==============================================================================
; MODULE: Test Progress Refusal Tests
; DESCRIPTION:
; Every refusal of the progress line names what it refused.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPR_Refused(Message, Fn) {
	AssertEqual("Test progress: " . Message, _LXO_Message(Fn))
}
_TPR_Messages() {
	for Bad in [-1, 1.5]
		_TPR_Refused("the total must be whole milliseconds.", TestProgress_EvenPlan.Bind(Bad, 1))
	for Bad in [0, 1.5]
		_TPR_Refused("a plan needs at least one step.", TestProgress_EvenPlan.Bind(10, Bad))
	for Bad in ["x", []]
		_TPR_Refused("a plan needs at least one step.", TestProgress_RemainingMs.Bind(Bad, 0, 0))
	for Bad in [[1, -1], ["a"]]
		_TPR_Refused("a planned duration is negative.", TestProgress_RemainingMs.Bind(Bad, 0, 0))
	for Bad in [-1, 0.5]
		_TPR_Refused("bad step count.", TestProgress_RemainingMs.Bind([1], Bad, 0))
	for Bad in [-1, "x"]
		_TPR_Refused("bad elapsed time.", TestProgress_RemainingMs.Bind([1], 0, Bad))
}
Test("test progress: a refused plan or position is named (test-progress-refusals)", _TPR_Messages)
