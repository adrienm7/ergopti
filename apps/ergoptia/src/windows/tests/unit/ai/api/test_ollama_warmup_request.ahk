; tests/unit/ai/api/test_ollama_warmup_request.ahk

; ==============================================================================
; MODULE: Ollama Warmup Request Tests
; DESCRIPTION:
; The warmup sends one tiny request so that Ollama loads the model. The cases give
; it a recorded transport and withdraw, replace or refuse the request at each
; step, and check what was sent, what was aborted and what stays in flight.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Recorded transport =======
; =====================================
; =====================================

; A transport that records each call. OnCall runs inside the named call and may give its answer.
class _OWRQ_Transport {
	__New(S, Name) {
		this.S := S, this.Name := Name, this.OnCall := Map(), this.Done := false, this.Routing := 0
	}

	Step(Call, Default := "") {
		this.S.Events.Push(this.Name . " " . Call)
		Hook := StrSplit(Call, " ")[1]
		return this.OnCall.Has(Hook) ? this.OnCall[Hook].Call() : Default
	}

	SetManagedRouting(Settings, Current) {
		this.Routing := Current
		this.Step("routing " . Settings)
	}

	SetDeadline(Started, Limit) {
		this.Started := Started
		this.Step("deadline " . Limit)
	}

	Open(Method, Url, Async) {
		this.Step("open " . Method . " " . Url . " " . Async)
	}

	SetTimeouts(Limits*) {
		Text := ""
		for Limit in Limits
			Text .= " " . Limit
		this.Step("limits" . Text)
	}

	SetRequestHeader(*) {
	}

	Send(Body) {
		this.Body := Body
		return this.Step("send", true)
	}

	WaitForResponse(Seconds) {
		return this.Step("wait " . Seconds, this.Done)
	}

	Completed => this.OnCall.Has("completed") ? this.OnCall["completed"].Call() : this.Done

	Abort() {
		return this.Step("abort", true)
	}

	Status := 200
	ResponseText := "body"
}

; Gives the warmup one transport after another, named A, B, C. OnBuild runs while one is built.
class _OWRQ_Factory {
	__New(S) {
		this.S := S, this.Built := [], this.OnBuild := 0, this.OnCall := Map()
		S.Replace(CurlAsyncRequest, (*) => this.Build())
	}

	Build() {
		Transport := _OWRQ_Transport(this.S, Chr(65 + this.Built.Length))
		for Call, Hook in this.OnCall
			Transport.OnCall[Call] := Hook
		this.Built.Push(Transport)
		if this.OnBuild
			this.OnBuild.Call(Transport)
		return Transport
	}
}

global _OWRQ_SETUP := "A routing 0 | A deadline 90000 | A open POST http://127.0.0.1:11/api/chat 1 | A limits 90000 90000 90000 90000 | A send"
global _OWRQ_SENT := _OWRQ_SETUP . " | A wait 0"
global _OWRQ_GRACE := "info|LLM.ollama|Warmup poll ended (send) — grace inference may proceed."

; The answer of a warmup call as a word.
_OWRQ_Answer(Value) {
	return Value == "" ? "none" : Value ? "true" : "false"
}





; ===============================
; ===============================
; ======= 2/ Sent request =======
; ===============================
; ===============================

