; tests/unit/ai/servers/test_local_server_probe_slots.ahk

; ==============================================================================
; MODULE: Local Server Probe Slot Tests
; DESCRIPTION:
; Checks who holds a provider slot during a sweep, when it passes on, and when a
; request loses its permission, so that a late answer publishes nothing.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Probe Slots =======
; ==============================
; ==============================

; A producer whose logical ticket changes the owner while it is read.
_LSWC_DirectProbe(World, Verdict, Action := 0, SweepGeneration := 0) {
	Native := World.Native
	Target := Native.Target("alpha")
	Sweep := Map("source", {Generation: 1}, "targets", Map("alpha", Target), "configuration", Native.ConfigurationGeneration,
		"intent", Native.RescanGeneration, "generation", SweepGeneration, "accepted", false)
	Ticket := Map("is_current", (*) => (Action ? Action.Call() : 0, Verdict))
	return Native._Probe(Sweep, Map("id", "alpha", "base_url", Target["base_url"]), (*) => 0, Ticket)
}

_LSWC_ProducerRefusals() {
	for Verdict in [false, "1", 2, ""] {
		World := _LSWC_World()
		AssertEqual(true, _LSWC_DirectProbe(World, Verdict), "a retired producer has nothing to report")
		AssertEqual(0, World.Native.Jobs.Count)
	}
	Suspended := A_IsSuspended
	for Kind in ["generation", "intent", "configuration", "closed", "paused"] {
		World := _LSWC_World()
		try AssertEqual(false, _LSWC_DirectProbe(World, true, ObjBindMethod(World, "Change", Kind)), Kind)
		finally Suspend(Suspended)
		AssertEqual(0, World.Native.Jobs.Count, Kind)
	}
	World := _LSWC_World()
	AssertEqual(false, _LSWC_DirectProbe(World, true, 0, 7), "a sweep of another generation owns no slot")
	AssertEqual(0, World.Native.Jobs.Count)
}
Test("local server sweep contract: a producer that lost its sweep takes no slot", _LSWC_ProducerRefusals)

; An unsettled request keeps its slot; the newest sweep waits behind it.
_LSWC_SlotSuccession(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(2, World.Transport.Probes.Length, "no request is sent behind an unsettled one")
	AssertEqual(0, World.Errors.Length)
	AssertEqual(2, World.Timers.Count, "the retained jobs keep their retry")
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Probes.Length)
	AssertTrue(World.Native.Controller.IsSweeping(), "a retained job leaves the newest search alone")
	World.Transport.Settles := true
	World.Tick("alpha"), World.Tick("beta")
	AssertEqual(4, World.Transport.Probes.Length, "each slot goes to its newest successor alone")
	World.Transport.Answer(1, 200, "old"), World.Transport.Answer(2, 200, "old")
	AssertEqual(0, World.Published.Length, "an older answer has no say")
	World.Transport.Answer(3, 200, "new"), World.Transport.Answer(4, 200)
	AssertEqual(1, World.Published.Length)
	AssertEqual("new", World.Native.Result("alpha")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a slot passes to its newest successor once settled", _LSWC_With.Bind(_LSWC_SlotSuccession))

; A foreign request in the slot is stopped, waited for, then replaced.
_LSWC_ForeignRequest(World) {
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.Transport.Settles := false
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Transport.Probes.Length, "only the free slot is used")
	AssertEqual("alpha", World.Transport.Cancels[1])
	AssertEqual(2, World.Timers.Count, "a waiting job keeps its retry")
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Cancels.Length, "each retry asks again")
	World.Transport.Settles := true
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Probes.Length)
	AssertEqual("alpha", World.Transport.Probes[2]["id"])
}
Test("local server sweep contract: a job waits for a foreign request to stop", _LSWC_With.Bind(_LSWC_ForeignRequest))

; The world changes while the foreign request is being stopped.
_LSWC_ChangedWhileStopping(World) {
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.ArmChange("cancel", 1, "source")
	World.Native.Rescan()
	AssertEqual(0, World.Transport.Probes.Length, "a replaced source is not probed")
}
Test("local server sweep contract: a source replaced while a request stops is not probed", _LSWC_With.Bind(_LSWC_ChangedWhileStopping))

