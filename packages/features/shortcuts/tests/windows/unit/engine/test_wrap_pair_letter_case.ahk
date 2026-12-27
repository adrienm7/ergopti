; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_pair_letter_case.ahk

; ==============================================================================
; MODULE: Wrap pair of a letter and its capital
; DESCRIPTION:
; Regression (wrap-pair-letter-case): a custom pair whose closing symbol is the
; capital of its opening one wrapped only by the opening letter. The two sides
; were compared without their case, so the pair passed for a symmetric one. On
; macOS and Linux both letters wrap.
; ==============================================================================

#Requires AutoHotkey v2.0

_WPLC_BothLettersWrap() {
	Active := _WS_BuildActivePairs(Map(), [Map("left", "a", "right", "A")])
	AssertTrue(Active.Has("a"), "the opening letter wraps")
	AssertTrue(Active.Has("A"), "its capital closes the pair, so it wraps too")
	AssertEqual("A", Active["A"]["right"], "with the same pair")
}
Test("wrap symbols: a letter and its capital both wrap (wrap-pair-letter-case)", _WPLC_BothLettersWrap)
