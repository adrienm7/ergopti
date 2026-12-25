; tests/unit/ai/api/test_remote_backboard_steps.ahk

; ==============================================================================
; MODULE: Remote Backboard and Decisions Steps
; DESCRIPTION:
; The two providers that answer whole JSON objects: which request each step
; posts, what is kept for the session, and what a caller hears when an answer
; has another shape. The body port records every request, nothing is sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(Fx) with the body port recording.
_LRB_Run(Body) {
	_LRL_Run(_Inner)
	_Inner(Fx) {
		global _LLM_Remote_PostBodyFn
		_LLM_Remote_PostBodyFn := _LRL_Post.Bind(Fx)
		Body.Call(Fx)
	}
}

_LRB_Resolved(Token := "key-b", BaseUrl := "https://bb.invalid/api//", Fmt := "backboard") {
	return Map("Provider", "fx_backboard", "Format", Fmt, "BaseUrl", BaseUrl, "Token", Token, "Model", "openai/m")
}

_LRB_Spec(Model := "openai/m") {
	return Map("model", Model, "system", "sys", "text", "text")
}

_LRB_Send(Fx, Resolved, Spec, Args*) {
	return LLM_RemoteBackboard_Async(Resolved, Spec, _LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), Args*)
}





; =========================================
; =========================================
; ======= 2/ The Backboard exchange =======
; =========================================
; =========================================

_LRB_Exchange() {
	_LRB_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_BackboardAssistants, _LLM_Remote_BackboardExchanges
		Id := _LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec(), "bb_kind", 4321)
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Id), "the exchange can be cancelled by its id")
		AssertEqual("bb_kind", _LLM_Remote_BackboardExchanges[Id]["kind"], "and spared by its kind")
		Create := Fx.Posts[1]
		AssertEqual("https://bb.invalid/api/assistants", Create.Url, "the assistant is created first")
		AssertEqual(4321, Create.TimeoutMs, "within the caller's budget")
		AssertEqual("bb_kind", Create.Kind, "under its kind")
		AssertEqual(0, _LLM_Remote_BackboardAssistants.Count, "nothing is kept before the answer")
		Create.OnSuccess.Call('{"assistant_id":"a1"}')
		AssertEqual(1, _LLM_Remote_BackboardAssistants.Count, "one assistant is kept")
		AssertEqual("a1", _LLM_Remote_BackboardAssistants["https://bb.invalid/api`nkey-b"], "by address and key")
		Message := Fx.Posts[2]
		AssertEqual("https://bb.invalid/api/threads/messages", Message.Url, "then the message goes")
		AssertEqual(4321, Message.TimeoutMs)
		AssertEqual("bb_kind", Message.Kind)
		AssertEqual('{"assistant_id":"a1","content":"text","llm_provider":"openai","memory":"off","model_name":"m",'
			. '"stream":false,"system_prompt":"sys"}', Message.Payload, "to that assistant")
		Usage := Map("total_tokens", 3)
		Message.OnSuccess.Call('{"content":"demain"}', Usage)
		AssertEqual(1, Fx.Calls.Length, "one callback")
		AssertEqual("on_success", Fx.Calls[1].Kind)
		AssertEqual("demain", Fx.Calls[1].Args[1]["content"], "the decoded answer")
		AssertTrue(Fx.Calls[1].Args[2] == Usage, "and its usage")
		AssertEqual(0, _LLM_Remote_BackboardExchanges.Count, "the exchange is over")
		_LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec(), "again", 99)
		AssertEqual("https://bb.invalid/api/threads/messages", Fx.Posts[3].Url, "the assistant serves the next message")
		AssertEqual(99, Fx.Posts[3].TimeoutMs)
		AssertEqual("again", Fx.Posts[3].Kind)
		_LRB_Send(Fx, _LRB_Resolved("other-key"), _LRB_Spec())
		AssertEqual("https://bb.invalid/api/assistants", Fx.Posts[4].Url, "another key has its own")
		AssertEqual(1, _LRL_Logged(Fx, "INFO", "Backboard assistant created, kept for this session."))
	}
}
Test("Remote Backboard: the assistant is created once per key, then each message goes to it", _LRB_Exchange)

