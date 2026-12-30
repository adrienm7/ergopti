; tests/unit/ai/api/test_remote_catalogue_values.ahk

; ==============================================================================
; MODULE: Remote API Values
; DESCRIPTION:
; The pure half of the remote API, table by table: what each format serves,
; which address, key and model an entry resolves to, how a credential is
; written for curl, how an answer is classified, counted and priced.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Provider formats =======
; ===================================
; ===================================

_LRV_FormatServes() {
	for Row in [["openai", true, true], ["anthropic", true, true], ["gemini", true, true],
			["perplexity_agent", true, false], ["backboard", true, false], ["decisions", false, false],
			["OpenAI", false, false], ["", false, false], ["unknown", false, false], [0, false, false]] {
		AssertEqual(Row[2], LLM_RemoteFormatServes(Row[1], "chat"), "chat over '" . Row[1] . "'")
		AssertEqual(Row[3], LLM_RemoteFormatServes(Row[1], "images"), "images over '" . Row[1] . "'")
		AssertEqual(false, LLM_RemoteFormatServes(Row[1], "audio"), "nothing else over '" . Row[1] . "'")
	}
}
Test("Remote values: what each format serves", _LRV_FormatServes)

_LRV_ProviderFormats() {
	_LRL_Run(_Body)
	_Body(Fx) {
		for Row in [["fx", "openai", true], ["fx_anthropic", "anthropic", true], ["fx_gemini", "gemini", true],
				["fx_agent", "perplexity_agent", true], ["fx_backboard", "backboard", false],
				["fx_decisions", "decisions", false], ["nowhere", "", false], [0, "", false]] {
			AssertEqual(Row[2], LLM_RemoteProviderFormat(Row[1]), "the format of '" . Row[1] . "'")
			AssertEqual(Row[3], LLM_RemoteHasReadyPing(Row[1]), "the save-time ping of '" . Row[1] . "'")
		}
	}
}
Test("Remote values: a provider's format and its save-time ping", _LRV_ProviderFormats)

_LRV_TopLevelKeys() {
	AssertEqual("(String)", LLM_RemoteTopLevelKeys("private text"), "never the value")
	AssertEqual("(Array)", LLM_RemoteTopLevelKeys(["private"]))
	AssertEqual("(none)", LLM_RemoteTopLevelKeys(Map()))
	AssertEqual("status", LLM_RemoteTopLevelKeys(Map("status", "private")))
	AssertEqual("content, status, usage", LLM_RemoteTopLevelKeys(Map("status", 1, "content", 2, "usage", 3)))
}
Test("Remote values: a log names an answer's keys, never its values", _LRV_TopLevelKeys)

_LRV_DecodeObject() {
	Decoded := _LLMRemote_DecodeObject('{"a":1}')
	AssertTrue(Decoded is Map && Decoded["a"] == 1, "an object")
	for Text in ["", "[1]", "3", '"a"', '{"a":', "prose", Map("a", 1), 5]
		AssertEqual("", _LLMRemote_DecodeObject(Text), "row " . A_Index . " is no JSON object")
	Before := JsonDecodeTally()["document_passes"]
	for Nothing in ["", Map("a", 1), 5]
		_LLMRemote_DecodeObject(Nothing)
	AssertEqual(Before, JsonDecodeTally()["document_passes"], "an answer without text costs no decode")
}
Test("Remote values: only a JSON object is decoded", _LRV_DecodeObject)





; ============================================
; ============================================
; ======= 2/ Addresses and credentials =======
; ============================================
; ============================================

