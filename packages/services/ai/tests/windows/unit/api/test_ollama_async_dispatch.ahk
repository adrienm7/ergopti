; tests/unit/ai/api/test_ollama_async_dispatch.ahk

; ==============================================================================
; MODULE: Ollama Async Dispatch Tests
; DESCRIPTION:
; Between the reservation of the slot and the curl launch, a request names its
; private files, asks the server for its models and writes its body. Each step
; can be cancelled, paused, replaced or refused; the cases drive each step with
; recorded boundaries and read what it launched, told and left behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Preparation =======
; ==============================
; ==============================

; Reserves request 7001 and dispatches it with its private folder observed.
_OADS_Dispatch(S, OnFolder, Fields*) {
	Job := S.Job(7001, Fields*)
	Entry := _LLM_Ollama_ReserveAsync(Job)
	S.Replace(_LLM_Ollama_TempDir, (Self) => (S.Events.Push("folder"), OnFolder ? OnFolder.Call(Entry) : 0, S.Dir))
	_LLM_Ollama_DispatchAsync(Job, Entry)
	return Entry
}

_OADS_BuiltBodyIsSpawned(S) {
	global _LLM_Ollama_LastSweepTick
	_LLM_Ollama_LastSweepTick := 0
	Seen := []
	S.Replace(_LLM_Ollama_DoSpawn, (Self, Values*) => Seen.Push(Values))
	Entry := _OADS_Dispatch(S, 0, "system_prompt", "Use PREFIX TAIL_CORRECTED.", "tail_text", "end")
	S.Armed("-1,-1", "the sweep, then the spawn")
	AssertTrue(S.Timers[1].Fn == _LLM_Ollama_StreamCleanupOrphans, "the leftovers of a crash are swept first")
	S.Timers.RemoveAt(1)
	S.Fire()
	AssertEqual(1, Seen.Length, "one spawn")
	AssertEqual(7001, Seen[1][1])
	AssertEqual('{"model":"m:1b","messages":[{"role":"system","content":"Use PREFIX TAIL_CORRECTED."},'
		. '{"role":"user","content":"PREFIX: \"typed\"\nTAIL: \"end\""}],"stream":false,"think":false,"keep_alive":"7m",'
		. '"options":{"temperature":0,"num_predict":5,"thinking_budget":0,"stop":["S"]}}', Seen[1][2], "the body")
	AssertTrue(RegExMatch(Entry["tmp_payload"], "^\Q" . S.Dir . "\ergopti_ollama_\E(\d+_\d+)\.json$", &Name) > 0,
		"the body file is private: " . Entry["tmp_payload"])
	Base := S.Dir . "\ergopti_ollama_" . Name[1]
	AssertEqual(Base . ".out", Entry["tmp_stdout"], "the answer file has the same number")
	AssertEqual(Base . ".out.status", Entry["tmp_status"])
	AssertEqual(Base . ".out.exit", Entry["tmp_exit"])
	AssertEqual(Entry["tmp_payload"], Seen[1][3], "the spawn writes the registered body file")
	AssertEqual(Entry["tmp_stdout"], Seen[1][4], "the spawn reads the registered answer file")
	AssertEqual(7001, Seen[1][5]["req_id"], "the spawn knows its job")
	S.Happened("folder", "a prepared request")
}
Test("Ollama dispatch: a built body is spawned from its own private files", _OAAD_In.Bind(_OADS_BuiltBodyIsSpawned))

; Without a stop list of its own, the answer mode of the request picks the stops.
_OADS_BatchModeReachesTheBody(S) {
	Seen := []
	S.Replace(_LLM_Ollama_DoSpawn, (Self, Values*) => Seen.Push(Values[2]))
	for Batch in [true, false] {
		_LLM_Ollama_Async.Clear()
		_OADS_Dispatch(S, 0, "stop_sequences", "", "is_batch", Batch)
		S.Fire()
	}
	AssertContains(Seen[1], '"PREFIX:","TAIL:"]}}', "a batch")
	AssertContains(Seen[2], '"SUITE","NEXT_WORDS:"]}}', "a line")
}
Test("Ollama dispatch: the answer mode of the request reaches its body", _OAAD_In.Bind(_OADS_BatchModeReachesTheBody))

