; tests/unit/ai/api/test_aux_cleanup_debts.ahk

; ==============================================================================
; MODULE: Auxiliary Request Cleanup Debt Tests
; DESCRIPTION:
; An auxiliary request hands its timer, cancellation and finalizer to one
; cleanup record. These tests drive that record through every refusal and prove
; that nothing runs twice, nothing is dropped, and a record that changed hands
; is left to its new holder. The fixture of this file isolates the request
; ledgers for the other request tests: it records timers and log lines, and
; stands in for the curl launcher, so no process, timer or network is used.
; ==============================================================================

#Requires AutoHotkey v2.0




; ================================================
; ================================================
; ======= 1/ Isolated Request Ledgers ============
; ================================================
; ================================================

; A tree task that answers a termination request as the test decides.
class _LRL_Task {
	Receipt := true
	Calls := 0
	Critical := []

	requestTerminate() {
		this.Calls += 1
		this.Critical.Push(A_IsCritical)
		if this.Receipt is Error
			throw this.Receipt
		return this.Receipt
	}
}

; Replaces what a function does until the fixture ends. Handlers receive the
; function object first, then the arguments of the call.
_LRL_Patch(World, Fn, Handler) {
	World["patched"].Push(Fn)
	Fn.DefineProp("Call", {Call: Handler})
}

; Calls the function a handler replaced, then puts the handler back.
_LRL_CallOriginal(Fn, Handler, Args*) {
	Fn.DeleteProp("Call")
	try return Fn.Call(Args*)
	finally Fn.DefineProp("Call", {Call: Handler})
}

_LRL_RecordTimer(World, Self, Fn, Period) {
	World["timers"].Push(Map("callback", Fn, "period", Period, "critical", A_IsCritical))
	if World["timer_error"] is Error
		throw World["timer_error"]
}

_LRL_RecordLog(World, Level, Self, Args*) {
	World[Level].Push(Args)
}

_LRL_Timing(World, Self, Section, Key) {
	return World["timings"][Section . "/" . Key]
}

_LRL_Step(World, Name, Result, Args*) {
	World["steps"].Push(Name)
	if Result is Error
		throw Result
	return Result
}

; A callable that writes its name in the order log, then returns or throws.
_LRL_Does(World, Name, Result := true) {
	return _LRL_Step.Bind(World, Name, Result)
}

_LRL_Joined(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}

; The error a call raised, or 0 when it returned.
_LRL_Thrown(Callback) {
	try Callback.Call()
	catch Any as Err
		return Err
	return 0
}

_LRL_AssertRefused(Expected, Phrase, Callback, Label) {
	Err := _LRL_Thrown(Callback)
	AssertTrue(IsObject(Err), Label . " must be refused")
	AssertEqual(Expected, Type(Err), Label . " must be refused with its own error type")
	AssertContains(Err.Message, Phrase, Label . " must say why")
	return Err
}

_LRL_World() {
	return Map("patched", [], "timers", [], "timer_error", 0, "steps", [],
		"warnings", [], "errors", [], "debugs", [], "successes", [],
		"timings", Map("llm/local_server_probe_timeout_ms", 1500),
		"runs", [], "run_error", 0, "run_action", 0, "process", 0, "task", 0,
		"results", [], "pid", 4242)
}

; A wrapped curl process as the launcher returns it, with a task under test control.
_LRL_TreeOwner(World) {
	World["task"] := _LRL_Task()
	World["process"] := Map("pid", World["pid"], "handle", 0, "released", false, "releasing", false,
		"cleanup_debt_id", 0, "tree", World["task"], "terminal", 0)
	return World["process"]
}

