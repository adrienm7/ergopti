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
	static LENGTH := 120000, KEPT := 200, BUDGET_MS := 2000
	Long := StrReplace(Format("{:" . LENGTH . "}", ""), " ", "x")
	Started := A_TickCount
	Cut := UserActionFirstLine(Long, KEPT)
	Elapsed := A_TickCount - Started
	AssertEqual(SubStr(Long, 1, KEPT) . "…", Cut)
	AssertTrue(Elapsed < BUDGET_MS, "a long line is cut at once, took " . Elapsed . " ms")
}
Test("user action values: a very long error line is cut at once (user-action-values)", _R3RefusalLongLine)
