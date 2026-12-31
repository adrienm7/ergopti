; tests/unit/ai/ui_mutation/test_panel_repair.ahk

; ==============================================================================
; MODULE: Local Server Panel Timer Ledger Mutation Tests
; DESCRIPTION:
; Queued preparation, deferred discovery, resume and shutdown repairs, the exact
; one-shot ledger, pause and retirement.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; =====================================
; =====================================
; ======= 1/ Queued Preparation =======
; =====================================
; =====================================

_PNL_Poll() => TimingsGet("llm", "poll_interval_ms")

_PNL_Queue(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueuePreparation())
	Record := Panel.Preparation
	AssertEqual("view", Record["kind"])
	AssertEqual(0, Record["generation"])
	AssertEqual(100, Record["epoch"])
	AssertEqual(0, Record["transition"])
	AssertEqual(7, Record["authority"])
	AssertEqual(33, Record["configuration"])
	AssertEqual(44, Record["rescan"])
	AssertTrue(Record["cache"] == World.Native.Cache)
	AssertEqual(22, Record["models"])
	AssertEqual(55, Record["controller"])
	AssertFalse(Record["built"])
	AssertFalse(Record["busy"])
	AssertEqual(0, Record["resume"])
	AssertEqual(1, World.TimerLog.Length)
	AssertTrue(World.TimerLog[1][1] == Record["timer"])
	AssertEqual(-_PNL_Poll(), World.TimerLog[1][2], "a one-shot at the shared poll cadence")
	AssertTrue(Panel.RepairRecords.Get(ObjPtr(Record), 0) == Record)
	AssertTrue(Panel._QueuePreparation(), "a pending preparation is shared")
	AssertTrue(Panel.Preparation == Record)
	AssertEqual(1, World.TimerLog.Length, "and not re-armed")
}
Test("panel mutation: a queued preparation is one fenced one-shot", _PNL_With.Bind(_PNL_Queue))

/** Moves every fence away from its fixture default. */
_PNL_AdvanceGenerations(World) {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	World.Panel.Generation := 3
	World.State["generation"] := 205
	_LLM_Menu_ApiPrivateAuthorityGeneration := 9
	World.Native.ViewGeneration := 111
	World.Native.ModelGeneration := 222
	World.Native.ConfigurationGeneration := 333
	World.Native.RescanGeneration := 444
	World.Native.Cache := {name: "advanced"}
	World.Native.Controller.Generation := 555
	World.Transition("resume")
}

_PNL_RecordsFollowCurrentFences(World) {
	_PNL_AdvanceGenerations(World)
	Panel := World.Panel
	AssertTrue(Panel._QueuePreparation())
	AssertTrue(Panel._PreparationCurrent(Panel.Preparation), "a new preparation is current")
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	AssertTrue(Panel._DiscoveryCurrent(Panel.Discovery), "a new discovery is current")
	AssertTrue(Panel._QueueRepair(true))
	AssertTrue(Panel._RepairCurrent(Panel.Repair), "a new repair is current")
}
Test("panel mutation: new records are fenced on the generations current at that time",
	_PNL_With.Bind(_PNL_RecordsFollowCurrentFences))

_PNL_QueueRefused(Kind, World) {
	switch Kind {
		case "writing": World.Panel.Writing := true
		case "closed": World.Native.Closed := true
		case "shutdown": World.State["attempt"] := 3
	}
	AssertFalse(World.Panel._QueuePreparation(), Kind)
	AssertFalse(World.Panel.Preparation is Map)
	AssertEqual(0, World.Panel.RepairRecords.Count)
	AssertEqual(0, World.TimerLog.Length)
}
for _PNL_Kind in ["writing", "closed", "shutdown"]
	Test("panel mutation: no preparation is queued while " . _PNL_Kind, _PNL_With.Bind(_PNL_QueueRefused.Bind(_PNL_Kind)))

_PNL_QueueReplacesStale(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Old := Panel.Preparation, Callback := Old["timer"]
	World.Native.ConfigurationGeneration += 1
	AssertTrue(Panel._QueuePreparation())
	AssertFalse(Panel.Preparation == Old)
	AssertFalse(Panel.RepairRecords.Has(ObjPtr(Old)))
	AssertFalse(World.Timers.Has(ObjPtr(Callback)))
	AssertEqual(1, Panel.RepairRecords.Count)
}
Test("panel mutation: a stale preparation is retired and replaced", _PNL_With.Bind(_PNL_QueueReplacesStale))

_PNL_FenceRefused(Kind, World) {
	global _LifecycleLatestTransition, _LLM_Menu_ApiPrivateAuthorityGeneration
	Panel := World.Panel
	Record := _PNL_ViewRecord(World)
	AssertTrue(Panel._PreparationFence(Record), "the matching record passes")
	switch Kind {
		case "writing": Panel.Writing := true
		case "closed": World.Native.Closed := true
		case "generation": Panel.Generation += 1
		case "epoch": World.State["generation"] += 1
		case "attempt": World.State["attempt"] := 1
		case "transition": _LifecycleLatestTransition := {}
		case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration += 1
		case "configuration": World.Native.ConfigurationGeneration += 1
		case "rescan": World.Native.RescanGeneration += 1
		case "cache": World.Native.Cache := {name: "replacement"}
		case "models": World.Native.ModelGeneration += 1
		case "controller": World.Native.Controller.Generation += 1
	}
	AssertFalse(Panel._PreparationFence(Record), Kind)
}
for _PNL_Kind in ["writing", "closed", "generation", "epoch", "attempt", "transition", "authority",
	"configuration", "rescan", "cache", "models", "controller"]
	Test("panel mutation: the preparation fence refuses a changed " . _PNL_Kind,
		_PNL_With.Bind(_PNL_FenceRefused.Bind(_PNL_Kind)))