_LRB_Questions() {
	_LRB_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_BackboardAssistants
		_LLM_Remote_BackboardAssistants["https://bb.invalid/api`nkey-b"] := "a1"
		Spec := _LRB_Spec()
		Spec["questions"] := Map("q1", Map("type", "noul"))
		_LRB_Send(Fx, _LRB_Resolved(), Spec)
		AssertEqual("noul", JsonParse(Fx.Posts[1].Payload)["system_one"]["questions"]["q1"]["type"], "the questions go along")
		_LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec())
		AssertFalse(JsonParse(Fx.Posts[2].Payload).Has("system_one"), "a plain message asks none")
	}
}
Test("Remote Backboard: a message carries its questions, and only those", _LRB_Questions)

_LRB_Refusals() {
	_LRB_Run(_Caller)
	_LRB_Run(_Model)
	_LRB_Run(_Broken)
	_Caller(Fx) {
		for Bad in ["", _LRB_Resolved("k", "https://x.invalid", "openai")] {
			Err := _LRL_Raised(_LRB_Send.Bind(Fx, Bad, _LRB_Spec()), "another provider's entry")
			AssertEqual("ValueError", Type(Err), "is a caller's mistake")
			AssertEqual("LLM_RemoteBackboard_Async needs a resolved backboard entry.", Err.Message, "said in words")
		}
		AssertEqual(0, Fx.Posts.Length + Fx.Calls.Length, "nothing is sent, nobody is told")
	}
	_Model(Fx) {
		global _LLM_Remote_BackboardExchanges
		AssertEqual(0, _LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec("no-provider")), "no exchange")
		_LRL_AssertFailed(Fx, "invalid_model", "a model without its provider")
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Backboard request refused: the model 'no-provider' names no provider "
			. "(expected <llm_provider>/<model_name>)."), "in the log")
		AssertEqual(0, Fx.Posts.Length + _LLM_Remote_BackboardExchanges.Count, "nothing is sent")
	}
	; A record the exchange cannot use: its error is raised, its handle is not kept.
	_Broken(Fx) {
		global _LLM_Remote_BackboardExchanges
		Resolved := _LRB_Resolved()
		Resolved.Delete("Token")
		Err := _LRL_Raised(_LRB_Send.Bind(Fx, Resolved, _LRB_Spec()), "a record without its key field")
		AssertEqual("UnsetItemError", Type(Err), "the original error")
		AssertEqual(0, _LLM_Remote_BackboardExchanges.Count, "no exchange is left behind")
	}
}
Test("Remote Backboard: what is refused before anything is posted", _LRB_Refusals)

_LRB_CreationFailures() {
	Refusal := _LLMRemote_FailInfo("provider_error", 401, "bad key")
	for Mode in ["refused", "no id", "unreadable"]
		_LRB_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_BackboardAssistants
		_LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec())
		if Mode == "refused"
			Fx.Posts[1].OnFail.Call(Refusal)
		else
			Fx.Posts[1].OnSuccess.Call(Mode == "no id" ? '{"name":"x","id":7}' : "prose")
		AssertEqual(1, Fx.Posts.Length, Mode . ": no message is sent")
		AssertEqual(0, _LLM_Remote_BackboardAssistants.Count, Mode . ": nothing is kept")
		if Mode == "refused" {
			_LRL_AssertFailed(Fx, "provider_error", Mode, 401, "bad key")
			AssertTrue(Fx.Calls[1].Args[1] == Refusal, "the provider's own refusal")
			return
		}
		_LRL_AssertFailed(Fx, "backboard_assistant", Mode)
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Backboard assistant creation failed: the answer carries no assistant_id (keys: "
			. (Mode == "no id" ? "id, name" : "(String)") . "); the next request tries again."), Mode . ": in the log")
	}
}
Test("Remote Backboard: a creation that fails is reported and never kept", _LRB_CreationFailures)

_LRB_CreationFailureReasons() {
	for Row in [[_LLMRemote_FailInfo("timeout"), "timeout"], [Map("status", 500), "unknown"], ["", "unknown"]]
		_LRB_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		_LLMRemote_OnBackboardAssistantFail(_LRL_Heard.Bind(Fx, "on_fail"), Row[1])
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Backboard assistant creation failed (" . Row[2] . "); the next request tries again."),
			"the reason in the log: " . Row[2])
		if Row[1] is Map {
			AssertEqual(1, Fx.Calls.Length, "one callback")
			AssertTrue(Fx.Calls[1].Args[1] == Row[1], "the transport's own record")
		} else
			_LRL_AssertFailed(Fx, "backboard_assistant", "no record")
	}
}
Test("Remote Backboard: a failed creation passes the transport's record on", _LRB_CreationFailureReasons)

