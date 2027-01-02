; tests/fixtures/metrics/journal/harness_limit_body.ahk

; ==============================================================================
; MODULE: Child Harness Limit Cases
; DESCRIPTION:
; Each case of a child has the whole limit: what the cases before it used is not
; counted. With "endless" as the second argument, the second case never ends.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk

; Uses up all but the last of the limit, on a clock that no longer moves.
Case_Long() {
	Still := ChildLimit_Read()
	ChildLimit.read := () => Still, ChildLimit.seen := Still
	ChildLimit.had := ChildLimit.STILL_MS - 1
}

Case_Next() {
	Same(0, ChildLimit.had)
	if A_Args.Length == 1
		return
	ChildLimit.read := ChildLimit_Read, ChildLimit.STILL_MS := 1
	loop
		Sleep(10) ; host-bound: the child's own limit ends it
}

Child_RunCases(() => 0, Case_Long, Case_Next)
