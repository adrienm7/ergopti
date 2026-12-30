; packages/services/ai/tests/windows/unit/api/test_model_capabilities_boundaries.ahk

; ==============================================================================
; MODULE: Model Capabilities Boundaries
; DESCRIPTION:
; The edges of _shared/ai/data/model_capabilities.ahk the shared corpus does
; not reach: every refusal of its configuration, the listing entries it cannot
; describe, the flags that mean "not supported", and the cache at its time to
; live.
;
; ROOT CAUSE ENCODED:
; Only an explicit "not supported" may skip a control: a flag read one way too
; far sends a reasoning model a request without its off switch.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Configuration =======
; ================================
; ================================

; A decoded capability_listing with one member replaced or removed.
_LMCB_Config(Name := "", Value := unset) {
	Raw := Map("ttl_hours", 2, "providers", Map("open_router2", "openrouter", "anthropic", "anthropic",
		"gemini", "gemini"), "page_query", Map("anthropic", "limit=1000", "gemini", "pageSize=5", "_note", 7))
	if (Name != "") {
		if IsSet(Value)
			Raw[Name] := Value
		else
			Raw.Delete(Name)
	}
	return Raw
}

; Fails unless Callback throws a ValueError whose message is exactly Reason.
_LMCB_Refused(Raw, Reason, Label) {
	Message := "(accepted)"
	try LLM_ModelCapsParseConfig(Raw)
	catch ValueError as Refusal
		Message := Refusal.Message
	AssertEqual(Reason, Message, Label)
}

_LMCB_ConfigIsRead() {
	Config := LLM_ModelCapsParseConfig(_LMCB_Config())
	AssertEqual(7200, Config["ttl_sec"])
	AssertEqual(3, Config["providers"].Count)
	AssertEqual("openrouter", Config["providers"]["open_router2"])
	AssertEqual(2, Config["page_query"].Count, "a comment key is no query")
	AssertEqual("limit=1000", Config["page_query"]["anthropic"])
	AssertEqual("pageSize=5", Config["page_query"]["gemini"])
	AssertEqual(3600, LLM_ModelCapsParseConfig(_LMCB_Config("ttl_hours", 1))["ttl_sec"])
}
Test("LLM model capabilities bounds: a valid configuration is read whole", _LMCB_ConfigIsRead)

_LMCB_ConfigRefusals() {
	_LMCB_Refused([], "capability_listing must be an object.", "not an object")
	_LMCB_Refused(0, "capability_listing must be an object.", "absent")
	Hours := "capability_listing.ttl_hours must be a positive integer."
	_LMCB_Refused(_LMCB_Config("ttl_hours"), Hours, "no ttl")
	for Value in [0, -1, 1.5, "2"]
		_LMCB_Refused(_LMCB_Config("ttl_hours", Value), Hours, "ttl " . Value)
	Providers := "capability_listing.providers must be a non-empty object."
	_LMCB_Refused(_LMCB_Config("providers"), Providers, "no providers")
	_LMCB_Refused(_LMCB_Config("providers", []), Providers, "providers array")
	_LMCB_Refused(_LMCB_Config("providers", Map()), Providers, "providers empty")
	Entry := "capability_listing.providers holds an invalid entry "
	_LMCB_Refused(_LMCB_Config("providers", Map("Open", "openrouter")), Entry . "Open.", "upper case id")
	_LMCB_Refused(_LMCB_Config("providers", Map("a-b", "openrouter")), Entry . "a-b.", "dash in id")
	_LMCB_Refused(_LMCB_Config("providers", Map(" a", "openrouter")), Entry . " a.", "leading space")
	_LMCB_Refused(_LMCB_Config("providers", Map("a ", "openrouter")), Entry . "a .", "trailing space")
	_LMCB_Refused(_LMCB_Config("providers", Map("p", 1)), Entry . "p.", "listing no string")
	_LMCB_Refused(_LMCB_Config("providers", Map("p", "openai")), Entry . "p.", "unknown listing")
	Query := "capability_listing.page_query must be an object."
	_LMCB_Refused(_LMCB_Config("page_query"), Query, "no page_query")
	_LMCB_Refused(_LMCB_Config("page_query", []), Query, "page_query array")
	Bad := "capability_listing.page_query holds an invalid entry "
	_LMCB_Refused(_LMCB_Config("page_query", Map("openai", "limit=1")), Bad . "openai.", "unknown listing")
	_LMCB_Refused(_LMCB_Config("page_query", Map("gemini", 1)), Bad . "gemini.", "query no string")
	for Value in ["limit", "limit=", "=1", "limit=a", "a_b=1", "limit=1&x=2", " limit=1", "limit=1 "]
		_LMCB_Refused(_LMCB_Config("page_query", Map("gemini", Value)), Bad . "gemini.", "query " . Value)
}
Test("LLM model capabilities bounds: a malformed configuration is refused with its reason", _LMCB_ConfigRefusals)





