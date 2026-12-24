; tests/unit/ai/api/test_remote_thinking_state.ahk

; ==============================================================================
; MODULE: Remote Thinking Controls State
; DESCRIPTION:
; What the driver remembers about turning a model's reasoning off: the refused
; fields it keeps across restarts, the capability listings it fetches behind a
; request, and the single retry a refused field earns. A small families table
; and private stores replace the shipped ones; a listing's fetch is held at the
; token exchange or refused before its transport, so no request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Two reasoning families, one that only takes the default sampling, and
; capability listings for "listed" (with a page query) and "unpaged".
_LRTS_Table() {
	global LTE_PROVIDER
	return '{"refusal_expiry_days": 1, "ollama_think_levels": ["low"],'
		. ' "capability_listing": {"ttl_hours": 1, "providers": {"listed": "openrouter", "unpaged": "anthropic", "'
		. LTE_PROVIDER . '": "openrouter"}, "page_query": {"openrouter": "limit=5"}},'
		. ' "families": [{"models": ["qwen*"], "controls": [{"kind": "toggle", "intent": "off"}]},'
		. ' {"models": ["oss*"], "controls": [{"kind": "effort", "intent": "lowest", "level": "low"}]},'
		. ' {"models": ["fixed*"], "controls": [], "default_sampling_only": true},'
		. ' {"models": ["*"], "controls": [{"kind": "toggle", "intent": "off"}]}]}'
}

; Runs Body(Lines) on private thinking stores, then puts the driver's back.
_LRTS_Run(Body) {
	global LLM_THINKING_FAMILIES, _LLM_ThinkingRefused, _LLM_RemoteCapabilities, _LLM_Remote_RetryOf, _LLM_Remote_Async
	global LLM_REMOTE_READY_PING_DEADLINE_MS, _LLM_AuxOwners, _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEBUG_ENABLED
	Saved := { Families: LLM_THINKING_FAMILIES, Refused: _LLM_ThinkingRefused, Listings: _LLM_RemoteCapabilities,
		Retries: _LLM_Remote_RetryOf, Requests: _LLM_Remote_Async, Budget: LLM_REMOTE_READY_PING_DEADLINE_MS,
		Owners: _LLM_AuxOwners, Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED, Debug: _LOGGER_DEBUG_ENABLED,
		Stored: ST_Get("llm_thinking_refused", "") }
	Lines := []
	try {
		LLM_THINKING_FAMILIES := LLM_ThinkingOffParseFamilies(_LRTS_Table())
		_LLM_ThinkingRefused := Map()
		_LLM_RemoteCapabilities := Map()
		_LLM_Remote_RetryOf := Map()
		_LLM_Remote_Async := Map()
		_LLM_AuxOwners := Map()
		; Without a budget a capability fetch is refused before its transport
		LLM_REMOTE_READY_PING_DEADLINE_MS := 0
		_LOGGER_INFO_ENABLED := true
		_LOGGER_DEBUG_ENABLED := true
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body(Lines)
	} finally {
		Left := []
		for Kind, Owner in _LLM_AuxOwners
			Left.Push(Owner)
		for Owner in Left
			_LLM_AuxRetireOwner(Owner, false)
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
		_LOGGER_DEBUG_ENABLED := Saved.Debug
		LLM_REMOTE_READY_PING_DEADLINE_MS := Saved.Budget
		_LLM_AuxOwners := Saved.Owners
		_LLM_Remote_Async := Saved.Requests
		_LLM_Remote_RetryOf := Saved.Retries
		_LLM_RemoteCapabilities := Saved.Listings
		_LLM_ThinkingRefused := Saved.Refused
		LLM_THINKING_FAMILIES := Saved.Families
		if (Saved.Stored is Map)
			ST_Set("llm_thinking_refused", Saved.Stored)
		else
			ST_Delete("llm_thinking_refused")
	}
}

_LRTS_CountLines(Lines, Needle) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Needle, true) > 0
	return Count
}

