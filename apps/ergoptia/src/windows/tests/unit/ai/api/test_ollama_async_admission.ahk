; tests/unit/ai/api/test_ollama_async_admission.ahk

; ==============================================================================
; MODULE: Ollama Async Admission Tests
; DESCRIPTION:
; A prediction takes the single Ollama slot, waits behind the request in flight
; or stands beside its concurrent siblings. The cases drive the public entry
; points and read the slots, the parked job, the timers and the callbacks they
; leave, with the origin, the requester and the queue changed at each step.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Transport scene =======
; ==================================
; ==================================

; Holds the state of the Ollama transport for one case and restores all of it.
; Timers are recorded instead of armed, so a case runs a deferred step itself;
; log lines and callbacks are recorded in the order they happen. Every callback
; raises after it was recorded: the driver must name it in its log and go on.
class _OAAD_Scene {
	static NAMES := ["_LLM_Ollama_Async", "_LLM_Ollama_Pending", "_LLM_Ollama_ActiveStreams", "_LLM_Ollama_IsReady",
		"_LLM_Ollama_AsyncCounter", "_LLM_Ollama_PreflightPort", "_LLM_Ollama_LastSweepTick", "_LLM_ManagedBootstrap",
		"LLM_OLLAMA_BASE_URL", "LLM_OLLAMA_TIMEOUT", "LLM_OLLAMA_POLL_MS", "LLM_OLLAMA_MAX_INFLIGHT", "LLM_OLLAMA_KEEP_ALIVE",
		"LLM_OLLAMA_STREAM_MAX_READ_BYTES", "_LLM_OLLAMA_ORPHAN_SWEEP_MS", "_LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES",
		"_LLM_OLLAMA_STREAM_FLUSH_RETRY_MS", "_LLM_AuxGeneration", "_LLM_AuxOwners", "_LLM_AuxCleanupDebt",
		"_LLM_CurlCleanupDebt", "_LLM_CurlCleanupRetryTimer", "_LLM_Ollama_InstanceNonce", "_LLM_Ollama_WarmupHttp",
		"_LLM_Ollama_WarmupPendingFn", "_LLM_Ollama_WarmupRetryFn", "_LLM_Ollama_WarmupRetryIntervalMs",
		"_LLM_Ollama_WarmupRetryModel", "_LLM_Ollama_WarmupStartedTick", "_LLM_Ollama_WarmupGeneration",
		"LLM_OLLAMA_WARMUP_TIMEOUT", "_LLM_OLLAMA_WARMUP_POLL_MS", "_LLM_Ollama_RepairPort", "_LLM_Ollama_RepairedModels",
		"_LLM_Menu", "HTTP_CURL_MAX_HEADER_BYTES"]

	__New() {
		global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_IsReady
		global _LLM_Ollama_AsyncCounter, _LLM_Ollama_PreflightPort, _LLM_Ollama_LastSweepTick, _LLM_ManagedBootstrap
		global LLM_OLLAMA_BASE_URL, LLM_OLLAMA_TIMEOUT, LLM_OLLAMA_POLL_MS, LLM_OLLAMA_MAX_INFLIGHT, LLM_OLLAMA_KEEP_ALIVE
		global LLM_OLLAMA_STREAM_MAX_READ_BYTES, _LLM_OLLAMA_ORPHAN_SWEEP_MS, _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES
		global _LLM_OLLAMA_STREAM_FLUSH_RETRY_MS, _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt
		global _LLM_CurlCleanupDebt, _LLM_CurlCleanupRetryTimer, _LLM_Ollama_InstanceNonce, _LLM_Ollama_WarmupHttp
		global _LLM_Ollama_WarmupPendingFn, _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupRetryIntervalMs
		global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_WarmupGeneration
		global LLM_OLLAMA_WARMUP_TIMEOUT, _LLM_OLLAMA_WARMUP_POLL_MS, _LLM_Ollama_RepairPort, _LLM_Ollama_RepairedModels
		global _LLM_Menu, HTTP_CURL_MAX_HEADER_BYTES
		static Sequence := 0
		Sequence += 1
		this.Critical := Critical("Off")
		this.Suspended := A_IsSuspended
		this.Saved := Map(), this.Replaced := []
		for Name in _OAAD_Scene.NAMES
			this.Saved[Name] := {Present: IsSet(%Name%), Value: IsSet(%Name%) ? %Name% : 0}
		this.Events := [], this.Logs := [], this.Timers := []
		this.Dir := A_Temp . "\ergopti_ollama_scene_" . DllCall("Kernel32\GetCurrentProcessId") . "_" . A_TickCount . "_" . Sequence
		DirCreate(this.Dir)
		_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := "", _LLM_Ollama_ActiveStreams := []
		_LLM_Ollama_IsReady := false, _LLM_Ollama_AsyncCounter := 7000, _LLM_Ollama_PreflightPort := 0
		_LLM_Ollama_LastSweepTick := A_TickCount, _LLM_ManagedBootstrap := 0
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:11", LLM_OLLAMA_TIMEOUT := 180000, LLM_OLLAMA_POLL_MS := 37
		LLM_OLLAMA_MAX_INFLIGHT := 16, LLM_OLLAMA_KEEP_ALIVE := "7m", LLM_OLLAMA_STREAM_MAX_READ_BYTES := 4096
		_LLM_OLLAMA_ORPHAN_SWEEP_MS := 60000, _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES := 2
		_LLM_OLLAMA_STREAM_FLUSH_RETRY_MS := 41, _LLM_AuxGeneration := 41, _LLM_AuxOwners := Map()
		_LLM_AuxCleanupDebt := Map(), _LLM_CurlCleanupDebt := Map(), _LLM_CurlCleanupRetryTimer := 0
		_LLM_Ollama_WarmupHttp := 0, _LLM_Ollama_WarmupPendingFn := 0
		_LLM_Ollama_WarmupRetryFn := unset
		_LLM_Ollama_WarmupRetryIntervalMs := 20000, _LLM_Ollama_WarmupRetryModel := "", _LLM_Ollama_WarmupStartedTick := 0
		_LLM_Ollama_WarmupGeneration := 500, LLM_OLLAMA_WARMUP_TIMEOUT := 90000, _LLM_OLLAMA_WARMUP_POLL_MS := 251
		_LLM_Ollama_RepairPort := 0, _LLM_Ollama_RepairedModels := Map(), _LLM_Menu := Map("enabled", true)
		this.Replace(SetTimer, ObjBindMethod(this, "RecordTimer"))
		this.Replace(LoggerInfo, ObjBindMethod(this, "RecordLog", "info"))
		this.Replace(LoggerWarn, ObjBindMethod(this, "RecordLog", "warn"))
		this.Replace(LoggerError, ObjBindMethod(this, "RecordLog", "error"))
	}

