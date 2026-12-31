; tests/unit/metrics/engine/walker/test_history_limit.ahk

; ==============================================================================
; MODULE: Walker History Limit Tests
; DESCRIPTION:
; The history a correction reads back is written with every tick, so a long text
; may not make it longer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; ==========================
; ==========================
; ======= 1/ History =======
; ==========================
; ==========================

_WHL_LongText() {
	_WKB_Type(_WKB_Keys("abcdefghijklmnopqrst"))
	Kept := ""
	for Entry in KLW_GetAppCtx(_WKB_APP)["hist"]
		Kept .= Entry["c"]
	AssertEqual("mnopqrst", Kept, "a long text keeps its last eight keys")
	_WKB_Type([["[BS]", 70], ["[BS]", 70]])
	Kept := ""
	for Entry in KLW_GetAppCtx(_WKB_APP)["hist"]
		Kept .= Entry["c"] . " "
	AssertEqual("m n o p q r s [BS] ", Kept, "a correction takes the place of what it erased")
}
Test("Keystats walker: a long text keeps its last eight keys for a correction (walker-history-limit)", _WKB_Run.Bind(_WHL_LongText))

; Each entry is a tick of its own: what one leaves is all the next one knows.
_WHL_AfterPause() {
	_WKB_Type(_WKB_Keys("ab"))
	_WKB_Type([["c", 6000]])
	KLW_ResetBatch()
	_WKB_Type([["[BS]", 70]])
	AssertEqual("[BS] 1/70/1/0, c 0/0/0/1", _WKB_Grams("chars"), "the key after the pause was erased, not one before it")
}
Test("Keystats walker: a correction after a long pause erases the key typed since (walker-history-pause)", _WKB_Run.Bind(_WHL_AfterPause))
