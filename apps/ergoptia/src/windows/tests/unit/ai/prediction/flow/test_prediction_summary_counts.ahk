; tests/unit/ai/prediction/flow/test_prediction_summary_counts.ahk

; ==============================================================================
; MODULE: Prediction Summary Counts
; DESCRIPTION:
; The summary line a support log is read for must count every candidate of a
; request: how many answers were usable, how many repeated another one and how
; many were kept.
;
; ROOT CAUSE ENCODED:
; A request sent as several calls parses each answer on its own. The parser's
; tally of the last answer replaced the counts of the whole request, and the
; slot step then counted that answer again: whatever a request produced, its
; summary read two candidates.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Whole Requests =======
; =================================
; =================================

; Asserts the counts a finished request hands to its summary line.
_LPSC_AssertCounts(State, Candidates, Duplicates, Kept, Message) {
	Stats := State["dedup_stats"]
	AssertEqual(Candidates, Stats["candidates"], Message . ": usable answers")
	AssertEqual(Duplicates, Stats["duplicates"], Message . ": answers another one already gave")
	AssertEqual(Kept, Stats["kept"], Message . ": predictions kept")
}

_LPSC_Concurrent() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchConcurrent(State)
		Calls[1]["ok"].Call(LCC_ANSWERS[1])
		_LPSC_AssertCounts(State, 1, 0, 1, "after one answer")
		Calls[2]["ok"].Call(LCC_ANSWERS[1])
		_LPSC_AssertCounts(State, 2, 1, 1, "after a repeated answer")
		Calls[3]["ok"].Call(LCC_ANSWERS[2])
		Calls[4]["ok"].Call(LCC_ANSWERS[3])
		AssertEqual(1, Tooltip.Finals().Length, "the request is finished")
		_LPSC_AssertCounts(State, 4, 1, 3, "of the whole request")
	}
}
Test("LLM prediction summary: candidates sent at once are all counted", _LPSC_Concurrent)

_LPSC_Sequential() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchVariant(State)
		for Index, Answer in LCC_ANSWERS {
			AssertEqual(Index, Calls.Length, "the next candidate leaves once the previous one answered")
			Calls[Index]["ok"].Call(Answer)
		}
		AssertEqual(1, Tooltip.Finals().Length, "the request is finished")
		_LPSC_AssertCounts(State, 3, 0, 3, "of the whole request")
	}
}
Test("LLM prediction summary: candidates sent one after the other are all counted", _LPSC_Sequential)