; ==================================
; ==================================
; ======= 2/ Listing entries =======
; ==================================
; ==================================

; The records of a decoded answer written as JSON.
_LMCB_Parse(Listing, Text, &Reason := "") {
	return LLM_ModelCapsParse(Listing, JsonParse(Text), &Reason)
}

_LMCB_OpenRouterEntries() {
	Records := _LMCB_Parse("openrouter", '{"data":[1,{"supported_parameters":[]},{"id":7,"supported_parameters":[]},'
		. '{"id":"none"},{"id":"text","supported_parameters":"a"},{"id":"mixed","supported_parameters":["a",1]},'
		. '{"id":"ok","supported_parameters":["a","b"]},{"id":"ok","supported_parameters":["z"]},'
		. '{"id":"bare","supported_parameters":[]}]}', &Reason)
	AssertEqual("", Reason)
	AssertEqual(2, Records.Count)
	AssertEqual(2, Records["ok"]["params"].Count, "the first entry of an id wins")
	AssertTrue(Records["ok"]["params"].Has("a") && Records["ok"]["params"].Has("b"))
	AssertEqual(1, Records["ok"]["params"]["a"], "a listed parameter is a flag, as every stated support")
	AssertEqual(0, Records["bare"]["params"].Count)
}
Test("LLM model capabilities bounds: an OpenRouter entry it cannot describe is left out", _LMCB_OpenRouterEntries)

_LMCB_AnthropicEntries() {
	Records := _LMCB_Parse("anthropic", '{"data":[{"id":1,"capabilities":{}},{"capabilities":{}},{"id":"nocaps"},'
		. '{"id":"list","capabilities":[]},{"id":"plain","capabilities":{"thinking":1,"effort":[]}},'
		. '{"id":"full","capabilities":{"thinking":{"supported":true,"types":{"on":{"supported":true},'
		. '"off":{"supported":false},"two":{"supported":2},"text":{"supported":"no"},"bare":{},"flat":0}},'
		. '"effort":{"supported":false,"low":{"supported":false}}}},'
		. '{"id":"odd","capabilities":{"thinking":{"supported":2,"types":7},"effort":{}}}]}')
	AssertEqual(3, Records.Count)
	AssertEqual(0, Records["plain"].Count, "a capability that is no object says nothing")
	Full := Records["full"]
	AssertEqual(1, Full["thinking"]["supported"])
	AssertEqual(2, Full["thinking"]["types"].Count, "only a flag of 0 or 1 is kept")
	AssertEqual(1, Full["thinking"]["types"]["on"])
	AssertEqual(0, Full["thinking"]["types"]["off"])
	AssertEqual(0, Full["effort"]["supported"])
	AssertEqual(1, Full["effort"]["levels"].Count)
	AssertEqual(0, Full["effort"]["levels"]["low"])
	AssertEqual("", Records["odd"]["thinking"]["supported"])
	AssertEqual(0, Records["odd"]["thinking"]["types"].Count)
	AssertEqual("", Records["odd"]["effort"]["supported"])
}
Test("LLM model capabilities bounds: an Anthropic entry keeps only the flags it states", _LMCB_AnthropicEntries)

_LMCB_GeminiEntries() {
	Records := _LMCB_Parse("gemini", '{"models":[{"thinking":true},{"name":3,"thinking":true},{"name":"models/none"},'
		. '{"name":"models/two","thinking":2},{"name":"models/word","thinking":"yes"},'
		. '{"name":"models/half","thinking":0.5},{"name":"models/yes","thinking":true},'
		. '{"name":"models/no","thinking":false},{"name":"tuned/models/x","thinking":true}]}')
	AssertEqual(3, Records.Count)
	AssertEqual(1, Records["yes"]["gemini_thinking"])
	AssertEqual(0, Records["no"]["gemini_thinking"])
	AssertEqual(1, Records["tuned/models/x"]["gemini_thinking"], "only a leading models/ is dropped")
}
Test("LLM model capabilities bounds: a Gemini entry needs its name and a boolean thinking", _LMCB_GeminiEntries)

