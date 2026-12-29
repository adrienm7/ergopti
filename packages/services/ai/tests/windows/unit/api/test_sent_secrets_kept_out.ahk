; tests/unit/ai/api/test_sent_secrets_kept_out.ahk

; ==============================================================================
; MODULE: A Service That Repeats What It Was Sent (Windows)
; DESCRIPTION:
; A provider or a token service may quote the key it refuses. The key reaches
; neither the log nor the failure handed to the prediction and the Test action;
; the rest of the sentence stays, so the refusal is still explained.
; ==============================================================================

#Requires AutoHotkey v2.0

_SSK_NoSecret(Texts, Secret) {
	for Text in Texts {
		for Spelling in [Secret, UriEncode(Secret), SubStr(Secret, 1, 10)]
			AssertFalse(InStr(Text, Spelling, true), "a kept text holds the key: " . Text)
	}
}

_SSK_ExchangeRefusal() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Results := []
		Auth := LLM_API_PROVIDERS[LTE_PROVIDER]["Auth"]
		LLM_TokenExchange_Prepare(LTE_PROVIDER, Auth, _LTE_Key(), (Ok, Failure) => Results.Push(Failure))
		_LTE_Pump()
		Posts[1]["answer"].Call(Map("status", 400, "body",
			'{"error_description":"Client secret fixture-secret and fixture-refresh are not known"}'))
		AssertEqual("the token exchange answered HTTP 400: Client secret <secret> and <secret> are not known",
			Results[1]["refusal"])
		AssertEqual(1, _LVS_LinesMentioning(Lines, "Client secret <secret>"), "the log explains the refusal")
		_LTE_AssertNoSecret(Lines)
	}
}
Test("sent secrets: a refused token exchange is explained without the key", _SSK_ExchangeRefusal)

_SSK_AssertionRefusal() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Results := []
		Corpus := _LTE_ExchangeCorpus(), Keys := _LTE_Rs256Corpus()["keys"]
		for Row in Corpus["requests"] {
			if Row.Has("service_account") && !Row.Has("reason") {
				Key := _LTE_StoredKey(Row, Keys)
				break
			}
		}
		Auth := LLM_API_PROVIDERS[LTE_PROVIDER]["Auth"]
		LLM_TokenExchange_Prepare(LTE_PROVIDER, Auth, Key, (Ok, Failure) => Results.Push(Failure))
		_LTE_Pump()
		Sent := UrlFormValue(Posts[1]["request"]["body"], "assertion")
		AssertTrue(StrLen(Sent) > 100, "a signed assertion left")
		Posts[1]["answer"].Call(Map("status", 400, "body", '{"error_description":"Invalid JWT ' . Sent . '."}'))
		AssertEqual("the token exchange answered HTTP 400: Invalid JWT <secret>.", Results[1]["refusal"])
		_SSK_NoSecret(Lines, Sent)
	}
	UrlFormValue(Form, Name) {
		RegExMatch(Form, "(?:^|&)" . Name . "=([^&]+)", &Found)
		return Found[1]
	}
}
Test("sent secrets: a refused assertion is explained without it", _SSK_AssertionRefusal)

_SSK_ProviderRefusal() {
	Secret := "FAKE/KEY+1234567890"
	Body := '{"error":{"message":"Provided key ' . Secret . ' or FAKE%2FKEY%2B1234... could not be found"}}'
	for Row in [[Map("exit", 0, "status", 401, "body_read", true, "body", Body)],
			[Map("exit", 0, "status", 200, "body_read", true, "body", Body)]] {
		Classified := _LLMRemoteClassifyTerminal("openai", Row[1], "", [Secret])
		AssertEqual("Provided key <secret> or <secret>... could not be found", Classified["server_message"])
	}
}
Test("sent secrets: a provider's refusal is kept without the key", _SSK_ProviderRefusal)