; Runs Body on empty ledgers and puts every global and function back.
_LRL_With(Body) {
	global _LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	global _LLM_CurlCleanupDebt, _LLM_CurlCleanupDebtCounter, _LLM_CurlCleanupRetryTimer
	global LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_KEEP_ALIVE
	global LLM_OLLAMA_POLL_MS, LLM_OLLAMA_DELETE_TIMEOUT_MS, _LLM_ManagedBootstrap
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupStartedTick, _LLM_Deps_State, _LLM_Ollama_InstanceNonce
	Saved := [_LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners,
		_LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter,
		_LLM_CurlCleanupDebt, _LLM_CurlCleanupDebtCounter, _LLM_CurlCleanupRetryTimer,
		LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_KEEP_ALIVE,
		LLM_OLLAMA_POLL_MS, LLM_OLLAMA_DELETE_TIMEOUT_MS, _LLM_ManagedBootstrap,
		_LLM_Ollama_IsReady, _LLM_Ollama_WarmupStartedTick, _LLM_Deps_State, _LLM_Ollama_InstanceNonce]
	World := _LRL_World()
	PreviousCritical := Critical("Off")
	try {
		_LLM_AuxGeneration := 41, _LLM_AuxOwnerCounter := 0, _LLM_AuxOwners := Map()
		_LLM_AuxCleanupDebt := Map(), _LLM_AuxCleanupDebtCounter := 0
		_LLM_CurlCleanupDebt := Map(), _LLM_CurlCleanupDebtCounter := 0, _LLM_CurlCleanupRetryTimer := 0
		LLM_OLLAMA_PORT := 18434, LLM_OLLAMA_BASE_URL := "http://127.0.0.1:18434"
		LLM_OLLAMA_POLL_MS := 50, LLM_OLLAMA_DELETE_TIMEOUT_MS := 10000
		_LLM_ManagedBootstrap := 0
		_LRL_Patch(World, SetTimer, _LRL_RecordTimer.Bind(World))
		_LRL_Patch(World, LoggerWarn, _LRL_RecordLog.Bind(World, "warnings"))
		_LRL_Patch(World, LoggerError, _LRL_RecordLog.Bind(World, "errors"))
		_LRL_Patch(World, LoggerDebug, _LRL_RecordLog.Bind(World, "debugs"))
		_LRL_Patch(World, LoggerSuccess, _LRL_RecordLog.Bind(World, "successes"))
		_LRL_Patch(World, TimingsGet, _LRL_Timing.Bind(World))
		Body.Call(World)
	} finally {
		for Fn in World["patched"]
			if Fn.HasOwnProp("Call")
				Fn.DeleteProp("Call")
		_LLM_AuxGeneration := Saved[1], _LLM_AuxOwnerCounter := Saved[2], _LLM_AuxOwners := Saved[3]
		_LLM_AuxCleanupDebt := Saved[4], _LLM_AuxCleanupDebtCounter := Saved[5]
		_LLM_CurlCleanupDebt := Saved[6], _LLM_CurlCleanupDebtCounter := Saved[7]
		_LLM_CurlCleanupRetryTimer := Saved[8]
		LLM_OLLAMA_PORT := Saved[9], LLM_OLLAMA_BASE_URL := Saved[10], LLM_OLLAMA_KEEP_ALIVE := Saved[11]
		LLM_OLLAMA_POLL_MS := Saved[12], LLM_OLLAMA_DELETE_TIMEOUT_MS := Saved[13]
		_LLM_ManagedBootstrap := Saved[14], _LLM_Ollama_IsReady := Saved[15]
		_LLM_Ollama_WarmupStartedTick := Saved[16], _LLM_Deps_State := Saved[17]
		_LLM_Ollama_InstanceNonce := Saved[18]
		Critical(PreviousCritical)
	}
}




; =====================================================
; =====================================================
; ======= 2/ One Attempt On One Resource Set ==========
; =====================================================
; =====================================================

_LRL_Resources(World, Overrides := 0) {
	Resources := Map("timer", (*) => 0, "timer_cancel", _LRL_Does(World, "timer"),
		"cancel", _LRL_Does(World, "cancel"), "finalizer", _LRL_Does(World, "finalizer"))
	if Overrides is Map
		for Key, Value in Overrides
			Resources[Key] := Value
	return Resources
}

_LRL_AssertHeld(Resources, Held, Label) {
	for Key in ["timer", "timer_cancel", "cancel", "finalizer"] {
		if InStr("," . Held . ",", "," . Key . ",")
			AssertTrue(HasMethod(Resources[Key], "Call"), Label . " must keep " . Key . " for the retry")
		else
			AssertEqual(0, Resources[Key], Label . " must drop " . Key)
	}
}