_LRV_BaseUrls() {
	for Row in [
			["https://api.example/v1", "https://api.example/v1"],
			["HTTPS://Api.Example/V1///", "https://Api.Example/V1"],
			["http://h", "http://h"],
			["http://h/", "http://h"],
			["https://a_b-c.d/x", "https://a_b-c.d/x"],
			["https://h:1", "https://h:1"],
			["https://h:65535/v1", "https://h:65535/v1"],
			["https://h:000443/v1", "https://h:000443/v1"],
			["https://[::1]", "https://[::1]"],
			["https://[::1]:8080/v1", "https://[::1]:8080/v1"]] {
		Checked := LLM_RemoteBaseUrlNormalize(Row[1])
		AssertEqual(Row[2], Checked["url"], Row[1])
		AssertEqual("ok", Checked["reason"], Row[1])
	}
	Blank := "base URL contains whitespace, a control character or a backslash"
	Host := "base URL host is invalid", Port := "base URL port is outside 1..65535"
	for Row in [
			["", "base URL is empty"], [5, "base URL is empty"], [Map(), "base URL is empty"],
			["https://a b", Blank], ["https://a/`t", Blank], ["https://a\b", Blank], ["https://a/" . Chr(0x7F), Blank],
			["api.example/v1", "base URL must include a scheme and host"],
			["https:///v1", "base URL must include a scheme and host"],
			["1http://h", "base URL must include a scheme and host"],
			["ftp://h", "base URL scheme must be http or https"], ["httpx://h", "base URL scheme must be http or https"],
			["https://user:pw@h", "base URL must not contain userinfo"], ["https://user@h/v1", "base URL must not contain userinfo"],
			["https://h/v1?k=1", "base URL must not contain a query or fragment"],
			["https://h?k=1", "base URL must not contain a query or fragment"],
			["https://h/v1#f", "base URL must not contain a query or fragment"],
			["https://h:", Host], ["https://h:80x", Host], ["https://h$", Host], ["https://[zz]", Host], ["https://[::1", Host],
			["https://a:b:80", Host],
			["https://h:0", Port], ["https://h:000", Port], ["https://h:65536", Port], ["https://h:100000", Port],
			["https://h:99999999999999999999", Port], ["https://[::1]:70000", Port]] {
		Checked := LLM_RemoteBaseUrlNormalize(Row[1])
		AssertEqual(Row[2], Checked["reason"], "refusal " . A_Index)
		AssertEqual("", Checked["url"], "refusal " . A_Index . " gives no address")
	}
}
Test("Remote values: the addresses admitted and the reason of each refusal", _LRV_BaseUrls)

_LRV_ConfigScalars() {
	for Row in [["", true], ["key-1 é", true], [Chr(0xA0), true], [Chr(0x7E), true], [Chr(0x1F), false], ["a`nb", false],
			["a`rb", false], [Chr(0x7F), false], [Chr(0x80), false], [Chr(0x9F), false], [5, false], [Map(), false]]
		AssertEqual(Row[2], _LLMRemote_ConfigScalarIsSafe(Row[1]) ? true : false, "row " . A_Index)
	AssertEqual('"plain"', _LLMRemote_CurlConfQuote("plain"))
	AssertEqual('"a\\b\"c\\\"d"', _LLMRemote_CurlConfQuote('a\b"c\"d'), "a backslash and a quote are escaped, in that order")
}
Test("Remote values: what may enter a curl config file, and how it is quoted", _LRV_ConfigScalars)

_LRV_CurlConfig() {
	Head := 'url = "https://h.invalid/v1"`nheader = "Content-Type: application/json"`n'
	for Row in [["openai", 'header = "Authorization: Bearer k-1"`n', ""],
			["perplexity_agent", 'header = "Authorization: Bearer k-1"`n', ""],
			["anthropic", 'header = "x-api-key: k-1"`nheader = "anthropic-version: 2023-06-01"`n',
				'header = "anthropic-version: 2023-06-01"`n'],
			["gemini", "", ""], ["backboard", 'header = "X-API-Key: k-1"`n', ""],
			["decisions", 'header = "Authorization: Bearer k-1"`n', ""]] {
		AssertEqual(Head . Row[2], _LLMRemote_BuildCurlConfig(Row[1], "k-1", "https://h.invalid/v1"), Row[1])
		AssertEqual(Head . Row[3], _LLMRemote_BuildCurlConfig(Row[1], "", "https://h.invalid/v1"), Row[1] . " without a key")
	}
	AssertEqual("", _LLMRemote_BuildCurlConfig("open`nai", "k-1", "https://h.invalid/v1"), "an unsafe format")
	AssertEqual("", _LLMRemote_BuildCurlConfig("openai", "k`n1", "https://h.invalid/v1"), "an unsafe key")
	AssertEqual("", _LLMRemote_BuildCurlConfig("openai", "k-1", "https://h.invalid/`n"), "an unsafe address")
}
Test("Remote values: the whole curl config of every format, with and without a key", _LRV_CurlConfig)





