; tests/unit/ai/api/test_ollama_warmup_request.ahk

; ==============================================================================
; MODULE: Ollama Warmup Request Tests
; DESCRIPTION:
; The warmup sends one tiny request so that Ollama loads the model, then tries
; again with a growing delay until it is ready. The cases give it a recorded
; transport and withdraw, replace, refuse or answer the request at each step, and
; check what was sent, what was aborted, the delay and the next timer.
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





; =========================================
; =========================================
; ======= 3/ Observation and answer =======
; =========================================
; =========================================

_OWRQ_RetryObservesTheRequest(S) {
	global _LLM_Ollama_WarmupPendingFn, _LLM_Ollama_WarmupGeneration, _LLM_Ollama_IsReady
	Factory := _OWRQ_Factory(S), State := {Late: S.Script(false)}
	S.Replace(_LLM_DeadlineExpired, (*) => State.Late())
	LLM_OllamaWarmup("m:1b")
	Request := Factory.Built[1], Pending := _LLM_Ollama_WarmupPendingFn, Generation := _LLM_Ollama_WarmupGeneration
	S.Events := []
	AssertEqual("true", _OWRQ_Answer(Pending("m:1b")), "still loading")
	AssertEqual("false", _OWRQ_Answer(Pending("M:1b")), "another spelling is another model")
	State.Late := S.Script(true, false)
	AssertEqual("false", _OWRQ_Answer(Pending("m:1b")), "past its deadline")
	State.Late := S.Script(false, true)
	AssertEqual("false", _OWRQ_Answer(Pending("m:1b")), "past its deadline once read")
	State.Late := S.Script(false)
	Request.OnCall["completed"] := (*) => (_LLM_Ollama_WarmupGeneration += 1, false)
	AssertEqual("false", _OWRQ_Answer(Pending("m:1b")), "cancelled while read")
	Request.OnCall["completed"] := (*) => (_LLM_Ollama_WarmupGeneration := Generation, false)
	AssertEqual("false", _OWRQ_Answer(Pending("m:1b")), "cancelled before")
	_LLM_Ollama_WarmupGeneration := Generation
	S.Happened("", "an observation never polls")
	Request.OnCall.Delete("completed")
	Request.Done := true, Request.Status := 503
	AssertEqual("false", _OWRQ_Answer(Pending("m:1b")), "a finished refusal lets the retry go on")
	S.Happened("A wait 0", "the finished answer is taken now")
	Request.Status := 200
	AssertEqual("true", _OWRQ_Answer(Pending("m:1b")), "a finished success ends the retries")
	AssertEqual(true, _LLM_Ollama_IsReady)
}
Test("Ollama warmup request: a retry observes the request in flight", _OAAD_In.Bind(_OWRQ_RetryObservesTheRequest))

_OWRQ_PollEnds(S) {
	global _LLM_Ollama_WarmupGeneration
	Factory := _OWRQ_Factory(S), Late := false
	S.Replace(_LLM_DeadlineExpired, (*) => Late)
	LLM_OllamaWarmup("m:1b")
	S.Events := [], Late := true
	S.Fire()
	S.Happened("A wait 0 | A abort", "a poll past its deadline")
	S.Logged("info|LLM.ollama|Warmup poll ended (timeout) — grace inference may proceed.")
	Answered := []
	S.Replace(_LLM_Ollama_OnWarmupDone, (Self, Values*) => Answered.Push(Values))
	_LLM_Ollama_OnWarmupPollResult((*) => true, 501, 200, "body")
	AssertEqual("200 501 body", Answered[1][1] . " " . Answered[1][2] . " " . Answered[1][3], "a current answer")
	_LLM_Ollama_OnWarmupPollResult((*) => false, 501, 200, "body")
	AssertEqual(1, Answered.Length, "a withdrawn answer is not read")
	S.Logged("info|LLM.ollama|Warmup poll ended (source_withdrawal) — grace inference may proceed.")
	_LLM_Ollama_WarmupGeneration := 5
	for Vector in [[0, 1], [5, 1], [1, 0], [4, 0]] {
		_LLM_Ollama_OnWarmupPollFailed("why", Vector[1])
		AssertEqual(Vector[2], S.Logs.Length, "generation " . Vector[1])
		S.Logs := []
	}
}
Test("Ollama warmup request: the end of its poll is logged by its owner", _OAAD_In.Bind(_OWRQ_PollEnds))