; A resolved request of Provider for Model whose dialect carries both controls.
_LRTS_Resolved(Provider, Model, Fmt := "openai") {
	return Map("Provider", Provider, "Model", Model, "Format", Fmt, "BaseUrl", "https://x.invalid/v1", "Token", "k",
		"ThinkingDialect", Map("toggle", '{"think":false}', "effort", '{"effort_level":"$level"}'))
}

; Seconds since 1970, counted from a known one: 2020-01-01 is 1577836800.
_LRTS_Now() {
	return 1577836800 + DateDiff(A_NowUTC, "20200101000000", "Seconds")
}

_LRTS_AssertNear(Expected, Actual, Message) {
	AssertTrue(Actual is Integer && Abs(Actual - Expected) <= 2, Message . " - expected about " . Expected . ", actual " . String(Actual))
}

; Lets every timer due within Ms run.
_LRTS_Elapse(Ms) {
	Started := A_TickCount
	while (A_TickCount - Started < Ms)
		Sleep(1)
}





; =====================================
; =====================================
; ======= 2/ The families table =======
; =====================================
; =====================================

; Loads thinking_off.json with this text from a private shared root; "" leaves
; the file absent.
_LRTS_LoadTable(Text) {
	global _SharedDir
	static Serial := 0
	Serial += 1
	SavedDir := _SharedDir
	SavedEncoding := A_FileEncoding
	Root := A_Temp . "\ergopti-thinking-table-" . DllCall("GetCurrentProcessId") . "-" . Serial
	try {
		DirCreate(Root . "\ai\data")
		if (Text != "")
			FileAppend(Text, Root . "\ai\data\thinking_off.json", "UTF-8-RAW")
		_SharedDir := Root
		FileEncoding("CP1252")
		_LLMRemote_LoadThinkingFamilies()
	} finally {
		FileEncoding(SavedEncoding)
		_SharedDir := SavedDir
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

_LRTS_Families(Lines) {
	global LLM_THINKING_FAMILIES
	LLM_THINKING_FAMILIES := []
	_LRTS_LoadTable(_LRTS_Table())
	AssertEqual(4, LLM_THINKING_FAMILIES.Length, "every family of the table is loaded")
	AssertEqual(0, Lines.Length)
	_LRTS_LoadTable('{"refusal_expiry_days": 1, "ollama_think_levels": ["low"], "capability_listing":'
		. ' {"ttl_hours": 1, "providers": {"listed": "openrouter"}, "page_query": {}},'
		. ' "families": [{"models": ["a"], "controls": [], "clé": 1}]}')
	AssertEqual(0, LLM_THINKING_FAMILIES.Length, "a malformed table turns nothing off")
	AssertEqual(1, _LRTS_CountLines(Lines, "thinking_off.json is unreadable (family 1 has an unknown key clé.)"),
		"and its fault is named as it is written")
	LLM_THINKING_FAMILIES := [1]
	_LRTS_LoadTable("")
	AssertEqual(0, LLM_THINKING_FAMILIES.Length, "a missing table turns nothing off")
}
Test("remote thinking: the families table is loaded whole or not at all", _LRTS_Run.Bind(_LRTS_Families))

_LRTS_OllamaThink(Lines) {
	AssertEqual("false", LLM_OllamaThink("qwen3:4b"), "a model with a switch is turned off")
	AssertEqual(0, Lines.Length, "which is the ordinary case, not logged")
	AssertEqual('"low"', LLM_OllamaThink("oss-20b"), "a model without one gets its lowest level")
	AssertEqual(1, _LRTS_CountLines(Lines, 'Ollama think for model oss-20b: "low".'))
}
Test("remote thinking: an Ollama model is turned off, or down to its lowest level", _LRTS_Run.Bind(_LRTS_OllamaThink))





; =====================================
; =====================================
; ======= 3/ The refused fields =======
; =====================================
; =====================================

_LRTS_StoreReading(Lines) {
	global _LLM_ThinkingRefused, LLM_THINKING_FAMILIES
	_LRTS_AssertNear(_LRTS_Now(), _LLMRemoteEpochNow(), "the store is stamped in epoch seconds")
	Known := _LLM_ThinkingRefused
	AssertEqual(ObjPtr(Known), ObjPtr(_LLMRemoteThinkingRefused()), "a store already read is not read again")

	Now := _LRTS_Now()
	ST_Set("llm_thinking_refused", Map("p|m", Map("think", Now - 100)))
	_LLM_ThinkingRefused := 0
	Lines.Length := 0
	Read := _LLMRemoteThinkingRefused()
	AssertEqual(1, Read.Count)
	AssertEqual(Now - 100, Read["p|m"]["think"], "a stored refusal holds after a restart")
	AssertEqual(0, Lines.Length, "a sound store is read in silence")

	ST_Set("llm_thinking_refused", Map("p|m", Map("think", Now - 100), "nobody", Map("think", Now)))
	_LLM_ThinkingRefused := 0
	AssertEqual(1, _LLMRemoteThinkingRefused().Count, "a malformed entry is dropped alone")
	AssertEqual(1, _LRTS_CountLines(Lines, "1 malformed refused thinking field entr(ies) dropped."))

	; Nothing stored: nothing dropped
	ST_Delete("llm_thinking_refused")
	Lines.Length := 0
	_LLM_ThinkingRefused := 0
	AssertEqual(0, _LLMRemoteThinkingRefused().Count)
	AssertEqual(0, _LRTS_CountLines(Lines, "malformed refused thinking field"), "an absent store is no malformed one")

	; No families table, so no lifetime: nothing is remembered
	ST_Set("llm_thinking_refused", Map("p|m", Map("think", _LRTS_Now())))
	LLM_THINKING_FAMILIES := []
	_LLM_ThinkingRefused := 0
	AssertEqual(0, _LLMRemoteThinkingRefused().Count, "without the table no refusal is kept")
}
Test("remote thinking: refused fields are read back once, malformed ones dropped", _LRTS_Run.Bind(_LRTS_StoreReading))

_LRTS_RefusalRecorded(Lines) {
	global _LLM_ThinkingRefused
	Resolved := _LRTS_Resolved("plain", "qwen3")
	Body := '{"a":1,"think":false}'
	AssertEqual(true, _LLMRemoteThinkingRefusal(Resolved, _LLMRemote_FailInfo("http", 400, "unknown field think"), [["think"]], &Body))
	AssertEqual('{"a":1}', Body, "the refused field leaves the body")
	_LRTS_AssertNear(_LRTS_Now(), _LLM_ThinkingRefused["plain|qwen3"]["think"], "the refusal is remembered with its time")
	Stored := ST_Get("llm_thinking_refused", "")
	AssertTrue(Stored is Map && Stored.Has("plain|qwen3"), "and stored for the next start")
	AssertEqual(0, _LRTS_CountLines(Lines, "could not be saved"))
	AssertEqual(1, _LRTS_CountLines(Lines, "Provider 'plain' refused the thinking field 'think' for model qwen3: sent once more"))

	Body := '{"think":false}'
	AssertEqual(true, _LLMRemoteThinkingRefusal(Map(), _LLMRemote_FailInfo("http", 400, "think"), [["think"]], &Body))
	AssertTrue(_LLM_ThinkingRefused.Has("|"), "a record naming neither provider nor model is kept as such")
	AssertEqual(1, _LRTS_CountLines(Lines, "Provider '' refused the thinking field 'think' for model : sent once more"))

	; A value the store cannot write: the refusal holds for the session
	_LLM_ThinkingRefused := Map("other|m", Map("think", {}))
	Body := '{"think":false}'
	AssertEqual(true, _LLMRemoteThinkingRefusal(Resolved, _LLMRemote_FailInfo("http", 400, "think"), [["think"]], &Body))
	AssertTrue(_LLM_ThinkingRefused["plain|qwen3"].Has("think"))
	AssertEqual(1, _LRTS_CountLines(Lines, "The refused thinking fields could not be saved"))
}
Test("remote thinking: a refused field is removed, remembered and stored", _LRTS_Run.Bind(_LRTS_RefusalRecorded))

_LRTS_RefusalIgnored(Lines) {
	global _LLM_ThinkingRefused
	Resolved := _LRTS_Resolved("plain", "qwen3")
	Rows := [
		["no failure record", 0],
		["another status", _LLMRemote_FailInfo("http", 500, "unknown field think")],
		["no status", Map("message", "unknown field think")],
		["another field", _LLMRemote_FailInfo("http", 400, "unknown field top_k")]
	]
	for Row in Rows {
		Body := '{"think":false}'
		AssertEqual(false, _LLMRemoteThinkingRefusal(Resolved, Row[2], [["think"]], &Body), Row[1] . " refuses no field")
		AssertEqual('{"think":false}', Body, "the body is kept with " . Row[1])
	}
	Body := '{"a":1}'
	AssertEqual(false, _LLMRemoteThinkingRefusal(Resolved, Map("status", 400), [["a"]], &Body), "a refusal without a message names no field")
	AssertEqual(0, _LLM_ThinkingRefused.Count, "nothing is remembered")
}
Test("remote thinking: any other failure refuses no field", _LRTS_Run.Bind(_LRTS_RefusalIgnored))

_LRTS_RefusalStoreFull(Lines) {
	global _LLM_ThinkingRefused, LLM_THINKING_OFF_MAX_REFUSALS
	loop LLM_THINKING_OFF_MAX_REFUSALS
		_LLM_ThinkingRefused["full|" . A_Index] := Map("think", _LRTS_Now())
	ST_Delete("llm_thinking_refused")
	Body := '{"think":false}'
	AssertEqual(true, _LLMRemoteThinkingRefusal(_LRTS_Resolved("plain", "qwen3"), _LLMRemote_FailInfo("http", 400, "think"),
		[["think"]], &Body), "a full store still corrects the request")
	AssertEqual("{}", Body)
	_LRTS_AssertNear(_LRTS_Now(), _LLM_ThinkingRefused["plain|qwen3"]["think"], "the refusal holds for the session")
	AssertEqual("", ST_Get("llm_thinking_refused", ""), "but is not stored")
	AssertEqual(1, _LRTS_CountLines(Lines, "The refused thinking fields are full: 'think' for model qwen3 is not remembered."))
}
Test("remote thinking: a full store keeps a refusal for the session only", _LRTS_Run.Bind(_LRTS_RefusalStoreFull))





; ==========================================
; ==========================================
; ======= 4/ The capability listings =======
; ==========================================
; ==========================================

; A listing in which only "able" takes the toggle's field.
_LRTS_Records() {
	return Map("able", Map("params", Map("think", 1)), "unable", Map("params", Map("top_p", 1)))
}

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
	for Row in Rows {
		_LLM_RemoteCapabilities := Map("listed", Row[2])
		AssertEqual(Row[3], _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")), "a listing " . Row[1])
	}
	AssertEqual(0, _LRTS_CountLines(Lines, "requested."), "nothing is asked before the request that needs it has left")
	_LRTS_Elapse(60)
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
	AssertEqual(true, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")))
	AssertEqual(true, _LLM_RemoteCapabilities["listed"]["pending"], "a second request asks nothing meanwhile")
	AssertEqual(false, _LLMRemoteRefreshCapabilities(_LRTS_Resolved("listed", "m")))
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





; ====================================
; ====================================
; ======= 5/ Completing a body =======
; ====================================
; ====================================

_LRTS_ApplyControls(Lines) {
	global _LLM_ThinkingRefused, _LLM_RemoteCapabilities
	AssertEqual('{"a":1,"think":false}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "qwen3"), '{"a":1}', &Added))
	AssertEqual(1, Added.Length)
	AssertEqual("think", Added[1][1], "the added field is reported")
	AssertEqual(1, _LRTS_CountLines(Lines, "Thinking off: family 1 applies to model qwen3 through provider 'plain' (toggle)."))
	AssertEqual('{"a":1,"effort_level":"low"}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "oss-20b"), '{"a":1}'))

	; A control the body already sets, or one refused before, adds nothing
	Lines.Length := 0
	AssertEqual('{"think":true}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "qwen3"), '{"think":true}', &Added))
	AssertEqual(0, Added.Length)
	_LLM_ThinkingRefused := Map("plain|qwen3", Map("think", 5), "|qwen3", Map("think", 5), "plain|", Map("think", 5))
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "qwen3"), '{"a":1}'), "a refused field is not sent again")
	Unnamed := _LRTS_Resolved("plain", "qwen3")
	Unnamed.Delete("Provider")
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(Unnamed, '{"a":1}'), "a record naming no provider has its own refusals")
	Unnamed := _LRTS_Resolved("plain", "qwen3")
	Unnamed.Delete("Model")
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(Unnamed, '{"a":1}'), "as has one naming no model")
	AssertEqual(0, Lines.Length, "nothing added, nothing logged")

	Bare := _LRTS_Resolved("plain", "qwen4")
	Bare.Delete("ThinkingDialect")
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(Bare, '{"a":1}'), "a provider without a dialect takes no control")

	; The listing behind the request, and the control it says is lacking
	_LLM_RemoteCapabilities := Map("listed", Map("records", _LRTS_Records(), "at", _LRTS_Now(), "pending", false))
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("listed", "unable"), '{"a":1}'), "a lacking control is not sent")
	AssertEqual('{"a":1,"think":false}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("listed", "able"), '{"a":1}'))
	_LLM_RemoteCapabilities := Map()
	_LLMRemoteApplyThinkingOff(_LRTS_Resolved("listed", "able"), '{"a":1}')
	AssertEqual(true, _LLM_RemoteCapabilities["listed"]["pending"], "a missing listing is asked behind the request")
	TestTimerTurn()
}
Test("remote thinking: a request carries its family's control, once and unless refused", _LRTS_Run.Bind(_LRTS_ApplyControls))