_OADS_WrittenBodyIsCheckedFirst(S) {
	global _LLM_Ollama_PreflightPort
	Seen := [], Port := Map("schedule", (Fn, Period) => S.Timers.Push({Fn: Fn, Period: Period}))
	_LLM_Ollama_PreflightPort := Port
	S.Replace(_LLM_Ollama_Preflight, (Self, Values*) => Seen.Push(Values))
	_OADS_Dispatch(S, 0, "payload", '{"model":"m"}')
	S.Armed("-1", "one deferred model check")
	S.Fire()
	AssertEqual(1, Seen.Length)
	AssertEqual(7001, Seen[1][1])
	AssertEqual('{"model":"m"}', Seen[1][2], "the body is the one the caller wrote")
	AssertEqual(7001, Seen[1][3]["req_id"])
	AssertEqual(Port, Seen[1][4], "the check keeps its boundary")
	; A job without the field at all has no body of its own.
	Spawned := []
	S.Replace(_LLM_Ollama_DoSpawn, (Self, Values*) => Spawned.Push(Values[2]))
	_OADS_Dispatch(S, 0, "payload", unset)
	S.Fire()
	AssertEqual(1, Spawned.Length, "a job without a body builds one")
	AssertContains(Spawned[1], '"model":"m:1b"')
}
Test("Ollama dispatch: a written body waits for the model check", _OAAD_In.Bind(_OADS_WrittenBodyIsCheckedFirst))

_OADS_SchedulerBoundaryIsUsed(S) {
	global _LLM_Ollama_PreflightPort
	_LLM_Ollama_PreflightPort := Map("schedule", (Fn, Period) => S.Events.Push("scheduled " . Period))
	_OADS_Dispatch(S, 0, "payload", "{}")
	S.Happened("folder | scheduled -1", "the given scheduler")
	S.Armed("", "no timer beside it")
}
Test("Ollama dispatch: the model check uses the given scheduler", _OAAD_In.Bind(_OADS_SchedulerBoundaryIsUsed))

; The registry can lose or replace the reservation whenever a step yields.
_OADS_LostReservationStops(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_LastSweepTick, LLM_OLLAMA_MAX_INFLIGHT
	Successor := Map("cancelled", false)
	for Lost in [Remove, Substitute] {
		Note := A_Index == 1 ? "removed" : "replaced"
		_LLM_Ollama_Async := Map(), _LLM_Ollama_LastSweepTick := 0, LLM_OLLAMA_MAX_INFLIGHT := 16
		Job := S.Job(7001)
		Entry := _LLM_Ollama_ReserveAsync(Job)
		Lost()
		_LLM_Ollama_DispatchAsync(Job, Entry)
		S.Armed("", Note . " before the preparation: no sweep, no spawn")
		_LLM_Ollama_LastSweepTick := A_TickCount
		; While the folder was opened: nothing may be evicted for a request that is gone.
		_LLM_Ollama_Async := Map(), LLM_OLLAMA_MAX_INFLIGHT := 1
		S.Entry(6000)
		_OADS_Dispatch(S, Lost)
		AssertTrue(_LLM_Ollama_Async.Has(6000), Note . " with its folder: the other request stays")
		S.Armed("", Note . " with its folder")
		; While an older request was evicted.
		_LLM_Ollama_Async := Map(), LLM_OLLAMA_MAX_INFLIGHT := 2
		S.Entry(6000, "on_fail", S.Cb("evicted", Lost))
		S.Events := []
		Entry := _OADS_Dispatch(S, 0)
		S.Happened("folder | evicted() | named on_fail", Note . " by an eviction")
		S.Armed("", Note . " by an eviction")
		AssertEqual("", Entry["tmp_payload"], Note . " by an eviction: no file is named")
	}
	AssertEqual(Successor, _LLM_Ollama_Async[7001], "the successor keeps the slot")
	Remove(*) {
		global _LLM_Ollama_Async
		_LLM_Ollama_Async.Delete(7001)
	}
	Substitute(*) {
		global _LLM_Ollama_Async
		_LLM_Ollama_Async[7001] := Successor
	}
}
Test("Ollama dispatch: a lost reservation prepares nothing more", _OAAD_In.Bind(_OADS_LostReservationStops))

