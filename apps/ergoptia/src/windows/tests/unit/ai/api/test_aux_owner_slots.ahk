; tests/unit/ai/api/test_aux_owner_slots.ahk

; ==============================================================================
; MODULE: Auxiliary Request Owner Slot Tests
; DESCRIPTION:
; One slot per request kind holds the owner whose answer may still be shown.
; These tests cover who is current, how a slot is taken, armed, prepared,
; finished and retired, and which resources go with each of those steps.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Who Holds The Slot =================
; ===============================================
; ===============================================

_LOS_BeginRecordsItsRequest(World) {
	global _LLM_AuxOwnerCounter, _LLM_AuxOwners
	_LLM_AuxOwnerCounter := 6
	Custody := (*) => true
	Owner := LLM_AuxBegin("tags", Map("backend", "ollama", "endpoint", "http://a",
		"identity", "model-a", "origin_custody", Custody))
	Expected := Map("token", 7, "kind", "tags", "backend_generation", 41, "endpoint_generation", 41,
		"lifecycle_generation", 41, "backend", "ollama", "endpoint", "http://a", "identity", "model-a",
		"process_pid", 0, "timer", 0, "timer_cancel", 0, "cancel", 0, "finalizer", 0,
		"cleanup_claimed", false, "origin_custody", Custody)
	AssertEqual(Expected.Count, Owner.Count, "an owner carries its request and nothing else")
	for Key, Value in Expected
		AssertEqual(Value, Owner[Key], "owner field " . Key)
	AssertTrue(_LLM_AuxOwners["tags"] == Owner)
	AssertEqual(true, LLM_AuxIsCurrent(Owner))
	AssertEqual(41, LLM_AuxGeneration())

	for Context in [0, "", Map()] {
		Plain := LLM_AuxBegin("plain", Context)
		for Key in ["backend", "endpoint", "identity"]
			AssertEqual("", Plain[Key], "an undescribed request has an empty " . Key)
		AssertFalse(Plain.Has("origin_custody"), "no custody is invented")
	}
	AssertEqual(10, Plain["token"], "every owner takes the next token")
	for Kind in ["", 0, 5, Map()]
		_LRL_AssertRefused("ValueError", "requires a non-empty kind", LLM_AuxBegin.Bind(Kind),
			"a request without a kind")
}
Test("LLM auxiliary owner: a request is recorded with its own token and generation",
	_LRL_With.Bind(_LOS_BeginRecordsItsRequest))

_LOS_CurrencyNeedsEveryField(World) {
	global _LLM_AuxOwners
	for Invalid in [0, "", [], Map()]
		AssertEqual(false, LLM_AuxIsCurrent(Invalid))
	for Key in ["token", "kind", "backend_generation", "endpoint_generation", "lifecycle_generation"] {
		Owner := LLM_AuxBegin("tags")
		Value := Owner.Delete(Key)
		AssertEqual(false, LLM_AuxIsCurrent(Owner), "an owner without " . Key . " is not current")
		Owner[Key] := Value
		AssertEqual(true, LLM_AuxIsCurrent(Owner))
	}
	for Key in ["backend_generation", "endpoint_generation", "lifecycle_generation"] {
		Owner := LLM_AuxBegin("tags")
		Owner[Key] := 40
		AssertEqual(false, LLM_AuxIsCurrent(Owner), "a stale " . Key . " retires the owner")
	}
	Owner := LLM_AuxBegin("tags")
	AssertEqual(false, LLM_AuxIsCurrent(Owner.Clone()), "an equal copy does not hold the slot")
	Owner["kind"] := "ping"
	AssertEqual(false, LLM_AuxIsCurrent(Owner), "an empty slot has no owner")
	Owner["kind"] := 5
	_LLM_AuxOwners[5] := Owner
	AssertEqual(false, LLM_AuxIsCurrent(Owner), "a kind is text")
}
Test("LLM auxiliary owner: a slot is held by one exact and complete owner",
	_LRL_With.Bind(_LOS_CurrencyNeedsEveryField))

_LOS_Bound(World, Kind, Name) {
	Owner := LLM_AuxBegin(Kind)
	AssertEqual(true, LLM_AuxBindResources(Owner, Map("cancel", _LRL_Does(World, Name . ":cancel"),
		"finalizer", _LRL_Does(World, Name . ":files"))))
	return Owner
}

