; tests/unit/ai/actions/test_vision_request_routing.ahk

; ==============================================================================
; MODULE: Screen Reading Requests (Windows)
; DESCRIPTION:
; Where a request to a named backend goes and what it carries: the API entry
; that lends its key, the address of each dialect, the transport, the one more
; try without a refused field, and the prediction that gives way. Then who may
; still speak: a requester that is withdrawn sends nothing and is told nothing.
;
; ROOT CAUSE ENCODED:
; A screenshot sent with another provider's key, or after the AI was switched
; off, leaves the computer for a request nobody asked for.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_LVRQ_Entry(Id, Provider, Token, BaseUrl := "https://example.invalid/v1") {
	return Map("Id", Id, "Provider", Provider, "BaseUrl", BaseUrl, "Token", Token, "Model", "menu-model")
}

; Runs Body with the menu holding these API entries.
_LVRQ_WithEntries(Entries, ActiveId, Body) {
	Menu := _LPP_Menu()
	Menu["api_entries"] := Entries
	Menu["api_entry_id"] := ActiveId
	_LVCP_Run((Calls, Lines, Fx) => Body.Call(Fx, Lines), Menu)
}

; An engine with a prediction pending, and whether it gave way.
_LVRQ_ArmEngine() {
	global _LLM_Engine
	_LLM_Engine["request_id"] := 5
	_LLM_Engine["timer_active"] := true
	_LLM_Engine["request_plan"] := LLMRequestPlan(() => 0)
}

_LVRQ_AssertEngine(GaveWay, Why) {
	global _LLM_Engine
	AssertEqual(GaveWay ? 6 : 5, _LLM_Engine["request_id"], Why . ": the request in flight")
	AssertEqual(GaveWay ? false : true, _LLM_Engine["timer_active"], Why . ": the pending one")
	AssertEqual(GaveWay ? true : false, _LLM_Engine["request_plan"].LastSentMs is Integer, Why . ": the rate floor")
}





; =======================================
; =======================================
; ======= 2/ The backend's target =======
; =======================================
; =======================================

_LVRQ_Targets() {
	Entries := [_LVRQ_Entry("o", "openai", "key-o"), _LVRQ_Entry("a", "anthropic", "key-a", "https://a.invalid/v1/"),
		_LVRQ_Entry("g", "gemini", "key-g", "https://g.invalid/v1beta"), _LVRQ_Entry("bare", "mistral", "key-m", ""),
		_LVRQ_Entry("none", "groq", "")]
	Entries[4].Delete("BaseUrl")
	Entries[5].Delete("Token")
	_LVRQ_WithEntries(Entries, "o", Body)
	Body(Fx, Lines) {
		Reason := "stale"
		Near := _LLM_Vision_TryResolveTarget("local", "m", &Reason)
		AssertEqual("ollama", Near["format"], "the local server's dialect")
		AssertEqual(1, Near.Count, "and nothing else")
		AssertEqual("", Reason)
		for Row in [
			["openai", "openai", "https://example.invalid/v1/chat/completions", "key-o"],
			["anthropic", "anthropic", "https://a.invalid/v1/messages", "key-a"],
			["gemini", "gemini", "https://g.invalid/v1beta/models/vision-m:generateContent?key=key-g", "key-g"],
			["mistral", "openai", "https://api.mistral.ai/v1/chat/completions", "key-m"],
		] {
			Reason := "stale"
			Target := _LLM_Vision_TryResolveTarget(Row[1], "vision-m", &Reason)
			AssertEqual("", Reason, Row[1] . ": no refusal")
			AssertEqual(Row[2], Target["format"], Row[1] . ": its dialect")
			AssertEqual(Row[3], Target["url"], Row[1] . ": its address")
			AssertEqual(Row[1], Target["resolved"]["Provider"], Row[1] . ": its own entry")
			AssertEqual(Row[4], Target["resolved"]["Token"], Row[1] . ": its own key")
			AssertEqual("vision-m", Target["resolved"]["Model"], Row[1] . ": the vision model, not the menu's")
		}
	}
}
Test("screen reading: each backend has its dialect, address and key", _LVRQ_Targets)

_LVRQ_TargetRefusals() {
	_LVRQ_WithEntries([_LVRQ_Entry("bad", "openai", "key", "ftp://example.invalid")], "bad", Body)
	Body(Fx, Lines) {
		for Row in [
			["nope", "'nope' is not an API provider"],
			["gemini", "no API entry is configured for 'gemini'"],
			["openai", "the API entry for 'openai' has no usable key or address"],
		] {
			AssertEqual("", _LLM_Vision_TryResolveTarget(Row[1], "m", &Reason), Row[1])
			AssertEqual(Row[2], Reason, Row[1] . ": why")
			AssertEqual(0, Lines.Length, "asking quietly logs nothing")
			AssertEqual("", _LLM_Vision_ResolveTarget(Row[1], "m", "The agent"))
			AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "The agent refused: " . Row[2] . "."), Row[1] . ": in its caller's name")
			Lines.Length := 0
		}
		AssertEqual("ollama", _LLM_Vision_ResolveTarget("local", "m")["format"])
		AssertEqual(0, Lines.Length, "a reachable backend logs no refusal")
	}
}
Test("screen reading: an unreachable backend is refused with its reason", _LVRQ_TargetRefusals)