_OADS_RefusedFolderFailsOnce(S) {
	global _LLM_Ollama_Async
	State := {Successor: 0}
	S.Replace(_LLM_Ollama_TempDir, Refuse)
	Job := S.Job(7001), Entry := _LLM_Ollama_ReserveAsync(Job)
	Entry["tmp_payload"] := S.File("early.json")
	_LLM_Ollama_DispatchAsync(Job, Entry)
	S.Happened("on_fail() | named on_fail", "the caller is told once")
	AssertEqual("", S.Left(Entry), "what was already written goes")
	AssertFalse(_LLM_Ollama_Async.Has(7001))
	S.Logged("error|LLM.ollama|Private curl directory unavailable: no folder")
	; The parked request takes the slot, and is refused in its turn.
	S.Park()
	Entry := _LLM_Ollama_ReserveAsync(Job)
	_LLM_Ollama_DispatchAsync(Job, Entry)
	AssertEqual("", _LLM_Ollama_Pending, "the parked request is tried")
	S.Happened("on_fail() | named on_fail | on_fail() | named on_fail", "each request is told once")
	; The same refusal after the slot changed hands belongs to nobody.
	State.Successor := Map()
	S.Park()
	Entry := _LLM_Ollama_ReserveAsync(Job)
	Entry["tmp_payload"] := S.File("late.json")
	_LLM_Ollama_DispatchAsync(Job, Entry)
	S.Happened("", "a refusal after the slot changed hands")
	AssertEqual("tmp_payload", S.Left(Entry), "nothing is cleaned for it")
	AssertEqual(State.Successor, _LLM_Ollama_Async[7001])
	S.AssertParked("the successor holds the slot")
	Refuse(*) {
		global _LLM_Ollama_Async
		if State.Successor
			_LLM_Ollama_Async[7001] := State.Successor
		throw Error("no folder")
	}
}
Test("Ollama dispatch: a refused private folder fails its own request once", _OAAD_In.Bind(_OADS_RefusedFolderFailsOnce))

_OADS_SchedulerErrorIsRaised(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_PreflightPort
	Successor := Map(), State := {Swap: false}
	_LLM_Ollama_PreflightPort := Map("schedule", Refuse)
	S.Replace(_LLM_Ollama_TempDir, (Self) => S.Dir)
	S.Park()
	Job := S.Job(7001, "payload", "{}"), Entry := _LLM_Ollama_ReserveAsync(Job)
	AssertEqual("Error: no timer", _OAAD_Refusal(_LLM_Ollama_DispatchAsync, Job, Entry), "the error reaches the caller")
	AssertFalse(_LLM_Ollama_Async.Has(7001), "the reservation is released")
	AssertEqual("", S.Left(Entry), "its files go")
	S.Happened("", "the raised error is the only answer")
	S.AssertDrained("a refused timer")
	_LLM_Ollama_Async := Map(), State.Swap := true
	S.Park()
	Entry := _LLM_Ollama_ReserveAsync(Job)
	AssertEqual("Error: no timer", _OAAD_Refusal(_LLM_Ollama_DispatchAsync, Job, Entry))
	AssertEqual(Successor, _LLM_Ollama_Async[7001], "a successor is not released")
	AssertEqual("tmp_payload", S.Left(Entry), "nor are files cleaned for it")
	S.AssertParked("the successor holds the slot")
	Refuse(*) {
		global _LLM_Ollama_Async
		FileAppend("x", _LLM_Ollama_Async[7001]["tmp_payload"], "UTF-8-RAW")
		if State.Swap
			_LLM_Ollama_Async[7001] := Successor
		throw Error("no timer")
	}
}
Test("Ollama dispatch: a scheduler error releases only its own reservation", _OAAD_In.Bind(_OADS_SchedulerErrorIsRaised))

