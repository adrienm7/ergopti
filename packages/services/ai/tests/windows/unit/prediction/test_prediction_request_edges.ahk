; packages/services/ai/tests/windows/unit/prediction/test_prediction_request_edges.ahk

; ==============================================================================
; MODULE: Prediction Request Edges (Windows)
; DESCRIPTION:
; The sentence a rewrite takes when the user typed several spaces after it, and
; the name under which a request that could not be told its failure is logged.
; The transport scene is that of test_ollama_async_admission.ahk.
;
; ROOT CAUSE ENCODED:
; A finished sentence followed by two spaces read as blank has nothing to
; rewrite; a failure logged without a name leads the reader nowhere.
; ==============================================================================

#Requires AutoHotkey v2.0

_LPDE_SpacesAfterTheSentence() {
	for Tail in ["", " ", "  ", " `t ", "  `r`n"]
		AssertEqual("Fin." . Tail, LLM_Rewrite_SentenceSpan("Fin." . Tail),
			"a finished sentence followed by " . StrLen(Tail) . " spacing characters")
	AssertEqual("Ok ?  ", LLM_Rewrite_SentenceSpan("Bonjour. Ok ?  "), "only the last sentence is taken")
}
Test("prediction request edges: a finished sentence stays rewritable after several spaces", _LPDE_SpacesAfterTheSentence)

; No server address is known, and the requester raises when it is told so.
_LPDE_UntoldFailureIsNamed(S) {
	global LLM_OLLAMA_BASE_URL, _LLM_Ollama_Async
	Raise(*) {
		throw Error("probe")
	}
	LLM_OLLAMA_BASE_URL := ""
	AssertEqual(7001, _OAAD_Generate(S, S.Script(true, Raise)))
	S.Happened("named on_fail", "the callback that could not run")
	AssertEqual(0, _LLM_Ollama_Async.Count, "the request takes no slot")
}
Test("prediction request edges: a requester that raises on a failure is logged by name", _OAAD_In.Bind(_LPDE_UntoldFailureIsNamed))