; ==============================
; ==============================
; ======= 3/ API entries =======
; ==============================
; ==============================

_LRV_ResolvedEntry() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_API_PROVIDERS, LLM_LOCAL_SERVER_SCANS
		Resolved := _LLMRemoteResolveEntry(_LRL_Entry())
		for Key, Expected in Map("Provider", "fx", "Format", "openai", "BaseUrl", "https://fx.invalid/v1",
				"Token", "fx-key", "Model", "fx-model")
			AssertEqual(Expected, Resolved[Key], Key)
		AssertEqual(7, Resolved["Extras"]["top_k"], "the model's extras")
		AssertEqual("true", Resolved["RequestFields"]["cache"], "the provider's fields")
		AssertTrue(Resolved["ThinkingDialect"].Has("effort"), "the provider's thinking dialect")
		AssertFalse(Resolved.Has("StoredKey"), "a key sent as it is")
		Unaddressed := _LRL_Entry()
		Unaddressed.Delete("BaseUrl")
		AssertEqual("https://fx.invalid/v1", _LLMRemoteResolveEntry(Unaddressed)["BaseUrl"], "an entry stored without an address")
		Other := _LLMRemoteResolveEntry(_LRL_Entry("fx", "another"))
		AssertEqual(0, Other["Extras"].Count, "extras belong to one model")
		Own := _LRL_Entry("fx_anthropic")
		Own["BaseUrl"] := "HTTPS://own.invalid/v1/"
		Own.Delete("Model")
		Resolved := _LLMRemoteResolveEntry(Own)
		AssertEqual("https://own.invalid/v1", Resolved["BaseUrl"], "the entry's own address, normalized")
		AssertEqual("fx-model", Resolved["Model"], "the provider's default model")
		AssertEqual(0, Resolved["Extras"].Count + Resolved["RequestFields"].Count + Resolved["ThinkingDialect"].Count,
			"a provider without extras, fields or dialect")
		LLM_API_PROVIDERS["fx"]["ModelExtras"] := "broken"
		AssertEqual(0, _LLMRemoteResolveEntry(_LRL_Entry())["Extras"].Count, "unreadable extras add nothing")
		Compatible := _LLMRemoteResolveEntry(Map("BaseUrl", "http://127.0.0.1:1234/v1", "Token", ""))
		AssertEqual("openai_compat", Compatible["Provider"], "an entry naming no provider")
		AssertEqual("", Compatible["Token"], "a server of this machine needs no key")
		LLM_LOCAL_SERVER_SCANS["fx"] := Map("running", true, "base_url", "http://127.0.0.1:9999/v1")
		AssertEqual("http://127.0.0.1:9999/v1", _LLMRemoteResolveEntry(_LRL_Entry())["BaseUrl"], "where the scan found it")
		LLM_LOCAL_SERVER_SCANS["fx"]["running"] := false
		AssertEqual("https://fx.invalid/v1", _LLMRemoteResolveEntry(_LRL_Entry())["BaseUrl"], "not a server that stopped")
	}
}
Test("Remote values: the address, key, model and fields an entry resolves to", _LRV_ResolvedEntry)

_LRV_ExchangedKey() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_API_PROVIDERS
		LLM_API_PROVIDERS["fx"]["Auth"] := Map("kind", "token_exchange")
		Resolved := _LLMRemoteResolveEntry(_LRL_Entry())
		AssertEqual("fx-key", Resolved["StoredKey"], "the stored key is kept apart")
		AssertEqual("", Resolved["Token"], "and never sent")
		AssertEqual("fx-key", _LLMRemoteStoredKey(Resolved), "a resolved record still names it")
		LLM_API_PROVIDERS["fx"]["Auth"] := "none"
		AssertFalse(_LLMRemoteResolveEntry(_LRL_Entry()).Has("StoredKey"), "a provider without an exchange")
	}
	AssertEqual("k", _LLMRemoteStoredKey(Map("Token", "k")), "an entry's own key")
	AssertEqual("k", _LLMRemoteStoredKey({ Token: "k" }), "an object entry's")
	AssertEqual("", _LLMRemoteStoredKey(Map()), "none")
}
Test("Remote values: an exchanged key never travels as a credential", _LRV_ExchangedKey)