_OADS_PreflightTimerIsOneShot(S) {
	Step := (*) => 0
	for Period in [-1, -250, 0] {
		_LLM_Ollama_SchedulePreflight(Step, Period)
		AssertEqual(1, S.Timers.Length, "one timer call for " . Period)
		Timer := S.Timers.Pop()
		AssertEqual(Period, Timer.Period)
		AssertEqual(Step, Timer.Fn)
	}
	Refusal := "ValueError: _LLM_Ollama_SchedulePreflight: expected a negative one-shot period or zero cancellation."
	for Period in [1, 250, "-1", -1.5, ""]
		AssertEqual(Refusal, _OAAD_Refusal(_LLM_Ollama_SchedulePreflight, Step, Period), "period <" . Period . ">")
	S.Armed("", "a refused period arms nothing")
}
Test("Ollama dispatch: the model check runs once or is cancelled", _OAAD_In.Bind(_OADS_PreflightTimerIsOneShot))





; ==============================
; ==============================
; ======= 2/ Model check =======
; ==============================
; ==============================

; Runs the model check of request 7001 with a recorded listing.
_OADS_Check(S, Payload, Port := 0) {
	_LLM_Ollama_Preflight(7001, Payload, S.Job(7001), Port ? Port : Map("list_models", (*) => S.Events.Push("list")))
}

_OADS_CheckRefusesBeforeListing(S) {
	global _LLM_Ollama_Async, _LLM_AuxGeneration
	_OADS_Check(S, '{"model":"m"}')
	S.Happened("", "an unknown request")
	S.Park()
	S.Entry(7001, "cancelled", true)
	_OADS_Check(S, '{"model":"m"}')
	S.Happened("", "a cancelled request is retired without a word")
	AssertFalse(_LLM_Ollama_Async.Has(7001))
	S.AssertDrained("cancelled")
	Cases := [
		["not json", "invalid_chat_payload", []],
		["[1]", "invalid_chat_model", []],
		["{}", "invalid_chat_model", []],
		['{"model":""}', "invalid_chat_model", []],
		['{"model":5}', "invalid_chat_model", []],
		['{"model":"m"}', "request_superseded", ["presence_generation", 40]],
		['{"model":"m"}', "request_superseded", ["requester_current", (*) => false]]
	]
	for Item in Cases {
		_LLM_Ollama_Async := Map()
		S.Entry(7001, Item[3]*)
		S.Park()
		_OADS_Check(S, Item[1])
		S.Happened("on_fail(" . Item[2] . ") | named on_fail", "body " . Item[1])
		AssertFalse(_LLM_Ollama_Async.Has(7001), "body " . Item[1] . " releases the slot")
		S.AssertDrained("body " . Item[1])
	}
	_LLM_Ollama_Async := Map()
	S.Entry(7001)
	Suspend(true)
	_OADS_Check(S, '{"model":"m"}')
	Suspend(false)
	S.Happened("on_fail(request_cancelled) | named on_fail", "a paused driver")
	; An entry without an epoch is not of the first one.
	_LLM_AuxGeneration := 1
	S.Entry(7001, "presence_generation", unset)
	_OADS_Check(S, '{"model":"m"}')
	S.Happened("on_fail(request_superseded) | named on_fail", "an entry without an epoch")
}
Test("Ollama model check: a request that cannot run never lists the models", _OAAD_In.Bind(_OADS_CheckRefusesBeforeListing))