_LOS_ReplacementServicesOldDebt(World) {
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	_LLM_AuxCleanupDebtCounter := 1
	_LLM_AuxCleanupDebt[1] := Map("resources", Map("finalizer", _LRL_Does(World, "debt")),
		"cancel_work", true, "running", false)
	First := _LOS_Bound(World, "tags", "first")
	AssertEqual("debt", _LRL_Joined(World["steps"]), "a new request retries an older cleanup")
	Second := LLM_AuxBegin("tags")
	AssertEqual("debt,first:cancel,first:files", _LRL_Joined(World["steps"]))
	AssertEqual(false, LLM_AuxIsCurrent(First))
	AssertEqual(true, LLM_AuxIsCurrent(Second))
	AssertEqual(true, First["cleanup_claimed"])
}
Test("LLM auxiliary owner: a replacement cancels its predecessor and retries old debts",
	_LRL_With.Bind(_LOS_ReplacementServicesOldDebt))

_LOS_Invalidation(World) {
	global _LLM_AuxOwners
	First := _LOS_Bound(World, "ping", "ping")
	Second := _LOS_Bound(World, "tags", "tags")
	Seen := []
	Observe(Reason) {
		Seen.Push(Reason, LLM_AuxGeneration(), _LLM_AuxOwners.Count, World["steps"].Length, A_IsCritical > 0)
	}
	AssertEqual(42, LLM_AuxInvalidate("port", Observe))
	AssertEqual("port,42,0,0,1", _LRL_Joined(Seen),
		"derived state resets once, atomically, before any retired request is cancelled")
	AssertEqual("ping:cancel,ping:files,tags:cancel,tags:files", _LRL_Joined(World["steps"]))
	AssertEqual(false, LLM_AuxIsCurrent(First) || LLM_AuxIsCurrent(Second))
	AssertEqual(43, LLM_AuxInvalidate(), "a reset is optional")
	AssertEqual(4, World["steps"].Length)

	Third := _LOS_Bound(World, "tags", "third")
	Failure := ValueError("controlled reset failure")
	Raised := _LRL_Thrown(() => LLM_AuxInvalidate("port", (*) => _LRL_Step(World, "reset", Failure)))
	AssertTrue(Raised == Failure, "the caller receives the reset's own error")
	AssertEqual("reset,third:cancel,third:files",
		_LRL_Joined([World["steps"][5], World["steps"][6], World["steps"][7]]),
		"a failed reset still cancels what it retired")
	AssertEqual(44, LLM_AuxGeneration())
}
Test("LLM auxiliary owner: an invalidation retires every slot in one step", _LRL_With.Bind(_LOS_Invalidation))

_LOS_FinishAndRetire(World) {
	Owner := _LOS_Bound(World, "tags", "done")
	AssertEqual(true, LLM_AuxFinish(Owner))
	AssertEqual("done:files", _LRL_Joined(World["steps"]), "finished work is not cancelled")
	AssertEqual(false, LLM_AuxIsCurrent(Owner))
	AssertEqual(false, LLM_AuxFinish(Owner), "a request finishes once")
	Owner := _LOS_Bound(World, "tags", "dropped")
	AssertEqual(true, _LLM_AuxRetireOwner(Owner))
	AssertEqual("done:files,dropped:cancel,dropped:files", _LRL_Joined(World["steps"]))
	AssertEqual(false, _LLM_AuxRetireOwner(Owner))
	AssertEqual(3, World["steps"].Length)
}
Test("LLM auxiliary owner: finishing keeps the work, retiring cancels it", _LRL_With.Bind(_LOS_FinishAndRetire))

_LOS_PrefixRetirement(World) {
	for Kind in ["validation:a", "validation:b", "Validation:c", "xvalidation:d", "valid"]
		_LOS_Bound(World, Kind, Kind)
	for Invalid in ["", 5, 0]
		AssertEqual(false, LLM_AuxRetirePrefix(Invalid), "an empty prefix would retire every request")
	AssertEqual(0, World["steps"].Length)
	AssertEqual(true, LLM_AuxRetirePrefix("validation:"))
	AssertEqual("validation:a:cancel,validation:a:files,validation:b:cancel,validation:b:files",
		_LRL_Joined(World["steps"]))
	AssertEqual(true, LLM_AuxRetirePrefix("validation:"), "nothing left is not a refusal")
	AssertEqual(4, World["steps"].Length)
	global _LLM_AuxOwners
	Kinds := []
	for Kind in _LLM_AuxOwners
		Kinds.Push(Kind)
	AssertEqual("Validation:c,valid,xvalidation:d", _LRL_Joined(Kinds), "other requests keep their slot")
}
Test("LLM auxiliary owner: a prefix retires exactly its own requests", _LRL_With.Bind(_LOS_PrefixRetirement))




; ===============================================
; ===============================================
; ======= 2/ Resources Of The Slot ==============
; ===============================================
; ===============================================

