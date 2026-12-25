; tests/unit/ai/api/test_ollama_warmup_retries.ahk

; ==============================================================================
; MODULE: Ollama Warmup Retry Tests
; DESCRIPTION:
; A warmup is observed, answered, repaired once and tried again with a growing
; delay until the model is ready. The cases answer the recorded transport of the
; request tests, pause, cancel or switch off the driver between two tries, and
; check the ready mark, the delay, the next timer and what is told.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Observation and answer =======
; =========================================
; =========================================

_OWRT_RetryObservesTheRequest(S) {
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
Test("Ollama warmup request: a retry observes the request in flight", _OAAD_In.Bind(_OWRT_RetryObservesTheRequest))

_OWRT_PollEnds(S) {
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
Test("Ollama warmup request: the end of its poll is logged by its owner", _OAAD_In.Bind(_OWRT_PollEnds))

_OWRT_AnswerIsJudged(S) {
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
Test("Ollama warmup request: only 200 of the current one means ready", _OAAD_In.Bind(_OWRT_AnswerIsJudged))

_OWRT_StopIsAcknowledged(S) {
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
Test("Ollama warmup request: it is released only once it stopped", _OAAD_In.Bind(_OWRT_StopIsAcknowledged))





; =========================
; =========================
; ======= 2/ Repair =======
; =========================
; =========================

; A managed runtime that records the pulls asked of it.
class _OWRT_Runtime {
	__New(S, Accept) {
		this.S := S, this.Accept := Accept, this.Done := 0
	}

	PullModel(Tag, Done, CurrentFn, Repair) {
		this.Done := Done
		this.S.Events.Push("pull " . Tag . " " . CurrentFn . " " . Repair)
		return this.Accept
	}
}

_OWRT_RepairPullsOnce(S) {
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
	Runtime := _OWRT_Runtime(S, true)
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
	_LLM_Ollama_RepairPort := Map("flow", _OWRT_Runtime(S, false), "notify", Notify)
	AssertEqual("false", _OWRQ_Answer(LLM_OllamaRepairModel("M")), "a refused pull")
	S.Happened("pull M 0 1", "a refused pull is not announced")
	S.Logged("error|LLM.ollama|The repair pull of 'M', which Ollama could not load, was refused.")
	AssertTrue(_LLM_Ollama_RepairedModels.Has("m:latest"), "and is not asked again")
}
Test("Ollama warmup repair: a broken model is pulled once", _OAAD_In.Bind(_OWRT_RepairPullsOnce))

_OWRT_RepairNoticeHasATitle(S) {
	Sent := []
	S.Replace(NotifierSend, (Self, Text, Options) => (Sent.Push(Text . "|" . S.Describe(Options)), true))
	AssertEqual("true", _OWRQ_Answer(_LLM_Ollama_RepairNotify("body", "title")))
	AssertEqual("body|{level=info,title=title}", Sent[1])
}
Test("Ollama warmup repair: its notice is an information with a title", _OAAD_In.Bind(_OWRT_RepairNoticeHasATitle))





; ==========================
; ==========================
; ======= 3/ Retries =======
; ==========================
; ==========================

; Records the warmups instead of sending them.
_OWRT_RecordWarmups(S) {
	S.Replace(LLM_OllamaWarmup, (Self, Model) => S.Events.Push("warm " . Model))
}

_OWRT_ScheduleStartsAndRearms(S) {
	global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_WarmupRetryFn, _LLM_Menu, _LLM_Ollama_IsReady
	_OWRT_RecordWarmups(S)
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
Test("Ollama warmup retry: a schedule warms once and arms one retry", _OAAD_In.Bind(_OWRT_ScheduleStartsAndRearms))

; One tick with the state of a normal retry.
_OWRT_Tick(S, Pending := 0) {
	global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupPendingFn
	S.Timers := [], S.Logs := []
	_LLM_Ollama_WarmupRetryModel := "m:1b", _LLM_Ollama_WarmupRetryIntervalMs := 20000
	_LLM_Ollama_WarmupRetryFn := (*) => 0
	_LLM_Ollama_WarmupPendingFn := Pending
	LLM_Ollama_WarmupRetryTick()
	return _LLM_Ollama_WarmupRetryIntervalMs
}

_OWRT_TickRetriesWithGrowingDelay(S) {
	global _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupRetryModel
	_OWRT_RecordWarmups(S)
	S.Replace(LLM_ResolveOllamaTag, (Self, Name) => Name)
	AssertEqual(40000, _OWRT_Tick(S), "the delay doubles")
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
Test("Ollama warmup retry: the delay doubles up to a minute", _OAAD_In.Bind(_OWRT_TickRetriesWithGrowingDelay))

_OWRT_TickWaits(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_IsReady, _LLM_Menu, _LLM_Ollama_WarmupGeneration, _LLM_Ollama_WarmupRetryFn
	_OWRT_RecordWarmups(S)
	S.Replace(LLM_ResolveOllamaTag, (Self, Name) => Name)
	Asked := []
	AssertEqual(20000, _OWRT_Tick(S, (Model) => (Asked.Push(Model), true)), "a request that still loads")
	AssertEqual("m:1b", Asked[1], "is asked for its model")
	S.Armed("-20000", "the retry stays alive")
	AssertEqual(20000, _OWRT_Tick(S, (Model) => (_LLM_Ollama_WarmupGeneration += 1, false)), "cancelled while asked")
	S.Armed("-20000", "cancelled while asked")
	_LLM_Ollama_Async := Map(1, true)
	AssertEqual(20000, _OWRT_Tick(S), "a prediction in flight")
	S.Armed("-20000", "a prediction in flight")
	_LLM_Ollama_Async := Map()
	Suspend(true)
	AssertEqual(20000, _OWRT_Tick(S), "paused")
	Suspend(false)
	S.Armed("-20000", "paused")
	_LLM_Ollama_IsReady := true
	AssertEqual(20000, _OWRT_Tick(S), "ready")
	S.Armed("", "ready")
	_LLM_Ollama_IsReady := false
	_LLM_Menu := Map("enabled", false)
	Generation := _LLM_Ollama_WarmupGeneration
	AssertEqual(20000, _OWRT_Tick(S), "switched off")
	S.Armed("-20000,0", "switched off: the retry is stopped")
	AssertFalse(IsSet(_LLM_Ollama_WarmupRetryFn))
	AssertEqual(Generation + 1, _LLM_Ollama_WarmupGeneration, "and the request in flight revoked")
	S.Happened("", "none of these warms")
	S.Logged()
	_LLM_Menu := Map()
	AssertEqual(40000, _OWRT_Tick(S, (*) => false), "a request that ended, in a menu without the switch")
	S.Happened("warm m:1b")
	S.Logged("info|LLM.ollama|Warmup retry in 40000 ms for 'm:1b'.")
	AssertEqual(40000, _OWRT_Tick(S, Refuse), "a request that cannot be asked")
	S.Happened("warm m:1b")
	S.Logged("warn|LLM.ollama|Warmup pending observation failed: no answer.", "info|LLM.ollama|Warmup retry in 40000 ms for 'm:1b'.")
	Refuse(*) {
		throw Error("no answer")
	}
}
Test("Ollama warmup retry: a tick waits, stops or goes on", _OAAD_In.Bind(_OWRT_TickWaits))

_OWRT_CancelStopsTheRetries(S) {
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
Test("Ollama warmup retry: a cancel stops the timer and the request", _OAAD_In.Bind(_OWRT_CancelStopsTheRetries))