; The last step before the request is sent.
_LSWC_ChangedAtDispatch(Kind, World) {
	World.ArmChange("pending", 1, Kind)
	World.Native.Rescan()
	Sent := 0
	for Record in World.Transport.Probes
		Sent += Record["id"] == "alpha"
	AssertEqual(0, Sent, "nothing is sent for a slot lost at the last step")
}
for Kind in ["closed", "paused", "slot", "cancelled"]
	Test("local server sweep contract: a " . Kind . " slot sends nothing", _LSWC_With.Bind(_LSWC_ChangedAtDispatch.Bind(Kind)))

; What the transport answers to the request itself.
_LSWC_DispatchVerdict(Verdict, World) {
	World.Transport.Verdict := Verdict
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Published.Length, "a refused request is a verdict")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	AssertEqual(0, World.Errors.Length)
	AssertEqual(0, World.Native.Jobs.Count)
	AssertEqual(0, World.Timers.Count)
}
for Verdict in [false, "1", 2]
	Test("local server sweep contract: a request answered by " . Type(Verdict) . " " . Verdict . " is down",
		_LSWC_With.Bind(_LSWC_DispatchVerdict.Bind(Verdict)))

_LSWC_DispatchThrows(World) {
	World.Arm("probe", 1, _LSWC_ThrowNow)
	AssertEqual(true, World.Native.Rescan())
	AssertEqual("probe", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
	World.Transport.Answer(2, 200, "b")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	AssertEqual("up", World.Native.Result("beta")["status"])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a request that throws is reported and down", _LSWC_With.Bind(_LSWC_DispatchThrows))

_LSWC_ImmediateAnswer(World) {
	World.Arm("probe", 1, () => World.Transport.Answer(1, 200, "fast"))
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Native.Jobs.Count, "an answer given during the send frees its slot")
	AssertEqual(1, World.Timers.Count)
	World.Transport.Answer(2, 200)
	AssertEqual("fast", World.Native.Result("alpha")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: an answer during the send is kept", _LSWC_With.Bind(_LSWC_ImmediateAnswer))

; The transport can drop a request without an answer.
_LSWC_SilentTransport(World) {
	World.Native.Rescan()
	World.Transport.Records.Delete("alpha")
	World.Tick("alpha")
	AssertEqual(1, World.Native.Jobs.Count, "a dropped request frees its slot")
	World.Transport.Answer(2, 200, "b")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a request dropped in silence is down", _LSWC_With.Bind(_LSWC_SilentTransport))

_LSWC_RunningTick(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"], Ticket := Job["ticket"]
	Asked := World.Count("source")
	World.Tick("alpha")
	AssertEqual(Asked, World.Count("source"), "a running request is not checked twice")
	AssertEqual(2, World.Timers.Count)
	; A ticket read as lost once, then as held, retires nothing.
	Answers := [false]
	Job["ticket"] := (*) => Answers.Length ? Answers.Pop() : Ticket.Call()
	World.Tick("alpha")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(0, World.Published.Length)
	Suspend(true)
	World.Tick("alpha"), World.Tick("beta")
	AssertEqual(2, World.Native.Jobs.Count, "a pause keeps the running requests")
	AssertEqual(0, World.Transport.Cancels.Length)
	Suspend(false)
	for Verdict in ["1", 2] {
		Job["ticket"] := _LSMC_Constant.Bind(Verdict)
		AssertEqual(false, World.Transport.Probes[1]["current"].Call())
		AssertEqual(false, World.Native._PendingJobCurrent(Job) ? true : false, "a ticket answers an exact true")
	}
	World.Tick("alpha")
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length, "one lost ticket retires the whole sweep")
	AssertEqual(0, World.Published.Length)
}
Test("local server sweep contract: a running request is watched without a second check", _LSWC_With.Bind(_LSWC_RunningTick))

_LSWC_CancelledDuringPause(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(false, World.Call("Cancel"))
	Suspend(true)
	World.Transport.Settles := true
	World.Tick("alpha"), World.Tick("beta")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a pause does not keep a cancelled request", _LSWC_With.Bind(_LSWC_CancelledDuringPause))

; A nested poll must leave the job to the one already running.
_LSWC_NestedTick(World) {
	Seen := []
	World.Arm("source", 2, () => (World.Tick("alpha"), Seen.Push(World.Transport.Probes.Length)))
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(0, Seen[1], "the nested poll sends nothing")
	AssertEqual(2, World.Transport.Probes.Length)
}
Test("local server sweep contract: a nested poll sends nothing twice", _LSWC_With.Bind(_LSWC_NestedTick))

; Alpha answered but its request is not settled; its retries spare the search.
_LSWC_AnsweredDebt(World) {
	World.Native.Rescan()
	Probe := World.Transport.Probes[1]
	World.Transport.Settles := false
	Probe["settle"].Call(Map("ok", true, "status", 200, "body", '{"data":[{"id":"a"}]}'))
	AssertTrue(World.Native.Jobs.Has("alpha"))
	Asked := World.Count("source")
	Probe["settle"].Call(0)
	AssertEqual(Asked, World.Count("source"), "a second answer is not looked at")
	World.Tick("alpha")
	AssertTrue(World.Native.Controller.IsSweeping(), "the other server is still searched")
	World.Transport.Settles := true
	World.Tick("alpha")
	AssertFalse(World.Native.Jobs.Has("alpha"))
	Late := World.TimerCalls.Length
	Probe["settle"].Call(0)
	AssertTrue(World.Native.Controller.IsSweeping(), "an answer after the end cannot stop the search")
	World.Transport.Answer(2, 200, "b")
	AssertEqual("a", World.Native.Result("alpha")["models"][1])
	AssertEqual("b", World.Native.Result("beta")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a late or repeated answer cannot stop the search", _LSWC_With.Bind(_LSWC_AnsweredDebt))

_LSWC_StaleAnswer(World) {
	World.Native.Rescan()
	World.Change("source")
	World.Transport.Answer(1, 200, "a")
	AssertEqual(0, World.Published.Length)
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length, "the whole sweep of a replaced source is stopped")
}
Test("local server sweep contract: an answer under a replaced source ends its sweep", _LSWC_With.Bind(_LSWC_StaleAnswer))

; Alpha's poll is running when beta's answer finds the source replaced.
_LSWC_BusyJobStopped(World) {
	Seen := []
	World.Native.Rescan()
	World.Transport.Records.Delete("alpha")
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.Native.Jobs["alpha"]["phase"] := "waiting"
	World.Arm("source", 1, () => (World.Change("source"), World.Transport.Answer(2, 200, "b"),
		Seen.Push(World.Transport.Records.Has("alpha"), World.Native.Jobs.Has("beta"))))
	World.Tick("alpha")
	AssertEqual(false, Seen[1], "alpha's request is stopped without waiting for its poll")
	AssertEqual(false, Seen[2], "beta's slot is freed at once")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a replaced source stops a busy job's request at once", _LSWC_With.Bind(_LSWC_BusyJobStopped))

; Beta's older job is polled while the new sweep sends alpha's request.
_LSWC_OlderSweepRetired(World) {
	World.Native.Rescan()
	World.Arm("probe", 1, ObjBindMethod(World, "Tick", "beta"))
	AssertEqual(true, World.Native.Rescan())
	AssertTrue(World.Native.Controller.IsSweeping(), "the older sweep's end is not the newer one's")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(4, World.Transport.Probes.Length)
	World.Transport.Answer(3, 200, "a"), World.Transport.Answer(4, 200, "b")
	AssertEqual("a", World.Native.Result("alpha")["models"][1])
	AssertEqual(0, World.Errors.Length)
}
Test("local server sweep contract: retiring an older sweep spares the newer one", _LSWC_With.Bind(_LSWC_OlderSweepRetired))





; =====================================
; =====================================
; ======= 2/ Request Permission =======
; =====================================
; =====================================

; The permission the transport asks for before it sends or delivers.
_LSWC_Permission(World) {
	World.Native.Rescan()
	World.Calls := Map()
	return World.Transport.Probes[1]["current"]
}

; Port, call number, answer, and how often the source and entry were then read.
_LSWC_PermissionRefused(Port, Nth, Value, Sources, Entries, World) {
	Current := _LSWC_Permission(World)
	World.Answer(Port, Nth, Value)
	AssertEqual(false, Current.Call())
	AssertEqual(Sources, World.Count("source"), "a refused step is the last one")
	AssertEqual(Entries, World.Count("entry"))
	AssertEqual(true, Current.Call())
}
for Row in [["admit", 1, false, 0, 0], ["source", 1, false, 1, 0], ["source", 1, "1", 1, 0], ["admit", 2, false, 1, 1],
	["source", 2, false, 2, 1], ["entry", 1, 0, 1, 1]]
	Test("local server sweep contract: a request loses its permission when " . Row[1] . " " . Row[2] . " answers " . Type(Row[3]) . " " . Row[3],
		_LSWC_With.Bind(_LSWC_PermissionRefusedWithEntry.Bind(Row*)))

_LSWC_PermissionRefusedWithEntry(Port, Nth, Value, Sources, Entries, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	_LSWC_PermissionRefused(Port, Nth, Value, Sources, Entries, World)
}

_LSWC_PermissionTicket(World) {
	Current := _LSWC_Permission(World)
	Job := World.Native.Jobs["alpha"], Ticket := Job["ticket"]
	for Nth in [1, 2] {
		State := {Left: Nth}
		Job["ticket"] := (*) => (State.Left -= 1, State.Left == 0 ? false : Ticket.Call())
		World.Calls := Map()
		AssertEqual(false, Current.Call())
		AssertEqual(Nth - 1, World.Count("source"), "a lost ticket is the last step")
	}
	Job["ticket"] := Ticket
	AssertEqual(true, Current.Call())
}
Test("local server sweep contract: a request asks its ticket before and after its target", _LSWC_With.Bind(_LSWC_PermissionTicket))

; The state changes at the very last source check.
_LSWC_PermissionChanged(Kind, World) {
	Current := _LSWC_Permission(World)
	World.ArmChange("source", 2, Kind)
	AssertEqual(false, Current.Call() ? true : false)
	AssertEqual(2, World.Count("source"))
}
for Kind in ["slot", "cancelled", "closed", "paused", "configuration", "intent", "generation"]
	Test("local server sweep contract: a " . Kind . " change at the last check withdraws a request", _LSWC_With.Bind(_LSWC_PermissionChanged.Bind(Kind)))

; An older job of the same slot, a cancelled job and a closed owner ask nothing.
_LSWC_PermissionLost(Kind, World) {
	Current := _LSWC_Permission(World)
	if Kind == "replaced" {
		World.Native.Rescan()
		World.Calls := Map()
	} else
		World.Change(Kind)
	AssertEqual(false, Current.Call())
	AssertEqual(0, World.Count("admit"))
	AssertEqual(0, World.Count("source"))
}
for Kind in ["replaced", "cancelled", "closed", "slot"]
	Test("local server sweep contract: a " . Kind . " job asks for no permission", _LSWC_With.Bind(_LSWC_PermissionLost.Bind(Kind)))

_LSWC_PermissionBatch(World) {
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
	Current := _LSWC_Permission(World)
	AssertEqual(true, Current.Call())
	AssertEqual(1, World.BatchIds.Length)
	AssertEqual("alpha", World.BatchIds[1], "only the job's own entry is read")
	AssertEqual(1, World.Count("source"), "the batch already checked its source once")
	Source := World.Native.Jobs["alpha"]["source"]
	Refused := [0, Map(), Map("source", {}, "entries", Map("alpha", 0)), Map("source", Source), Map("source", Source, "entries", [0]),
		Map("source", Source, "entries", Map()), Map("source", Source, "entries", Map("beta", 0)),
		Map("source", Source, "entries", Map("alpha", 0, "beta", 0)), Map("source", Source, "entries", Map("alpha", _LSWC_Entry()))]
	for Index, Batch in Refused {
		World.Answer("batch", 1, Batch)
		AssertEqual(false, Current.Call(), "refused batch " . Index)
	}
	AssertEqual(true, Current.Call())
}
Test("local server sweep contract: a batched target must hold the job's entry alone", _LSWC_With.Bind(_LSWC_PermissionBatch))