_OADS_CheckListsUnderItsOwner(S) {
	global _LLM_Ollama_Async
	Custody := (Action, *) => Action == "current"
	Entry := S.Entry(7001, "origin_custody", Custody)
	Seen := []
	_OADS_Check(S, '{"model":"M:2b"}', Map("list_models", (Values*) => Seen.Push(Values)))
	AssertEqual(1, Seen.Length, "the models are listed once")
	Owner := Seen[1][2]
	AssertEqual(true, Seen[1][3], "the listing must be strict")
	for Key, Value in Map("kind", "ollama_chat_presence:7001", "backend", "ollama", "endpoint", "http://127.0.0.1:11",
		"identity", "M:2b", "origin_custody", Custody)
		AssertEqual(Value, Owner[Key], "listing " . Key)
	AssertEqual(Owner, Entry["presence_owner"], "the slot holds its listing")
	AssertEqual(true, Entry["presence_pending"])
	S.Happened("", "a listing in flight")
	S.Park()
	Owner["on_retired"].Call()
	S.Happened("on_fail(request_superseded) | named on_fail", "a listing that ends without an answer")
	S.AssertDrained("a retired listing")
	; Without a captured origin the owner says so.
	_LLM_Ollama_Async := Map()
	S.Entry(7001)
	_OADS_Check(S, '{"model":"m"}', Map("list_models", (Values*) => Seen.Push(Values)))
	AssertEqual(0, Seen[2][2]["origin_custody"], "no origin was captured")
	LLM_AuxFinish(Owner), LLM_AuxFinish(Seen[2][2])
}
Test("Ollama model check: the listing belongs to its request", _OAAD_In.Bind(_OADS_CheckListsUnderItsOwner))

_OADS_ListingErrorRetiresItsOwner(S) {
	Seen := []
	S.Entry(7001)
	S.Park()
	_OADS_Check(S, '{"model":"m"}', Map("list_models", Refuse))
	S.Happened("on_fail(model_list_unavailable) | named on_fail | cancel", "a listing that raises")
	AssertFalse(LLM_AuxIsCurrent(Seen[1]), "its owner is retired")
	S.AssertDrained("a listing that raises")
	Refuse(Callback, Owner, Strict) {
		Seen.Push(Owner)
		LLM_AuxBindResources(Owner, Map("cancel", (*) => (S.Events.Push("cancel"), true)))
		throw Error("no listing")
	}
}
Test("Ollama model check: a listing that raises fails once and is cancelled", _OAAD_In.Bind(_OADS_ListingErrorRetiresItsOwner))

_OADS_RefusalSettlesItsOwnSlot(S) {
	global _LLM_Ollama_Async
	Entry := S.Entry(7001)
	_LLM_Ollama_Async.Delete(7001)
	S.Park()
	_LLM_Ollama_PresenceFail(7001, Entry, "late")
	Successor := S.Entry(7001)
	_LLM_Ollama_PresenceFail(7001, Entry, "late")
	S.Happened("", "a request that lost its slot")
	AssertEqual(Successor, _LLM_Ollama_Async[7001], "the successor stays")
	S.AssertParked("a request that lost its slot")
	AssertEqual("tmp_payload tmp_stdout tmp_status tmp_exit", S.Left(Entry), "nothing is cleaned for it")
	Successor["presence_pending"] := true
	Successor["on_fail"] := S.Cb("on_fail", Observe)
	_LLM_Ollama_PresenceFail(7001, Successor, "why")
	S.Happened("on_fail(why) | free 0 <> | named on_fail", "the slot is settled before the caller is told")
	S.AssertDrained("a refusal")
	; A retired listing only matters while it is pending.
	_LLM_Ollama_Async := Map()
	Entry := S.Entry(7001)
	_LLM_Ollama_PresenceRetired(7001, Entry)
	Entry["presence_pending"] := false
	_LLM_Ollama_PresenceRetired(7001, Entry)
	S.Happened("", "a listing that already answered")
	AssertTrue(_LLM_Ollama_Async.Has(7001))
	Observe(*) {
		global _LLM_Ollama_Async
		S.Events.Push((_LLM_Ollama_Async.Has(7001) ? "held " : "free ") . Successor["presence_pending"] . " <" . S.Left(Successor) . ">")
	}
}
Test("Ollama model check: a refusal settles exactly its own slot", _OAAD_In.Bind(_OADS_RefusalSettlesItsOwnSlot))





; ===============================
; ===============================
; ======= 3/ Model answer =======
; ===============================
; ===============================