_SSK_LongRefusal() {
	Secret := "FAKEkeyABCDEFGHIJ1234567890", Lead := ""
	Loop 190
		Lead .= "."
	Classified := _LLMRemoteClassifyResponse("openai", '{"message":"' . Lead . Secret . ' refused"}', "", [Secret])
	AssertEqual(Lead . "<secret> r...", Classified["server_message"], "masked before it is cut")
}
Test("sent secrets: a long refusal is masked before it is cut", _SSK_LongRefusal)

; A transport that answers one refusal repeating the key.
class _SSK_Http {
	__New(Body) {
		this.Body := Body
	}
	WaitForResponse(*) => true
	Status => 401
	ResponseText => this.Body
	ResponseEncodingValid => true
	ManagedPauseRevoked => false
	Send(*) => true
	__Call(*) => true
}

; Sends one request through a dispatcher and reads the refusal it is answered.
_SSK_DispatchedRefusal(Dispatch) {
	global _LLM_Remote_Async, _LOGGER_TEST_SINK
	Secret := "FAKEkeyABCDEFGHIJ1234567890", ReqId := 7301, Lines := [], Infos := []
	Http := _SSK_Http('{"error":{"message":"Incorrect API key provided: ' . Secret . '"}}')
	SavedSink := _LOGGER_TEST_SINK
	Resolved := Map("Provider", "openai", "Format", "openai", "BaseUrl", "https://x.invalid/v1", "Token", Secret, "Model", "m")
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Dispatch.Call(ReqId, Resolved, "https://x.invalid/v1/chat/completions", "{}", (*) => 0,
			(Info := "", *) => Infos.Push(Info), 30000, Map("create_http", (*) => Http, "managed_settings", 0))
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		if _LLM_Remote_Async.Has(ReqId)
			_LLM_Remote_Async.Delete(ReqId)
	}
	AssertEqual(1, Infos.Length)
	AssertEqual(401, Infos[1]["status"], "the provider answered: " . Infos[1]["reason"])
	AssertEqual("Incorrect API key provided: <secret>", Infos[1]["message"])
	_SSK_NoSecret(Lines, Secret)
}
for _SSK_Row in [["managed worker", _LLMRemote_DispatchCurl], ["COM transport", _LLMRemote_DispatchWinHttp]]
	Test("sent secrets: a refusal through the " . _SSK_Row[1] . " reaches its caller without the key",
		_SSK_DispatchedRefusal.Bind(_SSK_Row[2]))

; The curl seam logs the provider's words: the log explains the refusal too.
_SSK_LoggedRefusal() {
	global _LLM_Remote_Async, _LOGGER_TEST_SINK
	Secret := "FAKEkeyABCDEFGHIJ1234567890", ReqId := 7302, Lines := [], Infos := []
	SavedSink := _LOGGER_TEST_SINK, SavedRegistry := _LLM_Remote_Async
	_LLM_Remote_Async := Map(ReqId, Map("transport", "curl", "cancelled", false, "format", "openai",
		"sent_secrets", [Secret], "start_tick", A_TickCount, "timeout_ms", 30000, "tmp_status", "", "tmp_exit", "",
		"tmp_stdout", "", "on_success", (*) => 0, "on_fail", (Info := "", *) => Infos.Push(Info)))
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_LLMRemote_PollCurl(ReqId, Map("cleanup", (*) => 0, "read_terminal", (*) => Map("complete", true, "exit", 0,
			"status", 401, "body_read", true, "body", '{"error":{"message":"Incorrect API key provided: ' . Secret . '"}}')))
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_LLM_Remote_Async := SavedRegistry
	}
	AssertEqual("Incorrect API key provided: <secret>", Infos[1]["message"])
	AssertEqual(1, _LVS_LinesMentioning(Lines, "Incorrect API key provided: <secret>"), "the log explains the refusal")
	_SSK_NoSecret(Lines, Secret)
}
Test("sent secrets: the log explains a provider's refusal without the key", _SSK_LoggedRefusal)