_OWRQ_AnswerIsJudged(S) {
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupGeneration, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupRetryModel
	Repaired := [], Accept := true
	S.Replace(LLM_OllamaRepairModel, (Self, Model) => (Repaired.Push(Model), Accept))
	_LLM_Ollama_WarmupRetryModel := "m:1b", _LLM_Ollama_WarmupGeneration := 5
	for Generation in [1, 4, 6] {
		_LLM_Ollama_OnWarmupDone(200, Generation)
		AssertEqual(false, _LLM_Ollama_IsReady, "generation " . Generation . " is over")
	}
	S.Logged()
	for Generation in [0, 5] {
		_LLM_Ollama_IsReady := false, _LLM_Ollama_WarmupGeneration := 5, _LLM_Ollama_WarmupRetryIntervalMs := 20000
		_LLM_Ollama_OnWarmupDone(200, Generation)
		AssertEqual(true, _LLM_Ollama_IsReady, "generation " . Generation)
		AssertEqual(5000, _LLM_Ollama_WarmupRetryIntervalMs, "the next warmup starts from the base delay")
		AssertEqual(6, _LLM_Ollama_WarmupGeneration, "the retries are over")
		S.Logged("info|LLM.ollama|Model warmed up — ready for predictions.")
	}
	_LLM_Ollama_IsReady := false
	for Status in [201, 503] {
		_LLM_Ollama_OnWarmupDone(Status, 0, "busy")
		S.Logged("info|LLM.ollama|Warmup finished with HTTP " . Status . " — will retry.")
	}
	AssertEqual(0, Repaired.Length, "only a broken model is repaired")
	_LLM_Ollama_OnWarmupDone(500, 0, "unable to load model")
	AssertEqual("m:1b", Repaired[1], "the model of the retries")
	S.Logged("info|LLM.ollama|Warmup ended: Ollama could not load the model, which is pulled once more.")
	Accept := false
	_LLM_Ollama_OnWarmupDone(500, 0, "unable to load model")
	S.Logged("info|LLM.ollama|Warmup finished with HTTP 500 — will retry.")
	AssertEqual(false, _LLM_Ollama_IsReady)
}
Test("Ollama warmup request: only 200 of the current one means ready", _OAAD_In.Bind(_OWRQ_AnswerIsJudged))

_OWRQ_StopIsAcknowledged(S) {
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupPendingFn
	AssertEqual("true", _OWRQ_Answer(_LLM_Ollama_StopWarmupRequest()), "nothing in flight")
	Refused := "error|LLM.ollama|Warmup cancellation was refused; exact request ownership was retained: "
	Pending := (*) => true
	for Vector in [[true, ""], [false, "transport returned false"], [2, "transport returned false"], ["1", "transport returned false"],
		["raise", "no abort"]] {
		Request := _OWRQ_Transport(S, "A"), Value := Vector[1]
		Request.OnCall["abort"] := Value == "raise" ? Refuse : (*) => Value
		_LLM_Ollama_WarmupHttp := Request, _LLM_Ollama_WarmupPendingFn := Pending
		Stopped := _LLM_Ollama_StopWarmupRequest()
		S.Happened("A abort", "one abort")
		if Vector[2] == "" {
			AssertEqual("true", _OWRQ_Answer(Stopped))
			AssertEqual(0, _LLM_Ollama_WarmupHttp, "nothing is in flight any more")
			AssertEqual(0, _LLM_Ollama_WarmupPendingFn, "nor observed")
			S.Logged()
		} else {
			AssertEqual("false", _OWRQ_Answer(Stopped), "abort answer " . A_Index)
			AssertEqual(Request, _LLM_Ollama_WarmupHttp, "the request stays owned")
			AssertEqual(Pending, _LLM_Ollama_WarmupPendingFn)
			S.Logged(Refused . Vector[2] . ".")
		}
	}
	; A successor started while the old one was aborted.
	Successor := _OWRQ_Transport(S, "B"), Request := _OWRQ_Transport(S, "A")
	Request.OnCall["abort"] := (*) => (_LLM_Ollama_WarmupHttp := Successor, false)
	_LLM_Ollama_WarmupHttp := Request
	AssertEqual("true", _OWRQ_Answer(_LLM_Ollama_StopWarmupRequest()), "the old request is gone")
	AssertEqual(Successor, _LLM_Ollama_WarmupHttp, "the successor stays")
	S.Logged()
	Refuse(*) {
		throw Error("no abort")
	}
}
Test("Ollama warmup request: it is released only once it stopped", _OAAD_In.Bind(_OWRQ_StopIsAcknowledged))





