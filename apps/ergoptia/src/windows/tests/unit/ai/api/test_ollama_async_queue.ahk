; tests/unit/ai/api/test_ollama_async_queue.ahk

; ==============================================================================
; MODULE: Ollama Async Queue Tests
; DESCRIPTION:
; A reserved slot carries its whole request, stays current while its server and
; requester do, and hands over to the parked request when it ends. The cases read
; the reserved fields, each reason to lose currency, and what a cancellation, an
; eviction and a cleanup retire.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Reserved entry =======
; =================================
; =================================

_OAQU_ReservedEntryIsComplete(S) {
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
Test("Ollama reservation: the slot carries every field of its request", _OAAD_In.Bind(_OAQU_ReservedEntryIsComplete))





; ===========================
; ===========================
; ======= 2/ Currency =======
; ===========================
; ===========================

_OAQU_RequesterMustAnswerTrue(S) {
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
Test("Ollama currency: only an exact yes keeps a requester", _OAAD_In.Bind(_OAQU_RequesterMustAnswerTrue))

_OAQU_EntryCurrency(S) {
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
Test("Ollama currency: an entry follows its origin, epoch and requester", _OAAD_In.Bind(_OAQU_EntryCurrency))





; =======================================
; =======================================
; ======= 3/ Queue and retirement =======
; =======================================
; =======================================

_OAQU_DrainWaitsForAFreeSlot(S) {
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
Test("Ollama queue: the parked request starts once the slot is free", _OAAD_In.Bind(_OAQU_DrainWaitsForAFreeSlot))

_OAQU_OnlyTheOwnerIsDeleted(S) {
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
Test("Ollama queue: only the exact owner of a slot is deleted", _OAAD_In.Bind(_OAQU_OnlyTheOwnerIsDeleted))

_OAQU_CleanupRemovesTheFourFiles(S) {
	Entry := S.Entry()
	AssertEqual("tmp_payload tmp_stdout tmp_status tmp_exit", S.Left(Entry), "the four private files exist")
	_LLM_Ollama_CleanupCurlFiles(0)
	_LLM_Ollama_CleanupCurlFiles(Entry)
	AssertEqual("", S.Left(Entry), "none is left")
	Entry := S.Entry(7002, "tmp_status", unset)
	_LLM_Ollama_CleanupCurlFiles(Entry)
	AssertEqual("", S.Left(Entry), "a missing name does not keep the others")
}
Test("Ollama queue: the four private files of a request are removed", _OAAD_In.Bind(_OAQU_CleanupRemovesTheFourFiles))

_OAQU_CancelAllReachesEveryOwner(S) {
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
Test("Ollama cancel: every slot, stream and parked request is retired", _OAAD_In.Bind(_OAQU_CancelAllReachesEveryOwner))

_OAQU_CancelWithoutProcessArmsNothing(S) {
	global _LLM_Ollama_Pending
	Entry := S.Entry(1)
	_LLM_Ollama_Pending := Map("req_id", 5)
	LLM_OllamaCancelAllAsync()
	AssertEqual(true, Entry["cancelled"])
	AssertEqual("", _LLM_Ollama_Pending)
	S.Armed("", "nothing to kill")
	S.Happened("", "a parked job without a callback")
}
Test("Ollama cancel: without a process nothing is deferred", _OAAD_In.Bind(_OAQU_CancelWithoutProcessArmsNothing))

_OAQU_InferenceSuccessMarksReadyOnce(S) {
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
Test("Ollama ready: the first success ends the warmup, once", _OAAD_In.Bind(_OAQU_InferenceSuccessMarksReadyOnce))

_OAQU_OldestRequestIsEvicted(S) {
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
Test("Ollama queue: the oldest request is evicted at the limit", _OAAD_In.Bind(_OAQU_OldestRequestIsEvicted))