_OWRQ_RequestIsExact(S) {
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupPendingFn, _LLM_Ollama_WarmupGeneration, _OWRQ_SENT
	Factory := _OWRQ_Factory(S), Before := A_TickCount
	AssertEqual("true", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened(_OWRQ_SENT, "the calls, in order")
	AssertEqual('{"model":"m:1b","messages":[{"role":"user","content":" "}],"stream":false,"think":false,"keep_alive":"7m",'
		. '"options":{"temperature":0,"num_predict":1,"thinking_budget":0,"stop":["<|eot_id|>","<|im_end|>","[/INST]",'
		. '"PREFIX:","TAIL:","\n\n","===","\n","\r","</","Suite finale","SUITE","NEXT_WORDS:"]}}', Factory.Built[1].Body, "the body")
	S.Armed("-251", "the answer is polled")
	AssertEqual(501, _LLM_Ollama_WarmupGeneration, "a new generation")
	AssertEqual(Factory.Built[1], _LLM_Ollama_WarmupHttp, "the request in flight")
	AssertTrue(HasMethod(_LLM_Ollama_WarmupPendingFn, "Call"), "a retry can observe it")
	AssertTrue(Factory.Built[1].Started >= Before && Factory.Built[1].Started <= A_TickCount, "the deadline starts with the call")
	AssertEqual(0, A_IsCritical, "the caller's own interruptibility comes back")
	S.Logged()
}
Test("Ollama warmup request: one token is asked of the model", _OAAD_In.Bind(_OWRQ_RequestIsExact))

_OWRQ_NothingToWarm(S) {
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupGeneration
	Factory := _OWRQ_Factory(S)
	AssertEqual("none", _OWRQ_Answer(LLM_OllamaWarmup("")), "no model")
	_LLM_Ollama_IsReady := true
	AssertEqual("none", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")), "a ready model")
	AssertEqual(500, _LLM_Ollama_WarmupGeneration, "neither revokes the request in flight")
	AssertEqual(0, Factory.Built.Length)
}
Test("Ollama warmup request: no model or a ready one sends nothing", _OAAD_In.Bind(_OWRQ_NothingToWarm))

_OWRQ_PreviousRequestIsReplaced(S) {
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupGeneration, _OWRQ_SENT
	Factory := _OWRQ_Factory(S)
	_LLM_Ollama_WarmupHttp := _OWRQ_Transport(S, "Old")
	AssertEqual("true", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened("Old abort | " . _OWRQ_SENT, "the old request is aborted first")
	; It refuses to stop: no second request is built beside it.
	Factory := _OWRQ_Factory(S), Old := _OWRQ_Transport(S, "Old")
	Old.OnCall["abort"] := (*) => false
	_LLM_Ollama_WarmupHttp := Old
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	AssertEqual(502, _LLM_Ollama_WarmupGeneration, "its late answer is revoked all the same")
	S.Happened("Old abort", "a refused stop")
	AssertEqual(0, Factory.Built.Length)
	AssertEqual(Old, _LLM_Ollama_WarmupHttp, "it stays the request in flight")
	; The abort let a cancellation through.
	Old.OnCall["abort"] := (*) => (_LLM_Ollama_WarmupGeneration += 1, true)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	AssertEqual(0, Factory.Built.Length, "a cancelled warmup builds nothing")
}
Test("Ollama warmup request: the previous one must stop first", _OAAD_In.Bind(_OWRQ_PreviousRequestIsReplaced))

_OWRQ_WithdrawnWhileBuilt(S) {
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupGeneration
	Debt := "warn|LLM.ollama|Superseded warmup "
	Other := _OWRQ_Transport(S, "Other")
	; Cancelled while the transport was built.
	for Vector in [[(*) => true, ""], [(*) => false, "retained native cancellation debt."], [(*) => 2, "retained native cancellation debt."],
		[(*) => "1", "retained native cancellation debt."], [Refuse, "cancellation failed: no abort."]] {
		Factory := _OWRQ_Factory(S)
		Factory.OnCall["abort"] := Vector[1]
		Factory.OnBuild := (*) => _LLM_Ollama_WarmupGeneration += 1
		AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")), "abort answer " . A_Index)
		S.Happened("A abort", "only the candidate is retired")
		AssertEqual(0, _LLM_Ollama_WarmupHttp, "it never was the request in flight")
		if Vector[2] == ""
			S.Logged()
		else
			S.Logged(Debt . Vector[2])
	}
	; Another request took the place meanwhile.
	Factory := _OWRQ_Factory(S)
	Factory.OnBuild := (*) => _LLM_Ollama_WarmupHttp := Other
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened("A abort", "the other request is not touched")
	AssertEqual(Other, _LLM_Ollama_WarmupHttp)
	S.Armed("", "nothing is polled")
	Refuse(*) {
		throw Error("no abort")
	}
}
Test("Ollama warmup request: a candidate withdrawn while built is retired", _OAAD_In.Bind(_OWRQ_WithdrawnWhileBuilt))

_OWRQ_FailedBuildIsLogged(S) {
	global _LLM_Ollama_WarmupHttp, _OWRQ_GRACE
	Other := _OWRQ_Transport(S, "Other")
	S.Replace(CurlAsyncRequest, Refuse)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Logged("warn|LLM.ollama|Warmup POST failed: no transport.", _OWRQ_GRACE)
	S.Happened("", "a transport that cannot be built leaves the other request alone")
	AssertEqual(Other, _LLM_Ollama_WarmupHttp)
	Refuse(*) {
		global _LLM_Ollama_WarmupHttp
		_LLM_Ollama_WarmupHttp := Other
		throw Error("no transport")
	}
}
Test("Ollama warmup request: a transport that cannot be built is logged", _OAAD_In.Bind(_OWRQ_FailedBuildIsLogged))

_OWRQ_WithdrawnWhileSent(S) {
	global _LLM_Ollama_WarmupHttp, _OWRQ_SETUP, _OWRQ_GRACE, _LLM_Ollama_WarmupPendingFn
	; The server is lost right after its address was read.
	Served := false
	Asked := []
	S.Replace(LLM_OllamaCaptureOriginCustody, (*) => Custody)
	Factory := _OWRQ_Factory(S)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened("A abort", "a lost server")
	AssertEqual("origin", Asked[1], "the address is read from the captured server")
	AssertEqual(0, _LLM_Ollama_WarmupHttp)
	Served := true
	; The send refuses.
	Factory := _OWRQ_Factory(S)
	Factory.OnCall["send"] := (*) => false
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened(_OWRQ_SETUP . " | A abort", "a refused send")
	S.Logged(_OWRQ_GRACE)
	AssertEqual(0, _LLM_Ollama_WarmupHttp)
	; The send let a loss of the server through.
	Factory := _OWRQ_Factory(S)
	Factory.OnCall["send"] := (*) => (Served := false, true)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened(_OWRQ_SETUP . " | A abort", "a server lost during the send")
	S.Logged()
	AssertEqual(0, _LLM_Ollama_WarmupPendingFn, "a retired request cannot be observed")
	Served := true
	; A call raises.
	Factory := _OWRQ_Factory(S)
	Factory.OnCall["open"] := Refuse
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaWarmup("m:1b")))
	S.Happened("A routing 0 | A deadline 90000 | A open POST http://127.0.0.1:11/api/chat 1 | A abort", "a call that raises")
	S.Logged("warn|LLM.ollama|Warmup POST failed: no open.", _OWRQ_GRACE)
	S.Armed("", "nothing is polled")
	Custody(Action, Origin := "") {
		Asked.Push(Action)
		return Action == "origin" ? "http://127.0.0.1:11" : Served
	}
	Refuse(*) {
		throw Error("no open")
	}
}
Test("Ollama warmup request: a request that cannot be sent is retired", _OAAD_In.Bind(_OWRQ_WithdrawnWhileSent))

; The transport asks this before each of its own steps.
_OWRQ_RoutingFollowsTheRequest(S) {
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupGeneration
	State := {Served: true, Act: 0}
	S.Replace(LLM_OllamaCaptureOriginCustody, (*) => Custody)
	Factory := _OWRQ_Factory(S)
	LLM_OllamaWarmup("m:1b")
	Request := Factory.Built[1], Generation := _LLM_Ollama_WarmupGeneration
	AssertEqual("true", _OWRQ_Answer(Request.Routing.Call()), "the request in flight")
	State.Served := false
	AssertEqual("false", _OWRQ_Answer(Request.Routing.Call()), "a lost server")
	State.Served := true
	_LLM_Ollama_WarmupGeneration += 1
	AssertEqual("false", _OWRQ_Answer(Request.Routing.Call()), "a cancelled warmup")
	_LLM_Ollama_WarmupGeneration := Generation, _LLM_Ollama_WarmupHttp := 0
	AssertEqual("false", _OWRQ_Answer(Request.Routing.Call()), "a request that is not the one in flight")
	_LLM_Ollama_WarmupHttp := Request
	State.Act := (*) => _LLM_Ollama_WarmupGeneration += 1
	AssertEqual("false", _OWRQ_Answer(Request.Routing.Call()), "cancelled while the server was asked")
	_LLM_Ollama_WarmupGeneration := Generation
	State.Act := (*) => _LLM_Ollama_WarmupHttp := 0
	AssertEqual("false", _OWRQ_Answer(Request.Routing.Call()), "replaced while the server was asked")
	Custody(Action, Origin := "") {
		if Action == "origin"
			return "http://127.0.0.1:11"
		if State.Act
			State.Act.Call()
		return State.Served
	}
}
Test("Ollama warmup request: its transport stops with it", _OAAD_In.Bind(_OWRQ_RoutingFollowsTheRequest))