	Close() {
		global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_IsReady
		global _LLM_Ollama_AsyncCounter, _LLM_Ollama_PreflightPort, _LLM_Ollama_LastSweepTick, _LLM_ManagedBootstrap
		global LLM_OLLAMA_BASE_URL, LLM_OLLAMA_TIMEOUT, LLM_OLLAMA_POLL_MS, LLM_OLLAMA_MAX_INFLIGHT, LLM_OLLAMA_KEEP_ALIVE
		global LLM_OLLAMA_STREAM_MAX_READ_BYTES, _LLM_OLLAMA_ORPHAN_SWEEP_MS, _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES
		global _LLM_OLLAMA_STREAM_FLUSH_RETRY_MS, _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt
		global _LLM_CurlCleanupDebt, _LLM_CurlCleanupRetryTimer, _LLM_Ollama_InstanceNonce, _LLM_Ollama_WarmupHttp
		global _LLM_Ollama_WarmupPendingFn, _LLM_Ollama_WarmupRetryFn, _LLM_Ollama_WarmupRetryIntervalMs
		global _LLM_Ollama_WarmupRetryModel, _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_WarmupGeneration
		global LLM_OLLAMA_WARMUP_TIMEOUT, _LLM_OLLAMA_WARMUP_POLL_MS, _LLM_Ollama_RepairPort, _LLM_Ollama_RepairedModels
		global _LLM_Menu, HTTP_CURL_MAX_HEADER_BYTES
		while this.Replaced.Length {
			Item := this.Replaced.Pop()
			if Item.Saved
				Item.Fn.DefineProp("Call", Item.Saved)
			else
				Item.Fn.DeleteProp("Call")
		}
		for Name, Item in this.Saved
			%Name% := Item.Present ? Item.Value : unset
		if A_IsSuspended != this.Suspended
			Suspend(this.Suspended)
		this.Timers := []
		if DirExist(this.Dir)
			DirDelete(this.Dir, true)
		Critical(this.Critical)
	}

	; Handler receives the replaced function first, then its arguments.
	Replace(Fn, Handler) {
		this.Replaced.Push({Fn: Fn, Saved: Fn.HasOwnProp("Call") ? Fn.GetOwnPropDesc("Call") : 0})
		Fn.DefineProp("Call", {Call: Handler})
	}

	RecordTimer(Native, Fn := 0, Period := 250, *) {
		this.Timers.Push({Fn: Fn, Period: Period})
	}

	RecordLog(Level, Native, Tag, Text, Values*) {
		if Tag == "LLM" && InStr(Text, "Callback '{1}' raised") == 1
			this.Events.Push("named " . Values[1] . (Values[2] == "probe" ? "" : " with " . Values[2]))
		else
			this.Logs.Push(Level . "|" . Tag . "|" . Format(Text, Values*))
	}

	Describe(Value) {
		if Value is Map {
			Text := ""
			for Key, Item in Value
				Text .= (Text == "" ? "" : ",") . Key . "=" . this.Describe(Item)
			return "{" . Text . "}"
		}
		return IsObject(Value) ? Type(Value) : String(Value)
	}

	; A callback that records its arguments, runs Extra, then raises.
	Cb(Name, Extra := 0) {
		return Called
		Called(Values*) {
			Text := ""
			for Index, Value in Values
				Text .= (Index == 1 ? "" : ",") . this.Describe(Value)
			this.Events.Push(Name . "(" . Text . ")")
			if Extra
				Extra.Call(Values*)
			throw Error("probe")
		}
	}