; The creation answers after its exchange was cancelled.
_LRB_LateCreation() {
	_LRB_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_BackboardAssistants
		Exchange := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "")
		LLM_RemoteCancelAsync(Exchange["id"])
		_LLMRemote_OnBackboardAssistant(Exchange, _LRB_Resolved(), "slot", _LRB_Spec(), _LRL_Heard.Bind(Fx, "on_success"),
			_LRL_Heard.Bind(Fx, "on_fail"), "", 0, '{"assistant_id":"a1"}')
		AssertEqual(0, _LLM_Remote_BackboardAssistants.Count, "nothing is kept")
		AssertEqual(0, Fx.Posts.Length, "no message is sent")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
}
Test("Remote Backboard: a creation answered after its cancel does nothing", _LRB_LateCreation)

_LRB_Chat() {
	for Row in [['{"content":"demain","status":"COMPLETED"}', "demain", ""], ['{"content":"","status":"FAILED"}', "", "FAILED"],
			['{"status":"QUEUED"}', "", "QUEUED"], ['{"content":7}', "", ""], ['{"content":null,"status":3}', "", "none"]]
		_LRB_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global _LLM_Remote_BackboardAssistants
		_LLM_Remote_BackboardAssistants["https://bb.invalid/api`nkey-b"] := "a1"
		Usage := Map("total_tokens", 3)
		LLM_RemoteBackboardChat_Async(_LRB_Resolved(), "sys", "text", _LRL_Heard.Bind(Fx, "on_success"),
			_LRL_Heard.Bind(Fx, "on_fail"), "chat_kind", 77)
		AssertEqual('{"assistant_id":"a1","content":"text","llm_provider":"openai","memory":"off","model_name":"m",'
			. '"stream":false,"system_prompt":"sys"}', Fx.Posts[1].Payload, "the entry's model, the prompt and the text")
		AssertEqual(77, Fx.Posts[1].TimeoutMs)
		AssertEqual("chat_kind", Fx.Posts[1].Kind)
		Fx.Posts[1].OnSuccess.Call(Row[1], Usage)
		if Row[2] != "" {
			_LRL_AssertSucceeded(Fx, Row[2], "the answer's text")
			AssertTrue(Fx.Calls[1].Args[2] == Usage, "and its usage")
		} else {
			_LRL_AssertFailed(Fx, "canonical_empty", Row[1])
			AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Backboard answer carried no text (status: " . Row[3] . ")."), Row[1])
		}
	}
}
Test("Remote Backboard: a chat hears the text, or that there is none", _LRB_Chat)





; ==================================
; ==================================
; ======= 3/ Typed decisions =======
; ==================================
; ==================================

_LRB_Decide(Fx, Resolved, Args*) {
	return LLM_RemoteDecisions_Async(Resolved, "the state", Map("q1", Map("type", "noul")),
		_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), Args*)
}

_LRB_Decisions() {
	for Row in [['{"answers":{"q1":{"probability":0.5}}}', "Map", "", ""], ['{"answers":[1]}', "Array", "", ""],
			['{"model":"m","id":1}', "", "unsupported_shape", "Decisions answer carried no answers (keys: id, model)."],
			['{"answers":"yes"}', "", "unsupported_shape", "Decisions answer carried no answers (keys: answers)."],
			["[1]", "", "unsupported_json_root", "Remote answer is not a JSON object (3 character(s))."],
			[5, "", "unsupported_json_root", "Remote answer is not a JSON object (0 character(s))."]]
		_LRB_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Usage := Map("total_tokens", 3)
		Resolved := _LRB_Resolved("key-t", "https://de.invalid/v1/systemone", "decisions")
		AssertEqual(900001, _LRB_Decide(Fx, Resolved, "de_kind", 88), "the request's id")
		Post := Fx.Posts[1]
		AssertEqual("https://de.invalid/v1/systemone", Post.Url, "the whole endpoint")
		AssertEqual('{"model":"openai/m","questions":{"q1":{"type":"noul"}},"state":"the state"}', Post.Payload, "the typed questions")
		AssertEqual(88, Post.TimeoutMs)
		AssertEqual("de_kind", Post.Kind)
		Post.OnSuccess.Call(Row[1], Usage)
		if Row[2] != "" {
			AssertEqual(1, Fx.Calls.Length, "one callback")
			AssertEqual("on_success", Fx.Calls[1].Kind)
			AssertEqual(Row[2], Type(Fx.Calls[1].Args[1]), "the answers alone")
			AssertTrue(Fx.Calls[1].Args[2] == Usage, "and their usage")
			AssertEqual(1, _LRL_Logged(Fx, "ERROR", "Callback 'on_success' raised"), "named on_success")
		} else {
			_LRL_AssertFailed(Fx, Row[3], Row[4])
			AssertEqual(1, _LRL_Logged(Fx, "WARNING", Row[4]), Row[4])
		}
	}
}
Test("Remote decisions: the typed questions sent, and what each answer means", _LRB_Decisions)