_PNL_PreparationOwnership(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	AssertTrue(Panel._PreparationCurrent(Record))
	Other := Record.Clone()
	AssertFalse(Panel._PreparationCurrent(Other), "only the held record is current")
	Panel.Preparation := 0
	AssertFalse(Panel._PreparationCurrent(Record), "a released slot is not current")
	Panel.Preparation := Record
	Panel.RepairRecords.Delete(ObjPtr(Record))
	AssertFalse(Panel._PreparationCurrent(Record), "a record outside the ledger is not current")
	Panel.RepairRecords[ObjPtr(Record)] := Record
	World.Native.ModelGeneration += 1
	AssertFalse(Panel._PreparationCurrent(Record), "a stale fence is not current")
}
Test("panel mutation: preparation currency needs the slot, the ledger and the fence",
	_PNL_With.Bind(_PNL_PreparationOwnership))

_PNL_Tick(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation, Callback := Record["timer"]
	_PNL_UnderCritical(() => Panel._RepairTick(Record))
	AssertTrue(Panel.PreparedRows is Array)
	AssertTrue(Panel.PreparedOwner == Panel.View)
	AssertTrue(Panel.PreparedRecord == Record)
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_view_prepared", World.Builds[1])
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertFalse(World.Timers.Has(ObjPtr(Callback)), "the one-shot is released")
	AssertFalse(Panel.Preparation is Map)
	AssertFalse(Record["busy"])
	Prepared := Panel.PreparedRows
	AssertTrue(Panel.Rows() == Prepared, "the next build takes the prepared rows")
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a ready tick publishes prepared rows and asks for one build", _PNL_With.Bind(_PNL_Tick))

_PNL_TickSkips(Kind, World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	switch Kind {
		case "busy": Record["busy"] := true
		case "outside the ledger": Panel.RepairRecords.Delete(ObjPtr(Record))
	}
	Panel._RepairTick(Record)
	AssertEqual(0, World.Source.AdmitCalls, Kind)
	AssertEqual(1, World.TimerLog.Length, Kind . " touches no timer")
	AssertEqual(Kind == "busy" ? true : false, Record["busy"])
	Panel.RepairRecords[ObjPtr(Record)] := Record
}
for _PNL_Kind in ["busy", "outside the ledger"]
	Test("panel mutation: a tick on a " . _PNL_Kind . " record does nothing", _PNL_With.Bind(_PNL_TickSkips.Bind(_PNL_Kind)))

_PNL_TickDrops(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.Native.ModelGeneration += 1
	Panel._RepairTick(Record)
	AssertEqual(0, World.Source.AdmitCalls)
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertEqual(1, World.Arms())
	AssertFalse(Record["busy"])
}
Test("panel mutation: a stale preparation tick drops its record", _PNL_With.Bind(_PNL_TickDrops))

_PNL_TickNotReady(World) {
	global _DriverReady
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	_DriverReady := false
	Panel._RepairTick(Record)
	AssertEqual(0, World.Source.AdmitCalls)
	AssertEqual(2, World.Arms(), "an unready driver re-arms")
	AssertTrue(Panel.Preparation == Record)
	AssertFalse(Record["busy"])
}
Test("panel mutation: an unready driver re-arms the same preparation", _PNL_With.Bind(_PNL_TickNotReady))

_PNL_TickUnready(Kind, World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	switch Kind {
		case "refused view": World.Source.Admitted := false
		case "lost readiness":
			World.Native.OnView := Unready
		case "held view lost":
			World.OnTimer := LoseView
	}
	Panel._RepairTick(Record)
	AssertFalse(Panel.PreparedRows is Array, Kind)
	AssertFalse(Panel.PreparedOwner is Map, Kind)
	AssertEqual(0, World.Builds.Length, Kind)
	AssertEqual(0, Panel.RepairRecords.Count)

	Unready() {
		global _DriverReady := false
	}
	LoseView(Callback, Period) {
		if Period == 0
			World.Native.ViewGeneration += 1
	}
}
for _PNL_Kind in ["refused view", "lost readiness", "held view lost"]
	Test("panel mutation: a tick publishes nothing on a " . _PNL_Kind, _PNL_With.Bind(_PNL_TickUnready.Bind(_PNL_Kind)))

_PNL_TickReadinessLostOnRelease(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.OnTimer := Unready
	Panel._RepairTick(Record)
	AssertFalse(Panel.PreparedRows is Array, "readiness is checked again at the claim")
	AssertEqual(0, World.Builds.Length)

	Unready(Callback, Period) {
		global _DriverReady := false
	}
}
Test("panel mutation: readiness lost while releasing the timer publishes nothing",
	_PNL_With.Bind(_PNL_TickReadinessLostOnRelease))

_PNL_TickThrows(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.BuildAnswer := 1
	Panel.Options["build"] := (*) => ThrowBuild()
	Panel._RepairTick(Record)
	AssertTrue(World.Logged("owner reported 'view'.") != "", "a failing build request is reported")
	AssertFalse(Record["busy"])

	ThrowBuild() {
		throw Error("independent build failure")
	}
}
Test("panel mutation: a failing publication is reported and releases the record", _PNL_With.Bind(_PNL_TickThrows))





; =====================================
; =====================================
; ======= 2/ Deferred Discovery =======
; =====================================
; =====================================

_PNL_QueueDiscoveryRecord(World) {
	AssertTrue(World.Panel._QueueDiscovery(World.Source.Receipt))
	return World.Panel.Discovery
}

_PNL_Discovery(World) {
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	AssertEqual("discovery", Record["kind"])
	AssertTrue(Record["source"] == World.Source.Receipt)
	AssertEqual(0, Record["generation"])
	AssertEqual(100, Record["epoch"])
	AssertEqual(1, Record["intent"])
	AssertEqual(1, Panel.DiscoveryGeneration)
	AssertEqual(0, Record["transition"])
	AssertEqual(7, Record["authority"])
	AssertEqual(33, Record["configuration"])
	AssertEqual(44, Record["rescan"])
	AssertFalse(Record["built"])
	AssertFalse(Record["busy"])
	AssertEqual(0, Record["resume"])
	AssertTrue(Panel.RepairRecords.Get(ObjPtr(Record), 0) == Record)
	AssertEqual(1, World.Arms())
	AssertEqual(-_PNL_Poll(), World.TimerLog[1][2])
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt), "the same source is coalesced")
	AssertTrue(Panel.Discovery == Record)
	AssertEqual(1, Panel.DiscoveryGeneration)
	AssertEqual(2, World.Arms(), "the coalesced request re-arms the same record")
}
Test("panel mutation: a queued discovery is one fenced one-shot", _PNL_With.Bind(_PNL_Discovery))

