; tests/unit/ai/servers/local_models/test_servers_owner_edges.ahk

; ==============================================================================
; MODULE: Local Servers Owner Edges (Windows)
; DESCRIPTION:
; What a retired search or row keeps, what a stop answers when a request or a
; timer refuses to end, and the state another thread may never see half
; written. The scripted ports are those of test_local_server_sweep_contract.ahk.
;
; ROOT CAUSE ENCODED:
; A retired job that keeps its callbacks holds the keys and results of a search
; the user already left; a stop that says "done" too early lets the driver exit
; over a request still in flight.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Atomic Writes =======
; ================================
; ================================

; Notes in Levels the A_IsCritical of each write of Object's field Name.
_LSOE_WatchField(Object, Name, Levels) {
	Object.DefineProp(Name, {Get: _LSOE_ReadField.Bind(Object.%Name%, State := {}), Set: _LSOE_WriteField.Bind(State, Levels)})
}
_LSOE_ReadField(Initial, State, Object) {
	return State.HasOwnProp("Value") ? State.Value : Initial
}
_LSOE_WriteField(State, Levels, Object, Value) {
	Levels.Push(A_IsCritical)
	State.Value := Value
}

; The same for the keys of a Map: Name limits it to one key, "" takes them all.
_LSOE_WatchKeys(Target, Name, Levels) {
	; Two watches of one Map follow each other.
	Native := (Target.HasOwnProp("__Item") ? Target : Map.Prototype).GetOwnPropDesc("__Item")
	Target.DefineProp("__Item", {Get: Native.Get, Set: _LSOE_WriteKey.Bind(Native.Set, Name, Levels)})
}
_LSOE_WriteKey(Write, Name, Levels, Target, Value, Key) {
	if Name == "" || Key == Name
		Levels.Push(A_IsCritical)
	Write.Call(Target, Value, Key)
}

_LSOE_AssertAtomic(Levels, Count, What) {
	AssertEqual(Count, Levels.Length, What . " is written")
	for Level in Levels
		AssertTrue(Level > 0, What . " is written where no other thread runs")
}

_LSOE_AtomicSearch(World) {
	Queue := [], Sweeps := []
	_LSOE_WatchField(World.Native, "QueuedRescan", Queue)
	_LSOE_WatchField(World.Native, "Sweeps", Sweeps)
	AssertEqual(true, World.Native.Rescan())
	_LSOE_AssertAtomic(Queue, 1, "the waiting search")
	_LSOE_AssertAtomic(Sweeps, 1, "the running search")
}
Test("local server owner edges: a search registers itself in one step", _LSWC_With.Bind(_LSOE_AtomicSearch))

_LSOE_AtomicProbe(World) {
	Phases := [], Releases := []
	World.Arm("probe", 1, () => (_LSOE_WatchKeys(World.Native.Jobs["alpha"], "phase", Phases),
		_LSOE_WatchKeys(World.Native.Jobs["alpha"], "timer", Releases)))
	World.Native.Rescan()
	AssertEqual("active", World.Native.Jobs["alpha"]["phase"])
	_LSOE_AssertAtomic(Phases, 1, "the sent probe")
	World.Transport.Answer(1, 200, "m")
	_LSOE_AssertAtomic(Releases, 1, "the released timer")
	_LSOE_AssertAtomic(Phases, 2, "the end of the probe")
}
Test("local server owner edges: a probe changes state in one step", _LSWC_With.Bind(_LSOE_AtomicProbe))

_LSOE_AtomicPoll(World) {
	World.Native.Rescan()
	Busy := []
	_LSOE_WatchKeys(World.Native.Jobs["alpha"], "busy", Busy)
	World.Tick("alpha")
	_LSOE_AssertAtomic(Busy, 2, "the turn of a poll")
}
Test("local server owner edges: a poll takes and gives its turn back in one step", _LSWC_With.Bind(_LSOE_AtomicPoll))