_LOS_BindingValidatesFirst(World) {
	Owner := LLM_AuxBegin("tags")
	_LRL_AssertRefused("TypeError", "must be a Map", LLM_AuxBindResources.Bind(Owner, 0), "a missing resource set")
	Callback := (*) => true
	Zero := Map("process_pid", 11, "timer", 0, "timer_cancel", 0, "cancel", 0, "finalizer", 0)
	AssertEqual(true, LLM_AuxBindResources(Owner, Zero), "zero says that nothing was acquired")
	for Key in ["timer", "timer_cancel", "cancel", "finalizer"] {
		for Invalid in ["invalid", "", "0", 1, 0.0] {
			Err := _LRL_AssertRefused("TypeError", "must be callable or zero",
				LLM_AuxBindResources.Bind(Owner, Map("process_pid", 99, Key, Invalid)), Key . " as " . Type(Invalid))
			AssertEqual(Key, Err.Extra, "the refusal names the resource")
		}
		AssertEqual(0, Owner[Key])
		AssertEqual(true, LLM_AuxBindResources(Owner, Map(Key, Callback)))
		AssertTrue(Owner[Key] == Callback, Key . " is stored under its own name")
		AssertEqual(11, Owner["process_pid"], "an unnamed resource keeps its value")
	}
	AssertEqual(true, LLM_AuxBindResources(Owner, Map("process_pid", 12)))
	AssertEqual(12, Owner["process_pid"])
	AssertTrue(Owner["cancel"] == Callback, "binding a pid keeps the cancellation")
}
Test("LLM auxiliary resources: a set is checked whole before any of it is stored",
	_LRL_With.Bind(_LOS_BindingValidatesFirst))

_LOS_BindingToStaleOwner(World) {
	Owner := LLM_AuxBegin("tags")
	LLM_AuxInvalidate()
	AssertEqual(false, LLM_AuxBindResources(Owner, _LRL_Resources(World)))
	AssertEqual("timer,cancel,finalizer", _LRL_Joined(World["steps"]),
		"resources that arrive after the retirement are cancelled at once")
	AssertEqual(0, Owner["cancel"], "a retired owner acquires nothing")
}
Test("LLM auxiliary resources: a retired owner cannot acquire a process",
	_LRL_With.Bind(_LOS_BindingToStaleOwner))

_LOS_ScheduleArmsOneShot(World) {
	global _LLM_AuxOwners
	Owner := LLM_AuxBegin("tags")
	_LRL_AssertRefused("TypeError", "requires a callable callback", LLM_AuxSchedule.Bind(Owner, 0, -10),
		"a timer without a callback")
	Fired := []
	Observe(*) {
		Fired.Push(Owner["timer"], Owner["timer_cancel"])
	}
	for Row in [[-150, -150], [75, -75], [0, -1], [1, -1], [-1, -1], [2, -2]] {
		World["timers"] := []
		AssertEqual(true, LLM_AuxSchedule(Owner, Observe, Row[1]))
		Armed := World["timers"][World["timers"].Length]
		AssertEqual(Row[2], Armed["period"], "a poll runs once, never sooner than 1 ms: " . Row[1])
		AssertTrue(Armed["critical"] > 0, "the timer and its owner are published together")
	}
	AssertEqual(2, World["timers"].Length)
	AssertEqual(0, World["timers"][1]["period"], "the previous timer stops before the next one starts")
	Timer := World["timers"][2]["callback"]
	AssertTrue(Owner["timer"] == Timer)
	Owner["timer_cancel"].Call()
	AssertTrue(World["timers"][3]["callback"] == Timer)
	AssertEqual(0, World["timers"][3]["period"])

	AssertEqual(true, Timer.Call())
	AssertEqual("0,0", _LRL_Joined(Fired), "the timer is spent before its callback runs")
	AssertEqual(false, Timer.Call(), "a spent timer is inert")
	AssertEqual(2, Fired.Length)
	LLM_AuxInvalidate()
	World["timers"] := []
	AssertEqual(false, LLM_AuxSchedule(Owner, Observe, -150))
	AssertEqual(0, World["timers"].Length, "a retired owner arms nothing")
}
Test("LLM auxiliary timer: a poll is armed once and spent once", _LRL_With.Bind(_LOS_ScheduleArmsOneShot))

