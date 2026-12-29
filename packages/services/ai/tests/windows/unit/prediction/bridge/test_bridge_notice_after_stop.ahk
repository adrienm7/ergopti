; packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_notice_after_stop.ahk

; ==============================================================================
; MODULE: LLM Bridge Notice After A Stop (Windows)
; DESCRIPTION:
; A typed character announced without its field, once the predictions were stopped:
; the live field is no longer the bridge's, so nothing of it is read or told.
;
; ROOT CAUSE ENCODED:
; A field that is no longer bound was used as one, and the keystroke ended on an error.
; ==============================================================================

#Requires AutoHotkey v2.0





_LWNS_Stopped() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer
		_LLM_Bridge_Active := false
		AssertEqual("", _LBF_Raised(() => AssertEqual(0, _LLM_Bridge_NotifyChar("b", "older"), "the notice is refused")),
			"without an error")
		AssertEqual("", _LBF_Order(State), "and nobody is told or asked")
		AssertEqual("ab", _LLM_Bridge_Buffer, "the text already held is left as it was")
	}
}
Test("LLM bridge notice: a character typed after a stop is told to nobody", _LWNS_Stopped)
