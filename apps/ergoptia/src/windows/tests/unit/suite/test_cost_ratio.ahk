; tests/unit/suite/test_cost_ratio.ahk

; ==============================================================================
; MODULE: Cost Ratio Tests
; DESCRIPTION:
; The fastest of its rounds is a cost only when the rounds differ. All of them met the
; same heap, and in one process out of three each call then paid for a memory page.
; ==============================================================================

#Requires AutoHotkey v2.0

_TCR_EachRoundMeetsAnotherHeap() {
	Places := Map(), Rounds := 0
	Work() {
		Rounds += 1
		Places[Buffer(TEST_COST_HEAP_STEP_BYTES).Ptr] := true
	}
	Reference() {
		loop 1000
			continue
	}
	AssertTrue(TestCostRatio(Work, Reference) > 0, "a cost is measured")
	AssertEqual(30, Rounds)
	AssertTrue(Places.Count > 1, "what a round allocates does not always land in one place")
}
Test("cost ratio: each round meets another heap (cost-ratio-heap)", _TCR_EachRoundMeetsAnotherHeap)