_LMCB_ParseRefusals() {
	for Row in [["openai", '{"data":[]}', "unsupported"], [1, '{"data":[]}', "unsupported"],
		["openrouter", '[1]', "unreadable"], ["openrouter", '{"models":[]}', "unreadable"],
		["anthropic", '{"data":{}}', "unreadable"], ["gemini", '{"data":[]}', "unreadable"]] {
		Reason := "stale"
		AssertEqual("", _LMCB_Parse(Row[1], Row[2], &Reason), "row " . A_Index)
		AssertEqual(Row[3], Reason, "row " . A_Index)
	}
	Reason := "stale"
	AssertEqual(0, _LMCB_Parse("openrouter", '{"data":[]}', &Reason).Count)
	AssertEqual("", Reason)
}
Test("LLM model capabilities bounds: an answer it cannot read is refused with its reason", _LMCB_ParseRefusals)

_LMCB_ListingIsBounded() {
	Items := []
	loop 2001
		Items.Push(Map("name", "models/m" . A_Index, "thinking", 1))
	Records := LLM_ModelCapsParse("gemini", Map("models", Items))
	AssertEqual(2000, Records.Count)
	AssertTrue(Records.Has("m2000") && !Records.Has("m2001"), "the first two thousand are kept")
}
Test("LLM model capabilities bounds: a listing keeps two thousand models", _LMCB_ListingIsBounded)





; ====================================
; ====================================
; ======= 3/ Records and lacks =======
; ====================================
; ====================================

_LMCB_RecordLookup() {
	Records := Map("m", "bare", "models/q", "full", "q", "other")
	AssertEqual("bare", LLM_ModelCapsRecord(Records, "m"))
	AssertEqual("bare", LLM_ModelCapsRecord(Records, "models/m"))
	AssertEqual("full", LLM_ModelCapsRecord(Records, "models/q"), "the exact id comes first")
	AssertEqual("", LLM_ModelCapsRecord(Records, "x/models/m"))
	AssertEqual("", LLM_ModelCapsRecord(Records, "z"))
	AssertEqual("", LLM_ModelCapsRecord("", "m"))
	AssertEqual("", LLM_ModelCapsRecord(Records, 5))
	AssertEqual("", LLM_ModelCapsRecord(Map(5, "number"), 5), "a model that is no text has no record")
}
Test("LLM model capabilities bounds: a record is found by the id a request names", _LMCB_RecordLookup)

_LMCB_Lacks(Record, Kind, Level := "", Fields := '{"a":1}') {
	return LLM_ModelCapsLacks(Record, Kind, Level, Fields) ? 1 : 0
}

_LMCB_Stated(Node, Supported, Flags) {
	return Map(Node[1], Map("supported", Supported, Node[2], Flags))
}