	; Answers in turn, then keeps giving the last answer. A function is called for its answer.
	Script(Answers*) {
		Calls := 0
		return Answer
		Answer(*) {
			Calls += 1
			Item := Answers[Min(Calls, Answers.Length)]
			return HasMethod(Item, "Call") ? Item.Call() : Item
		}
	}

	File(Name, Text := "x") {
		Path := this.Dir . "\" . Name
		FileAppend(Text, Path, "UTF-8-RAW")
		return Path
	}

	; A process owner whose termination is an event; Exit is its exit code, "" while it runs.
	Owner(Exit := "") {
		Tree := {requestTerminate: (*) => (this.Events.Push("terminate"), true)}
		return Map("pid", 4242, "handle", 0, "released", false, "releasing", false, "cleanup_debt_id", 0,
			"tree", Tree, "terminal", Exit == "" ? 0 : Map("exit", Exit))
	}

	; Fields holds key, value pairs; unset as a value removes the key.
	Job(Id := 7001, Fields*) {
		Job := Map("req_id", Id, "model", "m:1b", "system_prompt", "", "full_text", "typed", "temperature", 0,
			"on_success", this.Cb("on_success"), "on_fail", this.Cb("on_fail"), "stop_sequences", ["S"], "max_tokens", 5,
			"is_batch", false, "tail_text", "", "payload", "", "requester_current", 0,
			"base_url", "http://127.0.0.1:11", "presence_generation", 41)
		return _OAAD_With(Job, Fields)
	}

	; An entry with real files, registered under Id.
	Entry(Id := 7001, Fields*) {
		global _LLM_Ollama_Async
		static Files := 0
		Files += 1
		Entry := Map("requester_current", 0, "pid", 0, "process_owner", 0, "cancelled", false,
			"on_success", this.Cb("on_success"), "on_fail", this.Cb("on_fail"), "start_tick", A_TickCount,
			"timeout_ms", 180000, "payload_snip", "", "base_url", "http://127.0.0.1:11", "presence_generation", 41)
		for Key, Suffix in Map("tmp_payload", ".json", "tmp_stdout", ".out", "tmp_status", ".out.status", "tmp_exit", ".out.exit")
			Entry[Key] := this.File("entry_" . Files . Suffix)
		_LLM_Ollama_Async[Id] := _OAAD_With(Entry, Fields)
		return Entry
	}

	; The private files of an entry that are still on disk.
	Left(Entry) {
		Text := ""
		for Key in ["tmp_payload", "tmp_stdout", "tmp_status", "tmp_exit"]
			if Entry.Has(Key) && Entry[Key] != "" && FileExist(Entry[Key])
				Text .= Key . " "
		return Trim(Text)
	}

	; Parks request 7900 behind the slot; a finished request must hand the slot to it.
	Park() {
		global _LLM_Ollama_Pending
		_LLM_Ollama_Pending := this.Job(7900)
	}

	AssertDrained(Note := "") {
		global _LLM_Ollama_Pending, _LLM_Ollama_Async
		AssertEqual("", _LLM_Ollama_Pending, Note . ": the parked request leaves the queue")
		AssertTrue(_LLM_Ollama_Async.Has(7900), Note . ": the parked request takes the slot")
	}

	AssertParked(Note := "") {
		global _LLM_Ollama_Pending, _LLM_Ollama_Async
		AssertTrue(_LLM_Ollama_Pending is Map, Note . ": the parked request stays in the queue")
		AssertFalse(_LLM_Ollama_Async.Has(7900), Note . ": the parked request takes no slot")
	}

	; Compares what happened, in order, and forgets it.
	Happened(Expected, Note := "") {
		Text := ""
		for Event in this.Events
			Text .= (Text == "" ? "" : " | ") . Event
		this.Events := []
		AssertEqual(Expected, Text, Note . ": events")
	}

	; Compares the log lines, one per argument, and forgets them.
	Logged(Expected*) {
		Text := "", Wanted := ""
		for Line in this.Logs
			Text .= Line . " / "
		for Line in Expected
			Wanted .= Line . " / "
		this.Logs := []
		AssertEqual(Wanted, Text, "log lines")
	}

	; Compares the periods of the recorded timers.
	Armed(Expected, Note := "") {
		Text := ""
		for Timer in this.Timers
			Text .= (Text == "" ? "" : ",") . Timer.Period
		AssertEqual(Expected, Text, Note . ": timers")
	}

	; Runs the oldest recorded timer.
	Fire() {
		Timer := this.Timers.RemoveAt(1)
		return Timer.Fn.Call()
	}
}

; Applies key, value pairs to a Map; an unset value removes its key.
_OAAD_With(Target, Fields) {
	loop Fields.Length // 2 {
		Key := Fields[A_Index * 2 - 1]
		if Fields.Has(A_Index * 2)
			Target[Key] := Fields[A_Index * 2]
		else if Target.Has(Key)
			Target.Delete(Key)
	}
	return Target
}

; Runs one case inside a fresh scene.
_OAAD_In(Body, Values*) {
	Scene := _OAAD_Scene()
	try Body.Call(Scene, Values*)
	finally Scene.Close()
}

; The refusal an entry point raises for these arguments.
_OAAD_Refusal(Fn, Values*) {
	try Fn.Call(Values*)
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}





; ============================
; ============================
; ======= 2/ Admission =======
; ============================
; ============================

