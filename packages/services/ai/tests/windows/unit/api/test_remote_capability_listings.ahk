; tests/unit/ai/api/test_remote_capability_listings.ahk

; ==============================================================================
; MODULE: Remote Capability Listings
; DESCRIPTION:
; The listing that says which reasoning controls a model takes: when it is asked
; behind a request, whose owner it has, and which answers replace the old one.
; Private stores come from test_remote_thinking_state.ahk; a fetch is held at
; the token exchange or refused before its transport, so no request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ==========================================
; ==========================================
; ======= 1/ The capability listings =======
; ==========================================
; ==========================================

_LRTS_Lacks(Lines) {
	global LLM_THINKING_FAMILIES, _LLM_RemoteCapabilities
	for Provider in ["listed", "stranger"]
		_LLM_RemoteCapabilities[Provider] := Map("records", _LRTS_Records(), "at", _LRTS_Now(), "pending", false)
	AssertEqual(0, _LLMRemoteCapabilityLacks("stranger", "unable"), "a provider without a listing lacks nothing")
	AssertEqual(0, _LLMRemoteCapabilityLacks("listed", "unheard"), "nor does a model the listing does not describe")
	AssertEqual(0, _LLMRemoteCapabilityLacks("unpaged", "unable"), "nor does a provider not read yet")
	Lacks := _LLMRemoteCapabilityLacks("listed", "unable")
	AssertTrue(Lacks.Call("toggle", "", '{"think":false}'), "a control the listing does not name is lacking")
	AssertEqual(1, _LRTS_CountLines(Lines, "Model unable of provider 'listed' lacks the toggle control (its listing): skipped."))
	AssertFalse(_LLMRemoteCapabilityLacks("listed", "able").Call("toggle", "", '{"think":false}'), "a named one is not")
	AssertEqual(1, Lines.Length, "only a skipped control is logged")
	LLM_THINKING_FAMILIES := []
	AssertEqual(0, _LLMRemoteCapabilityLacks("listed", "unable"), "without the families table nothing is skipped")
}
Test("remote capabilities: only a described model lacks a control", _LRTS_Run.Bind(_LRTS_Lacks))

