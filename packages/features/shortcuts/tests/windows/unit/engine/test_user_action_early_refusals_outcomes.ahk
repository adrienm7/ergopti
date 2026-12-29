; tests/unit/shortcuts/engine/test_user_action_early_refusals_outcomes.ahk

; ==============================================================================
; MODULE: User Action Early Refusals (Windows)
; DESCRIPTION:
; What the user action helpers refuse before any costly work: a stored value
; that is not text is never handed to the JSON decoder, and a very long error
; line is cut without measuring it once per character removed.
; ==============================================================================

#Requires AutoHotkey v2.0

_R3RefusalUndecoded() {
	Tally := _JsonDecodeCounters()
	Before := Tally.Documents
	for Value in [7, 0, 1.5, Map(), []]
		AssertFalse(UserActionParseCommand(Value) is Map, "not a command")
	AssertEqual(Before, Tally.Documents, "no document was decoded")
}
Test("user action values: a value that is not text is never decoded (user-action-values)", _R3RefusalUndecoded)

_R3RefusalLongLine() {
	; Cutting costs a few measures of the whole line; once per character removed costs thousands.
	static LENGTH := 120000, KEPT := 200, MAX_RATIO := 50, ROUNDS := 3
	Long := StrReplace(Format("{:" . LENGTH . "}", ""), " ", "x")
	AssertEqual(SubStr(Long, 1, KEPT) . "…", UserActionFirstLine(Long, KEPT))
	Ratio := TestCostRatio(() => UserActionFirstLine(Long, KEPT), () => UserActionFirstLine(Long, LENGTH), ROUNDS)
	AssertTrue(Ratio < MAX_RATIO, "a long line is cut at once, cost ratio " . Ratio)
}
Test("user action values: a very long error line is cut at once (user-action-values)", _R3RefusalLongLine)
