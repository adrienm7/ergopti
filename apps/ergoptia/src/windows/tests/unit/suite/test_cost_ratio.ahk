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

; Wherever the heap ends when the measure starts, one work has one cost: from some places
; the calls of the typing criterion, which nest, were twelve times dearer in every round.
_TCR_StartsFromAnyHeap() {
	Work() {
		loop 200
			TapHoldRollUndecided()
	}
	Nothing() {
		return false
	}
	Reference() {
		loop 200
			Nothing()
	}
	Lowest := Highest := 0, Kept := []
	loop 80 {
		Cost := TestCostRatio(Work, Reference)
		Lowest := Lowest ? Min(Lowest, Cost) : Cost, Highest := Max(Highest, Cost)
		loop 7
			Kept.Push(Buffer(TEST_COST_HEAP_STEP_BYTES))
	}
	AssertTrue(Highest < 4 * Lowest, "from " . Round(Lowest, 2) . " to " . Round(Highest, 2))
}
Test("cost ratio: a cost does not depend on where the heap ends (cost-ratio-heap)", _TCR_StartsFromAnyHeap)