; A pending listing of request 7001 and the function that gives it Receipt.
_OADS_Answer(S, Receipt, Fields*) {
	Owner := LLM_AuxBegin("listing", Map())
	Entry := S.Entry(7001, "presence_pending", true, "presence_owner", Owner)
	_OAAD_With(Entry, Fields)
	return {Entry: Entry, Owner: Owner, Give: Give}
	Give(*) {
		_LLM_Ollama_OnPresence(7001, Entry, "body", "job", "M:2b", Owner, Map("spawn", Spawn), Receipt)
	}
	Spawn(Id, Body, BodyPath, AnswerPath, Job) {
		AssertEqual(Entry["tmp_payload"], BodyPath, "the spawn writes the registered body file")
		AssertEqual(Entry["tmp_stdout"], AnswerPath, "the spawn reads the registered answer file")
		S.Events.Push("spawn " . Id . " " . Body . " " . Job . " pending " . Entry["presence_pending"]
			. " admitted " . Entry["presence_admitted"] . " " . Entry["presence_model"])
	}
}

_OADS_InstalledModelIsSpawned(S) {
	Installed := Map("ok", true, "names", Map("m:2b", true))
	Answer := _OADS_Answer(S, Installed)
	Answer.Give()
	S.Happened("spawn 7001 body job pending 0 admitted 1 M:2b", "an installed model")
	Answer.Give()
	S.Happened("", "a second answer to the same listing")
	Answer := _OADS_Answer(S, Installed, "presence_pending", unset)
	Answer.Give()
	S.Happened("", "an entry that lists nothing")
}
Test("Ollama model answer: an installed model starts its request once", _OAAD_In.Bind(_OADS_InstalledModelIsSpawned))

_OADS_RefusedAnswers(S) {
	global _LLM_Ollama_Async
	Installed := Map("ok", true, "names", Map("m:2b", true))
	Cases := [
		[0, "model_list_unavailable", []],
		[Map("ok", false, "reason", "unreadable_model_list"), "unreadable_model_list", []],
		[Map("ok", false), "model_list_unavailable", []],
		[Map("names", Map("m:2b", true)), "model_list_unavailable", []],
		[Map("ok", true, "names", Map("other:2b", true)), "{base_url=http://127.0.0.1:11,model=M:2b,reason=model_missing}", []],
		[Installed, "request_superseded", ["presence_generation", 40]],
		[Installed, "request_superseded", ["requester_current", (*) => false]]
	]
	for Item in Cases {
		_LLM_Ollama_Async := Map()
		Answer := _OADS_Answer(S, Item[1], Item[3]*)
		S.Park()
		Answer.Give()
		S.Happened("on_fail(" . Item[2] . ") | named on_fail", "answer " . A_Index)
		AssertEqual(false, Answer.Entry["presence_pending"], "answer " . A_Index . " ends the listing")
		S.AssertDrained("answer " . A_Index)
	}
	_LLM_Ollama_Async := Map()
	Answer := _OADS_Answer(S, Installed, "cancelled", true)
	S.Park()
	Answer.Give()
	S.Happened("", "a cancelled request")
	S.AssertDrained("a cancelled request")
	Answer := _OADS_Answer(S, Installed)
	Suspend(true)
	Answer.Give()
	Suspend(false)
	S.Happened("on_fail(request_superseded) | named on_fail", "a paused driver")
	Answer := _OADS_Answer(S, Installed)
	LLM_AuxFinish(Answer.Owner)
	Answer.Give()
	S.Happened("on_fail(request_superseded) | named on_fail", "a finished listing")
	; An answer for a slot that changed hands.
	Answer := _OADS_Answer(S, Installed)
	_LLM_Ollama_Async.Delete(7001)
	Answer.Give()
	Successor := S.Entry(7001)
	Answer.Give()
	S.Happened("", "a slot that changed hands")
	AssertEqual(Successor, _LLM_Ollama_Async[7001])
}
Test("Ollama model answer: a refused answer says why and frees the slot", _OAAD_In.Bind(_OADS_RefusedAnswers))