_LRTS_DefaultSampling(Lines) {
	Note := "accepts only the default sampling: no temperature is sent."
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "fixed-1"), '{"a":1,"temperature":0.30}'),
		"a model with a fixed sampling gets no temperature")
	AssertEqual(1, _LRTS_CountLines(Lines, "Model fixed-1 " . Note))
	AssertEqual('{"a":1}', _LLMRemoteApplyThinkingOff(_LRTS_Resolved("plain", "fixed-1"), '{"a":1}'))
	AssertEqual(1, _LRTS_CountLines(Lines, Note), "a body without one is left as it is")
	Kept := _LRTS_Resolved("plain", "qwen3")
	AssertEqual('{"temperature":0.30,"think":false}', _LLMRemoteApplyThinkingOff(Kept, '{"temperature":0.30}'),
		"any other model keeps its temperature")
}
Test("remote thinking: a model with a fixed sampling gets no temperature", _LRTS_Run.Bind(_LRTS_DefaultSampling))

_LRTS_CompleteBody(Lines) {
	global LLM_AGENT_FORMAT
	Fields := Map("kwargs", '{"on":false}', "n", "2")
	; [format, request fields, body]
	Rows := [
		["openai", Map(), '{"a":1,"think":false}'],
		["openai", "", '{"a":1,"think":false}'],
		["openai", Map("n", "2"), '{"a":1,"n":2,"think":false}'],
		["openai", Fields, '{"a":1,"kwargs":{"on":false},"n":2,"think":false}'],
		["anthropic", Fields, '{"a":1,"think":false}'],
		["gemini", Fields, '{"a":1,"think":false}'],
		[LLM_AGENT_FORMAT, Fields, '{"a":1}'],
		["backboard", Fields, '{"a":1}'],
		["decisions", Fields, '{"a":1}']
	]
	for Row in Rows {
		Resolved := _LRTS_Resolved("plain", "qwen3", Row[1])
		Resolved["RequestFields"] := Row[2]
		AssertEqual(Row[3], _LLMRemoteCompleteBody(Resolved, '{"a":1}', &Added), "a " . Row[1] . " body")
		AssertEqual(InStr(Row[3], "think") ? 1 : 0, Added.Length, "the thinking paths added to a " . Row[1] . " body")
	}
	Undeclared := _LRTS_Resolved("plain", "qwen3")
	AssertEqual('{"a":1,"think":false}', _LLMRemoteCompleteBody(Undeclared, '{"a":1}'), "a provider declaring no field")
	Undeclared.Delete("Format")
	AssertEqual('{"a":1}', _LLMRemoteCompleteBody(Undeclared, '{"a":1}'), "a record naming no format")
	; Nothing to add: the body is not even read
	Untouched := _LRTS_Resolved("plain", "qwen3")
	Untouched["ThinkingDialect"] := Map()
	AssertEqual("not json", _LLMRemoteCompleteBody(Untouched, "not json"))
}
Test("remote thinking: a body written whole is completed as its format allows", _LRTS_Run.Bind(_LRTS_CompleteBody))





