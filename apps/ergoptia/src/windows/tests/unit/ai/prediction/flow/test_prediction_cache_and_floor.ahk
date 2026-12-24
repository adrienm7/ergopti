; tests/unit/ai/prediction/flow/test_prediction_cache_and_floor.ahk

; ==============================================================================
; MODULE: Answers Replayed and Requests Postponed (Windows)
; DESCRIPTION:
; When a fired request needs no call, because its text already had an answer or
; was typed along one, and when it must wait for the interval the user set
; between two requests, keeping everything it was fired with.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_fire_flow.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Cached answers =======
; =================================
; =================================

; Leaves the engine with the answers of an earlier request on LastCtx.
_LXH_Remember(World, LastCtx, Results, Override := 0) {
	global _LLM_Engine
	_LXF_Fire(LastCtx, Override)
	_LLM_Engine["last_ctx"] := LastCtx
	_LLM_Engine["last_results"] := Results
	_LLM_Engine["last_semantic_signature"] := _LLM_Engine["active_request_signature"]
	World.Clear()
}

_LXH_SameContextIsReplayed() {
	_LXA_Run(Map("min_request_interval_ms", 0), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXH_Remember(World, LXF_BUFFER, [" acheter du pain", " voir"])
		_LXF_Fire()
		AssertEqual("http_cancel chain_timing final", World.Order(), "the request in flight goes, the answer comes back")
		AssertEqual("", World.Last("http_cancel")["spare"], "nothing in flight is spared")
		Paint := World.Last("final")
		AssertEqual(" acheter du pain| voir", Paint["texts"])
		AssertEqual(1, Paint["active"])
		AssertEqual(42, Paint["meta"]["offer_id"])
		AssertEqual("exact_cache", _LLM_Engine["performance_request"].Path)
		_LLM_Engine["last_results"] := [" voir"]
		World.Clear()
		_LXF_Fire()
		AssertEqual("http_cancel chain_timing final", World.Order(), "a single answer is replayed as well")
	}
}
Test("LLM fire: the same text gets its last answer back without a request", _LXH_SameContextIsReplayed)

; Changes one term of a valid cache at a time: each sends a request.
_LXH_CacheMisses() {
	for LastCtx in [LXF_BUFFER, "Demain je vais"]
		for Broken in ["none", "other text", "other case", "no results", "empty results", "text results",
				"other settings", "forgotten text"]
			_LXA_Run(Map("min_request_interval_ms", 0), _LXH_AssertCacheMiss.Bind(LastCtx, Broken))
}
_LXH_AssertCacheMiss(LastCtx, Broken, World) {
	global _LLM_Engine
	_LXH_Remember(World, LastCtx, [" au marché acheter du pain"])
	switch Broken {
		case "other text": _LLM_Engine["last_ctx"] := StrReplace(LastCtx, "vais", "vois")
		case "other case": _LLM_Engine["last_ctx"] := StrReplace(LastCtx, "Demain", "demain")
		case "no results": _LLM_Engine.Delete("last_results")
		case "empty results": _LLM_Engine["last_results"] := []
		case "text results": _LLM_Engine["last_results"] := " au marché acheter du pain"
		case "other settings": _LLM_Engine["last_semantic_signature"] := "older"
		case "forgotten text":
			_LLM_Engine["last_ctx"] := ""
			_LLM_Engine["last_results"] := [LXF_BUFFER . " acheter du pain"]
	}
	_LXF_Fire()
	Hit := Broken == "none"
	AssertEqual(Hit ? "http_cancel chain_timing final" : "chain_start loading post", World.Order(),
		"'" . LastCtx . "' with " . Broken)
}
Test("LLM fire: a cached answer is replayed for its own text, settings and results only", _LXH_CacheMisses)

; What was typed since the answer is taken off the answers it agrees with.
_LXH_TypedPastTheAnswer() {
	_LXA_Run(Map("min_request_interval_ms", 0), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXH_Remember(World, "Demain je vais", [" au marché", " Au marché couvert", " à la mer", " au", " au parc"])
		_LXF_Fire("Demain je vais au")
		AssertEqual("http_cancel chain_timing final", World.Order())
		AssertEqual("", World.Last("http_cancel")["spare"])
		Paint := World.Last("final")
		AssertEqual(" marché| parc", Paint["texts"], "answers that differ, or were typed whole, are dropped")
		AssertEqual(1, Paint["active"])
		AssertEqual(42, Paint["meta"]["offer_id"])
		AssertEqual("prefix_cache", _LLM_Engine["performance_request"].Path)
		_LXH_Remember(World, "Demain je vais", [" à la mer", " au"])
		_LXF_Fire("Demain je vais au")
		AssertEqual("chain_start post", World.Order(), "no answer agrees: the model is asked, what is shown stays")
	}
}
Test("LLM fire: typing along an answer keeps what is left of it", _LXH_TypedPastTheAnswer)

; A cached rewrite would be typed without the erasure it needs.
_LXH_RewriteIsNeverReplayed() {
	for LastCtx in ["ok pr jd 14h", "ok pr jd"]
		_LXA_Run(Map("min_request_interval_ms", 0), _LXH_AssertRewriteIsAsked.Bind(LastCtx))
}
_LXH_AssertRewriteIsAsked(LastCtx, World) {
	Override := Map("profile_id", "rewrite")
	_LXH_Remember(World, LastCtx, [" 14h précises"], Override)
	_LXF_Fire("ok pr jd 14h", Override)
	AssertEqual("chain_start loading post", World.Order())
}
Test("LLM fire: a rewrite is asked for each time", _LXH_RewriteIsNeverReplayed)





; =============================================
; =============================================
; ======= 2/ The floor between requests =======
; =============================================
; =============================================

_LXH_FloorPostpones() {
	for Index, Row in [[1, 1], [0, 1], [250, 250]]
		_LXA_Run(Map(), _LXH_AssertFloor.Bind(Row[1], Row[2]))
}
_LXH_AssertFloor(DelayMs, Expected, World) {
	global _LLM_Engine
	Plan := _LXF_Plan(Map("action", "defer", "delay_ms", DelayMs))
	_LLM_Engine["request_plan"] := Plan
	Override := Map("profile_id", "advanced", "live", true)
	_LXF_Fire(, Override)
	AssertEqual("arm", World.Order(), "nothing is shown or sent before the floor")
	AssertEqual(Expected, World.Timer.Armed[1]["delay"])
	AssertTrue(_LLM_Engine["timer_active"] == true)
	AssertTrue(_LLM_Engine["pending_timer"] == World.Timer.Armed[1]["callback"])
	AssertEqual(0, Plan.Sent.Length, "a postponed request is not counted as sent")
	AssertTrue(Plan.Asked[1] == false, "a live request is an automatic one")
	Plan.Decision := Map("action", "send")
	World.Timer.Armed[1]["callback"].Call()
	AssertEqual("arm chain_start loading post", World.Order())
	AssertEqual(1, Plan.Sent.Length, "the call that left starts the next interval")
	AssertTrue(Plan.Sent[1] > 0 && Plan.Sent[1] <= A_TickCount)
	AssertEqual(LXF_BUFFER, World.Posts[1]["ctx"])
	AssertEqual("advanced", _LLM_Engine["request_prompt_override"]["profile_id"])
	AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(_LLM_Engine["request_accept_source"]))
}
Test("LLM fire: a request below the floor is sent when the interval ends", _LXH_FloorPostpones)