_LRL_AttemptRunsInOrder(World) {
	Resources := _LRL_Resources(World)
	AssertEqual(true, _LLM_AuxAttemptCleanup(Resources))
	AssertEqual("timer,cancel,finalizer", _LRL_Joined(World["steps"]),
		"the poll stops first, then the work, and only then its files go")
	AssertEqual(0, World["timers"].Length, "an owned cancellation replaces the native timer call")
	_LRL_AssertHeld(Resources, "", "a complete cleanup")

	World["steps"] := []
	Resources := _LRL_Resources(World)
	AssertEqual(true, _LLM_AuxAttemptCleanup(Resources, false))
	AssertEqual("timer,finalizer", _LRL_Joined(World["steps"]), "finished work is not cancelled")
	_LRL_AssertHeld(Resources, "", "a completion")

	World["steps"] := []
	AssertEqual(true, _LLM_AuxAttemptCleanup(Map()), "a request that acquired nothing is clean")
	AssertEqual(true, _LLM_AuxAttemptCleanup(Map("finalizer", _LRL_Does(World, "finalizer"))))
	AssertEqual("finalizer", _LRL_Joined(World["steps"]), "a lone finalizer still runs")
	AssertEqual(0, World["timers"].Length, "no timer means no timer call")
	for Invalid in [0, "", []]
		AssertEqual(false, _LLM_AuxAttemptCleanup(Invalid), "only a resource map can be cleaned")
}
Test("LLM auxiliary cleanup: timer, work and files retire in that order",
	_LRL_With.Bind(_LRL_AttemptRunsInOrder))

_LRL_AttemptStopsNativeTimer(World) {
	Callback := (*) => 0
	Resources := Map("timer", Callback)
	AssertEqual(true, _LLM_AuxAttemptCleanup(Resources))
	AssertEqual(1, World["timers"].Length, "a timer without its own cancellation is stopped natively")
	AssertEqual(ObjPtr(Callback), ObjPtr(World["timers"][1]["callback"]), "the exact timer is stopped")
	AssertEqual(0, World["timers"][1]["period"], "a zero period is what deletes a timer")
	AssertEqual(0, Resources["timer"])

	World["timer_error"] := Error("controlled timer refusal")
	Resources := _LRL_Resources(World, Map("timer_cancel", 0))
	AssertEqual(false, _LLM_AuxAttemptCleanup(Resources), "a timer that cannot stop keeps the cleanup open")
	AssertEqual(0, World["steps"].Length, "the work and files wait for the timer")
	_LRL_AssertHeld(Resources, "timer,cancel,finalizer", "a refused timer")
}
Test("LLM auxiliary cleanup: a native timer is stopped by its exact callback",
	_LRL_With.Bind(_LRL_AttemptStopsNativeTimer))

_LRL_AttemptKeepsWhatFailed(World) {
	Failure := Error("controlled refusal")
	for Row in [
		["timer_cancel", Failure, "timer", "timer,timer_cancel,cancel,finalizer", 0],
		["cancel", Failure, "timer,cancel", "cancel,finalizer", 0],
		["cancel", false, "timer,cancel", "cancel,finalizer", 1],
		["cancel", 2, "timer,cancel", "cancel,finalizer", 1],
		["finalizer", Failure, "timer,cancel,finalizer", "finalizer", 0]
	] {
		World["steps"] := [], World["warnings"] := []
		Label := Row[1] . " answering " . (Row[2] is Error ? "an error" : Row[2])
		Step := Row[1] == "timer_cancel" ? "timer" : Row[1]
		Resources := _LRL_Resources(World, Map(Row[1], _LRL_Does(World, Step, Row[2])))
		AssertEqual(false, _LLM_AuxAttemptCleanup(Resources), Label . " leaves a debt")
		AssertEqual(Row[3], _LRL_Joined(World["steps"]), Label . " stops the sequence there")
		_LRL_AssertHeld(Resources, Row[4], Label)
		AssertEqual(Row[5], World["warnings"].Length, Label . " is a refusal only when it returned one")
		if Row[5] {
			AssertEqual("LLM", World["warnings"][1][1])
			AssertContains(World["warnings"][1][2], "retaining cleanup ownership")
		}
	}
}
Test("LLM auxiliary cleanup: a refused step keeps itself and every later one",
	_LRL_With.Bind(_LRL_AttemptKeepsWhatFailed))