_PNL_DiscoveryRefused(Kind, World) {
	global _LLM_Menu
	switch Kind {
		case "source": World.Source.CurrentOk := false
		case "paused": Suspend(true)
		case "writing": World.Panel.Writing := true
		case "closed": World.Native.Closed := true
		case "shutdown": World.State["attempt"] := 2
		case "disabled": _LLM_Menu["enabled"] := false
	}
	AssertFalse(World.Panel._QueueDiscovery(World.Source.Receipt), Kind)
	AssertFalse(World.Panel.Discovery is Map)
	AssertEqual(0, World.Panel.DiscoveryGeneration)
	AssertEqual(0, World.TimerLog.Length)
}
for _PNL_Kind in ["source", "paused", "writing", "closed", "shutdown", "disabled"]
	Test("panel mutation: no discovery is queued on " . _PNL_Kind, _PNL_With.Bind(_PNL_DiscoveryRefused.Bind(_PNL_Kind)))

_PNL_DiscoveryStalePrior(Kind, World) {
	Panel := World.Panel
	Old := _PNL_QueueDiscoveryRecord(World)
	switch Kind {
		case "stale epoch": World.State["generation"] += 1
		case "lost source": Old["source"] := {name: "old"}
	}
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	AssertFalse(Panel.Discovery == Old, Kind)
	AssertFalse(Panel.RepairRecords.Has(ObjPtr(Old)))
	AssertEqual(2, Panel.DiscoveryGeneration)
}
for _PNL_Kind in ["stale epoch", "lost source"]
	Test("panel mutation: a discovery with a " . _PNL_Kind . " is replaced",
		_PNL_With.Bind(_PNL_DiscoveryStalePrior.Bind(_PNL_Kind)))

_PNL_DiscoverySourceLostAfterDrop(World) {
	Panel := World.Panel
	Old := _PNL_QueueDiscoveryRecord(World)
	World.State["generation"] += 1
	; Admitted on entry, refused when re-checked after the stale record was dropped.
	World.Source.CurrentAnswers := [true, false]
	AssertFalse(Panel._QueueDiscovery(World.Source.Receipt))
	AssertFalse(Panel.Discovery is Map)
	AssertEqual(1, Panel.DiscoveryGeneration)
}
Test("panel mutation: a source lost while dropping the stale discovery queues nothing",
	_PNL_With.Bind(_PNL_DiscoverySourceLostAfterDrop))

_PNL_DiscoveryReentrantSlot(Kind, World) {
	Panel := World.Panel
	if Kind == "replaced"
		_PNL_QueueDiscoveryRecord(World)
	Successor := Map("successor", true)
	World.Source.OnCurrent := Install
	AssertFalse(Panel._QueueDiscovery(World.Source.Receipt), Kind)
	AssertTrue(Panel.Discovery == Successor, "a reentrant successor keeps the slot")
	Panel.Discovery := 0

	Install(Calls) {
		; The last source check of the entry happens after the slot was read.
		if Calls == World.Source.CurrentCalls && (Kind == "empty" || Calls >= 3)
			Panel.Discovery := Successor
	}
}
for _PNL_Kind in ["empty", "replaced"]
	Test("panel mutation: a discovery slot taken during the source checks is refused (" . _PNL_Kind . ")",
		_PNL_With.Bind(_PNL_DiscoveryReentrantSlot.Bind(_PNL_Kind)))

_PNL_DiscoveryFence(Kind, World) {
	global _LifecycleLatestTransition, _LLM_Menu_ApiPrivateAuthorityGeneration, _LLM_Menu
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	AssertTrue(Panel._DiscoveryCurrent(Record))
	switch Kind {
		case "no slot": Panel.Discovery := 0
		case "other slot": Panel.Discovery := Record.Clone()
		case "ledger": Panel.RepairRecords.Delete(ObjPtr(Record))
		case "paused": Suspend(true)
		case "writing": Panel.Writing := true
		case "closed": World.Native.Closed := true
		case "disabled": _LLM_Menu["enabled"] := false
		case "generation": Panel.Generation += 1
		case "epoch": World.State["generation"] += 1
		case "intent": Panel.DiscoveryGeneration += 1
		case "attempt": World.State["attempt"] := 1
		case "transition": _LifecycleLatestTransition := {}
		case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration += 1
		case "configuration": World.Native.ConfigurationGeneration += 1
		case "rescan": World.Native.RescanGeneration += 1
	}
	AssertFalse(Panel._DiscoveryCurrent(Record), Kind)
}
for _PNL_Kind in ["no slot", "other slot", "ledger", "paused", "writing", "closed", "disabled", "generation",
	"epoch", "intent", "attempt", "transition", "authority", "configuration", "rescan"]
	Test("panel mutation: a discovery is not current after a change of " . _PNL_Kind,
		_PNL_With.Bind(_PNL_DiscoveryFence.Bind(_PNL_Kind)))