; =========================
; =========================
; ======= 4/ Repair =======
; =========================
; =========================

; A managed runtime that records the pulls asked of it.
class _OWRQ_Runtime {
	__New(S, Accept) {
		this.S := S, this.Accept := Accept, this.Done := 0
	}

	PullModel(Tag, Done, CurrentFn, Repair) {
		this.Done := Done
		this.S.Events.Push("pull " . Tag . " " . CurrentFn . " " . Repair)
		return this.Accept
	}
}

_OWRQ_RepairPullsOnce(S) {
	global _LLM_Ollama_RepairPort, _LLM_Ollama_RepairedModels, _LLM_ManagedBootstrap, _LLM_Ollama_WarmupGeneration
	Notice := "notice Repairing Ollama model|Model appears corrupted. Attempting re-download: M", Shown := true
	Notify := (Text, Title) => (S.Events.Push("notice " . Title . "|" . Text), Shown)
	S.Replace(t, (Self, Key) => Key == "ollama.model_repair_title" ? "Repairing Ollama model"
		: Key == "ollama.model_repair" ? "Model appears corrupted. Attempting re-download: %s" : "no text for " . Key)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaRepairModel("")), "no model")
	S.Logged()
	; Only the managed runtime can pull again.
	Unmanaged := "warn|LLM.ollama|Ollama could not load 'M'; only the managed runtime pulls it again."
	for Runtime in [0, {}, Map("flow", 0)] {
		_LLM_ManagedBootstrap := Runtime is Map ? 0 : Runtime, _LLM_Ollama_RepairPort := Runtime is Map ? Runtime : 0
		AssertEqual("false", _OWRQ_Answer(LLM_OllamaRepairModel("M")), "runtime " . A_Index)
		S.Logged(Unmanaged)
	}
	AssertEqual(0, _LLM_Ollama_RepairedModels.Count, "the one repair is still due")
	Runtime := _OWRQ_Runtime(S, true)
	_LLM_Ollama_RepairPort := Map("flow", Runtime, "notify", Notify)
	AssertEqual("true", _OWRQ_Answer(LLM_OllamaRepairModel("M")))
	S.Happened("pull M 0 1 | " . Notice, "the pull, then the notice")
	AssertEqual(501, _LLM_Ollama_WarmupGeneration, "the retries stop during the pull")
	AssertTrue(_LLM_Ollama_RepairedModels["m:latest"], "one repair per model, whatever its spelling")
	S.Logged()
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaRepairModel("m:latest")), "a second repair")
	S.Happened("", "a second repair")
	S.Logged()
	Resumed := []
	S.Replace(LLM_OllamaScheduleWarmupRetry, (Self, Tag) => Resumed.Push(Tag))
	; The function was bound before it was replaced: its call is what counts.
	Runtime.Done.Call()
	AssertEqual("M", Resumed[1], "the warmup starts again after the pull")
	for Value in [false, "1", 2] {
		_LLM_Ollama_RepairedModels := Map(), Shown := Value
		AssertEqual("true", _OWRQ_Answer(LLM_OllamaRepairModel("M")), "the repair runs without its notice")
		S.Logged("warn|LLM.ollama|The model repair notice was not shown.")
	}
	S.Events := [], _LLM_Ollama_RepairedModels := Map()
	_LLM_Ollama_RepairPort := Map("flow", _OWRQ_Runtime(S, false), "notify", Notify)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaRepairModel("M")), "a refused pull")
	S.Happened("pull M 0 1", "a refused pull is not announced")
	S.Logged("error|LLM.ollama|The repair pull of 'M', which Ollama could not load, was refused.")
	AssertTrue(_LLM_Ollama_RepairedModels.Has("m:latest"), "and is not asked again")
}
Test("Ollama warmup repair: a broken model is pulled once", _OAAD_In.Bind(_OWRQ_RepairPullsOnce))

_OWRQ_RepairNoticeHasATitle(S) {
	Sent := []
	S.Replace(NotifierSend, (Self, Text, Options) => (Sent.Push(Text . "|" . S.Describe(Options)), true))
	AssertEqual("true", _OWRQ_Answer(_LLM_Ollama_RepairNotify("body", "title")))
	AssertEqual("body|{level=info,title=title}", Sent[1])
}
Test("Ollama warmup repair: its notice is an information with a title", _OAAD_In.Bind(_OWRQ_RepairNoticeHasATitle))