; ===================================
; ===================================
; ======= 6/ The single retry =======
; ===================================
; ===================================

_LRTS_RetryAlias(Lines) {
	global _LLM_Remote_RetryOf, _LLM_Remote_Async
	_LLM_Remote_Async[72] := Map("cancelled", false)
	_LLM_Remote_Async[73] := Map("cancelled", true)
	AssertEqual(72, _LLMRemoteRetryOf(1, 72), "the retry's id is handed on")
	AssertEqual(72, _LLM_Remote_RetryOf[1], "a live retry answers for the original")
	for Row in [[2, 0], [3, 71], [4, 73]] {
		AssertEqual(Row[2], _LLMRemoteRetryOf(Row[1], Row[2]))
		AssertFalse(_LLM_Remote_RetryOf.Has(Row[1]), "retry " . Row[2] . " is not live, so it answers for nothing")
	}
}
Test("remote retry: only a live retry answers for the original request", _LRTS_Run.Bind(_LRTS_RetryAlias))

_LRTS_RetryFailure(Lines) {
	Refused := _LLMRemote_FailInfo("http", 400, "unknown field think")
	Sent := [], Heard := []
	OnFail := (Args*) => Heard.Push(Args)
	_State(Retried, Body) {
		return Map("resolved", _LRTS_Resolved("plain", "qwen3"), "added", [["think"]], "body", Body, "retried", Retried,
			"send", (Text, Fail) => Sent.Push([Text, Fail]))
	}
	State := _State(false, '{"a":1,"think":false}')
	_LLMRemoteThinkingRetryFail(State, OnFail, Refused)
	AssertEqual(1, Sent.Length, "a refused field earns one more request")
	AssertEqual('{"a":1}', Sent[1][1], "without that field")
	AssertEqual(ObjPtr(OnFail), ObjPtr(Sent[1][2]), "whose failure is the caller's")
	AssertEqual(0, Heard.Length)
	AssertEqual(true, State["retried"])
	_LLMRemoteThinkingRetryFail(State, OnFail, Refused, "more")
	AssertEqual(1, Sent.Length, "and never a second one")
	AssertEqual(1, Heard.Length)
	AssertEqual(ObjPtr(Refused), ObjPtr(Heard[1][1]), "the failure is handed on whole")
	AssertEqual("more", Heard[1][2])

	_LLMRemoteThinkingRetryFail(_State(false, '{"think":false}'), OnFail, _LLMRemote_FailInfo("http", 500, "think"))
	AssertEqual(2, Heard.Length, "another failure is the caller's at once")
	_LLMRemoteThinkingRetryFail(_State(false, ""), OnFail, Refused)
	AssertEqual(3, Heard.Length, "as is a failure of a request with no body")
	_LLMRemoteThinkingRetryFail(_State(false, '{"think":false}'), OnFail)
	AssertEqual(4, Heard.Length, "and one that says nothing")
	AssertEqual(0, Heard[4].Length)
	_LLMRemoteThinkingRetryFail(_State(true, '{"think":false}'), 0, Refused)
	AssertEqual(1, Sent.Length)
}
Test("remote retry: a refused thinking field is sent again once, any other failure is not", _LRTS_Run.Bind(_LRTS_RetryFailure))
