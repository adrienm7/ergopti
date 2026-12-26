; tests/unit/ai/api/remote/test_remote_readiness_edges.ahk

; ==============================================================================
; MODULE: Remote Readiness And Listing Edges (Windows)
; DESCRIPTION:
; The one-shot timers of a readiness probe, the lines a listing leaves, what
; an answer without its container means, and the refused thinking fields when
; their store fails. The fixtures are those of the readiness, listing and
; thinking tests.
;
; ROOT CAUSE ENCODED:
; A repeating timer behind a probe keeps asking a provider long after the menu
; closed; a store that fails in silence asks for a refused field at each start.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The Probe's Timers =======
; =====================================
; =====================================

_RRY_Timers(Env) {
	global LLM_REMOTE_READY_PING_POLL_MS
	Armed := []
	Env.Http.Ready := false
	_LTSO_With([[LLM_AuxSchedule, (Self, Owner, Fn, Period) => Armed.Push(Period)]], _Probe)
	AssertEqual("-60000|" . -LLM_REMOTE_READY_PING_POLL_MS, _LMCT_Joined(Armed), "its budget, then its cadence, each once")
	_Probe() {
		Entry := Map("Id", "e", "Provider", "alpha", "Token", "k")
		LLM_RemoteIsReady_Async(Entry, Env.OnResult, 0, _LRRP_Port(Env))
		Env.Continue.Call(_LRRP_Direct())
	}
	AssertEqual(0, Env.Results.Length, "nothing is told yet")
}
Test("remote edge: a probe's timers fire once each", _LRRP_Run.Bind(_RRY_Timers))

_RRY_Lines(Env) {
	Port := _LRRP_Port(Env)
	Port["resolve_proxy"] := (*) => _LRC_Raise("no route")
	LLM_RemoteIsReady_Async(Map("Id", "e", "Provider", "alpha", "Token", "k"), Env.OnResult, 0, Port)
	_LRRP_AssertHeard(Env, false, "a proxy that cannot be asked")
	AssertEqual(1, _LRRP_CountLines(Env, "Readiness proxy admission failed."))
	Env.Http.Ready := "broken"
	_LLMRemote_PollReady(Env.Http, Env.OnResult, A_TickCount, 60000, _LRRP_Owner())
	AssertEqual(1, _LRRP_CountLines(Env, "PollReady WaitForResponse threw COM error — abandoning: the connection dropped"))
}
Test("remote edge: a probe that cannot go on leaves its line", _LRRP_Run.Bind(_RRY_Lines))





; ===========================
; ===========================
; ======= 2/ Listings =======
; ===========================
; ===========================

_RRY_ListingLines(Posts, Lines) {
	Owner := LLM_RemoteListModels_Async(_LTE_Entry(), (*) => 0)
	AssertEqual(1, _LRTS_CountLines(Lines, "Remote model listing requested (provider=token_fixture)."))
	AssertTrue(LLM_AuxIsCurrent(Owner))
	; The key exchange starts on the next turn: it must meet the fixture's transport.
	_LTE_Pump()
	AssertEqual(1, Posts.Length)
	for Row in [[false, "Remote model listing unavailable (provider=p)."], [Map("status", 200, "body", "x"), "Remote model listing could not be read (provider=p)."],
			[Map("status", 200, "body", '{"data":[{"id":"a"},{"id":"b"}]}'), "Remote model listing: 2 model(s) for provider p."]] {
		_LLMRemote_ListingDone("openai", "p", (*) => 0, Row[1])
		AssertEqual(1, _LRTS_CountLines(Lines, Row[2]), "one line")
	}
	Refused := LLM_RemoteListModels_Async(Map("Id", "d", "Provider", "decide", "Token", "k"), (*) => 0)
	AssertEqual("api_listing:d", Refused["kind"], "a provider without a listing still gives its owner back")
}
Test("remote edge: each listing leaves its line", _LRML_Run.Bind(_RRY_ListingLines))

; The rows of a page keep one order, capitals first, whatever order they came in.
_RRY_KnownOrder() {
	Plan := LLM_ApiListingPlan(Map("model", "m", "extras", ["b", "A", "a", "B", "two words"]), 0)
	Names := []
	for Row in Plan["models"]
		Names.Push(Row["model"])
	AssertEqual("m|A|B|a|b", _LMCT_Joined(Names))
	AssertEqual(1, LLM_ApiListingPlan(Map("model", "m"), 0)["models"].Length, "without extras, the configured model alone")
	AssertEqual(0, LLM_ApiListingIds("openai", Map("data", []))["ids"].Length, "an empty listing holds no name")
}
Test("remote edge: the known models are listed in one order", _RRY_KnownOrder)





; =======================================
; =======================================
; ======= 3/ Answers And Refusals =======
; =======================================
; =======================================

_RRY_MissingContainers() {
	global LLM_AGENT_FORMAT
	for Fmt in ["openai", "anthropic", "gemini", LLM_AGENT_FORMAT] {
		State := _LLMRemoteParseStructuredRootState(Fmt, Map("unrelated", 1))
		AssertEqual(3, State.Count, Fmt)
		AssertEqual(false, State["recognized"], Fmt . ": an answer without its container is not one of this format")
		AssertEqual("", State["text"], Fmt)
		AssertEqual("unsupported_shape", State["reason"], Fmt)
	}
}
Test("remote edge: an answer without its container says so", _RRY_MissingContainers)

_RRY_BrokenStore(Lines) {
	global _LLM_ThinkingRefused
	_LLM_ThinkingRefused := 0
	_LTSO_With([[ST_Get, (Self, *) => _LRC_Raise("the disk is gone")]], () => AssertEqual(0, _LLMRemoteThinkingRefused().Count))
	AssertEqual(1, _LRTS_CountLines(Lines, "The refused thinking fields could not be read (the disk is gone); they are learned again."))
	AssertEqual(0, _LRTS_CountLines(Lines, "malformed refused thinking field"), "what was not read is not malformed")
	Body := '{"model":"m","think":false}'
	_LTSO_With([[ST_Set, (Self, *) => _LRC_Raise("the disk is gone")]], () => AssertTrue(_LLMRemoteThinkingRefusal(_LRTS_Resolved("p", "m"),
		_LLMRemote_FailInfo("provider_error", 400, "Unknown parameter: think"), [["think"]], &Body)))
	AssertEqual(1, _LRTS_CountLines(Lines, "The refused thinking fields could not be saved; they hold until the next restart."))
	AssertEqual('{"model":"m"}', Body, "the request goes on without the field")
}
Test("remote edge: a store that fails is told, and the request goes on", _LRTS_Run.Bind(_RRY_BrokenStore))

; The listing is asked once the request that needs it has left, and once only.
_RRY_CapabilityTimer(Lines) {
	Armed := []
	_LTSO_With([[SetTimer, (Self, Fn, Period) => Armed.Push(Period)]],
		() => AssertEqual(true, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m"))))
	AssertEqual("-1", _LMCT_Joined(Armed))
}
Test("remote edge: a capability listing is asked at the next turn, once", _LRTS_Run.Bind(_RRY_CapabilityTimer))
