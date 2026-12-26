; tests/unit/ai/ui_mutation/browser/test_g8kill_ledger.ahk

; ==============================================================================
; MODULE: Local Server Panel Ledger Reentrancy Tests
; DESCRIPTION:
; Timer ticks that reenter themselves, records that change between a check and
; its claim, and the claims that must run uninterrupted.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Probes =======
; =========================
; =========================

/** A ledger that records whether each write and removal ran under Critical. */
class _G8K_Ledger extends Map {
	Writes := []
	Removals := []
	__Item[Key] {
		get => super[Key]
		set {
			this.Writes.Push(A_IsCritical)
			super[Key] := value
		}
	}
	Delete(Key) {
		this.Removals.Push(A_IsCritical)
		return super.Delete(Key)
	}
}

/** A preparation record that a lifecycle repair drops as soon as it is published. */
class _G8K_DroppedRecord extends Map {
	Has(Key) {
		Present := super.Has(Key)
		if Present && Key == "owner"
			this.Owning._DropRepair(this)
		return Present
	}
}

_G8K_Queued(World) {
	AssertTrue(World.Panel._QueuePreparation())
	return World.Panel.Preparation
}

/** Runs Body with interruptibility on, as the timer callbacks do. */
_G8K_Interruptible(Body) {
	Previous := Critical("Off")
	try return Body.Call()
	finally Critical(Previous)
}





; ==================================
; ==================================
; ======= 2/ Reentrant Ticks =======
; ==================================
; ==================================

_G8K_PreparationReentry(World) {
	Panel := World.Panel
	Record := _G8K_Queued(World)
	Armed := [true]
	Reenter() {
		if Armed.Length {
			Armed.Pop()
			Panel._PreparationTick(Record)
		}
	}
	World.Source.OnAdmit := Reenter
	Panel._PreparationTick(Record)
	AssertEqual(1, World.Source.AdmitCalls, "a running preparation refuses its own reentry")
}
Test("g8kill ledger: a preparation tick does not reenter itself", _PNL_With.Bind(_G8K_PreparationReentry))

_G8K_DiscoveryReentry(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	Record := Panel.Discovery
	Armed := [true]
	Seen := {sweeps: -1}
	Reenter(*) {
		if Armed.Length {
			Armed.Pop()
			Panel._DiscoveryTick(Record)
			Seen.sweeps := World.Native.RescanCalls.Length
		}
	}
	World.Source.OnCurrent := Reenter
	Panel._DiscoveryTick(Record)
	AssertEqual(0, Seen.sweeps, "the nested tick starts no sweep")
	AssertEqual(1, World.Native.RescanCalls.Length)
}
Test("g8kill ledger: a discovery tick does not reenter itself", _PNL_With.Bind(_G8K_DiscoveryReentry))

_G8K_RepairReentry(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueueRepair(true))
	Record := Panel.Repair
	Armed := [true]
	Reenter() {
		if Armed.Length {
			Armed.Pop()
			Panel._RepairTick(Record)
		}
	}
	World.Native.OnRetry := Reenter
	Panel._RepairTick(Record)
	AssertEqual(1, World.Native.RetryCalls, "a running repair refuses its own reentry")
}
Test("g8kill ledger: a repair tick does not reenter itself", _PNL_With.Bind(_G8K_RepairReentry))

_G8K_PreparationTimer(World) {
	Record := _G8K_Queued(World)
	Record["timer"].Call()
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_view_prepared", World.Builds[1])
}
Test("g8kill ledger: the armed preparation callback runs its tick", _PNL_With.Bind(_G8K_PreparationTimer))

_G8K_RepairTimerCallback(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueueRepair(true))
	Panel.Repair["timer"].Call()
	AssertEqual(1, World.Builds.Length)
	AssertEqual("local_servers_lifecycle_repaired", World.Builds[1])
}
Test("g8kill ledger: the armed repair callback runs its tick", _PNL_With.Bind(_G8K_RepairTimerCallback))