_OAAD_Generate(S, CurrentFn := 0, Concurrent := false) {
	return LLM_OllamaGenerate_Async("m:1b", "Continue.", "typed text", 0.5, S.Cb("on_success"), S.Cb("on_fail"),
		["S"], 5, true, "text", "", CurrentFn, Concurrent)
}

_OAAD_ArgumentsAreChecked(S) {
	global _LLM_Ollama_AsyncCounter
	Requester := "TypeError: Ollama requester admission must be callable or 0."
	for Value in ["x", "", 1, -1, "0", 0.0, Map()]
		AssertEqual(Requester, _OAAD_Refusal(_OAAD_Generate, S, Value), "requester " . S.Describe(Value))
	Siblings := "TypeError: Ollama concurrent admission must be a boolean."
	for Value in ["x", "", 2, -1, "1", "0", 1.0, Map()]
		AssertEqual(Siblings, _OAAD_Refusal(_OAAD_Generate, S, 0, Value), "concurrent " . S.Describe(Value))
	AssertEqual(7000, _LLM_Ollama_AsyncCounter, "a refused call takes no request number")
	for Value in [0, 1]
		AssertEqual("accepted", _OAAD_Refusal(_OAAD_Generate, S, 0, Value), "concurrent " . Value)
	AssertEqual("accepted", _OAAD_Refusal(_OAAD_Generate, S, (*) => true), "a callable requester")
	AssertEqual(7003, _LLM_Ollama_AsyncCounter, "each accepted call takes the next number")
}
Test("Ollama admission: a wrong requester or sibling flag is refused in words", _OAAD_In.Bind(_OAAD_ArgumentsAreChecked))

_OAAD_FreeSlotIsTaken(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	AssertEqual(7001, _OAAD_Generate(S), "the first request number")
	AssertEqual(1, _LLM_Ollama_Async.Count)
	AssertTrue(_LLM_Ollama_Async.Has(7001), "the request holds the slot at once")
	AssertEqual("", _LLM_Ollama_Pending, "nothing waits")
	S.Armed("-1", "one deferred spawn")
	S.Happened("", "a dispatched request")
	S.Logged()
	S.Replace(_LLM_Ollama_DoSpawn, (Self, Id, *) => S.Events.Push("spawn " . Id))
	S.Fire()
	S.Happened("spawn 7001", "the deferred step")
}
Test("Ollama admission: a free slot is taken and spawned later", _OAAD_In.Bind(_OAAD_FreeSlotIsTaken))

; The parked job is the whole request: what it carries is what will be sent.
_OAAD_BusySlotParksTheWholeRequest(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	S.Entry(6000)
	Requester := (*) => true
	AssertEqual(7001, _OAAD_Generate(S, Requester))
	AssertEqual(1, _LLM_Ollama_Async.Count, "one request in flight")
	S.Armed("", "a parked request")
	S.Happened("", "a parked request")
	S.Logged("info|LLM.ollama|Ollama busy — coalescing request #7001 until slot free.")
	Job := _LLM_Ollama_Pending
	AssertTrue(Job is Map, "the request waits")
	AssertEqual(17, Job.Count, "and nothing else travels with it")
	for Key, Value in Map("req_id", 7001, "model", "m:1b", "system_prompt", "Continue.", "full_text", "typed text",
		"temperature", 0.5, "max_tokens", 5, "is_batch", true, "tail_text", "text", "payload", "",
		"presence_generation", 41, "base_url", "http://127.0.0.1:11", "origin_owned", false, "requester_current", Requester)
		AssertEqual(Value, Job[Key], "parked " . Key)
	AssertEqual("S", Job["stop_sequences"][1], "parked stops")
	AssertEqual("http://127.0.0.1:11", Job["origin_custody"].Call("origin"), "parked origin")
	Job["on_success"].Call("answer")
	S.Happened("on_success(answer) | named on_success", "the parked success")
	Job["on_fail"].Call("reason")
	S.Happened("on_fail(reason) | named on_fail", "the parked failure")
}
Test("Ollama admission: a busy slot parks the whole request", _OAAD_In.Bind(_OAAD_BusySlotParksTheWholeRequest))

; The callbacks of a parked job are silent once the origin or the requester moved on.
_OAAD_WithdrawnCallbacksAreSilent(S) {
	global _LLM_Ollama_Pending, LLM_OLLAMA_BASE_URL
	S.Entry(6000)
	State := {Current: true}
	_OAAD_Generate(S, (*) => State.Current)
	Job := _LLM_Ollama_Pending
	State.Current := false
	Job["on_success"].Call("answer"), Job["on_fail"].Call()
	S.Happened("", "a withdrawn requester")
	State.Current := true
	LLM_OLLAMA_BASE_URL := "http://127.0.0.1:12"
	Job["on_success"].Call("answer"), Job["on_fail"].Call()
	S.Happened("", "another server")
}
Test("Ollama admission: a withdrawn request receives nothing", _OAAD_In.Bind(_OAAD_WithdrawnCallbacksAreSilent))