; ===================================================
; ===================================================
; ======= 3/ The API entry that lends its key =======
; ===================================================
; ===================================================

_LVRQ_ActiveEntryWins() {
	First := _LVRQ_Entry("a", "openai", "1"), Second := _LVRQ_Entry("b", "openai", "2")
	Other := _LVRQ_Entry("c", "mistral", "3"), Bare := Map("Provider", "openai")
	Answers := []
	for Row in [
		[[First, Second], "b", First, Second, "the active entry"],
		[[First, Second], "a", First, First, "the active entry, first"],
		[[First, Second], "c", First, First, "another provider's entry is active"],
		[[Other, First, Second], "c", First, First, "the first of its provider"],
		[[First, Bare], "", First, First, "no entry is active"],
		[[Bare, Second], "b", Second, Second, "an entry without an id is not the active one"],
		[[Other], "c", "", "", "none of its provider"],
		[[], "", "", "", "no entry at all"],
	] {
		_LVRQ_WithEntries(Row[1], Row[2], (Fx, Lines) => Answers.Push(_LLM_Vision_ProviderEntry("openai")))
		Found := Answers.Pop()
		AssertEqual(IsObject(Row[4]) ? ObjPtr(Row[4]) : "", IsObject(Found) ? ObjPtr(Found) : Found, Row[5])
	}
}
Test("screen reading: the active entry of the provider lends its key, else its first one", _LVRQ_ActiveEntryWins)

_LVRQ_BrokenMenuHasNoEntry() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Menu
		Whole := _LLM_Menu
		try {
			_LLM_Menu.Delete("api_entry_id")
			AssertEqual("secret", _LLM_Vision_ProviderEntry("openai")["Token"], "no active id: the first entry")
			_LLM_Menu["api_entries"] := "none"
			AssertEqual("", _LLM_Vision_ProviderEntry("openai"), "entries that are no list")
			_LLM_Menu.Delete("api_entries")
			AssertEqual("", _LLM_Vision_ProviderEntry("openai"), "no entries")
			_LLM_Menu := "broken"
			AssertEqual("", _LLM_Vision_ProviderEntry("openai"), "a menu that is no map")
			_LLM_Menu := unset
			AssertEqual("", _LLM_Vision_ProviderEntry("openai"), "a menu that is not built yet")
		} finally _LLM_Menu := Whole
	}
}
Test("screen reading: a menu without entries lends no key", _LVRQ_BrokenMenuHasNoEntry)





; ==========================
; ==========================
; ======= 4/ Sending =======
; ==========================
; ==========================

_LVRQ_SendGivesWay() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Target := Map("format", "ollama")
		OnSuccess := (*) => 0, OnFail := (*) => 0, Current := () => true
		for Row in [[true, "a request the user asked for"], [false, "an automatic one"]] {
			_LVRQ_ArmEngine()
			_LLM_Vision_Send(Target, "{}", OnSuccess, OnFail, Row[1], Current)
			_LVRQ_AssertEngine(Row[1], Row[2])
			Request := Fx.Ollama[A_Index]
			AssertEqual("{}", Request["body"], "the caller's body")
			AssertEqual(ObjPtr(OnSuccess), ObjPtr(Request["on_success"]))
			AssertEqual(ObjPtr(OnFail), ObjPtr(Request["on_fail"]))
			AssertEqual(ObjPtr(Current), ObjPtr(Request["requester_current"]), "under its requester")
		}
		_LVRQ_ArmEngine()
		AssertEqual(false, _LLM_Vision_Send(Target, "{}", OnSuccess, OnFail, true, _LATR_Current(0)))
		_LVRQ_AssertEngine(false, "a withdrawn requester")
		AssertEqual(false, _LLM_Vision_Send(Target, "{}", OnSuccess, OnFail, true, _LATR_Current(1)))
		_LVRQ_AssertEngine(true, "a requester withdrawn by the cancellation")
		AssertEqual(2, Fx.Ollama.Length, "neither sends")
	}
}
Test("screen reading: a prediction gives way to a request the user asked for only", _LVRQ_SendGivesWay)