; The poll of a waiting job reads the request in its way where nothing else runs.
_LSOE_AtomicWait(World) {
	World.Native.Rescan()
	World.Native.Jobs["alpha"]["phase"] := "waiting"
	Reads := []
	World.Native.Models.Records.DefineProp("Get", {Call: _LSOE_ReadRecord.Bind(Reads)})
	World.Tick("alpha")
	AssertTrue(Reads.Length > 0)
	AssertTrue(Reads[1] > 0, "the request in the way is read where no other thread runs")
}
_LSOE_ReadRecord(Reads, Records, Key, Default := 0) {
	Reads.Push(A_IsCritical)
	return Map.Prototype.Get.Call(Records, Key, Default)
}
Test("local server owner edges: a waiting poll reads the request in its way in one step", _LSWC_With.Bind(_LSOE_AtomicWait))

_LSOE_AtomicView(World) {
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
	World.Sweep()
	Rows := [], Views := []
	_LSOE_WatchKeys(World.Native.Views, "", Rows)
	World.Native.Capture("alpha")
	_LSOE_AssertAtomic(Rows, 1, "a captured row")
	_LSOE_WatchField(World.Native, "Views", Views)
	AssertEqual(false, World.Native.CaptureView({Generation: 1})["stale"])
	_LSOE_AssertAtomic(Views, 1, "a captured menu")
}
Test("local server owner edges: a row and a menu are published in one step", _LSWC_With.Bind(_LSOE_AtomicView))

_LSOE_AtomicChange(Saved, World) {
	AssertFalse(World.Native.WriteClaim is Map, "nobody writes yet")
	if Saved
		World.Entries["alpha"] := _LSWC_Entry()
	Receipt := World.Native.Capture("alpha")
	Generations := [], Turns := []
	_LSOE_WatchField(World.Native, "ConfigurationGeneration", Generations)
	_LSOE_WatchField(World.Native, "Writing", Turns)
	AssertTrue(World.Native.Apply(Receipt, Map("token", "new")) is Map)
	_LSOE_AssertAtomic(Generations, 1, "the changed configuration")
	_LSOE_AssertAtomic(Turns, 2, "the writer's turn")
}
Test("local server owner edges: a typed field is kept in one step", _LSWC_With.Bind(_LSOE_AtomicChange.Bind(false)))
Test("local server owner edges: a saved change is recorded in one step", _LSWC_With.Bind(_LSOE_AtomicChange.Bind(true)))





; ===================================
; ===================================
; ======= 2/ What Is Released =======
; ===================================
; ===================================

; A job that is over holds neither callback, timer nor successor.
_LSOE_AssertReleased(Job, What) {
	for Key in ["settle", "successor"]
		AssertEqual(0, Job[Key], What . ": " . Key)
	AssertEqual("cancelled", Job["phase"], What)
}

_LSOE_Answered(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"]
	World.Transport.Answer(1, 200, "m")
	_LSOE_AssertReleased(Job, "an answered probe")
	AssertEqual(0, Job["timer"], "its poll holds it no more")
}
Test("local server owner edges: an answered probe lets its search go", _LSWC_With.Bind(_LSOE_Answered))

_LSOE_Replaced(World) {
	World.Native.Rescan()
	Old := World.Native.Jobs["alpha"]
	World.Transport.Settles := false
	World.Native.Rescan()
	AssertEqual(0, Old["settle"], "a replaced probe answers nobody")
	AssertTrue(Old["successor"] is Map, "it hands its server over once it ends")
	World.Transport.Settles := true
	World.Tick("alpha")
	_LSOE_AssertReleased(Old, "a replaced probe")
	AssertEqual(0, Old["timer"])
	AssertFalse(World.Native.Jobs["alpha"] == Old)
}
Test("local server owner edges: a replaced probe hands over and keeps nothing", _LSWC_With.Bind(_LSOE_Replaced))