_PNL_Ready(World) {
	global _DriverReady, _LLM_MenuBuildCoordinator
	Panel := World.Panel
	AssertTrue(Panel._DiscoveryReady())
	for Value in [0, 2, "1", false] {
		_DriverReady := Value
		AssertFalse(Panel._DiscoveryReady(), "driver readiness " . Value)
	}
	_DriverReady := unset
	AssertFalse(Panel._DiscoveryReady())
	_DriverReady := true
	Coordinator := _LLM_MenuBuildCoordinator
	Coordinator.Active := true
	AssertFalse(Panel._DiscoveryReady(), "an active build")
	Coordinator.Active := false
	for Value in [0, {Active: false}] {
		_LLM_MenuBuildCoordinator := Value
		AssertFalse(Panel._DiscoveryReady())
	}
	_LLM_MenuBuildCoordinator := unset
	AssertFalse(Panel._DiscoveryReady())
	_LLM_MenuBuildCoordinator := Coordinator
}
Test("panel mutation: discovery waits for a ready driver with no active build", _PNL_With.Bind(_PNL_Ready))

_PNL_DiscoveryTick(World) {
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	Callback := Record["timer"]
	_PNL_UnderCritical(() => Panel._RepairTick(Record))
	AssertEqual(1, World.Native.RescanCalls.Length)
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_deferred_discovery", World.Builds[1])
	AssertFalse(Panel.Discovery is Map)
	AssertFalse(World.Timers.Has(ObjPtr(Callback)))
	AssertFalse(Record["busy"])
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a ready discovery tick runs one sweep and asks for a build", _PNL_With.Bind(_PNL_DiscoveryTick))

_PNL_DiscoveryTickOutcome(Kind, World) {
	global _DriverReady
	Panel := World.Panel
	Record := _PNL_QueueDiscoveryRecord(World)
	Arms := World.Arms()
	Timers := World.TimerLog.Length
	switch Kind {
		case "busy": Record["busy"] := true
		case "outside the ledger": Panel.RepairRecords.Delete(ObjPtr(Record))
		case "stale": World.State["generation"] += 1
		case "unready": _DriverReady := false
		case "lost source": World.Source.CurrentOk := false
		case "stale after source": World.Source.OnCurrent := (*) => World.State["generation"] += 1
		case "unready after source": World.Source.OnCurrent := (*) => Unready()
		case "stale after release": World.OnTimer := Stale
		case "unready after release": World.OnTimer := UnreadyOnRelease
		case "refused sweep": World.Native.RescanResult := 0
		case "textual sweep": World.Native.RescanResult := "1"
		case "failing sweep": World.Native.OnRescan := Fail
	}
	Panel._RepairTick(Record)
	Swept := InStr(Kind, "sweep") ? 1 : 0
	AssertEqual(Swept, World.Native.RescanCalls.Length, Kind)
	AssertEqual(0, World.Builds.Length, Kind)
	Rearmed := InStr(Kind, "unready") ? 1 : 0
	AssertEqual(Arms + Rearmed, World.Arms(), Kind)
	if Kind == "busy" || Kind == "outside the ledger" {
		AssertEqual(Timers, World.TimerLog.Length, Kind)
		Panel.RepairRecords[ObjPtr(Record)] := Record
	} else {
		AssertFalse(Record["busy"], Kind)
		AssertEqual(Rearmed, Panel.RepairRecords.Count, Kind)
	}
	if Kind == "refused sweep" || Kind == "textual sweep" || Kind == "failing sweep"
		AssertTrue(World.Logged("owner reported 'rescan'.") != "", Kind)

	Unready() {
		global _DriverReady := false
	}
	Stale(Callback, Period) {
		if Period == 0
			World.State["generation"] += 1
	}
	UnreadyOnRelease(Callback, Period) {
		if Period == 0
			Unready()
	}
	Fail() {
		throw Error("independent sweep failure")
	}
}
for _PNL_Kind in ["busy", "outside the ledger", "stale", "unready", "lost source", "stale after source",
	"unready after source", "stale after release", "unready after release", "refused sweep", "textual sweep",
	"failing sweep"]
	Test("panel mutation: a discovery tick on " . _PNL_Kind, _PNL_With.Bind(_PNL_DiscoveryTickOutcome.Bind(_PNL_Kind)))





; ======================================
; ======================================
; ======= 3/ Resume And Shutdown =======
; ======================================
; ======================================

_PNL_ResumeRequested(World) {
	Panel := World.Panel
	Panel.View := Map()
	Transition := World.Transition("resume")
	AssertTrue(Panel.ResumeRequested())
	AssertEqual(1, Panel.Generation)
	AssertEqual(0, Panel.View, "the paused view retires")
	Intent := Panel.ResumeIntent
	AssertTrue(Intent["transition"] == Transition)
	AssertEqual(1, Intent["generation"])
	AssertEqual(100, Intent["epoch"])
}
Test("panel mutation: a resume request records its exact intent", _PNL_With.Bind(_PNL_ResumeRequested))

_PNL_ResumeRequestRefused(Kind, World) {
	global _LifecycleLatestTransition
	Panel := World.Panel
	World.Transition(Kind == "other phase" ? "pause" : "resume")
	switch Kind {
		case "paused": Suspend(true)
		case "no transition": _LifecycleLatestTransition := 0
	}
	AssertFalse(Panel.ResumeRequested(), Kind)
	AssertEqual(0, Panel.Generation)
	AssertEqual(0, Panel.ResumeIntent)
}
for _PNL_Kind in ["paused", "no transition", "other phase"]
	Test("panel mutation: a resume request is refused on " . _PNL_Kind,
		_PNL_With.Bind(_PNL_ResumeRequestRefused.Bind(_PNL_Kind)))

_PNL_ResumeFinished(World) {
	Panel := World.Panel
	Transition := World.Transition("resume")
	Panel.ResumeRequested()
	AssertTrue(_PNL_UnderCritical(() => Panel.ResumeFinished(Transition)))
	AssertEqual(0, Panel.ResumeIntent)
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_lifecycle_repaired", World.Builds[1])
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertTrue(Panel.ResumeFinished(Transition), "without intent there is nothing left to do")
	AssertEqual(1, World.Builds.Length)
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a finished resume repairs once and consumes its intent", _PNL_With.Bind(_PNL_ResumeFinished))

_PNL_ResumeFinishRefused(Kind, World) {
	global _LifecycleLatestTransition
	Panel := World.Panel
	Transition := World.Transition("resume")
	Panel.ResumeRequested()
	Intent := Panel.ResumeIntent
	Asked := Transition
	switch Kind {
		case "other transition": Asked := {phase: "resume", finished: true, debt: []}
		case "superseded": _LifecycleLatestTransition := {phase: "resume", finished: true, debt: []}
		case "unfinished": Transition.finished := false
		case "debt": Transition.debt := ["step"]
		case "generation": Panel.Generation += 1
		case "epoch": World.State["generation"] += 1
		case "paused": Suspend(true)
	}
	AssertFalse(Panel.ResumeFinished(Asked), Kind)
	AssertTrue(Panel.ResumeIntent == Intent, Kind . " keeps the intent")
	AssertEqual(0, World.Builds.Length, Kind)
}
for _PNL_Kind in ["other transition", "superseded", "unfinished", "debt", "generation", "epoch", "paused"]
	Test("panel mutation: a resume does not finish on " . _PNL_Kind,
		_PNL_With.Bind(_PNL_ResumeFinishRefused.Bind(_PNL_Kind)))

_PNL_ResumeFinishKeepsIntentWhenQueueFails(World) {
	Panel := World.Panel
	Transition := World.Transition("resume")
	Panel.ResumeRequested()
	Intent := Panel.ResumeIntent
	World.Native.Closed := true
	AssertFalse(Panel.ResumeFinished(Transition))
	AssertTrue(Panel.ResumeIntent == Intent)
}
Test("panel mutation: a resume that cannot queue keeps its intent",
	_PNL_With.Bind(_PNL_ResumeFinishKeepsIntentWhenQueueFails))

_PNL_Shutdown(World) {
	Panel := World.Panel
	Panel.ResumeIntent := Map("transition", 0)
	AssertTrue(_PNL_UnderCritical(() => Panel.ShutdownRefused(99)))
	Record := Panel.Repair
	AssertTrue(Record is Map)
	AssertEqual(0, Record["generation"])
	AssertEqual(100, Record["epoch"])
	AssertEqual(1, Record["intent"])
	AssertEqual(0, Record["transition"])
	AssertEqual(0, Record["resume"], "a deferred repair carries no resume intent")
	AssertFalse(Record["built"])
	AssertFalse(Record["busy"])
	AssertEqual(1, World.Arms())
	AssertEqual(0, World.Builds.Length, "a refused shutdown only arms")
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: an honored shutdown refusal arms one deferred repair", _PNL_With.Bind(_PNL_Shutdown))

_PNL_ShutdownRejected(Attempt, Kind, World) {
	if Kind == "attempt active"
		World.State["attempt"] := 99
	AssertFalse(World.Panel.ShutdownRefused(Attempt), Kind)
	AssertFalse(World.Panel.Repair is Map)
	AssertEqual(0, World.Arms())
}
for _PNL_Case in [["99", "textual"], [0, "zero"], [-1, "negative"], [98, "older"], [100, "newer"], [99, "attempt active"]]
	Test("panel mutation: a shutdown refusal is ignored for a " . _PNL_Case[2] . " attempt",
		_PNL_With.Bind(_PNL_ShutdownRejected.Bind(_PNL_Case[1], _PNL_Case[2])))

_PNL_ShutdownZeroGeneration(World) {
	; Attempt 0 would pass the generation test; it is still no attempt.
	World.State["generation"] := 1
	AssertFalse(World.Panel.ShutdownRefused(0))
}
Test("panel mutation: attempt zero is never honored", _PNL_With.Bind(_PNL_ShutdownZeroGeneration))

_PNL_QueueRepairRace(Kind, World) {
	global _LifecycleLatestTransition
	Panel := World.Panel
	Stale := Map("timer", (*) => 0, "built", false, "resume", 0)
	Panel.RepairRecords[ObjPtr(Stale)] := Stale
	World.OnTimer := Race
	AssertFalse(Panel._QueueRepair(true), Kind)
	AssertFalse(Panel.Repair is Map)
	AssertEqual(0, World.Arms())

	Race(Callback, Period) {
		if Period != 0
			return
		World.OnTimer := 0
		switch Kind {
			case "newer intent": Panel.RepairGeneration += 1
			case "generation": Panel.Generation += 1
			case "epoch": World.State["generation"] += 1
			case "attempt": World.State["attempt"] := 1
			case "paused": Suspend(true)
			case "closed": World.Native.Closed := true
			case "transition": _LifecycleLatestTransition := {}
		}
	}
}
for _PNL_Kind in ["newer intent", "generation", "epoch", "attempt", "paused", "closed", "transition"]
	Test("panel mutation: a repair is not queued after a change of " . _PNL_Kind . " while dropping",
		_PNL_With.Bind(_PNL_QueueRepairRace.Bind(_PNL_Kind)))

_PNL_QueueRepairUndroppable(World) {
	Panel := World.Panel
	Stale := Map("timer", (*) => 0, "built", false, "resume", 0)
	Panel.RepairRecords[ObjPtr(Stale)] := Stale
	World.OnTimer := Refill
	AssertFalse(Panel._QueueRepair(true))
	AssertFalse(Panel.Repair is Map)

	Refill(Callback, Period) {
		World.OnTimer := 0
		Extra := Map("timer", (*) => 0, "built", false, "resume", 0)
		Panel.RepairRecords[ObjPtr(Extra)] := Extra
	}
}
Test("panel mutation: a ledger that refills while dropping refuses the repair",
	_PNL_With.Bind(_PNL_QueueRepairUndroppable))

_PNL_QueueRepairImmediate(World) {
	AssertTrue(World.Panel._QueueRepair(false))
	AssertEqual(1, World.Builds.Length, "an undeferred repair runs at once")
	AssertEqual(0, World.Arms())
}
Test("panel mutation: an immediate repair runs without a timer", _PNL_With.Bind(_PNL_QueueRepairImmediate))





; ===============================
; ===============================
; ======= 4/ Repair Ticks =======
; ===============================
; ===============================

_PNL_DeferredRepair(World) {
	AssertTrue(World.Panel._QueueRepair(true))
	return World.Panel.Repair
}

_PNL_RepairCurrency(Kind, World) {
	global _LifecycleLatestTransition
	Panel := World.Panel
	Record := _PNL_DeferredRepair(World)
	AssertTrue(Panel._RepairCurrent(Record))
	switch Kind {
		case "no slot": Panel.Repair := 0
		case "other slot": Panel.Repair := Record.Clone()
		case "paused": Suspend(true)
		case "closed": World.Native.Closed := true
		case "generation": Panel.Generation += 1
		case "epoch": World.State["generation"] += 1
		case "intent": Panel.RepairGeneration += 1
		case "transition": _LifecycleLatestTransition := {}
		case "attempt": World.State["attempt"] := 1
	}
	AssertFalse(Panel._RepairCurrent(Record), Kind)
}
for _PNL_Kind in ["no slot", "other slot", "paused", "closed", "generation", "epoch", "intent", "transition", "attempt"]
	Test("panel mutation: a repair is not current after a change of " . _PNL_Kind,
		_PNL_With.Bind(_PNL_RepairCurrency.Bind(_PNL_Kind)))

_PNL_RepairCurrentDispatch(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	AssertTrue(Panel._RepairCurrent(Panel.Preparation), "a view record is judged by its own fence")
	Discovery := _PNL_QueueDiscoveryRecord(World)
	AssertTrue(Panel._RepairCurrent(Discovery), "a discovery record by its own")
}
Test("panel mutation: repair currency follows the record kind", _PNL_With.Bind(_PNL_RepairCurrentDispatch))

_PNL_RepairTickRuns(World) {
	Panel := World.Panel
	Record := _PNL_DeferredRepair(World)
	Callback := Record["timer"]
	_PNL_UnderCritical(() => Panel._RepairTick(Record))
	AssertEqual(1, World.Native.RetryCalls)
	AssertEqual(1, World.Source.AdmitCalls)
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_lifecycle_repaired", World.Builds[1])
	AssertTrue(Record["built"])
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertFalse(Panel.Repair is Map)
	AssertFalse(Record["busy"])
	AssertFalse(World.Timers.Has(ObjPtr(Callback)))
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a repair tick retries debt, admits the source and builds once",
	_PNL_With.Bind(_PNL_RepairTickRuns))

_PNL_RepairTickOutcome(Kind, World) {
	Panel := World.Panel
	Record := _PNL_DeferredRepair(World)
	Arms := World.Arms()
	Log := World.TimerLog.Length
	switch Kind {
		case "busy": Record["busy"] := true
		case "outside the ledger": Panel.RepairRecords.Delete(ObjPtr(Record))
		case "stale": World.State["generation"] += 1
		case "built already": Record["built"] := true
		case "unsettled debt": World.Native.RetryResult := false
		case "refused admission": World.Source.Admitted := false
		case "stale after retry": World.Native.OnRetry := () => World.State["generation"] += 1
		case "stale after admission": World.Source.OnAdmit := () => World.State["generation"] += 1
		case "stale after release": World.OnTimer := StaleOnRelease
		case "refused build": World.BuildAnswer := 0
		case "textual build": World.BuildAnswer := "1"
		case "stale refused build": Panel.Options["build"] := (*) => StaleBuild()
	}
	Panel._RepairTick(Record)
	Built := InStr(Kind, "build") && Kind != "stale refused build" ? 1 : 0
	AssertEqual(Built, World.Builds.Length, Kind)
	Rearmed := (Kind == "unsettled debt" || Kind == "refused admission" || Kind == "refused build"
		|| Kind == "textual build") ? 1 : 0
	AssertEqual(Arms + Rearmed, World.Arms(), Kind)
	switch Kind {
		case "busy", "outside the ledger":
			AssertEqual(Log, World.TimerLog.Length, Kind)
			AssertEqual(0, World.Native.RetryCalls)
			Panel.RepairRecords[ObjPtr(Record)] := Record
		case "stale", "built already":
			AssertEqual(0, Panel.RepairRecords.Count, Kind)
			AssertEqual(0, World.Native.RetryCalls, Kind)
		case "stale after retry":
			AssertEqual(0, World.Source.AdmitCalls, Kind)
			AssertEqual(Log, World.TimerLog.Length, Kind)
		case "stale after admission":
			AssertEqual(Log, World.TimerLog.Length, Kind)
		case "stale after release", "stale refused build":
			AssertFalse(Record["built"], Kind)
		case "refused build", "textual build":
			AssertFalse(Record["built"], Kind)
			AssertEqual(1, Panel.RepairRecords.Count)
	}
	if Kind != "busy"
		AssertFalse(Record["busy"], Kind)

	StaleOnRelease(Callback, Period) {
		if Period == 0
			World.State["generation"] += 1
	}
	StaleBuild() {
		World.State["generation"] += 1
		return 0
	}
}
for _PNL_Kind in ["busy", "outside the ledger", "stale", "built already", "unsettled debt", "refused admission",
	"stale after retry", "stale after admission", "stale after release", "refused build", "textual build",
	"stale refused build"]
	Test("panel mutation: a repair tick on " . _PNL_Kind, _PNL_With.Bind(_PNL_RepairTickOutcome.Bind(_PNL_Kind)))





; ===============================
; ===============================
; ======= 5/ Timer Ledger =======
; ===============================
; ===============================

_PNL_ArmNotHeld(World) {
	Panel := World.Panel
	Record := Map("timer", (*) => 0, "kind", "view")
	AssertTrue(Panel._ArmRepair(Record), "a released record has nothing to arm")
	AssertEqual(0, World.TimerLog.Length)
}
Test("panel mutation: arming a released record touches no timer", _PNL_With.Bind(_PNL_ArmNotHeld))

_PNL_ArmStale(World) {
	Panel := World.Panel
	Record := _PNL_DeferredRepair(World)
	World.TimerLog := []
	World.State["generation"] += 1
	AssertTrue(Panel._ArmRepair(Record))
	AssertEqual(1, World.TimerLog.Length)
	AssertEqual(0, World.TimerLog[1][2], "a stale record is canceled, not armed")
	AssertEqual(0, Panel.RepairRecords.Count)
}
Test("panel mutation: arming a stale record drops it", _PNL_With.Bind(_PNL_ArmStale))

_PNL_ArmStaleAfterArming(World) {
	Panel := World.Panel
	Record := _PNL_DeferredRepair(World)
	Callback := Record["timer"]
	World.TimerLog := []
	World.OnTimer := Cancel
	AssertTrue(Panel._ArmRepair(Record))
	AssertEqual(0, World.TimerLog[World.TimerLog.Length][2], "the late arm is canceled")
	AssertTrue(World.TimerLog[World.TimerLog.Length][1] == Callback)
	AssertFalse(World.Timers.Has(ObjPtr(Callback)))
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertEqual(0, Record["timer"])

	Cancel(Armed, Period) {
		if Period >= 0
			return
		World.OnTimer := 0
		Panel.RepairRecords.Delete(ObjPtr(Record))
		Record["timer"] := 0
		Panel.Repair := 0
	}
}
Test("panel mutation: a record canceled while arming is canceled again", _PNL_With.Bind(_PNL_ArmStaleAfterArming))

_PNL_DropClearsOnlyItsSlots(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Discovery := _PNL_QueueDiscoveryRecord(World)
	Repair := Map("timer", (*) => 0, "built", false, "resume", 0)
	Panel.Repair := Repair
	Panel.RepairRecords[ObjPtr(Repair)] := Repair
	Preparation := Panel.Preparation
	AssertTrue(Panel._DropRepair(Discovery))
	AssertFalse(Panel.Discovery is Map)
	AssertTrue(Panel.Preparation == Preparation)
	AssertTrue(Panel.Repair == Repair)
	AssertTrue(Panel._DropRepair(Repair))
	AssertFalse(Panel.Repair is Map)
	AssertTrue(Panel.Preparation == Preparation)
	Discovery := _PNL_QueueDiscoveryRecord(World)
	AssertTrue(Panel._DropRepair(Preparation))
	AssertFalse(Panel.Preparation is Map)
	AssertTrue(Panel.Discovery == Discovery)
	AssertEqual(0, Preparation["timer"])
	Log := World.TimerLog.Length
	AssertTrue(Panel._DropRepair(Preparation), "a released record is a settled drop")
	AssertEqual(Log, World.TimerLog.Length)
}
Test("panel mutation: a drop releases only its own slot", _PNL_With.Bind(_PNL_DropClearsOnlyItsSlots))

_PNL_DropResumeIntent(Built, Same, Cleared, World) {
	Panel := World.Panel
	Intent := Map("transition", 0)
	Panel.ResumeIntent := Intent
	Record := Map("timer", (*) => 0, "built", Built, "resume", Same ? Intent : 0)
	Panel.RepairRecords[ObjPtr(Record)] := Record
	AssertTrue(Panel._DropRepair(Record))
	AssertEqual(Cleared, !(Panel.ResumeIntent is Map))
}
for _PNL_Case in [[true, true, true], [false, true, false], [true, false, false]]
	Test("panel mutation: a drop consumes the resume intent only for its built record (" . _PNL_Case[1] . _PNL_Case[2] . ")",
		_PNL_With.Bind(_PNL_DropResumeIntent.Bind(_PNL_Case[1], _PNL_Case[2], _PNL_Case[3])))

_PNL_DropAll(World) {
	Panel := World.Panel
	AssertTrue(Panel._DropRepairs())
	Panel._QueuePreparation()
	_PNL_QueueDiscoveryRecord(World)
	AssertTrue(Panel._DropRepairs())
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertEqual(0, World.Timers.Count)
}
Test("panel mutation: dropping every record empties the ledger", _PNL_With.Bind(_PNL_DropAll))

_PNL_TimerPort(World) {
	Panel := World.Panel
	Callback := (*) => 0
	AssertTrue(Panel._RepairTimer(Callback, -5))
	AssertTrue(Panel._RepairTimer(Callback, 0))
	for Period in [1, "0", 1.5] {
		Refused := 0
		try Panel._RepairTimer(Callback, Period)
		catch as Err
			Refused := Err
		AssertTrue(Refused is TypeError, "period " . Period)
		AssertEqual("Panel repair timers require cancellation or a negative one-shot period.", Refused.Message)
	}
	AssertEqual(2, World.TimerLog.Length, "an invalid period never reaches the port")
	for Answer in [0, 2, "1", ""] {
		World.TimerAnswer := Answer
		Refused := 0
		try Panel._RepairTimer(Callback, -5)
		catch as Err
			Refused := Err
		AssertTrue(Refused is Error, "port answer " . Answer)
		AssertEqual("Local server panel repair timer was refused.", Refused.Message)
	}
}
Test("panel mutation: the timer port accepts only one-shots and cancellations", _PNL_With.Bind(_PNL_TimerPort))

_PNL_RealTimer(World) {
	Panel := World.Panel
	Panel.Options.Delete("timer")
	Fired := []
	Once := () => Fired.Push(1)
	Never := () => Fired.Push(2)
	try {
		AssertTrue(Panel._RepairTimer(Once, -20))
		TestTimersHeld(() => (AssertTrue(Panel._RepairTimer(Never, -20)), AssertTrue(Panel._RepairTimer(Never, 0))))
		; host-bound: a real SetTimer is watched past ten periods to prove it never repeats
		Sleep(200)
	} finally {
		SetTimer(Once, 0)
		SetTimer(Never, 0)
	}
	AssertEqual(1, Fired.Length, "one firing: the other was canceled and none repeats")
	AssertEqual(1, Fired[1])
}
Test("panel mutation: without a port the timer is a real one-shot", _PNL_With.Bind(_PNL_RealTimer))





; =======================================
; =======================================
; ======= 6/ Pause And Retirement =======
; =======================================
; =======================================

_PNL_Loaded(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	_PNL_ArmPrepared(World)
	Panel.ResumeIntent := Map("transition", 0)
}

_PNL_AssertRetiredState(Panel) {
	AssertEqual(1, Panel.Generation)
	AssertEqual(0, Panel.View)
	_PNL_AssertNothingPrepared(Panel)
	AssertEqual(0, Panel.ResumeIntent)
	AssertEqual(1, Panel.RepairGeneration)
	AssertEqual(1, Panel.DiscoveryGeneration)
	AssertEqual(0, Panel.RepairRecords.Count)
}

_PNL_Pause(Native, Refill, Expected, World) {
	Panel := World.Panel
	_PNL_Loaded(World)
	World.Native.PauseResult := Native
	if Refill
		World.OnTimer := Refilling
	AssertEqual(Expected, _PNL_UnderCritical(() => Panel.Pause()))
	if !Refill
		_PNL_AssertRetiredState(Panel)
	AssertEqual(1, World.Native.PauseCalls)
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_paused", World.Builds[1])
	_PNL_AssertObservedOutsideCritical(World)

	Refilling(Callback, Period) {
		World.OnTimer := 0
		Extra := Map("timer", (*) => 0, "built", false, "resume", 0)
		Panel.RepairRecords[ObjPtr(Extra)] := Extra
	}
}
Test("panel mutation: a pause retires the view and timers and pauses the native owner",
	_PNL_With.Bind(_PNL_Pause.Bind(true, false, true)))
Test("panel mutation: a pause reports unsettled native work", _PNL_With.Bind(_PNL_Pause.Bind(false, false, false)))
Test("panel mutation: a pause reports unsettled panel timers", _PNL_With.Bind(_PNL_Pause.Bind(true, true, false)))

_PNL_PauseAfterTimerFailure(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	World.TimerAnswer := 0
	AssertThrows(() => Panel.Pause())
	AssertEqual(1, World.Native.PauseCalls, "the native work still pauses")
}
Test("panel mutation: a refused timer stop still pauses the native owner", _PNL_With.Bind(_PNL_PauseAfterTimerFailure))

_PNL_Retire(Shutdown, World) {
	Panel := World.Panel
	_PNL_Loaded(World)
	AssertTrue(_PNL_UnderCritical(() => Panel.Retire(Shutdown)))
	_PNL_AssertRetiredState(Panel)
	AssertEqual(1, World.Native.CancelCalls.Length)
	AssertEqual(Shutdown, World.Native.CancelCalls[1])
	AssertEqual(1, World.Native.RetryCalls)
	AssertEqual(0, World.Builds.Length)
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a retirement cancels the native work reversibly", _PNL_With.Bind(_PNL_Retire.Bind(false)))
Test("panel mutation: a shutdown retirement cancels for good", _PNL_With.Bind(_PNL_Retire.Bind(true)))

_PNL_RetireUnsettled(Kind, World) {
	Panel := World.Panel
	if Kind == "native"
		World.Native.RetryResult := false
	else {
		Panel._QueuePreparation()
		World.OnTimer := Refilling
	}
	AssertFalse(Panel.Retire(false), Kind)

	Refilling(Callback, Period) {
		World.OnTimer := 0
		Extra := Map("timer", (*) => 0, "built", false, "resume", 0)
		Panel.RepairRecords[ObjPtr(Extra)] := Extra
	}
}
Test("panel mutation: a retirement reports unsettled native work", _PNL_With.Bind(_PNL_RetireUnsettled.Bind("native")))
Test("panel mutation: a retirement reports unsettled panel timers", _PNL_With.Bind(_PNL_RetireUnsettled.Bind("timers")))

_PNL_RetireAfterTimerFailure(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	World.TimerAnswer := 0
	AssertThrows(() => Panel.Retire(false))
	AssertEqual(1, World.Native.CancelCalls.Length)
	AssertEqual(1, World.Native.RetryCalls)
}
Test("panel mutation: a refused timer stop still cancels the native work", _PNL_With.Bind(_PNL_RetireAfterTimerFailure))