_LMCB_LacksOnlyWhatIsStated() {
	Listed := Map("params", Map("a", 1, "b", 1))
	AssertEqual(0, _LMCB_Lacks(Listed, "toggle", , '{"a":1,"b":2}'))
	AssertEqual(1, _LMCB_Lacks(Listed, "toggle", , '{"a":1,"c":2}'))
	AssertEqual(0, _LMCB_Lacks("", "toggle"))
	for Kind, Node in Map("anthropic_thinking", ["thinking", "types"], "anthropic_effort", ["effort", "levels"]) {
		AssertEqual(1, _LMCB_Lacks(_LMCB_Stated(Node, 0, Map()), Kind, "x"), Kind . " not supported")
		AssertEqual(1, _LMCB_Lacks(_LMCB_Stated(Node, 0, Map("x", 1)), Kind, 5), Kind . " not supported, number level")
		AssertEqual(1, _LMCB_Lacks(_LMCB_Stated(Node, 1, Map("x", 0)), Kind, "x"), Kind . " level not supported")
		AssertEqual(1, _LMCB_Lacks(_LMCB_Stated(Node, "", Map("x", 0)), Kind, "x"))
		AssertEqual(0, _LMCB_Lacks(_LMCB_Stated(Node, 1, Map("x", 1)), Kind, "x"), Kind . " supported")
		AssertEqual(0, _LMCB_Lacks(_LMCB_Stated(Node, "", Map()), Kind, "x"), Kind . " unstated")
		AssertEqual(0, _LMCB_Lacks(_LMCB_Stated(Node, 1, Map(5, 0)), Kind, 5), Kind . " a number names no level")
		AssertEqual(0, _LMCB_Lacks(_LMCB_Stated(Node, 0, Map()), "effort", "x"), "another control is not spoken of")
		AssertEqual(0, _LMCB_Lacks(_LMCB_Stated(Node, 0, Map()), "gemini_level", "x"))
		AssertEqual(0, _LMCB_Lacks(Map(), Kind, "x"), Kind . " without a node")
	}
	AssertEqual(0, _LMCB_Lacks(Map("thinking", Map("supported", 0, "types", Map())), "anthropic_effort", "x"))
	AssertEqual(0, _LMCB_Lacks(Map("effort", Map("supported", 0, "levels", Map())), "anthropic_thinking", "x"))
	for Kind in ["gemini_budget", "gemini_level"] {
		AssertEqual(1, _LMCB_Lacks(Map("gemini_thinking", 0), Kind, 1), Kind)
		AssertEqual(0, _LMCB_Lacks(Map("gemini_thinking", 1), Kind, 1), Kind)
		AssertEqual(0, _LMCB_Lacks(Map("gemini_thinking", "0"), Kind, 1), "only a decoded 0 says no")
		AssertEqual(0, _LMCB_Lacks(Map(), Kind, 1), Kind)
	}
	AssertEqual(0, _LMCB_Lacks(Map("gemini_thinking", 0), "toggle"))
}
Test("LLM model capabilities bounds: a control is lacking only when the listing says so", _LMCB_LacksOnlyWhatIsStated)





; ========================
; ========================
; ======= 4/ Cache =======
; ========================
; ========================

_LMCB_CacheFetchBounds() {
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Map(), "p", 50, 10))
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Map("p", Map()), "p", 50, 10), "never fetched")
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Map("p", Map("at", 0)), "p", 50, 10), "stale with no fetch under way")
	Cache := Map("p", Map("at", 100, "pending", false))
	AssertEqual(0, LLM_ModelCapsNeedsFetch(Cache, "p", 100, 10))
	AssertEqual(0, LLM_ModelCapsNeedsFetch(Cache, "p", 109, 10))
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Cache, "p", 110, 10))
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Cache, "p", 99, 10), "a time ahead of the clock")
	AssertEqual(1, LLM_ModelCapsNeedsFetch(Cache, "q", 100, 10))
	Cache["p"]["pending"] := true
	AssertEqual(0, LLM_ModelCapsNeedsFetch(Cache, "p", 500, 10))
}
Test("LLM model capabilities bounds: a listing is fetched again at its time to live", _LMCB_CacheFetchBounds)

_LMCB_CacheBeginAndFinish() {
	Cache := Map()
	AssertEqual("", LLM_ModelCapsRecords(Cache, "p"))
	LLM_ModelCapsBegin(Cache, "p")
	AssertEqual(1, Cache["p"]["pending"])
	AssertEqual("", LLM_ModelCapsRecords(Cache, "p"))
	Records := Map("m", 1)
	LLM_ModelCapsFinish(Cache, "p", Records, 42)
	AssertEqual(0, Cache["p"]["pending"])
	AssertEqual(42, Cache["p"]["at"])
	AssertTrue(LLM_ModelCapsRecords(Cache, "p") == Records)
	LLM_ModelCapsBegin(Cache, "p")
	AssertTrue(LLM_ModelCapsRecords(Cache, "p") == Records, "the old listing serves during a fetch")
	LLM_ModelCapsFinish(Cache, "p", "", 43)
	AssertEqual(43, Cache["p"]["at"])
	AssertTrue(LLM_ModelCapsRecords(Cache, "p") == Records, "a failed fetch keeps them")
	LLM_ModelCapsFinish(Cache, "q", "", 44)
	AssertEqual(44, Cache["q"]["at"])
	AssertEqual(0, Cache["q"]["pending"])
	AssertEqual("", LLM_ModelCapsRecords(Cache, "q"))
}
Test("LLM model capabilities bounds: a fetch marks, replaces and keeps what it should", _LMCB_CacheBeginAndFinish)