_LRV_UnusableEntries() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_API_PROVIDERS, LLM_API_TOKEN_DPAPI_PREFIX
		LLM_API_PROVIDERS["f`nx"] := LLM_API_PROVIDERS["fx"]
		LLM_API_PROVIDERS["fx_format"] := Map("Format", "open`nai", "BaseUrl", "https://fx.invalid", "DefaultModel", "m")
		LLM_API_PROVIDERS["fx_template"] := Map("Format", "openai", "BaseUrl", "https://fx.invalid/{project}/v1", "DefaultModel", "m")
		for Row in [["an unknown provider", _LRL_Entry("nowhere")], ["no model", _LRL_Entry("fx", "")],
				["no key", _LRL_Entry("fx", "fx-model", "")],
				["a key this Windows account cannot decrypt", _LRL_Entry("fx", "fx-model", LLM_API_TOKEN_DPAPI_PREFIX . "YWJj")],
				["an unsafe provider", _LRL_Entry("f`nx")], ["an unsafe format", _LRL_Entry("fx_format")],
				["an unsafe key", _LRL_Entry("fx", "fx-model", "k`ny")], ["an unsafe model", _LRL_Entry("fx", "m`n")],
				["an unsafe address", _With("https://fx.invalid/" . Chr(0x85))], ["an invalid address", _With("ftp://fx.invalid")],
				["an address still to be filled", _LRL_Entry("fx_template")]]
			AssertEqual("", _LLMRemoteResolveEntry(Row[2]), Row[1])
		AssertEqual(1, _LRL_Logged(Fx, "ERROR", "API entry of provider 'fx_template' has no account address"),
			"the address to fill is named in the log, once")
	}
	_With(BaseUrl) {
		Entry := _LRL_Entry()
		Entry["BaseUrl"] := BaseUrl
		return Entry
	}
}
Test("Remote values: the entries that resolve to nothing", _LRV_UnusableEntries)

_LRV_EntryModel() {
	_LRL_Run(_Body)
	_Body(Fx) {
		AssertEqual("own", LLM_RemoteEntryModel(Map("Provider", "fx", "Model", "own")), "its own")
		AssertEqual("fx-model", LLM_RemoteEntryModel(Map("Provider", "fx")), "the provider's default")
		AssertEqual("fx-model", LLM_RemoteEntryModel(Map()), "a compatible server's default")
		AssertEqual("", LLM_RemoteEntryModel(Map("Provider", "nowhere", "Model", "own")), "none for an unknown provider")
	}
}
Test("Remote values: the model that answers an entry", _LRV_EntryModel)





; ====================================
; ====================================
; ======= 4/ Answers and costs =======
; ====================================
; ====================================

_LRV_Terminal(ExitCode, Status, Read, Body) {
	return Map("exit", ExitCode, "status", Status, "body_read", Read, "body", Body)
}

_LRV_Terminals() {
	Good := '{"choices":[{"message":{"content":"demain"}}]}'
	Refused := '{"error":{"message":"bad key"}}'
	Raw := '{"content":"x"}'
	for Row in [
			["openai", 0, 200, true, Good, true, "completion", "demain", ""],
			["openai", 0, 299, true, Good, true, "completion", "demain", ""],
			["openai", 0, 200, true, Refused, true, "provider_error", "", "bad key"],
			["openai", 0, 401, true, Refused, false, "provider_error", "", "bad key"],
			["openai", 0, 500, true, Good, false, "completion", "demain", ""],
			["openai", 28, 200, true, Good, false, "transport", "demain", ""],
			["openai", 28, 401, true, Refused, false, "transport", "", "bad key"],
			["openai", 0, 401, false, Refused, false, "transport", "", ""],
			["backboard", 0, 200, true, Raw, true, "completion", Raw, ""],
			["backboard", 0, 404, true, Raw, false, "provider_error", Raw, ""],
			["decisions", 0, 404, true, Raw, false, "provider_error", Raw, ""],
			["decisions", 7, 404, true, Raw, false, "transport", Raw, ""]] {
		Result := _LLMRemoteClassifyTerminal(Row[1], _LRV_Terminal(Row[2], Row[3], Row[4], Row[5]))
		AssertEqual(Row[6], Result["terminal_ok"], "row " . A_Index . ": the transport and status")
		AssertEqual(Row[7], Result["reason"], "row " . A_Index . ": reason")
		AssertEqual(Row[8], Result["text"], "row " . A_Index . ": text")
		AssertEqual(Row[9], Result["server_message"], "row " . A_Index . ": the provider's words")
	}
	AssertEqual("transport", _LLMRemoteClassifyTerminal("openai", Map("exit", 7, "status", 0, "body_read", true))["reason"],
		"a terminal without a body")
	AssertEqual("transport", _LLMRemoteClassifyTerminal("openai", Map("exit", 7))["reason"],
		"a terminal that says only its exit code")
	AssertEqual("empty_body", _LLMRemoteClassifyTerminal("openai", Map("exit", 0, "status", 500, "body_read", true))["reason"],
		"an answered refusal that carries nothing")
}
Test("Remote values: what each terminal means", _LRV_Terminals)