_LOS_RunScheduledAdmission(World) {
	Owner := LLM_AuxBegin("tags")
	Work := _LRL_Does(World, "work")
	Mine := (*) => 0
	AssertEqual(false, _LLM_AuxRunScheduled(0, Mine, Work))
	AssertEqual(false, _LLM_AuxRunScheduled(Owner, Mine, Work), "an unarmed owner runs no timer")
	Owner["timer"] := Mine
	AssertEqual(false, _LLM_AuxRunScheduled(Owner, (*) => 1, Work), "a replaced timer is inert")
	Untimed := LLM_AuxBegin("ping")
	Untimed.Delete("timer")
	AssertEqual(false, _LLM_AuxRunScheduled(Untimed, 1, Work), "an owner without a timer matches none")
	Stale := Owner.Clone()
	AssertEqual(false, _LLM_AuxRunScheduled(Stale, Mine, Work), "a retired owner's timer is inert")
	AssertEqual(0, World["steps"].Length)
	Owner["timer_cancel"] := Mine
	AssertEqual(true, _LLM_AuxRunScheduled(Owner, Mine, Work))
	AssertEqual("work", _LRL_Joined(World["steps"]))
	AssertEqual(0, Owner["timer"])
	AssertEqual(0, Owner["timer_cancel"])
}
Test("LLM auxiliary timer: only the armed timer of a current owner runs",
	_LRL_With.Bind(_LOS_RunScheduledAdmission))

_LOS_ScheduleThroughPort(World) {
	Owner := LLM_AuxBegin("tags")
	Calls := []
	Schedule(Fn, Period) {
		Calls.Push(Map("callback", Fn, "period", Period))
	}
	AssertEqual(true, LLM_AuxSchedule(Owner, (*) => 0, -150, Schedule))
	AssertEqual(1, Calls.Length)
	AssertEqual(-150, Calls[1]["period"])
	AssertTrue(Calls[1]["callback"] == Owner["timer"])
	Owner["timer_cancel"].Call()
	AssertEqual(0, Calls[2]["period"])
	AssertTrue(Calls[2]["callback"] == Owner["timer"])
	AssertEqual(0, World["timers"].Length, "an injected scheduler replaces the native one")

	Armed := Owner["timer"]
	Owner["timer_cancel"] := _LRL_Does(World, "stop", Error("controlled stop refusal"))
	AssertEqual(false, LLM_AuxSchedule(Owner, (*) => 0, -10, Schedule))
	AssertEqual(2, Calls.Length, "a timer that cannot stop is not doubled")
	AssertTrue(Owner["timer"] == Armed, "the running timer stays owned")
	AssertEqual(true, LLM_AuxIsCurrent(Owner))
	AssertEqual(1, World["errors"].Length)
}
Test("LLM auxiliary timer: an injected scheduler arms and stops the same timer",
	_LRL_With.Bind(_LOS_ScheduleThroughPort))

_LOS_ScheduleRefused(World) {
	World["timer_error"] := Error("controlled timer refusal")
	Owner := _LOS_Bound(World, "tags", "kept")
	AssertEqual(false, LLM_AuxSchedule(Owner, (*) => 0, -150, , true))
	AssertEqual(true, LLM_AuxIsCurrent(Owner), "the caller asked to keep its owner")
	AssertEqual(0, World["steps"].Length)
	AssertEqual(0, Owner["timer"], "a timer that never started is not owned")
	AssertEqual(0, Owner["timer_cancel"])

	AssertEqual(false, LLM_AuxSchedule(Owner, (*) => 0, -150))
	AssertEqual(false, LLM_AuxIsCurrent(Owner), "a request that cannot poll is over")
	AssertEqual("kept:cancel,kept:files", _LRL_Joined(World["steps"]),
		"its process is cancelled and its files removed")
}
Test("LLM auxiliary timer: a refused timer ends the request unless it is retained",
	_LRL_With.Bind(_LOS_ScheduleRefused))




; ===============================================
; ===============================================
; ======= 3/ Two-Step Finish ====================
; ===============================================
; ===============================================