; A requester that raises is a callback failure, named after the callback it guarded.
_OAAD_RaisingRequesterIsNamed(S) {
	global _LLM_Ollama_Pending
	S.Entry(6000)
	State := {Raise: false}
	_OAAD_Generate(S, Requester)
	Job := _LLM_Ollama_Pending
	State.Raise := true
	Job["on_success"].Call("answer"), Job["on_fail"].Call()
	S.Happened("named on_success | named on_fail", "a raising requester")
	Requester(*) {
		if State.Raise
			throw Error("probe")
		return true
	}
}
Test("Ollama admission: a requester that raises is logged with its callback", _OAAD_In.Bind(_OAAD_RaisingRequesterIsNamed))

_OAAD_WithdrawnRequesterTakesNothing(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	; Refused before the origin is read, although it would be admitted afterwards.
	AssertEqual(7001, _OAAD_Generate(S, S.Script(false, true)), "the number is still given")
	AssertEqual(0, _LLM_Ollama_Async.Count, "withdrawn at once")
	; Refused at the publication, which nothing may interrupt.
	State := {Critical: "", Calls: 0}
	AssertEqual(7002, _OAAD_Generate(S, Requester), "the number is still given")
	AssertEqual(2, State.Calls, "the requester is asked again before the slot is taken")
	AssertTrue(State.Critical > 0, "the second question is part of the publication")
	AssertEqual(0, A_IsCritical, "the caller's own interruptibility comes back")
	AssertEqual(0, _LLM_Ollama_Async.Count, "withdrawn while the origin was read")
	AssertEqual("", _LLM_Ollama_Pending)
	S.Armed("", "a withdrawn request")
	S.Happened("", "a withdrawn request")
	Requester(*) {
		State.Calls += 1
		State.Critical := A_IsCritical
		return State.Calls < 2
	}
}
Test("Ollama admission: a withdrawn requester takes no slot", _OAAD_In.Bind(_OAAD_WithdrawnRequesterTakesNothing))

_OAAD_UnknownOriginFailsOnce(S) {
	global _LLM_Ollama_Async, LLM_OLLAMA_BASE_URL
	LLM_OLLAMA_BASE_URL := ""
	AssertEqual(7001, _OAAD_Generate(S))
	S.Happened("on_fail() | named on_fail", "no server address")
	AssertEqual(0, _LLM_Ollama_Async.Count)
	S.Armed("", "no server address")
}
Test("Ollama admission: a request without a server fails once", _OAAD_In.Bind(_OAAD_UnknownOriginFailsOnce))

_OAAD_SiblingsStandBeside(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	_OAAD_Generate(S, 0, true), _OAAD_Generate(S, 0, true), _OAAD_Generate(S, 0, 1)
	AssertEqual(3, _LLM_Ollama_Async.Count, "each candidate has its own slot")
	AssertEqual("", _LLM_Ollama_Pending, "none waits")
	S.Armed("-1,-1,-1", "three spawns")
	S.Happened("", "no candidate displaces another")
	_OAAD_Generate(S)
	AssertEqual(3, _LLM_Ollama_Async.Count, "an ordinary request waits behind them")
	AssertEqual(7004, _LLM_Ollama_Pending["req_id"])
}
Test("Ollama admission: concurrent candidates never wait", _OAAD_In.Bind(_OAAD_SiblingsStandBeside))

_OAAD_NewestWaitingRequestWins(S) {
	global _LLM_Ollama_Pending
	S.Entry(6000)
	_LLM_Ollama_Pending := Map("req_id", 6999, "on_fail", S.Cb("older", Parked))
	_OAAD_Generate(S)
	S.Happened("older() | parked 7001 | named on_fail", "an older waiting request gives way")
	S.Logs := []
	; The same number is not a newer request.
	_LLM_Ollama_Pending := Map("req_id", 7002, "on_fail", S.Cb("same"))
	_OAAD_Generate(S)
	S.Happened("same() | named on_fail", "the same number gives way too")
	AssertEqual(7002, _LLM_Ollama_Pending["req_id"])
	AssertTrue(_LLM_Ollama_Pending.Has("model"), "by the new request")
	S.Logs := []
	; A request published while this one read its origin is newer: this one fails.
	Newer := Map("req_id", 7004, "on_fail", S.Cb("newer"))
	_LLM_Ollama_Pending := Newer
	AssertEqual(7003, _OAAD_Generate(S))
	S.Happened("on_fail() | named on_fail", "a newer waiting request stays")
	AssertEqual(Newer, _LLM_Ollama_Pending)
	S.Logged()
	; A waiting job without a failure callback has nobody to tell.
	_LLM_Ollama_Pending := Map("req_id", 7003)
	_OAAD_Generate(S)
	S.Happened("", "a job without a callback")
	AssertEqual(7004, _LLM_Ollama_Pending["req_id"])
	; Nothing waited at all.
	_LLM_Ollama_Pending := ""
	_OAAD_Generate(S)
	S.Happened("", "an empty queue")
	Parked(*) {
		global _LLM_Ollama_Pending
		S.Events.Push("parked " . _LLM_Ollama_Pending["req_id"])
	}
}
Test("Ollama admission: only the newest request waits, the other fails once", _OAAD_In.Bind(_OAAD_NewestWaitingRequestWins))