; ===============================================
; ===============================================
; ======= 3/ Retained Cleanup Records ===========
; ===============================================
; ===============================================

_LRL_Record(World, Result := true) {
	return Map("resources", Map("cancel", _LRL_Does(World, "cancel", Result),
		"finalizer", _LRL_Does(World, "finalizer")), "cancel_work", true, "running", false)
}

_LRL_RecordAdmission(World) {
	global _LLM_AuxCleanupDebt
	Record := _LRL_Record(World)
	AssertEqual(false, _LLM_AuxRetryCleanupRecord(7, Record), "a settled debt has nothing to retry")
	Other := _LRL_Record(World)
	_LLM_AuxCleanupDebt[7] := Other
	AssertEqual(false, _LLM_AuxRetryCleanupRecord(7, Record), "an id reused by another record is not ours")
	Other["running"] := true
	AssertEqual(false, _LLM_AuxRetryCleanupRecord(7, Other), "a running attempt is not entered twice")
	AssertEqual(0, World["steps"].Length, "no refused retry may touch a resource")
	AssertTrue(_LLM_AuxCleanupDebt.Has(7), "a refused retry leaves the debt registered")
	AssertEqual(true, Other["running"], "a refused retry leaves the running attempt marked")

	Other["running"] := false
	Other.Delete("running")
	AssertEqual(true, _LLM_AuxRetryCleanupRecord(7, Other), "a record that never ran is idle")
	AssertEqual("cancel,finalizer", _LRL_Joined(World["steps"]))
	AssertFalse(_LLM_AuxCleanupDebt.Has(7), "a complete cleanup settles its debt")
}
Test("LLM auxiliary cleanup: only the idle registered record is retried",
	_LRL_With.Bind(_LRL_RecordAdmission))

_LRL_RecordReentry(World) {
	global _LLM_AuxCleanupDebt
	Record := _LRL_Record(World, false)
	Nested := []
	Reenter(*) {
		Nested.Push(Record["running"])
		Nested.Push(_LLM_AuxRetryCleanupRecord(3, Record))
		return false
	}
	Record["resources"]["cancel"] := Reenter
	_LLM_AuxCleanupDebt[3] := Record
	AssertEqual(false, _LLM_AuxRetryCleanupRecord(3, Record))
	AssertEqual(2, Nested.Length, "the nested retry may not call the cancellation again")
	AssertEqual(true, Nested[1], "the attempt is marked while it runs")
	AssertEqual(false, Nested[2], "a nested retry is refused")
	AssertEqual(false, Record["running"], "a refused attempt becomes retryable again")
	AssertTrue(_LLM_AuxCleanupDebt[3] == Record, "a refused attempt keeps its debt")

	Record["cancel_work"] := false
	AssertEqual(true, _LLM_AuxRetryCleanupRecord(3, Record), "finished work needs no cancellation")
	AssertEqual(2, Nested.Length)
	AssertEqual("finalizer", _LRL_Joined(World["steps"]))
}
Test("LLM auxiliary cleanup: a record is never run inside itself", _LRL_With.Bind(_LRL_RecordReentry))

; Gives the id of a running record to another one, or to none.
_LRL_HandOver(DebtId, Successor, Result, *) {
	global _LLM_AuxCleanupDebt
	if Successor is Map
		_LLM_AuxCleanupDebt[DebtId] := Successor
	else
		_LLM_AuxCleanupDebt.Delete(DebtId)
	return Result
}