_LRB_DecisionRefusals() {
	_LRB_Run(_Body)
	_Body(Fx) {
		for Bad in ["", _LRB_Resolved()] {
			Err := _LRL_Raised(_LRB_Decide.Bind(Fx, Bad), "another provider's entry")
			AssertEqual("ValueError", Type(Err), "is a caller's mistake")
			AssertEqual("LLM_RemoteDecisions_Async needs a resolved decisions entry.", Err.Message, "said in words")
		}
		Resolved := _LRB_Resolved("key-t", "https://de.invalid/v1/systemone", "decisions")
		AssertEqual(0, _LRB_Decide(Fx, Resolved, "", 0, () => false), "no request for a withdrawn owner")
		AssertEqual(0, Fx.Posts.Length + Fx.Calls.Length, "nothing is sent, nobody is told")
	}
}
Test("Remote decisions: what is refused before anything is posted", _LRB_DecisionRefusals)

_LRB_BodyPort() {
	_LRB_Run(_Recorded)
	_LRL_Run(_Real)
	_Recorded(Fx) {
		OnSuccess := _LRL_Heard.Bind(Fx, "on_success"), OnFail := _LRL_Heard.Bind(Fx, "on_fail")
		AssertEqual(900001, _LLMRemote_PostBody(_LRL_Resolved(), "u", "p", OnSuccess, OnFail, 5, "k"), "the port's id")
		AssertTrue(Fx.Posts[1].OnSuccess == OnSuccess && Fx.Posts[1].OnFail == OnFail, "a standalone request's own callbacks")
		AssertEqual(0, _LLMRemote_PostBody(_LRL_Resolved(), "u", "p", OnSuccess, OnFail, 5, "k", () => false), "a withdrawn owner")
		AssertEqual(1, Fx.Posts.Length, "sends nothing")
		Owner := { Live: true }
		_LLMRemote_PostBody(_LRL_Resolved(), "u", "p", OnSuccess, OnFail, 5, "k", () => Owner.Live)
		Fx.Posts[2].OnSuccess.Call("demain")
		_LRL_AssertSucceeded(Fx, "demain", "a live owner")
		Fx.Calls := []
		Fx.Posts[2].OnFail.Call(_LLMRemote_FailInfo("timeout"))
		_LRL_AssertFailed(Fx, "timeout", "a live owner")
		Owner.Live := false
		Fx.Posts[2].OnSuccess.Call("late"), Fx.Posts[2].OnFail.Call(0)
		AssertEqual(1, Fx.Calls.Length, "a withdrawn owner hears nothing more")
	}
	_Real(Fx) {
		global _LLM_Remote_Async
		Current := () => true
		Id := _LLMRemote_PostBody(_LRL_Resolved(), "https://fx.invalid/v1/raw", "{}", (*) => 0, (*) => 0, 555, "k", Current)
		Entry := _LLM_Remote_Async[Id]
		AssertEqual("deadline 555", Fx.Https[1].Steps[2], "without a port the managed transport is used")
		AssertEqual("k", Entry["kind"])
		AssertTrue(Entry["requester_current"] == Current, "for the same owner")
	}
}
Test("Remote decisions: the body port and the managed transport keep the request's owner", _LRB_BodyPort)