_OAAD_ChatBodyIsKeptWhole(S) {
	global _LLM_Ollama_Pending
	for Value in ["", 42, Map()]
		AssertEqual("ValueError: LLM_OllamaChat_Async needs a JSON body.",
			_OAAD_Refusal(LLM_OllamaChat_Async, Value, S.Cb("on_success"), S.Cb("on_fail")), "body " . S.Describe(Value))
	S.Entry(6000)
	AssertEqual(7001, LLM_OllamaChat_Async('{"model":"m"}', S.Cb("on_success"), S.Cb("on_fail")), "a body")
	for Key, Value in Map("payload", '{"model":"m"}', "model", "", "system_prompt", "", "full_text", "", "temperature", 0,
		"stop_sequences", "", "max_tokens", "", "is_batch", false, "tail_text", "", "requester_current", 0)
		AssertEqual(Value, _LLM_Ollama_Pending[Key], "chat " . Key)
	_LLM_Ollama_Pending["on_success"].Call("a"), _LLM_Ollama_Pending["on_fail"].Call()
	S.Happened("on_success(a) | named on_success | on_fail() | named on_fail", "each callback keeps its place")
}
Test("Ollama admission: a chat body is sent as it was written", _OAAD_In.Bind(_OAAD_ChatBodyIsKeptWhole))





; =================================
; =================================
; ======= 3/ Reserved entry =======
; =================================
; =================================

_OAAD_ReservedEntryIsComplete(S) {
	global _LLM_Ollama_Async
	Before := A_TickCount
	Custody := (*) => true
	Job := S.Job(7001, "payload", "{}", "base_url", "http://server", "origin_custody", Custody, "origin_owned", true,
		"presence_generation", 12, "requester_current", Custody)
	Entry := _LLM_Ollama_ReserveAsync(Job)
	AssertEqual(Entry, _LLM_Ollama_Async[7001], "the entry is registered under its number")
	for Key, Value in Map("pid", 0, "process_owner", 0, "presence_owner", 0, "presence_pending", false,
		"presence_admitted", false, "presence_model", "", "tmp_payload", "", "tmp_stdout", "", "tmp_status", "", "tmp_exit", "",
		"on_success", Job["on_success"], "on_fail", Job["on_fail"], "cancelled", false, "timeout_ms", 185000,
		"payload_snip", "", "redact", true, "base_url", "http://server", "origin_custody", Custody, "origin_owned", true,
		"presence_generation", 12, "requester_current", Custody)
		AssertEqual(Value, Entry[Key], "reserved " . Key)
	AssertTrue(Entry["start_tick"] >= Before && Entry["start_tick"] <= A_TickCount, "the deadline starts now")
	Bare := Map("req_id", 7002, "on_success", 0, "on_fail", 0, "requester_current", 0)
	Entry := _LLM_Ollama_ReserveAsync(Bare)
	for Key, Value in Map("redact", false, "base_url", "", "origin_custody", 0, "origin_owned", false, "presence_generation", 41)
		AssertEqual(Value, Entry[Key], "default " . Key)
}
Test("Ollama reservation: the slot carries every field of its request", _OAAD_In.Bind(_OAAD_ReservedEntryIsComplete))





; ===========================
; ===========================
; ======= 4/ Currency =======
; ===========================
; ===========================

_OAAD_RequesterMustAnswerTrue(S) {
	AssertEqual(true, _LLM_Ollama_RequesterCurrent(0), "no requester is always current")
	AssertEqual(true, _LLM_Ollama_RequesterCurrent((*) => true))
	for Value in [false, 2, "1", 1.0, "", Map()]
		AssertEqual(false, _LLM_Ollama_RequesterCurrent(S.Script(Value)) ? true : false, "answer " . S.Describe(Value))
	for Value in [1, "0"]
		AssertTrue(_OAAD_Refusal(_LLM_Ollama_RequesterCurrent, Value) != "accepted", "a requester that cannot answer raises")
	_LLM_Ollama_InvokeRequesterCurrent(0, S.Cb("on_fail"), "on_fail", 1, 2)
	S.Happened("on_fail(1,2) | named on_fail", "every argument is handed over")
	_LLM_Ollama_InvokeRequesterCurrent((*) => false, S.Cb("on_fail"), "on_fail", 1, 2)
	S.Happened("", "a withdrawn requester")
}
Test("Ollama currency: only an exact yes keeps a requester", _OAAD_In.Bind(_OAAD_RequesterMustAnswerTrue))

