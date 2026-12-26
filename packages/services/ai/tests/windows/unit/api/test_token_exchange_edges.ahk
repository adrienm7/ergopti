; tests/unit/ai/api/test_token_exchange_edges.ahk

; ==============================================================================
; MODULE: API Token Exchange, Edges
; DESCRIPTION:
; The instants and texts where an exchange changes its answer: a pause that ends
; between two readings of the clock, a cache without its token, keys that would
; share a slot, and the reasons its journal gives.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the exchange's clock reading each of Times in turn, then the last.
_LTEE_AtTimes(Times, Body) {
	_LLM_TokenExchange_Now.DefineProp("Call", {Call: (*) => Times.Length > 1 ? Times.RemoveAt(1) : Times[1]})
	try Body.Call()
	finally _LLM_TokenExchange_Now.DeleteProp("Call")
}

_LTEE_PauseEnds() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Slot := _LTES_Slot(), Heard := []
		Ask() => LLM_TokenExchange_Prepare(LTE_PROVIDER, _LTES_Auth(), _LTE_Key(), (Ok, Failure) => Heard.Push(Ok))
		Slot["retry_at"] := 100, Slot["failure"] := Map("refusal", "x")
		_LTEE_AtTimes([99, 99], Ask)
		AssertEqual(1, Heard.Length, "one second early the refusal still answers")
		_LTEE_AtTimes([99, 100], Ask)
		AssertEqual(1, Heard.Length, "at its very second the refusal is over")
		AssertEqual(1, Slot["waiters"].Length)
		AssertEqual(true, Slot["pending"], "an exchange starts though the first reading was still in the pause")
		_LTE_Pump(), _LTE_Pump()
		AssertEqual(1, Posts.Length)
	}
}
Test("Token exchange edges: a pause that ends between two readings starts the exchange", _LTEE_PauseEnds)

_LTEE_Cache() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Refresh := 0
		AssertEqual(false, LLM_TokenExchange_State(_LTES_Auth(), Map("expires_at", 5000), 1, &Refresh), "no token in the cache")
		AssertEqual(true, Refresh)
		AssertEqual(true, LLM_TokenExchange_State(_LTES_Auth(), Map("expires_at", 5000, "token", "t"), 1, &Refresh))
		AssertFalse(_LLM_TokenExchange_Slot("a", "bc") == _LLM_TokenExchange_Slot("ab", "c"), "a pair never reads as another one")
	}
}
Test("Token exchange edges: a cache needs its token, and a slot its exact pair", _LTEE_Cache)

_LTEE_Told() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Provider := LTE_PROVIDER, Slot := _LTES_Slot()
		_LTES_Suspended(() => _LLM_TokenExchange_Begin(Slot, Provider, _LTES_Auth(), _LTE_Key()))
		AssertEqual(1, _LVS_LinesMentioning(Lines, "Access token of provider '" . Provider . "' not asked: the driver is paused."))
		_LLM_TokenExchange_Begin(Slot, Provider, _LTES_Auth(), "")
		AssertEqual(1, _LVS_LinesMentioning(Lines, "Access token of provider '" . Provider . "' cannot be asked: the key is empty."))
		_LLM_TokenExchange_OnAnswer(Slot, Provider, _LTES_Auth(), Map("pause_revoked", true))
		AssertEqual(1, _LVS_LinesMentioning(Lines, "Access token of provider '" . Provider . "' cancelled because the driver was paused."))
	}
}
Test("Token exchange edges: each end without a request is told", _LTEE_Told)

_LTEE_Poll() {
	Asked := []
	Http := {Status: 200, ResponseText: "", ResponseEncodingValid: true, ManagedPauseRevoked: false, ManagedTransport: false}
	Http.DefineProp("WaitForResponse", {Call: (Self, Seconds) => (Asked.Push(Seconds), true)})
	_LLM_TokenExchange_Poll(Http, (*) => 0)
	AssertEqual(1, Asked.Length)
	AssertEqual(0, Asked[1], "a poll never waits on the driver's thread")
}
Test("Token exchange edges: a poll does not wait", _LTEE_Poll)

_LTEE_ConfigBoolean() {
	for Text, Expected in Map("maybe", 0, "2", 0, "", 0, "true", 1) {
		Read := "kept"
		AssertEqual(Expected, LLM_Option_TryParseConfigBoolean(Text, &Read), "<" . Text . ">")
		AssertEqual(Expected, Read, "a refused text reads as false: <" . Text . ">")
	}
	Read := "kept"
	AssertEqual(false, LLM_Option_TryParseConfigBoolean([], &Read))
	AssertEqual(0, Read)
}
Test("Token exchange edges: a refused setting leaves no earlier value", _LTEE_ConfigBoolean)