; The model's price reaches the usage of an answer, completed or refused.
_LRV_TerminalModel() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_MODEL_PRICES
		LLM_REMOTE_MODEL_PRICES := Map("priced", Map("in", 2.0, "out", 4.0))
		Body := '{"choices":[{"message":{"content":"a"}}],"usage":{"prompt_tokens":1000000,"completion_tokens":500000}}'
		for Status in [200, 500] {
			AssertEqual(4.0, _LLMRemoteClassifyTerminal("openai", _LRV_Terminal(0, Status, true, Body), "priced")["usage"]["est_cost_usd"],
				"status " . Status)
			AssertEqual(0.0, _LLMRemoteClassifyTerminal("openai", _LRV_Terminal(0, Status, true, Body))["usage"]["est_cost_usd"],
				"status " . Status . " without a model")
		}
	}
}
Test("Remote values: an answer is priced by the model that gave it", _LRV_TerminalModel)

_LRV_UsageCounts() {
	Largest := 9223372036854775807
	for Row in [[0, 0], [1, 1], [Largest, Largest], [-1, 0], [0.0, 0], [2.9, 2], [-0.5, 0], [9.0e18, 9000000000000000000],
			[9223372036854775808.0, 0], [1.0e300, 0], ["7", 0], ["", 0], [Map(), 0]]
		AssertEqual(Row[2], _LLMRemoteUsageCount(Row[1]), "row " . A_Index)
	Empty := _LLMRemoteEmptyUsage()
	AssertEqual(4, Empty.Count)
	for Key in ["prompt_tokens", "completion_tokens", "total_tokens"]
		AssertEqual(0, Empty[Key], Key)
	AssertEqual("0.0", String(Empty["est_cost_usd"]), "an unknown cost is a decimal zero")
}
Test("Remote values: a usage counter is a whole number the driver can hold", _LRV_UsageCounts)

_LRV_Usage(Fmt, Keys, Prompt, Completion, Total, Model := "") {
	Usage := Map()
	for Index, Value in [Prompt, Completion, Total]
		if Value != ""
			Usage[Keys[Index]] := Value
	return _LLMRemoteExtractUsageRoot(Fmt, Map(Fmt == "gemini" ? "usageMetadata" : "usage", Usage), Model)
}

_LRV_UsageRoots() {
	Formats := Map("openai", ["prompt_tokens", "completion_tokens", "total_tokens"],
		"anthropic", ["input_tokens", "output_tokens", "total_tokens"],
		"perplexity_agent", ["input_tokens", "output_tokens", "total_tokens"],
		"gemini", ["promptTokenCount", "candidatesTokenCount", "totalTokenCount"])
	Largest := 9223372036854775807
	for Fmt, Keys in Formats {
		for Row in [[3, 4, 9, 3, 4, 9], [3, 4, "", 3, 4, 7], [3, 4, 1, 3, 4, 1], [3, "", "", 3, 0, 3], ["", 4, "", 0, 4, 4],
				["", "", "", 0, 0, 0], ["x", 4, -1, 0, 4, 4], [Largest - 1, 1, "", Largest - 1, 1, Largest],
				[Largest, 1, "", Largest, 1, 0]] {
			Usage := _LRV_Usage(Fmt, Keys, Row[1], Row[2], Row[3])
			AssertEqual(Row[4], Usage["prompt_tokens"], Fmt . " row " . A_Index . ": prompt")
			AssertEqual(Row[5], Usage["completion_tokens"], Fmt . " row " . A_Index . ": completion")
			AssertEqual(Row[6], Usage["total_tokens"], Fmt . " row " . A_Index . ": total")
			AssertEqual(0.0, Usage["est_cost_usd"], Fmt . " row " . A_Index . ": no price")
		}
	}
	for Root in ["", Map(), Map("usage", 5), Map("usageMetadata", Map("promptTokenCount", 3))]
		AssertEqual(0, _LLMRemoteExtractUsageRoot("openai", Root, "")["prompt_tokens"], "root " . A_Index . " has no usage")
	AssertEqual(0, _LLMRemoteExtractUsageRoot("gemini", Map("usage", Map("promptTokenCount", 3)), "")["prompt_tokens"],
		"another format's block is not read")
}
Test("Remote values: the counters of every format, inferred totals included", _LRV_UsageRoots)