_OAAD_EntryCurrency(S) {
	global _LLM_AuxGeneration, LLM_OLLAMA_BASE_URL
	Asked := []
	; With a captured origin
	AssertEqual(true, Current("origin_custody", Custody, "presence_generation", 41, "base_url", "http://a"), "captured")
	AssertEqual("current http://a", Asked.Pop(), "the captured origin is asked for its own address")
	AssertEqual(true, Current("origin_custody", Custody, "presence_generation", 41), "captured without an address")
	AssertEqual("current ", Asked.Pop(), "an unknown address stays unknown")
	AssertEqual(false, Current("origin_custody", (*) => false, "presence_generation", 41), "a lost origin")
	AssertEqual(false, Current("origin_custody", Custody, "presence_generation", 40), "an older epoch")
	_LLM_AuxGeneration := 1
	AssertEqual(false, Current("origin_custody", Custody), "an unknown epoch is not the first one")
	AssertEqual(false, Current("presence_admitted", true, "base_url", LLM_OLLAMA_BASE_URL), "nor after the model check")
	_LLM_AuxGeneration := 41
	; Without one
	AssertEqual(true, Current(), "a plain entry")
	AssertEqual(true, Current("base_url", "http://elsewhere"), "before the model check the address is not compared")
	AssertEqual(false, Current("origin_owned", true), "an owned origin needs its receipt")
	AssertEqual(true, Current("presence_admitted", true, "presence_generation", 41, "base_url", LLM_OLLAMA_BASE_URL), "same server")
	AssertEqual(false, Current("presence_admitted", true, "presence_generation", 41, "base_url", "http://elsewhere"), "other server")
	AssertEqual(false, Current("presence_admitted", true, "presence_generation", 40, "base_url", LLM_OLLAMA_BASE_URL), "older epoch")
	LLM_OLLAMA_BASE_URL := ""
	AssertEqual(true, Current("presence_admitted", true, "presence_generation", 41), "no address on both sides")
	LLM_OLLAMA_BASE_URL := "http://127.0.0.1:11"
	; The requester is asked before and after the origin
	AssertEqual(false, Current("requester_current", (*) => false), "a withdrawn requester")
	AssertEqual(false, Current("requester_current", S.Script(false, true)), "a requester back too late")
	AssertEqual(false, Current("requester_current", S.Script(true, false)), "withdrawn while the origin was read")
	AssertEqual(false, Current("requester_current", (*) => true, "origin_custody", (*) => false, "presence_generation", 41),
		"a requester does not replace the origin")
	S.Replace(LLM_OllamaManagedOriginRequired, (*) => true)
	AssertEqual(false, Current(), "a managed server needs its receipt")
	Custody(Action, Origin) {
		Asked.Push(Action . " " . Origin)
		return true
	}
	Current(Fields*) {
		return _LLM_Ollama_PresenceStillCurrent(_OAAD_With(Map("requester_current", 0), Fields)) ? true : false
	}
}
Test("Ollama currency: an entry follows its origin, epoch and requester", _OAAD_In.Bind(_OAAD_EntryCurrency))





; =======================================
; =======================================
; ======= 5/ Queue and retirement =======
; =======================================
; =======================================

_OAAD_DrainWaitsForAFreeSlot(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	S.Park()
	Suspend(true)
	_LLM_Ollama_DrainPending()
	S.AssertParked("paused")
	Suspend(false)
	S.Entry(6000)
	_LLM_Ollama_DrainPending()
	S.AssertParked("one request in flight")
	S.Armed("", "nothing starts")
	_LLM_Ollama_Async.Delete(6000)
	_LLM_Ollama_DrainPending()
	S.AssertDrained("free slot")
	S.Armed("-1", "the parked request is dispatched")
	_LLM_Ollama_Async := Map()
	_LLM_Ollama_DrainPending()
	AssertEqual(0, _LLM_Ollama_Async.Count, "an empty queue starts nothing")
	S.Armed("-1", "an empty queue")
}
Test("Ollama queue: the parked request starts once the slot is free", _OAAD_In.Bind(_OAAD_DrainWaitsForAFreeSlot))

_OAAD_OnlyTheOwnerIsDeleted(S) {
	global _LLM_Ollama_Async
	Entry := S.Entry(7001), Successor := Map()
	AssertEqual(false, _LLM_Ollama_DeleteAsyncOwned(7002, Entry), "an unknown number")
	_LLM_Ollama_Async[7001] := Successor
	AssertEqual(false, _LLM_Ollama_DeleteAsyncOwned(7001, Entry), "a replaced entry")
	AssertEqual(Successor, _LLM_Ollama_Async[7001], "the successor stays")
	AssertEqual(true, _LLM_Ollama_DeleteAsyncOwned(7001, Successor), "the owner")
	AssertFalse(_LLM_Ollama_Async.Has(7001))
	AssertEqual(0, A_IsCritical, "the caller's own interruptibility comes back")
}
Test("Ollama queue: only the exact owner of a slot is deleted", _OAAD_In.Bind(_OAAD_OnlyTheOwnerIsDeleted))

_OAAD_CleanupRemovesTheFourFiles(S) {
	Entry := S.Entry()
	AssertEqual("tmp_payload tmp_stdout tmp_status tmp_exit", S.Left(Entry), "the four private files exist")
	_LLM_Ollama_CleanupCurlFiles(0)
	_LLM_Ollama_CleanupCurlFiles(Entry)
	AssertEqual("", S.Left(Entry), "none is left")
	Entry := S.Entry(7002, "tmp_status", unset)
	_LLM_Ollama_CleanupCurlFiles(Entry)
	AssertEqual("", S.Left(Entry), "a missing name does not keep the others")
}
Test("Ollama queue: the four private files of a request are removed", _OAAD_In.Bind(_OAAD_CleanupRemovesTheFourFiles))

