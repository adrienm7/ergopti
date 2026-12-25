; tests/unit/ai/servers/test_local_server_models_slot.ahk

; ==============================================================================
; MODULE: Owned Models Provider Slot Tests
; DESCRIPTION:
; Checks that a provider slot is freed once and only by the request that holds it:
; cancellations that do not settle, locked private files, nested or late polls, and
; ports that retire or replace the request while they run.
; The scripted ports load from test_local_server_models_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Slot Ownership =======
; =================================
; =================================

_LSMC_Cancel(World) {
	AssertEqual(true, World.Owner.Cancel("alpha"), "a provider without a request is settled")
	World.Probe()
	World.Requests[1].AbortSettles := false
	Critical("On")
	Settled := World.Owner.Cancel("alpha")
	Critical("Off")
	AssertEqual(false, Settled, "a request that does not stop is still owed")
	AssertEqual(-20, World.TimerCalls[World.TimerCalls.Length]["period"], "its retry is armed")
	Critical("On")
	Owed := World.Owner.RetryPending()
	Critical("Off")
	AssertEqual(false, Owed)
	AssertEqual("open send abort abort ", World.Requests[1].Log, "each retry stops the same request")
	World.Requests[1].AbortSettles := true
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length)
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a cancelled request is owed until it stops", _LSMC_With.Bind(_LSMC_Cancel))