_LRL_RecordHandedOver(World) {
	global _LLM_AuxCleanupDebt
	Successor := _LRL_Record(World)
	Successor["running"] := true
	for Result in [true, false] {
		Record := _LRL_Record(World)
		Record["resources"]["cancel"] := _LRL_HandOver.Bind(5, Successor, Result)
		_LLM_AuxCleanupDebt[5] := Record
		AssertEqual(Result, _LLM_AuxRetryCleanupRecord(5, Record))
		AssertTrue(_LLM_AuxCleanupDebt.Has(5) && _LLM_AuxCleanupDebt[5] == Successor,
			"the record that took the id during the cleanup stays registered")
		AssertEqual(true, Successor["running"], "the successor's own attempt is untouched")
	}
	Record := _LRL_Record(World)
	Record["resources"]["cancel"] := _LRL_HandOver.Bind(5, 0, true)
	_LLM_AuxCleanupDebt[5] := Record
	AssertEqual(true, _LLM_AuxRetryCleanupRecord(5, Record), "a debt settled meanwhile is still complete")
	AssertEqual(0, _LLM_AuxCleanupDebt.Count)
}
Test("LLM auxiliary cleanup: a record that changed hands is left alone",
	_LRL_With.Bind(_LRL_RecordHandedOver))

class _LRL_BrokenMap extends Map {
	Get(*) {
		throw Error("controlled resource read failure")
	}
}

_LRL_RecordFailure(World) {
	global _LLM_AuxCleanupDebt
	Record := Map("resources", _LRL_BrokenMap(), "cancel_work", true, "running", false)
	_LLM_AuxCleanupDebt[9] := Record
	_LRL_AssertRefused("Error", "controlled resource read failure",
		() => _LLM_AuxRetryCleanupRecord(9, Record), "an unreadable resource set")
	AssertTrue(_LLM_AuxCleanupDebt.Has(9), "an attempt that raised did not clean anything")
	AssertEqual(false, Record["running"], "an attempt that raised can be retried")
}
Test("LLM auxiliary cleanup: an attempt that raises keeps a retryable debt",
	_LRL_With.Bind(_LRL_RecordFailure))

_LRL_DetachedDebt(World) {
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	_LLM_AuxCleanupDebtCounter := 7
	for Invalid in [0, "", []]
		AssertEqual(false, _LLM_AuxCleanupDetached(Invalid), "only a resource map can be detached")
	AssertEqual(7, _LLM_AuxCleanupDebtCounter, "a refused detach takes no id")

	Seen := []
	Observe(*) {
		for DebtId, Record in _LLM_AuxCleanupDebt
			Seen.Push(DebtId, Record["running"])
		return true
	}
	AssertEqual(true, _LLM_AuxCleanupDetached(Map("cancel", Observe)))
	AssertEqual("8,1", _LRL_Joined(Seen), "the debt is registered under the next id before its work runs")
	AssertEqual(0, _LLM_AuxCleanupDebt.Count)

	Resources := Map("cancel", _LRL_Does(World, "cancel", false))
	AssertEqual(false, _LLM_AuxCleanupDetached(Resources, true))
	AssertEqual(9, _LLM_AuxCleanupDebtCounter)
	Record := _LLM_AuxCleanupDebt[9]
	AssertTrue(Record["resources"] == Resources, "the debt owns the exact resources")
	AssertEqual(true, Record["cancel_work"])
	AssertEqual(false, Record["running"])
	AssertEqual(true, _LLM_AuxCleanupDetached(Resources, false), "finished work is not cancelled")
	AssertEqual("cancel", _LRL_Joined(World["steps"]))
}
Test("LLM auxiliary cleanup: a detached set is registered before it runs", _LRL_With.Bind(_LRL_DetachedDebt))

_LRL_RetryAll(World) {
	global _LLM_AuxCleanupDebt
	AssertEqual(true, LLM_AuxRetryCleanupDebt(), "no debt is a settled ledger")
	_LLM_AuxCleanupDebt[1] := _LRL_Record(World, false)
	_LLM_AuxCleanupDebt[2] := _LRL_Record(World)
	AssertEqual(false, LLM_AuxRetryCleanupDebt(), "one refusal keeps the ledger open")
	AssertEqual("cancel,cancel,finalizer", _LRL_Joined(World["steps"]), "a refusal does not stop the next debt")
	AssertTrue(_LLM_AuxCleanupDebt.Has(1) && !_LLM_AuxCleanupDebt.Has(2))
	_LLM_AuxCleanupDebt[1]["resources"]["cancel"] := _LRL_Does(World, "late")
	AssertEqual(true, LLM_AuxRetryCleanupDebt())
	AssertEqual(0, _LLM_AuxCleanupDebt.Count)
}
Test("LLM auxiliary cleanup: every debt gets its retry", _LRL_With.Bind(_LRL_RetryAll))