; ==========================
; ==========================
; ======= 5/ Retries =======
; ==========================
; ==========================

; Records the warmups instead of sending them.
_OWRQ_RecordWarmups(S) {
	S.Replace(LLM_OllamaWarmup, (Self, Model) => S.Events.Push("warm " . Model))
}

_OWRQ_ScheduleStartsAndRearms(S) {
	global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_WarmupRetryFn, _LLM_Menu, _LLM_Ollama_IsReady
	_OWRQ_RecordWarmups(S)
	Before := A_TickCount
	LLM_OllamaScheduleWarmupRetry()
	S.Happened("", "no model yet")
	S.Armed("", "no model yet")
	AssertTrue(_LLM_Ollama_WarmupStartedTick >= Before && _LLM_Ollama_WarmupStartedTick <= A_TickCount, "the wait starts now")
	_LLM_Ollama_WarmupStartedTick := 1
	LLM_OllamaScheduleWarmupRetry("Qwen3.5-0.8B")
	S.Happened("warm qwen3.5:0.8b", "the tag of the displayed name")
	S.Armed("-20000", "one retry")
	AssertEqual(1, _LLM_Ollama_WarmupStartedTick, "a wait that started goes on")
	First := _LLM_Ollama_WarmupRetryFn
	AssertEqual(First, S.Timers[1].Fn)
	S.Timers := []
	LLM_OllamaScheduleWarmupRetry()
	S.Happened("warm qwen3.5:0.8b", "without a name the model stays")
	S.Armed("0,-20000", "the old retry stops, the new one starts")
	AssertEqual(First, S.Timers[1].Fn)
	AssertEqual(_LLM_Ollama_WarmupRetryFn, S.Timers[2].Fn)
	S.Timers := []
	_LLM_Ollama_WarmupRetryFn := 0
	_LLM_Menu := Map()
	LLM_OllamaScheduleWarmupRetry()
	S.Armed("-20000", "a menu without the switch")
	S.Timers := [], S.Events := []
	_LLM_Menu := Map("enabled", false)
	LLM_OllamaScheduleWarmupRetry()
	_LLM_Menu := Map("enabled", true), _LLM_Ollama_IsReady := true
	LLM_OllamaScheduleWarmupRetry()
	_LLM_Ollama_IsReady := false
	Suspend(true)
	LLM_OllamaScheduleWarmupRetry()
	Suspend(false)
	S.Happened("", "switched off, ready or paused")
	S.Armed("", "switched off, ready or paused")
}
Test("Ollama warmup retry: a schedule warms once and arms one retry", _OAAD_In.Bind(_OWRQ_ScheduleStartsAndRearms))

; One tick with the state of a normal retry.
_OWRQ_Tick(S, Pending := 0) {
	global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupPendingFn
	S.Timers := [], S.Logs := []
	_LLM_Ollama_WarmupRetryModel := "m:1b", _LLM_Ollama_WarmupRetryIntervalMs := 20000
	_LLM_Ollama_WarmupRetryFn := (*) => 0
	_LLM_Ollama_WarmupPendingFn := Pending
	LLM_Ollama_WarmupRetryTick()
	return _LLM_Ollama_WarmupRetryIntervalMs
}

_OWRQ_TickRetriesWithGrowingDelay(S) {
	global _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupRetryModel
	_OWRQ_RecordWarmups(S)
	S.Replace(LLM_ResolveOllamaTag, (Self, Name) => Name)
	AssertEqual(40000, _OWRQ_Tick(S), "the delay doubles")
	S.Happened("warm m:1b", "one more warmup")
	S.Armed("-20000,0,-40000", "kept alive, then armed again with the new delay")
	S.Logged("info|LLM.ollama|Warmup retry in 40000 ms for 'm:1b'.")
	; Without a timer of its own the tick still schedules the next one.
	_LLM_Ollama_WarmupRetryFn := unset
	for Vector in [[5000, 10000], [40000, 60000], [60000, 60000]] {
		_LLM_Ollama_WarmupRetryIntervalMs := Vector[1], S.Timers := []
		LLM_Ollama_WarmupRetryTick()
		AssertEqual(Vector[2], _LLM_Ollama_WarmupRetryIntervalMs, "after " . Vector[1] . " ms")
		S.Armed(-Vector[2], "after " . Vector[1] . " ms")
		_LLM_Ollama_WarmupRetryFn := unset
	}
}
Test("Ollama warmup retry: the delay doubles up to a minute", _OAAD_In.Bind(_OWRQ_TickRetriesWithGrowingDelay))