_LOS_PrepareMovesResources(World) {
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	_LLM_AuxCleanupDebtCounter := 4
	Owner := LLM_AuxBegin("ping")
	for Key, Value in _LRL_Resources(World)
		Owner[Key] := Value
	Timer := Owner["timer"], Cancel := Owner["cancel"]
	AssertEqual(true, _LLM_AuxPrepareFinish(Owner))
	AssertEqual(5, _LLM_AuxCleanupDebtCounter)
	Record := _LLM_AuxCleanupDebt[5]
	AssertTrue(Record["resources"]["timer"] == Timer && Record["resources"]["cancel"] == Cancel)
	AssertEqual(false, Record["cancel_work"], "finished work is not cancelled")
	AssertEqual(false, Record["running"])
	_LRL_AssertHeld(Owner, "", "a prepared owner")
	AssertEqual(true, Owner["finish_prepared"])
	AssertTrue(Owner["finish_records"][5] == Record)
	AssertEqual(true, LLM_AuxIsCurrent(Owner), "preparing keeps the slot")

	; A second preparation finds one record settled and one still open.
	for Key in ["timer_cancel", "cancel", "finalizer"] {
		Owner.Delete("timer")
		Owner[Key] := _LRL_Does(World, Key)
		AssertEqual(true, _LLM_AuxPrepareFinish(Owner))
		Added := _LLM_AuxCleanupDebt[_LLM_AuxCleanupDebtCounter]
		AssertEqual(0, Added["resources"]["timer"], "an absent resource is zero")
		AssertTrue(HasMethod(Added["resources"][Key], "Call"), "a lone " . Key . " is handed over")
	}
	AssertEqual(8, _LLM_AuxCleanupDebtCounter)
	_LLM_AuxCleanupDebt.Delete(6)
	AssertEqual(true, _LLM_AuxPrepareFinish(Owner))
	AssertEqual(8, _LLM_AuxCleanupDebtCounter, "nothing acquired means no new debt")
	Ids := []
	for DebtId in Owner["finish_records"]
		Ids.Push(DebtId)
	AssertEqual("5,7,8", _LRL_Joined(Ids), "a settled record is forgotten, an open one is not")
}
Test("LLM auxiliary finish: preparing moves every resource and keeps the slot",
	_LRL_With.Bind(_LOS_PrepareMovesResources))

_LOS_PrepareAdmission(World) {
	global _LLM_AuxCleanupDebt
	Owner := _LOS_Bound(World, "ping", "ping")
	Owner["cleanup_claimed"] := true
	AssertEqual(false, _LLM_AuxPrepareFinish(Owner), "a cleanup already claimed the resources")
	AssertEqual(false, _LLM_AuxPrepareFinish(Owner.Clone()), "a copy holds no slot")
	AssertEqual(false, _LLM_AuxPrepareFinish(0))
	AssertEqual(0, _LLM_AuxCleanupDebt.Count)
	AssertFalse(Owner.Has("finish_prepared"))
	Unclaimed := _LOS_Bound(World, "tags", "tags")
	Stale := Unclaimed.Clone()
	AssertEqual(false, _LLM_AuxPrepareFinish(Stale))
	Unclaimed.Delete("cleanup_claimed")
	AssertEqual(true, _LLM_AuxPrepareFinish(Unclaimed))
}
Test("LLM auxiliary finish: only the unclaimed current owner is prepared",
	_LRL_With.Bind(_LOS_PrepareAdmission))

_LOS_CommitAdmission(World) {
	global _LLM_AuxCleanupDebt, _LLM_AuxOwners
	Owner := LLM_AuxBegin("ping")
	AssertEqual(false, _LLM_AuxCommitPreparedFinish(Owner), "an unprepared owner cannot be consumed")
	AssertEqual(true, _LLM_AuxPrepareFinish(Owner))
	Refuse(Why) {
		AssertEqual(false, _LLM_AuxCommitPreparedFinish(Owner), Why)
		AssertTrue(_LLM_AuxOwners.Has("ping") && _LLM_AuxOwners["ping"] == Owner, Why . ": the slot stays")
	}
	AssertEqual(false, _LLM_AuxCommitPreparedFinish(Owner.Clone()), "a copy holds no slot")
	Owner["cleanup_claimed"] := true
	Refuse("claimed owner")
	Owner["cleanup_claimed"] := false
	Owner["finish_prepared"] := false
	Refuse("withdrawn preparation")
	Owner["finish_prepared"] := true
	_LLM_AuxCleanupDebt[1] := _LRL_Record(World)
	Refuse("open cleanup debt")
	_LLM_AuxCleanupDebt.Delete(1)
	for Key in ["timer", "timer_cancel", "cancel", "finalizer"] {
		Owner[Key] := (*) => true
		Refuse("new " . Key)
		Owner[Key] := 0
	}
	Owner.Delete("cleanup_claimed")
	Owner["finish_records"] := Map(1, "settled")
	AssertEqual(true, _LLM_AuxCommitPreparedFinish(Owner))
	AssertEqual(0, _LLM_AuxOwners.Count, "the slot is free")
	AssertEqual(true, Owner["cleanup_claimed"])
	AssertEqual(0, Owner["finish_records"].Count)
	AssertEqual(false, _LLM_AuxCommitPreparedFinish(Owner), "a slot is consumed once")
	AssertEqual(0, World["steps"].Length, "consuming a slot does no cleanup of its own")
}
Test("LLM auxiliary finish: the slot is consumed only when nothing is left to clean",
	_LRL_With.Bind(_LOS_CommitAdmission))