; ===============================================
; ===============================================
; ======= 4/ Cleanup Of A Retired Owner =========
; ===============================================
; ===============================================

_LRL_OwnerCleanup(World) {
	global _LLM_AuxCleanupDebt
	for Invalid in [0, "", []]
		AssertEqual(false, _LLM_AuxCleanupOwner(Invalid))
	Owner := _LRL_Resources(World)
	Owner["cleanup_claimed"] := false
	AssertEqual(true, _LLM_AuxCleanupOwner(Owner))
	AssertEqual("timer,cancel,finalizer", _LRL_Joined(World["steps"]))
	AssertEqual(true, Owner["cleanup_claimed"])
	_LRL_AssertHeld(Owner, "", "a retired owner")
	Owner["finalizer"] := _LRL_Does(World, "late")
	AssertEqual(false, _LLM_AuxCleanupOwner(Owner), "one cleanup per owner")
	AssertEqual(3, World["steps"].Length)

	; Nothing but its cancellation: the record names the absent resources as zero.
	Bare := Map("cancel", _LRL_Does(World, "refused", false))
	AssertEqual(false, _LLM_AuxCleanupOwner(Bare, true), "an unclaimed owner is cleaned")
	AssertEqual(1, _LLM_AuxCleanupDebt.Count)
	for DebtId, Record in _LLM_AuxCleanupDebt {
		AssertEqual(0, Record["resources"]["finalizer"])
		AssertEqual(true, Record["cancel_work"])
	}

	World["steps"] := []
	Timed := Map("timer_cancel", _LRL_Does(World, "timer", Error("controlled timer refusal")))
	AssertEqual(false, _LLM_AuxCleanupOwner(Timed, false))
	Held := _LLM_AuxCleanupDebt[3]
	AssertEqual(0, Held["resources"]["timer"])
	AssertEqual(0, Held["resources"]["cancel"])
	AssertEqual(false, Held["cancel_work"], "a completion never turns into a cancellation")
	Untimed := Map("timer", (*) => 0)
	World["timer_error"] := Error("controlled timer refusal")
	AssertEqual(false, _LLM_AuxCleanupOwner(Untimed))
	AssertEqual(0, _LLM_AuxCleanupDebt[4]["resources"]["timer_cancel"])
}
Test("LLM auxiliary cleanup: a retired owner hands over each resource once", _LRL_With.Bind(_LRL_OwnerCleanup))

_LRL_OwnerCancelsPreparedFinish(World) {
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter
	_LLM_AuxCleanupDebtCounter := 10
	Finishing := _LRL_Record(World, false), Finishing["cancel_work"] := false
	Cancelling := _LRL_Record(World, false)
	Reused := _LRL_Record(World, false), Reused["cancel_work"] := false
	_LLM_AuxCleanupDebt[1] := Finishing
	_LLM_AuxCleanupDebt[2] := Cancelling
	_LLM_AuxCleanupDebt[3] := Reused
	Stale := _LRL_Record(World), Stale["cancel_work"] := false
	Settled := _LRL_Record(World), Settled["cancel_work"] := false
	Records := Map(1, Finishing, 2, Cancelling, 3, Stale, 4, Settled)
	AssertEqual(true, _LLM_AuxCleanupOwner(Map("finish_records", Records), false))
	AssertEqual(false, Finishing["cancel_work"], "a completion leaves a finishing record finishing")
	AssertEqual(true, Cancelling["cancel_work"], "a completion never withdraws a cancellation")
	AssertEqual(true, _LLM_AuxCleanupOwner(Map("finish_records", Records), true))
	AssertEqual(true, Finishing["cancel_work"], "a cancellation reaches the record that drains the work")
	AssertEqual(false, Reused["cancel_work"], "an id another request took is not cancelled")
	AssertEqual(false, Stale["cancel_work"], "a record that lost its id is not cancelled")
	AssertEqual(false, Settled["cancel_work"], "a settled record is not cancelled")
}
Test("LLM auxiliary cleanup: a cancellation reaches the finish already draining",
	_LRL_With.Bind(_LRL_OwnerCancelsPreparedFinish))