; The request of a probe whose poll is still running is ended at once.
_LSOE_ReplacedBusy(World) {
	World.Native.Rescan()
	World.Native.Jobs["alpha"]["busy"] := true
	World.Native.Rescan()
	AssertEqual("alpha", World.Transport.Cancels[1], "the older request does not wait for its poll")
	AssertEqual(1, _LSOE_CountOf(World.Transport.Cancels, "alpha"))
}
_LSOE_CountOf(Items, Wanted) {
	Count := 0
	for Item in Items
		Count += Item == Wanted
	return Count
}
Test("local server owner edges: a replaced probe is cancelled while its poll runs", _LSWC_With.Bind(_LSOE_ReplacedBusy))

_LSOE_Discarded(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"]
	World.Transport.Settles := false
	World.Change("source")
	World.Transport.Answer(2, 401)
	_LSOE_AssertReleased(Job, "a probe of a changed source")
	AssertEqual(true, World.Native.Jobs.Has("alpha"), "its request is still owed")
}
Test("local server owner edges: a discarded search keeps no callback", _LSWC_With.Bind(_LSOE_Discarded))

_LSOE_Stopped(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"]
	World.Transport.Settles := false
	World.Native.Rescan()
	AssertTrue(Job["successor"] is Map)
	AssertEqual(false, World.Call("Cancel"), "a request that refuses to end is still owed")
	_LSOE_AssertReleased(Job, "a stopped probe")
	Armed := World.TimerCalls.Length
	World.Tick("alpha")
	AssertEqual(Armed + 1, World.TimerCalls.Length)
	AssertEqual(-20, World.TimerCalls[Armed + 1]["period"], "its end is asked again at the next poll")
	World.Transport.Settles := true
	World.Tick("alpha")
	AssertEqual(false, World.Native.Jobs.Has("alpha"))
}
Test("local server owner edges: a stopped search keeps only the request it owes", _LSWC_With.Bind(_LSOE_Stopped))

_LSOE_StoppedOnce(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"]
	World.Transport.Settles := false
	AssertEqual(false, World.Call("Cancel"))
	_LSOE_AssertReleased(Job, "a stopped probe nothing replaced")
}
Test("local server owner edges: a stopped search answers nobody", _LSWC_With.Bind(_LSOE_StoppedOnce))

_LSOE_Rows(World) {
	World.Sweep()
	World.Native.Capture("alpha")
	World.Native.BeginView()
	AssertEqual(0, World.Native.Views.Count, "a new menu holds no older row")
	_LSVC_RowsWorld(World)
	World.Native.Capture("alpha")
	World.NextServers["alpha"]["label"] := "Renamed"
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(0, World.Native.Views.Count, "changed rows hold no older one")
	AssertFalse(World.Native.Cache is Map, "nor their results")
}
Test("local server owner edges: older rows and their keys are let go", _LSWC_With.Bind(_LSOE_Rows))





; ====================================
; ====================================
; ======= 3/ What Is Overtaken =======
; ====================================
; ====================================

_LSOE_TimerRefused(World) {
	World.Native.Rescan()
	World.TimerVerdict := false
	AssertEqual(false, World.Call("Cancel"), "a poll that refuses to stop is still owed")
	AssertEqual(2, World.Native.Jobs.Count)
	World.TimerVerdict := true
	AssertEqual(true, World.Call("RetryPending"))
	_LSWC_AssertIdle(World)
}
Test("local server owner edges: a stop is not over while a poll refuses to stop", _LSWC_With.Bind(_LSOE_TimerRefused))

; Another thread ends the job while its poll is being stopped.
_LSOE_DropOvertaken(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"]
	World.ArmChange("timer", 1, "slot")
	AssertEqual(false, World.Native._DropJob(Job), "the job was already taken")
	AssertEqual(false, World.Native.Jobs.Has("alpha"))
	AssertTrue(HasMethod(Job["timer"], "Call"), "nothing of it is touched twice")
}
Test("local server owner edges: a job ended elsewhere is not ended twice", _LSWC_With.Bind(_LSOE_DropOvertaken))