; ========================================================
; ========================================================
; ======= 3/ Changes Between A Check And Its Claim =======
; ========================================================
; ========================================================

_G8K_PriorStaleAtClaim(World) {
	Panel := World.Panel
	_G8K_Queued(World)
	Armed := [true]
	Read(*) {
		if Armed.Length {
			Armed.Pop()
			Panel.Generation += 1
		}
		return 55
	}
	World.Native.Controller.DefineProp("Generation", {Get: Read})
	AssertEqual(false, Panel._QueuePreparation(), "a preparation staled after its check is not reused")
}
Test("g8kill ledger: a preparation going stale before the claim is not coalesced", _PNL_With.Bind(_G8K_PriorStaleAtClaim))

_G8K_DiscoveryStaleAtClaim(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	Record := Panel.Discovery
	Reads := {count: 0}
	World.Native.DefineProp("RescanGeneration", {Get: (*) => (++Reads.count <= 2 ? 44 : 45)})
	World.TimerLog := []
	AssertEqual(false, Panel._QueueDiscovery(World.Source.Receipt))
	AssertTrue(Panel.Discovery == Record, "the refusal leaves the record to its own tick")
	AssertEqual(0, World.TimerLog.Length)
}
Test("g8kill ledger: a discovery going stale before the claim is refused untouched", _PNL_With.Bind(_G8K_DiscoveryStaleAtClaim))

_G8K_DroppedAfterPublication(World) {
	Panel := World.Panel
	Base := _G8K_Queued(World)
	Record := _G8K_DroppedRecord()
	Record.Owning := Panel
	for Key, Value in Base
		Record[Key] := Value
	Panel.RepairRecords.Delete(ObjPtr(Base))
	Panel.RepairRecords[ObjPtr(Record)] := Record
	Panel.Preparation := Record
	World.ClearLogs()
	Panel._PreparationTick(Record)
	AssertFalse(Panel.PreparedRows is Array, "a dropped preparation publishes no rows")
	AssertEqual(0, World.Builds.Length)
	AssertEqual("", World.Logged("owner reported"))
}
Test("g8kill ledger: a preparation dropped after its view publishes nothing", _PNL_With.Bind(_G8K_DroppedAfterPublication))

_G8K_UnreadyWithLostSource(World) {
	global _DriverReady
	Panel := World.Panel
	AssertTrue(Panel._QueueDiscovery(World.Source.Receipt))
	Record := Panel.Discovery
	_DriverReady := false
	World.Source.CurrentOk := false
	Calls := World.Source.CurrentCalls
	Arms := World.Arms()
	Panel._DiscoveryTick(Record)
	AssertTrue(Panel.Discovery == Record, "an unready driver keeps the discovery for later")
	AssertEqual(Arms + 1, World.Arms())
	AssertEqual(Calls, World.Source.CurrentCalls, "no source is read before the driver is ready")
}
Test("g8kill ledger: an unready driver defers without reading the source", _PNL_With.Bind(_G8K_UnreadyWithLostSource))

_G8K_RefusedBuildStaled(World) {
	Panel := World.Panel
	AssertTrue(Panel._QueueRepair(true))
	Record := Panel.Repair
	Panel.Options["build"] := (Reason) => (Panel.Generation += 1, 0)
	World.TimerLog := []
	Panel._RepairTick(Record)
	AssertEqual(1, World.TimerLog.Length, "only the one-shot is released")
	AssertEqual(0, World.TimerLog[1][2])
}
Test("g8kill ledger: a build refused after the repair went stale arms nothing", _PNL_With.Bind(_G8K_RefusedBuildStaled))