; Without a test transport the request reaches the driver's own ones.
_LVRQ_NativeTransports() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_RemoteTransport, _LLM_Vision_OllamaTransport
		_LLM_Vision_RemoteTransport := 0, _LLM_Vision_OllamaTransport := 0
		OnSuccess := (*) => 0, OnFail := (*) => 0, Current := () => true
		Near := _LATR_Record(LLM_OllamaChat_Async, () =>
			_LLM_Vision_Send(Map("format", "ollama"), "{}", OnSuccess, OnFail, false, Current))
		AssertEqual(1, Near.Length, "the local server's transport")
		for Index, Value in ["{}", OnSuccess, OnFail, Current]
			AssertEqual(IsObject(Value) ? ObjPtr(Value) : Value, IsObject(Value) ? ObjPtr(Near[1][Index]) : Near[1][Index],
				"local argument " . Index)
		Target := _LLM_Vision_TryResolveTarget("openai", "gpt-4o-mini")
		Remote := _LATR_Record(LLM_RemotePostBody_Async, () =>
			_LLM_Vision_Send(Target, '{"model":"gpt-4o-mini"}', OnSuccess, OnFail, false, Current))
		AssertEqual(1, Remote.Length, "the provider's transport")
		Sent := Remote[1]
		AssertEqual(ObjPtr(Target["resolved"]), ObjPtr(Sent[1]), "the provider's entry")
		AssertEqual("https://example.invalid/v1/chat/completions", Sent[2])
		AssertEqual("gpt-4o-mini", JsonParse(Sent[3])["model"])
		AssertEqual(ObjPtr(OnSuccess), ObjPtr(Sent[4]))
		for Index, Value in Map(6, 0, 7, "", 8, 0)
			AssertEqual(Value, Sent[Index], "the default of argument " . Index)
		AssertEqual(ObjPtr(Current), ObjPtr(Sent[9]))
	}
}
Test("screen reading: a request reaches the driver's own transport", _LVRQ_NativeTransports)

_LVRQ_RefusedThinkingField() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_ThinkingRefused
		Saved := _LLM_ThinkingRefused
		Resolved := _LTO_Resolved("deepseek", "deepseek-chat")
		Fails := [], Current := () => true, OnSuccess := (*) => 0
		Refusal := _LLMRemote_FailInfo("http", 400, "Unknown parameter: thinking")
		try {
			_LLM_ThinkingRefused := Map()
			_LLM_Vision_Send(Map("format", "openai", "resolved", Resolved, "url", "https://example.invalid/chat"),
				'{"model":"deepseek-chat"}', OnSuccess, (Info := "") => Fails.Push(Info), false, Current)
			AssertEqual("disabled", JsonParse(Fx.Vision[1]["body"])["thinking"]["type"], "the first try turns thinking off")
			Fx.Vision[1]["on_fail"].Call(Refusal)
			AssertEqual(2, Fx.Vision.Length, "it is sent once more")
			AssertFalse(JsonParse(Fx.Vision[2]["body"]).Has("thinking"), "without the refused field")
			for Request in Fx.Vision {
				AssertEqual(ObjPtr(Resolved), ObjPtr(Request["resolved"]), "try " . A_Index . ": the same entry")
				AssertEqual("https://example.invalid/chat", Request["url"], "try " . A_Index . ": the same address")
				AssertEqual(ObjPtr(OnSuccess), ObjPtr(Request["on_success"]), "try " . A_Index . ": the same caller")
				AssertEqual(ObjPtr(Current), ObjPtr(Request["requester_current"]), "try " . A_Index . ": the same requester")
			}
			AssertEqual(0, Fails.Length)
			Fx.Vision[2]["on_fail"].Call(Refusal)
			AssertEqual(2, Fx.Vision.Length, "and not a third time")
			AssertEqual(1, Fails.Length, "the second refusal is the caller's")
		} finally _LLM_ThinkingRefused := Saved
	}
}
Test("screen reading: a provider refusing a thinking field gets the image once more without it",
	_LTO_WithoutListingFetch.Bind(_LVRQ_RefusedThinkingField))

_LVRQ_SendAfterTheToken() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Fails := []
		Target := Map("format", "ollama")
		OnFail := (Info := "") => Fails.Push(Info)
		_LVRQ_ArmEngine()
		_LLM_Vision_SendOnAccess(Target, "{}", (*) => 0, OnFail, false, _LATR_Current(0), false, Map("status", 401))
		_LLM_Vision_SendOnAccess(Target, "{}", (*) => 0, OnFail, false, _LATR_Current(0), true, 0)
		AssertEqual(0, Fails.Length + Fx.Ollama.Length, "a withdrawn requester hears nothing and sends nothing")
		_LLM_Vision_SendOnAccess(Target, "{}", (*) => 0, OnFail, false, () => true, false, Map("status", 401))
		AssertEqual(1, Fails.Length, "a refused token fails the request")
		AssertEqual("token_exchange", Fails[1]["reason"])
		AssertEqual(401, Fails[1]["status"])
		AssertEqual(0, Fx.Ollama.Length, "and sends nothing")
		_LLM_Vision_SendOnAccess(Target, "{}", (*) => 0, OnFail, false, () => true, true, 0)
		AssertEqual(1, Fx.Ollama.Length, "a token sends the body")
		_LVRQ_AssertEngine(false, "an automatic request")
	}
}
Test("screen reading: a request that waited for its token still belongs to its requester", _LVRQ_SendAfterTheToken)
