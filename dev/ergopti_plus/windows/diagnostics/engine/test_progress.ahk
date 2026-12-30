; diagnostics/engine/test_progress.ahk

; ==============================================================================
; MODULE: Test Progress
; DESCRIPTION:
; The live progress line of a Debug test that announced how long it takes:
; « Test 3/8 — about 6 s left ». The remaining time comes from the same plan
; the announcement was made from, one planned duration per step, so the line
; and the announcement cannot disagree. The AutoHotkey twin of
; _shared/diagnostics/engine/test_progress.lua; both replay
; _shared/tests/corpus/diagnostics/test_progress_vectors.json.
;
; FEATURES & RATIONALE:
; 1. Pure: a plan, the steps done and the time spent in the current step in,
;    numbers and text out. The caller owns the clock and the display.
; 2. A step that overruns its plan holds its own share at zero instead of
;    going negative, and the line never reads « 0 s » while a step remains.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The Progress Line =======
; ====================================
; ====================================

/**
 * Splits an announced total into equal whole-millisecond steps; the first
 * steps take the remainder, so the plan adds up to the total exactly.
 * @param {Integer} TotalMs The announced duration.
 * @param {Integer} Count The number of steps, at least one.
 * @returns {Array} One planned duration per step.
 */
TestProgress_EvenPlan(TotalMs, Count) {
	if !IsInteger(TotalMs) || TotalMs < 0
		throw ValueError("Test progress: the total must be whole milliseconds.")
	if !IsInteger(Count) || Count < 1
		throw ValueError("Test progress: a plan needs at least one step.")
	Base := TotalMs // Count
	Extra := TotalMs - Base * Count
	Plan := []
	Loop Count
		Plan.Push(Base + (A_Index <= Extra ? 1 : 0))
	return Plan
}

; Refuses a plan or a position the line cannot be computed from.
_TestProgress_Check(Plan, Done, ElapsedMs) {
	if !(Plan is Array) || Plan.Length < 1
		throw ValueError("Test progress: a plan needs at least one step.")
	for Step in Plan {
		if !IsNumber(Step) || Step < 0
			throw ValueError("Test progress: a planned duration is negative.")
	}
	if !IsInteger(Done) || Done < 0
		throw ValueError("Test progress: bad step count.")
	if !IsNumber(ElapsedMs) || ElapsedMs < 0
		throw ValueError("Test progress: bad elapsed time.")
}

/**
 * The planned time left: the steps not started, plus what the current step
 * has left of its own plan (never below zero).
 * @param {Array} Plan One planned duration per step, in milliseconds.
 * @param {Integer} Done Steps finished.
 * @param {Number} ElapsedMs Time spent in the current step.
 * @returns {Number}
 */
TestProgress_RemainingMs(Plan, Done, ElapsedMs) {
	_TestProgress_Check(Plan, Done, ElapsedMs)
	if Done >= Plan.Length
		return 0
	Remaining := Max(0, Plan[Done + 1] - ElapsedMs)
	Index := Done + 2
	while Index <= Plan.Length {
		Remaining += Plan[Index]
		Index += 1
	}
	return Remaining
}

/**
 * The whole seconds the line shows: rounded up, and at least one while a step remains.
 * @param {Array} Plan
 * @param {Integer} Done
 * @param {Number} ElapsedMs
 * @returns {Integer}
 */
TestProgress_SecondsLeft(Plan, Done, ElapsedMs) {
	Remaining := TestProgress_RemainingMs(Plan, Done, ElapsedMs)
	if Done >= Plan.Length
		return 0
	return Max(1, Ceil(Remaining / 1000))
}

/**
 * The progress line. A plan of several steps names the current one
 * (test_progress.step_left), a single step only the time (test_progress.left).
 * @param {Array} Plan
 * @param {Integer} Done
 * @param {Number} ElapsedMs
 * @returns {String}
 */
TestProgress_Text(Plan, Done, ElapsedMs) {
	Seconds := TestProgress_SecondsLeft(Plan, Done, ElapsedMs)
	if Plan.Length > 1
		return Format(t("test_progress.step_left"), Min(Done + 1, Plan.Length), Plan.Length, Seconds)
	return Format(t("test_progress.left"), Seconds)
}
