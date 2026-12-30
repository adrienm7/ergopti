; tests/unit/metrics/engine/walker/test_row_shape.ahk

; ==============================================================================
; MODULE: Walker Row Shape Tests
; DESCRIPTION:
; What the walker does with a stored row no driver writes: it is refused where
; it would be saved, never counted as something it is not.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; =============================
; =============================
; ======= 1/ Characters =======
; =============================
; =============================

_WRS_NumberForCharacter() {
	_WKB_Type([["5", 100]])
	AssertContains(KLW_BuildBatchSql("pc"), "'5'", "a typed digit is a text")
	_WKB_Type([[5, 100]])
	Refusal := ""
	try KLW_BuildBatchSql("pc")
	catch ValueError as Err
		Refusal := Err.Message
	AssertContains(Refusal, "token", "a number is no character: the row is refused, not counted as a digit")
}
Test("Walker row shape: a number stored for a character is refused (walker-row-number)", _WKB_Run.Bind(_WRS_NumberForCharacter))