; The job changes right after its last check, before its answer is claimed.
_LSOE_SettleOvertaken(Kind, World) {
	World.Native.Rescan()
	_LSWC_Interrupt(World, "_CurrentJob", 1, ObjBindMethod(World, "Change", Kind))
	Settled := []
	Job := World.Native.Jobs["alpha"]
	Job["settle"] := (Response) => Settled.Push(Response)
	World.Native._SettleJob(Job, Map("ok", true, "status", 200, "body", "{}"))
	AssertEqual(0, Settled.Length, "an answer overtaken by another thread reaches nobody")
}
for Kind in ["slot", "cancelled"]
	Test("local server owner edges: an answer is not delivered after a " . Kind . " change", _LSWC_With.Bind(_LSOE_SettleOvertaken.Bind(Kind)))

_LSOE_SetupSuperseded(World) {
	World.ArmChange("admit", 2, "intent")
	AssertEqual(false, World.Native.Rescan(), "a search withdrawn during its admission did not start")
	AssertEqual(0, World.Count("capture"))
}
Test("local server owner edges: a search withdrawn during its admission is refused", _LSWC_With.Bind(_LSOE_SetupSuperseded))

_LSOE_StopDropsWaiting(World) {
	Waiting := []
	World.Arm("capture", 1, () => (World.Native.Rescan(), Waiting.Push(World.Native.QueuedRescan is Map),
		World.Native.Cancel(), Waiting.Push(World.Native.QueuedRescan is Map)))
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(true, Waiting[1])
	AssertEqual(false, Waiting[2], "a stop withdraws the search that waits")
	AssertEqual(0, World.Transport.Probes.Length)
}
Test("local server owner edges: a stop withdraws the waiting search", _LSWC_With.Bind(_LSOE_StopDropsWaiting))

; A search asked while a waiting one is served waits in its turn.
_LSOE_StillBusy(World) {
	Waiting := []
	World.Arm("capture", 1, () => (World.Native.Rescan(),
		World.Arm("capture", 1, () => (World.Native.Rescan(), Waiting.Push(World.Native.QueuedRescan is Map)))))
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, Waiting.Length)
	AssertEqual(true, Waiting[1], "the second search does not start inside the first")
	AssertEqual(3, World.Count("capture"), "each search is served once")
	AssertEqual(false, World.Native.RescanBusy)
}
Test("local server owner edges: a search asked during a waiting one waits too", _LSWC_With.Bind(_LSOE_StillBusy))

; The owner closes while the rows of a changed catalogue are read.
_LSOE_RowsClosed(World) {
	_LSVC_RowsWorld(World)
	World.NextOrder := ["beta", "alpha"]
	_LSWC_Interrupt(World, "_Call", 1, ObjBindMethod(World, "Change", "closed"))
	AssertEqual(false, World.Native._RefreshViews({Generation: 1}))
	AssertEqual("alpha", World.Native.Order[1], "a closed owner adopts no row")
	AssertEqual("alpha", World.Native.Controller.Order[1])
}
Test("local server owner edges: a closed owner adopts no new row", _LSWC_With.Bind(_LSOE_RowsClosed))

_LSOE_PublishedUnasked(World) {
	World.Native._Published(World.Native.Controller.Results, true)
	AssertEqual(0, World.Published.Length)
	AssertFalse(World.Native.Cache is Map, "results nobody asked for are not kept")
}
Test("local server owner edges: results without a search are dropped", _LSWC_With.Bind(_LSOE_PublishedUnasked))

_LSOE_RetryLevel(World) {
	Levels := []
	World.Transport.DefineProp("RetryPending", {Call: (*) => (Levels.Push(A_IsCritical), true)})
	AssertEqual(true, World.Call("RetryPending"))
	AssertEqual(1, Levels.Length)
	AssertEqual(0, Levels[1], "a retry lets the keyboard through")
}
Test("local server owner edges: a retry runs outside the caller's Critical", _LSWC_With.Bind(_LSOE_RetryLevel))