_LSMC_CancelThrows(World) {
	World.Probe()
	World.Requests[1].AbortThrows := true
	AssertEqual(false, World.Owner.Cancel("alpha"))
	AssertEqual("cancellation", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertContains(World.Errors[1]["error"].Message, "controlled stop failure")
	AssertTrue(World.Owner.HasPending("alpha"))
	World.Requests[1].AbortThrows := false
	AssertEqual(true, World.Owner.Cancel("alpha"))
}
Test("local models contract: a stop that fails is reported and retried", _LSMC_With.Bind(_LSMC_CancelThrows))

_LSMC_CleanupDebt(World) {
	World.Probe()
	Http := World.Requests[1]
	Http.Answer(200, '{"data":[]}')
	Http.CleanupPending := true, Http.CleanupWorks := false
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length, "the answer does not wait for the files")
	AssertTrue(World.Owner.HasPending("alpha"), "locked private files keep the slot")
	AssertEqual("open send cleanup ", Http.Log)
	Asked := World.TicketCalls
	_LSMC_Poll(World)
	AssertEqual("open send cleanup cleanup ", Http.Log, "an answered request is cleaned, never stopped")
	AssertEqual(1, World.Results.Length)
	AssertEqual(Asked, World.TicketCalls, "a delivered probe needs no ticket")
	Http.CleanupWorks := true
	_LSMC_Poll(World)
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: locked private files keep the slot after the answer", _LSMC_With.Bind(_LSMC_CleanupDebt))

; A poll that a port reenters leaves the request to the poll already running.
_LSMC_NestedPoll(World) {
	World.Probe()
	World.Requests[1].Answer(200, '{"data":[]}')
	Seen := []
	World.Arm("ticket", 1, () => (World.Owner.RetryPending(), Seen.Push(World.Results.Length, World.Owner.HasPending("alpha"))))
	_LSMC_Poll(World)
	AssertEqual(0, Seen[1], "the nested poll delivers nothing")
	AssertEqual(true, Seen[2])
	AssertEqual(1, World.Results.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a nested poll leaves the running one alone", _LSMC_With.Bind(_LSMC_NestedPoll))

; The route callback handed to the transport is the owner's own ownership check.
_LSMC_Managed(World) {
	World.Owner.Options.Delete("request")
	World.Owner.DefineProp("_NativeRequest", {Call: _LSMC_NativeFactory.Bind(World)})
	World.Probe()
	return World.Requests[1].Routing[2]
}

_LSMC_AssertLost(World, Current) {
	Asked := World.TicketCalls
	AssertEqual(false, Current.Call())
	AssertEqual(Asked, World.TicketCalls, "a request that lost its slot does not consult the ticket")
}

_LSMC_CurrentAfterCancel(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].AbortSettles := false
	World.Owner.Cancel("alpha")
	_LSMC_AssertLost(World, Current)
	World.Requests[1].AbortSettles := true
	AssertTrue(World.Owner.Cancel("alpha"))
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a cancelled request is not current", _LSMC_With.Bind(_LSMC_CurrentAfterCancel))

_LSMC_CurrentAfterDelivery(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].CleanupPending := true, World.Requests[1].CleanupWorks := false
	World.Requests[1].Answer(200, '{"data":[]}')
	_LSMC_Poll(World)
	AssertTrue(World.Owner.HasPending("alpha"))
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a delivered request is not current", _LSMC_With.Bind(_LSMC_CurrentAfterDelivery))

_LSMC_CurrentAfterDrop(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].Answer(200, '{"data":[]}')
	World.Arm("ticket", 2, ObjBindMethod(World, "Expire"))
	_LSMC_Poll(World)
	World.Valid := true
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a dropped request is not current again", _LSMC_With.Bind(_LSMC_CurrentAfterDrop))

; The ticket itself retires the request, then still answers true.
_LSMC_TicketReenters(Mode, World) {
	Current := _LSMC_Managed(World)
	Http := World.Requests[1]
	switch Mode {
		case "released": World.Arm("ticket", 1, () => World.Owner.Cancel("alpha"))
		case "cancelled":
			Http.AbortSettles := false
			World.Arm("ticket", 1, () => World.Owner.Cancel("alpha"))
		case "delivered":
			Http.CleanupPending := true, Http.CleanupWorks := false
			Http.Answer(200, '{"data":[]}')
			World.Arm("ticket", 1, () => World.Owner.RetryPending())
	}
	AssertEqual(false, Current.Call(), "a true ticket cannot revive a retired request")
	AssertEqual(Mode == "delivered" ? 1 : 0, World.Results.Length)
}
for Mode in ["released", "cancelled", "delivered"]
	Test("local models contract: a ticket that leaves its request " . Mode . " cannot bless it", _LSMC_With.Bind(_LSMC_TicketReenters.Bind(Mode)))

_LSMC_CurrentTypedVerdict(World) {
	Current := _LSMC_Managed(World)
	for Verdict in ["1", 2, 1.0, false] {
		World.Valid := Verdict
		AssertEqual(false, Current.Call() ? true : false, "only an exact true keeps a request current")
	}
	World.Valid := true
	AssertEqual(true, Current.Call())
}
Test("local models contract: a running request needs an exact true ticket", _LSMC_With.Bind(_LSMC_CurrentTypedVerdict))

; Another thread runs between the ticket check of a verdict and its claim.
_LSMC_InterruptedCheck(Calls, Original, Action, Owner, Record) {
	Verdict := Original.Call(Owner, Record)
	Calls[1] += 1
	if Calls[1] == 2 {
		Owner.DeleteProp("_IsCurrent")
		Action.Call()
	}
	return Verdict
}

_LSMC_ClaimInterrupted(Mode, World) {
	World.Probe()
	Http := World.Requests[1]
	Http.Answer(200, '{"data":[]}')
	Http.CleanupPending := true, Http.CleanupWorks := false
	Record := World.Owner.Records["alpha"]
	switch Mode {
		case "released":
			Http.CleanupWorks := true
			Action := () => World.Owner.Cancel("alpha")
		case "cancelled": Action := () => World.Owner.Cancel("alpha")
		case "delivered": Action := () => World.Owner._Deliver(Record, Map("first", true))
		case "paused": Action := ObjBindMethod(World, "Pause")
	}
	Original := LocalServerModelsOwner.Prototype.GetOwnPropDesc("_IsCurrent").Call
	World.Owner.DefineProp("_IsCurrent", {Call: _LSMC_InterruptedCheck.Bind([0], Original, Action)})
	_LSMC_Poll(World)
	AssertEqual(0, World.Errors.Length, "a lost claim is no failure")
	AssertEqual(Mode == "delivered" ? 1 : 0, World.Results.Length, "a lost claim delivers nothing")
	AssertEqual(Mode != "released", World.Owner.HasPending("alpha"))
}
for Mode in ["released", "cancelled", "delivered", "paused"]
	Test("local models contract: a verdict interrupted by a " . Mode . " request is not claimed", _LSMC_With.Bind(_LSMC_ClaimInterrupted.Bind(Mode)))

_LSMC_LateTimer(World) {
	World.Probe()
	Old := World.Armed
	World.Owner.Cancel("alpha")
	Record := 0
	World.Probe()
	Timers := World.TimerCalls.Length, Asked := World.TicketCalls
	Old.Call()
	AssertEqual(Timers, World.TimerCalls.Length, "a retired poll touches no timer")
	AssertEqual(Asked, World.TicketCalls)
	AssertEqual("open send ", World.Requests[2].Log, "nor its successor")
	AssertTrue(World.Owner.HasPending("alpha"))
}
Test("local models contract: a late poll of a retired request leaves its successor alone", _LSMC_With.Bind(_LSMC_LateTimer))

_LSMC_ExactCancel(World) {
	World.Probe()
	Old := World.Owner.Records["alpha"]
	World.Probe()
	AssertEqual(false, World.Owner._CancelRecord(Old), "a retired request has nothing left to cancel")
	AssertEqual("open send ", World.Requests[2].Log)
	AssertEqual("open send abort ", World.Requests[1].Log)
}
Test("local models contract: cancelling a retired request spares its successor", _LSMC_With.Bind(_LSMC_ExactCancel))

_LSMC_AbortReenters(World) {
	World.Probe()
	World.Arm("abort", 1, () => World.Owner.Cancel("alpha"))
	World.Owner.Cancel("alpha")
	_LSMC_AssertFree(World)
	AssertEqual(2, World.TimerCalls.Length, "the poll is armed once and stopped once")
}
Test("local models contract: a stop that settles its own request retires it once", _LSMC_With.Bind(_LSMC_AbortReenters))

_LSMC_TimerStopReenters(World) {
	World.Probe()
	World.Arm("timer", 1, () => (World.Owner.Cancel("alpha"), World.Probe()))
	AssertEqual(false, World.Owner.Cancel("alpha"), "the slot now belongs to the newer request")
	AssertEqual(true, World.Owner.HasPending("alpha"), "an older retirement cannot free it")
	AssertEqual("open send ", World.Requests[2].Log)
}
Test("local models contract: a retirement overtaken by a newer request spares it", _LSMC_With.Bind(_LSMC_TimerStopReenters))

class _LSMC_Witness {
	__New(Counter) {
		this.Counter := Counter
	}

	Call(*) {
		return true
	}

	__Delete() {
		this.Counter.Freed += 1
	}
}

_LSMC_ReleasedMemory(World) {
	Counter := {Freed: 0}
	World.Owner.Probe(World.Target(), (*) => 0, Map("is_current", _LSMC_Witness(Counter)))
	AssertEqual(0, Counter.Freed)
	World.Owner.Cancel("alpha")
	World.Requests := [], World.TimerCalls := [], World.Armed := 0
	AssertEqual(1, Counter.Freed, "a retired request keeps no logical ticket alive")
}
Test("local models contract: a retired request releases what it captured", _LSMC_With.Bind(_LSMC_ReleasedMemory))