_OWRQ_TickWaits(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_IsReady, _LLM_Menu, _LLM_Ollama_WarmupGeneration, _LLM_Ollama_WarmupRetryFn
	_OWRQ_RecordWarmups(S)
	S.Replace(LLM_ResolveOllamaTag, (Self, Name) => Name)
	Asked := []
	AssertEqual(20000, _OWRQ_Tick(S, (Model) => (Asked.Push(Model), true)), "a request that still loads")
	AssertEqual("m:1b", Asked[1], "is asked for its model")
	S.Armed("-20000", "the retry stays alive")
	AssertEqual(20000, _OWRQ_Tick(S, (Model) => (_LLM_Ollama_WarmupGeneration += 1, false)), "cancelled while asked")
	S.Armed("-20000", "cancelled while asked")
	_LLM_Ollama_Async := Map(1, true)
	AssertEqual(20000, _OWRQ_Tick(S), "a prediction in flight")
	S.Armed("-20000", "a prediction in flight")
	_LLM_Ollama_Async := Map()
	Suspend(true)
	AssertEqual(20000, _OWRQ_Tick(S), "paused")
	Suspend(false)
	S.Armed("-20000", "paused")
	_LLM_Ollama_IsReady := true
	AssertEqual(20000, _OWRQ_Tick(S), "ready")
	S.Armed("", "ready")
	_LLM_Ollama_IsReady := false
	_LLM_Menu := Map("enabled", false)
	Generation := _LLM_Ollama_WarmupGeneration
	AssertEqual(20000, _OWRQ_Tick(S), "switched off")
	S.Armed("-20000,0", "switched off: the retry is stopped")
	AssertFalse(IsSet(_LLM_Ollama_WarmupRetryFn))
	AssertEqual(Generation + 1, _LLM_Ollama_WarmupGeneration, "and the request in flight revoked")
	S.Happened("", "none of these warms")
	S.Logged()
	_LLM_Menu := Map()
	AssertEqual(40000, _OWRQ_Tick(S, (*) => false), "a request that ended, in a menu without the switch")
	S.Happened("warm m:1b")
	S.Logged("info|LLM.ollama|Warmup retry in 40000 ms for 'm:1b'.")
	AssertEqual(40000, _OWRQ_Tick(S, Refuse), "a request that cannot be asked")
	S.Happened("warm m:1b")
	S.Logged("warn|LLM.ollama|Warmup pending observation failed: no answer.", "info|LLM.ollama|Warmup retry in 40000 ms for 'm:1b'.")
	Refuse(*) {
		throw Error("no answer")
	}
}
Test("Ollama warmup retry: a tick waits, stops or goes on", _OAAD_In.Bind(_OWRQ_TickWaits))

_OWRQ_CancelStopsTheRetries(S) {
	global _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_IsReady
	global _LLM_Ollama_WarmupHttp, _LLM_Ollama_WarmupGeneration
	AssertEqual("true", _OWRQ_Answer(LLM_OllamaCancelWarmupRetry()), "nothing to stop")
	S.Armed("", "nothing to stop")
	Retry := (*) => 0
	_LLM_Ollama_WarmupRetryFn := Retry, _LLM_Ollama_WarmupStartedTick := 77
	_LLM_Ollama_WarmupHttp := _OWRQ_Transport(S, "A")
	_LLM_Ollama_WarmupHttp.OnCall["abort"] := (*) => false
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaCancelWarmupRetry()), "the request refuses to stop")
	S.Happened("A abort", "one abort")
	S.Armed("0", "the timer stops")
	AssertEqual(Retry, S.Timers[1].Fn)
	AssertFalse(IsSet(_LLM_Ollama_WarmupRetryFn))
	AssertEqual(502, _LLM_Ollama_WarmupGeneration)
	AssertEqual(20000, _LLM_Ollama_WarmupRetryIntervalMs, "the delay is kept")
	AssertEqual(77, _LLM_Ollama_WarmupStartedTick, "the wait is kept")
	_LLM_Ollama_IsReady := true
	LLM_OllamaCancelWarmupRetry(true)
	AssertEqual(5000, _LLM_Ollama_WarmupRetryIntervalMs, "a success starts from the base delay")
	AssertEqual(0, _LLM_Ollama_WarmupStartedTick, "and ends the wait")
}
Test("Ollama warmup retry: a cancel stops the timer and the request", _OAAD_In.Bind(_OWRQ_CancelStopsTheRetries))