_LRTS_RefreshAdmission(Lines) {
	global LLM_THINKING_FAMILIES, _LLM_RemoteCapabilities
	AssertEqual(false, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("stranger", "m")), "a provider without a listing is not asked")
	AssertEqual(false, _LLMRemoteRefreshCapabilities(Map()), "nor is a record naming none")
	Now := _LRTS_Now()
	; [the cached listing, whether it is asked again]; one hour is its lifetime
	Rows := [
		["read just now", Map("at", Now, "pending", false), false],
		["read 50 minutes ago", Map("at", Now - 3000, "pending", false), false],
		["being read", Map("at", Now - 9999, "pending", true), false],
		["read an hour ago", Map("at", Now - 3601, "pending", false), true]
	]
	TestTimersHeld(AskEach)
	AskEach() {
		for Row in Rows {
			_LLM_RemoteCapabilities := Map("listed", Row[2])
			AssertEqual(Row[3], _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")), "a listing " . Row[1])
		}
		AssertEqual(0, _LRTS_CountLines(Lines, "requested."), "nothing is asked before the request that needs it has left")
	}
	_LRAW_Elapse(60)
	AssertEqual(1, _LRTS_CountLines(Lines, "Capability listing of provider listed requested."), "a stale listing is asked once")
	LLM_THINKING_FAMILIES := []
	_LLM_RemoteCapabilities := Map()
	AssertEqual(false, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")), "without the families table nothing is asked")
}
Test("remote capabilities: a missing or stale listing is asked once, later", _LRTS_Run.Bind(_LRTS_RefreshAdmission))

_LRTS_FetchRefused(Lines) {
	global _LLM_RemoteCapabilities
	Old := _LRTS_Records()
	_LLM_RemoteCapabilities := Map("listed", Map("records", Old, "at", 5, "pending", false))
	TestTimersHeld(() => (AssertEqual(true, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m"))),
		AssertEqual(true, _LLM_RemoteCapabilities["listed"]["pending"], "a second request asks nothing meanwhile"),
		AssertEqual(false, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")))))
	TestTimerTurn()
	Entry := _LLM_RemoteCapabilities["listed"]
	AssertEqual(false, Entry["pending"], "a listing that cannot be sent is no longer awaited")
	_LRTS_AssertNear(_LRTS_Now(), Entry["at"], "its next attempt waits for the lifetime")
	AssertEqual(ObjPtr(Old), ObjPtr(Entry["records"]), "and the old listing keeps serving")
	AssertEqual(1, _LRTS_CountLines(Lines, "Capability listing of provider listed could not be sent"))
}
Test("remote capabilities: a listing that cannot be sent keeps the old one", _LRTS_Run.Bind(_LRTS_FetchRefused))

_LRTS_FetchOwner() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, ExchangeLines) {
		_LRTS_Run(_Body)
		_Body(Lines) {
			global LTE_PROVIDER, _LLM_RemoteCapabilities, _LLM_AuxOwners, LLM_REMOTE_READY_PING_DEADLINE_MS
			LLM_REMOTE_READY_PING_DEADLINE_MS := 60000
			; The token exchange holds the listing before any transport
			Resolved := Map("Provider", LTE_PROVIDER, "BaseUrl", "https://own.invalid/v1", "StoredKey", _LTE_Key(), "Token", "")
			AssertEqual(true, _LLMRemoteRefreshCapabilities(Resolved))
			_LTE_Pump()
			Owner := _LLM_AuxOwners["api_capabilities:" . LTE_PROVIDER]
			AssertEqual("api", Owner["backend"])
			AssertEqual("https://own.invalid/v1", Owner["endpoint"])
			AssertEqual(LTE_PROVIDER, Owner["identity"])
			AssertEqual(true, Owner["listing"], "the whole answer is asked for")
			AssertEqual("limit=5", Owner["listing_query"], "in its largest page")
			_LTE_Pump()
			AssertEqual(1, Posts.Length, "the listing waits for its token")
			_LTE_Answer(Posts[1], "", 503)
			AssertFalse(LLM_AuxIsCurrent(Owner))
			AssertEqual(false, _LLM_RemoteCapabilities[LTE_PROVIDER]["pending"], "a refused listing ends the fetch")
			AssertFalse(_LLM_RemoteCapabilities[LTE_PROVIDER].Has("records"))
			AssertEqual(1, _LRTS_CountLines(Lines, "Capability listing of provider " . LTE_PROVIDER . " unavailable (status=0)"))
		}
	}
}
Test("remote capabilities: a listing has its own owner and page", _LRTS_FetchOwner)

_LRTS_FetchUnpaged() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, ExchangeLines) {
		_LRTS_Run(_Body)
		_Body(Lines) {
			global LTE_PROVIDER, LLM_THINKING_FAMILIES, _LLM_AuxOwners, LLM_REMOTE_READY_PING_DEADLINE_MS
			LLM_REMOTE_READY_PING_DEADLINE_MS := 60000
			LLM_THINKING_FAMILIES.Capability["providers"][LTE_PROVIDER] := "anthropic"
			AssertEqual(true, _LLMRemoteRefreshCapabilities(Map("Provider", LTE_PROVIDER, "StoredKey", _LTE_Key(), "Token", "")))
			_LTE_Pump()
			Owner := _LLM_AuxOwners["api_capabilities:" . LTE_PROVIDER]
			AssertEqual("", Owner["listing_query"], "a listing without a page query asks for none")
			AssertEqual("", Owner["endpoint"], "and a record without an address names none")
		}
	}
}
Test("remote capabilities: a listing without a page query asks for none", _LRTS_FetchUnpaged)

_LRTS_ListingAnswers(Lines) {
	global _LLM_RemoteCapabilities
	Good := '{"data":[{"id":"new","supported_parameters":["think"]}]}'
	; [answer, whether the listing is replaced, log words]
	Rows := [
		[false, false, "unavailable (status=0): kept the old one."],
		[Map("body", Good), false, "unavailable (status=0): kept the old one."],
		[Map("status", 199, "body", Good), false, "unavailable (status=199)"],
		[Map("status", 200, "body", Good), true, "1 model(s) described."],
		[Map("status", 299, "body", Good), true, "1 model(s) described."],
		[Map("status", 300, "body", Good), false, "unavailable (status=300)"],
		[Map("status", 503, "body", Good), false, "unavailable (status=503)"],
		[Map("status", "200", "body", Good), false, "unavailable (status=200)"],
		[Map("status", 200, "body", "<html>"), false, "could not be read (unreadable)."],
		[Map("status", 200, "body", '{"data":1}'), false, "could not be read (unreadable)."],
		[Map("status", 200), false, "could not be read (unreadable)."]
	]
	for Index, Row in Rows {
		; A provider of its own, so the logger never folds two equal lines
		Provider := "listed" . Index
		_LLM_RemoteCapabilities := Map(Provider, Map("records", _LRTS_Records(), "at", 5, "pending", true))
		Lines.Length := 0
		_LLMRemoteCapabilitiesDone(Provider, "openrouter", Row[1])
		Entry := _LLM_RemoteCapabilities[Provider]
		AssertEqual(false, Entry["pending"], "answer " . Index . " ends the fetch")
		_LRTS_AssertNear(_LRTS_Now(), Entry["at"], "answer " . Index . " is dated")
		AssertEqual(Row[2], Entry["records"].Has("new"), "answer " . Index . " replaces the listing")
		AssertEqual(!Row[2], Entry["records"].Has("able"), "answer " . Index . " keeps the old listing")
		AssertEqual(1, Lines.Length, "answer " . Index . " is logged once")
		AssertContains(Lines[1], Row[3], "answer " . Index)
	}
}
Test("remote capabilities: only a readable 2xx answer replaces a listing", _LRTS_Run.Bind(_LRTS_ListingAnswers))