_G8K_ResumeRepairInterruptible(World) {
	Panel := World.Panel
	World.Transition()
	AssertTrue(Panel.ResumeRequested())
	_G8K_Queued(World)
	Transition := _LifecycleLatestTransition
	World.Observed := []
	_PNL_UnderCritical(() => Panel.ResumeFinished(Transition))
	_PNL_AssertObservedOutsideCritical(World)
}
Test("g8kill ledger: a finished resume runs its cleanup outside an inherited Critical",
	_PNL_With.Bind(_G8K_ResumeRepairInterruptible))





; =======================================
; =======================================
; ======= 4/ Uninterrupted Claims =======
; =======================================
; =======================================

_G8K_AssertAllCritical(Seen, Label) {
	AssertTrue(Seen.Length > 0, Label . " was observed")
	for Value in Seen
		AssertTrue(Value != 0, Label . " runs under Critical")
}

_G8K_ViewClaim(World) {
	Panel := World.Panel
	Record := _G8K_Queued(World)
	Cache := World.Native.Cache
	Seen := []
	After := {on: false}
	Read(*) {
		if After.on
			Seen.Push(A_IsCritical)
		return Cache
	}
	World.Native.DefineProp("Cache", {Get: Read})
	; The last source check precedes the publication claim.
	World.Source.OnCurrent := (*) => After.on := true
	Panel._PrepareRows(Record)
	AssertTrue(Record.Has("owner"))
	_G8K_AssertAllCritical(Seen, "the view publication check")
}
Test("g8kill ledger: a view is published under Critical", _PNL_With.Bind(_G8K_ViewClaim))

_G8K_PreparedRowsClaim(World) {
	Panel := World.Panel
	Record := _G8K_Queued(World)
	Cache := World.Native.Cache
	Seen := []
	Released := {on: false}
	Read(*) {
		if Released.on
			Seen.Push(A_IsCritical)
		return Cache
	}
	World.Native.DefineProp("Cache", {Get: Read})
	World.OnTimer := (Callback, Period) => (Period == 0 ? Released.on := true : 0)
	_G8K_Interruptible(() => Panel._PreparationTick(Record))
	AssertTrue(Panel.PreparedRows is Array)
	_G8K_AssertAllCritical(Seen, "the prepared rows check")
}
Test("g8kill ledger: prepared rows are claimed under Critical", _PNL_With.Bind(_G8K_PreparedRowsClaim))

_G8K_RepairClaim(World) {
	Panel := World.Panel
	Seen := []
	World.Native.DefineProp("Closed", {Get: (*) => (Seen.Push(A_IsCritical), false)})
	_G8K_Interruptible(() => Panel._QueueRepair(true))
	AssertTrue(Seen.Length > 1)
	AssertTrue(Seen[1] != 0, "the repair record is claimed under Critical")
}
Test("g8kill ledger: a repair record is claimed under Critical", _PNL_With.Bind(_G8K_RepairClaim))

_G8K_RestoreClaim(World) {
	Panel := World.Panel
	Ledger := _G8K_Ledger()
	Panel.RepairRecords := Ledger
	World.OnTimer := (Callback, Period) => (Period < 0 ? Panel.Generation += 1 : 0)
	_G8K_Interruptible(() => Panel._QueuePreparation())
	AssertEqual(2, Ledger.Writes.Length, "the cancelled record is restored as cleanup debt")
	_G8K_AssertAllCritical(Ledger.Writes, "a ledger write")
}
Test("g8kill ledger: a record armed after its cancellation is restored under Critical",
	_PNL_With.Bind(_G8K_RestoreClaim))

_G8K_RemovalClaim(World) {
	Panel := World.Panel
	Ledger := _G8K_Ledger()
	Panel.RepairRecords := Ledger
	Record := _G8K_Queued(World)
	_G8K_Interruptible(() => Panel._DropRepair(Record))
	AssertEqual(0, Ledger.Count)
	_G8K_AssertAllCritical(Ledger.Removals, "a ledger removal")
}
Test("g8kill ledger: a record leaves the ledger under Critical", _PNL_With.Bind(_G8K_RemovalClaim))