_OAAD_CancelAllReachesEveryOwner(S) {
	global _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams
	Aux := LLM_AuxBegin("probe", Map())
	LLM_AuxBindResources(Aux, Map("cancel", (*) => (S.Events.Push("aux cancel"), true)))
	Owner := S.Owner()
	Listing := S.Entry(1, "presence_owner", Aux), Running := S.Entry(2, "process_owner", Owner)
	Idle := S.Entry(3, "process_owner", 0), Bare := S.Entry(4, "process_owner", unset)
	Stream := {Pid: 0, ProcessOwner: 0, Cancelled: false}
	_LLM_Ollama_ActiveStreams := [Stream]
	_LLM_Ollama_Pending := Map("on_fail", S.Cb("parked", Observe))
	LLM_OllamaCancelAllAsync()
	for Entry in [Listing, Running, Idle, Bare]
		AssertEqual(true, Entry["cancelled"], "entry " . A_Index . " is flagged at once")
	AssertEqual(true, Stream.Cancelled, "the stream is flagged at once")
	AssertEqual(0, _LLM_Ollama_ActiveStreams.Length, "no stream stays registered")
	AssertEqual("", _LLM_Ollama_Pending, "nothing waits any more")
	S.Happened("parked() | queue empty | named on_fail", "nothing is killed on the caller's thread")
	S.Armed("-1", "the kills are deferred together")
	S.Fire()
	S.Happened("aux cancel | terminate", "each owner is retired")
	AssertFalse(LLM_AuxIsCurrent(Aux), "the listing is retired")
	AssertEqual(true, Owner["released"], "the process is released")
	Observe(*) {
		global _LLM_Ollama_Pending
		S.Events.Push(_LLM_Ollama_Pending == "" ? "queue empty" : "queue full")
	}
}
Test("Ollama cancel: every slot, stream and parked request is retired", _OAAD_In.Bind(_OAAD_CancelAllReachesEveryOwner))

_OAAD_CancelWithoutProcessArmsNothing(S) {
	global _LLM_Ollama_Pending
	Entry := S.Entry(1)
	_LLM_Ollama_Pending := Map("req_id", 5)
	LLM_OllamaCancelAllAsync()
	AssertEqual(true, Entry["cancelled"])
	AssertEqual("", _LLM_Ollama_Pending)
	S.Armed("", "nothing to kill")
	S.Happened("", "a parked job without a callback")
}
Test("Ollama cancel: without a process nothing is deferred", _OAAD_In.Bind(_OAAD_CancelWithoutProcessArmsNothing))

_OAAD_InferenceSuccessMarksReadyOnce(S) {
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupRetryIntervalMs, _LLM_Ollama_WarmupGeneration
	LLM_OllamaNoteInferenceSuccess()
	AssertEqual(true, _LLM_Ollama_IsReady)
	AssertEqual(5000, _LLM_Ollama_WarmupRetryIntervalMs, "the next warmup starts from the base delay")
	AssertEqual(501, _LLM_Ollama_WarmupGeneration, "the warmup in flight is over")
	S.Logged("info|LLM.ollama|Model ready — first successful prediction.")
	_LLM_Ollama_WarmupRetryIntervalMs := 20000
	LLM_OllamaNoteInferenceSuccess()
	AssertEqual(20000, _LLM_Ollama_WarmupRetryIntervalMs, "a later success changes nothing")
	AssertEqual(501, _LLM_Ollama_WarmupGeneration)
	S.Logged()
}
Test("Ollama ready: the first success ends the warmup, once", _OAAD_In.Bind(_OAAD_InferenceSuccessMarksReadyOnce))

_OAAD_OldestRequestIsEvicted(S) {
	global _LLM_Ollama_Async, LLM_OLLAMA_MAX_INFLIGHT
	LLM_OLLAMA_MAX_INFLIGHT := 3
	Owner := S.Owner()
	S.Entry(20), S.Entry(9)
	_LLM_Ollama_TrimAsyncRegistry()
	AssertEqual(2, _LLM_Ollama_Async.Count, "below the limit nothing is evicted")
	Oldest := S.Entry(5, "process_owner", Owner, "on_fail", S.Cb("evicted", Observe))
	_LLM_Ollama_TrimAsyncRegistry()
	S.Happened("terminate | evicted() | detached | named on_fail", "at the limit the oldest goes")
	AssertTrue(_LLM_Ollama_Async.Has(9) && _LLM_Ollama_Async.Has(20) && _LLM_Ollama_Async.Count == 2, "the others stay")
	AssertEqual("", S.Left(Oldest), "its private files go")
	S.Entry(3, "on_fail", unset)
	_LLM_Ollama_TrimAsyncRegistry()
	S.Entry(3, "on_fail", "not callable")
	_LLM_Ollama_TrimAsyncRegistry()
	AssertFalse(_LLM_Ollama_Async.Has(3))
	S.Happened("", "a request without a callback")
	_LLM_Ollama_Async := Map(), LLM_OLLAMA_MAX_INFLIGHT := 0
	_LLM_Ollama_TrimAsyncRegistry()
	AssertEqual(0, _LLM_Ollama_Async.Count, "an empty registry has nothing to evict")
	Observe(*) {
		global _LLM_Ollama_Async
		S.Events.Push(_LLM_Ollama_Async.Has(5) ? "held" : "detached")
	}
}
Test("Ollama queue: the oldest request is evicted at the limit", _OAAD_In.Bind(_OAAD_OldestRequestIsEvicted))
