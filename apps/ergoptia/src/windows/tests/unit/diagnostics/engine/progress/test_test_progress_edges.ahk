; tests/unit/diagnostics/engine/progress/test_test_progress_edges.ahk

; ==============================================================================
; MODULE: Test Progress Edge Tests
; DESCRIPTION:
; Boundaries of the progress line the shared vectors do not reach.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPE_Plans() {
	for Sample in [[10, 3, "4,3,3"], [11, 3, "4,4,3"], [9, 3, "3,3,3"], [2, 3, "1,1,0"], [0, 1, "0"]] {
		Out := ""
		for Step in TestProgress_EvenPlan(Sample[1], Sample[2])
			Out .= (Out == "" ? "" : ",") . Step
		AssertEqual(Sample[3], Out, Sample[1] . "/" . Sample[2])
	}
	for Bad in [[-1, 1], [1.5, 1], [10, 0], [10, 1.5]]
		AssertThrows(TestProgress_EvenPlan.Bind(Bad*), "refused " . A_Index)
}
Test("test progress edges: a total splits with the remainder first", _TPE_Plans)

_TPE_Refusals() {
	for Bad in [["x", 0, 0], [[], 0, 0], [[1, -1], 0, 0], [["a"], 0, 0], [[1], -1, 0], [[1], 0.5, 0],
			[[1], 0, -1], [[1], 0, "x"]]
		AssertThrows(TestProgress_RemainingMs.Bind(Bad*), "refused " . A_Index)
	AssertEqual(0, TestProgress_RemainingMs([0], 0, 0), "a zero step is allowed")
}
Test("test progress edges: a bad plan or position is refused", _TPE_Refusals)

_TPE_Remaining() {
	Plan := [1000, 2000, 3000]
	AssertEqual(6000, TestProgress_RemainingMs(Plan, 0, 0))
	AssertEqual(5600, TestProgress_RemainingMs(Plan, 0, 400))
	AssertEqual(5000, TestProgress_RemainingMs(Plan, 0, 1500), "an overrun step holds at zero")
	AssertEqual(2999, TestProgress_RemainingMs(Plan, 2, 1))
	AssertEqual(0, TestProgress_RemainingMs(Plan, 3, 0))
	AssertEqual(0, TestProgress_RemainingMs(Plan, 4, 0))
	AssertEqual(6, TestProgress_SecondsLeft(Plan, 0, 0))
	AssertEqual(6, TestProgress_SecondsLeft(Plan, 0, 1), "rounded up")
	AssertEqual(1, TestProgress_SecondsLeft(Plan, 2, 9000), "never zero while a step remains")
	AssertEqual(0, TestProgress_SecondsLeft(Plan, 3, 0))
}
Test("test progress edges: the time left and its whole seconds", _TPE_Remaining)

_TPE_Text() {
	Plan := [1000, 2000]
	AssertEqual(Format(t("test_progress.step_left"), 1, 2, 3), TestProgress_Text(Plan, 0, 0))
	AssertEqual(Format(t("test_progress.step_left"), 2, 2, 2), TestProgress_Text(Plan, 1, 0))
	AssertEqual(Format(t("test_progress.step_left"), 2, 2, 0), TestProgress_Text(Plan, 2, 0), "the last step is the cap")
	AssertEqual(Format(t("test_progress.left"), 4), TestProgress_Text([4000], 0, 0))
}
Test("test progress edges: the line names the current step, capped at the last", _TPE_Text)