_LRV_UsageBodies() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_MODEL_PRICES
		LLM_REMOTE_MODEL_PRICES := Map("m", Map("in", 2.0, "out", 4.0))
		Usage := _LLMRemoteExtractUsage("openai", '{"usage":{"prompt_tokens":1000000,"completion_tokens":500000}}', "m")
		AssertEqual(1500000, Usage["total_tokens"], "read from the body")
		AssertEqual(4.0, Usage["est_cost_usd"], "and priced")
		for Text in ["", "{", "[1]"]
			AssertEqual(0, _LLMRemoteExtractUsage("openai", Text, "m")["total_tokens"], "body " . A_Index . " counts nothing")
		Before := JsonDecodeTally()["document_passes"]
		_LLMRemoteExtractUsage("openai", "", "m")
		AssertEqual(Before, JsonDecodeTally()["document_passes"], "an empty body costs no decode")
	}
}
Test("Remote values: a body's usage, and none from an unreadable body", _LRV_UsageBodies)

_LRV_Costs() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_MODEL_PRICES
		LLM_REMOTE_MODEL_PRICES := Map("m", Map("in", 2.0, "out", 4.0), "free", Map("in", 0, "out", 0),
			"huge", Map("in", 1.7e308, "out", 0), "", Map("in", 1.0, "out", 1.0))
		for Row in [["m", 1000000, 0, 2.0], ["m", 0, 1000000, 4.0], ["m", 500000, 250000, 2.0], ["m", 0, 0, 0.0],
				["free", 1000000, 1000000, 0.0], ["huge", 1000000, 0, 1.7e308], ["huge", 10000000, 0, 0.0],
				["", 1000000, 0, 0.0], ["unknown", 1000000, 0, 0.0]] {
			Cost := _LLMRemoteEstimateCost(Row[1], Row[2], Row[3])
			AssertEqual(Row[4], Cost, "row " . A_Index)
			AssertTrue(Cost is Float, "row " . A_Index . " is a decimal amount")
		}
	}
}
Test("Remote values: the estimated cost, zero when it is unknown or out of range", _LRV_Costs)

_LRV_AdmittedPrices() {
	_LRL_Run(_Body)
	_Body(Fx) {
		Good := Map("in", 1.5, "out", 2, "note", "private")
		Admitted := _LLMRemoteAdmitPrices(Map("good", Good, "zero", Map("in", 0, "out", 0), "", Good, 5, Good, "text", "1.5",
			"no_in", Map("out", 1), "no_out", Map("in", 1), "bad_in", Map("in", -1, "out", 1), "bad_out", Map("in", 1, "out", "2")))
		AssertEqual(2, Admitted.Count, "only the complete rows")
		AssertEqual(1.5, Admitted["good"]["in"])
		AssertEqual(2, Admitted["good"]["out"])
		AssertEqual(2, Admitted["good"].Count, "with their two prices only")
		AssertEqual(0, Admitted["zero"]["in"], "a free model is priced")
		for Name in ["", "5", "text", "no_in", "no_out", "bad_in", "bad_out"]
			AssertEqual(1, _LRL_Logged(Fx, "WARNING", "invalid price row '" . Name . "' skipped."), "row '" . Name . "' is named")
	}
}
Test("Remote values: an invalid price row is skipped and named", _LRV_AdmittedPrices)
