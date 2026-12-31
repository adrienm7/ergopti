; tests/fixtures/metrics/system/system_answers_body.ahk

; ==============================================================================
; MODULE: System Answer Cases
; DESCRIPTION:
; Locks, sleeps, keep-awake times and exits: what each step answers exactly, and
; the fixed reason logged once when a row could not be written.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../journal/keystats_core.ahk

; An owner over a clock, a journal and a permission a case drives.
class Fake {
	Tick := 0, Allowed := true, Rows := "", Asked := 0
	OnClock := (*) => 0
	OnAppend := (Entry, Guard, Commit) => (Commit(), true)

	__New() {
		this.Owner := KLSystemEventOwner(() => ((this.OnClock)(), Map("tick", this.Tick, "timestamp", "t" . this.Tick)),
			ObjBindMethod(this, "Append"), () => (this.Asked += 1, this.Allowed))
	}
	Append(Entry, Guard, Commit) {
		this.Rows .= Entry["action"] . (Entry.Has("kind") ? " " . Entry["kind"] . " " . Entry["duration_ms"] : "") . " " . Entry["timestamp"] . ", "
		return (this.OnAppend)(Entry, Guard, Commit)
	}
	At(Tick) => (this.Tick := Tick, this.Owner)
	Left() => this.Owner.Pending.Length . " " . this.Owner.LastFailure
}
Fields(Of, Names*) {
	Text := ""
	for Name in Names
		Text .= (A_Index > 1 ? " " : "") . (IsObject(Of.%Name%) ? Type(Of.%Name%) : Of.%Name%)
	return Text
}
Refusal(Callback) {
	try Callback()
	catch Error as Failure
		return Type(Failure) . ": " . Failure.Message
	return ""
}
Broken(Text) {
	throw Error(Text)
}

; The driver's own owner of these events, started over the real journal.
Started() {
	KLWatch.system_events := false
	Same(true, _KL_Watchers_SystemStart())
	return KLWatch.system_events
}
Wrote() {
	Text := ""
	for Row in Keystats._pending_entries
		Text .= (A_Index > 1 ? ", " : "") . Row.Get("action", Row["type"]) . (Row.Has("kind") ? " " . Row["kind"] : "")
	Keystats._pending_entries := []
	return Text
}
Incomplete(Reason) => Logged("error Keystats System event delivery remains incomplete: " . Reason . ".")





; ============================
; ============================
; ======= 1/ Intervals =======
; ============================
; ============================

Case_Intervals() {
	Of := KLSystemIntervals()
	State() => Fields(Of, "Generation", "Locked", "Sleeping") . " <" . Of.Kind . "> " . Of.Since . " " . Of.LastTick
	Told(Done) => (IsObject(Done) ? Done["kind"] . " " . Done["duration_ms"] : Done) . " | " . State()
	Same("1 0 0 <> 0 0", State())
	Same("0 | 1 1 0 <lock> 5 5", Told(Of.Observe("lock", 5)))
	Same("0 | 1 1 0 <lock> 5 7", Told(Of.Observe("lock", 7)))
	Same("lock 4 | 1 1 1 <sleep> 9 9", Told(Of.Observe("sleep", 9)))
	Same("0 | 1 0 1 <sleep> 9 9", Told(Of.Observe("unlock", 9)))
	Same("0 | 1 0 0 <> 9 9", Told(Of.Observe("wake", 9)), "a sleep of no time")
	Same("0 | 1 0 0 <> 12 12", Told(Of.Finish(12)))
	Of.Observe("lock", 13), Of.Observe("sleep", 13)
	Same("sleep 1 | 1 0 0 <> 14 14", Told(Of.Finish(14)))
	Same("0 | 1 0 0 <> 14 14", Told(Of.Finish(14)))
	Of.Observe("sleep", 20), Of.Observe("lock", 21), Of.Reset()
	Same("2 0 0 <> 0 0", State())
	Of.Observe("lock", 5)
	Clock := "ValueError: System intervals require a monotonic integer clock."
	Same(Clock . Clock . Clock, Refusal(() => Of.Observe("lock", 4)) . Refusal(() => Of.Observe("lock", "5")) . Refusal(() => Of.Finish(4)))
	Same("ValueError: Unknown system interval transition.", Refusal(() => Of.Observe("Lock", 6)))
	Same("2 1 0 <lock> 5 5", State())
}





; ========================
; ========================
; ======= 2/ Owner =======
; ========================
; ========================

Case_Owner() {
	Of := Fake()
	Same("0 0 0 ", Fields(Of.Owner, "Draining", "Stopping", "Stopped", "LastFailure"))
	Same("2 1", KLSystemEventOwner.APPEND_RETRY . " " . Of.Owner.Intervals.Generation)
	Same("1 1 1 0 ", Of.At(5).Observe("lock") . " " . Of.At(9).Observe("unlock") . " " . Of.At(9).RecordCompleted(Map("kind", "awake", "duration_ms", 3)) . " " . Of.Left())
	Same("lock t5, unlock t9, passive_period lock 4 t9, passive_period awake 3 t9, ", Of.Rows)
	Of.Allowed := false
	Same("1 0 ", Of.At(10).Observe("lock") . " " . Of.Left())
	Same("0 1 collection-paused", Of.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 3)) . " " . Of.Left())
	Same("0 1 collection-paused", Of.Owner.Observe("unlock") . " " . Of.Left())
	Same("0 1 collection-paused", Of.Owner.Drain() . " " . Of.Left())
	Of.Allowed := true
	Same("1 0 ", Of.Owner.Drain() . " " . Of.Left())
	Of.Owner.LastFailure := "old", Of.Allowed := false
	Same("1 0 ", Of.Owner.Drain() . " " . Of.Left())
	Of := Fake(), Of.OnClock := () => Of.Owner.Pause()
	Same("0 0 0 ", Of.Owner.Observe("lock") . " " . Of.Owner.Intervals.Locked . " " . Of.Left(), "a pause while the clock was read")
	Same("0 0", Of.Owner.Stop() . " " . Of.Owner.Stopping)
	Of.OnClock := (*) => 0, Of.Owner.Enqueue("lock", Map(), "t"), Of.Owner.Intervals.Observe("lock", 5)
	Of.Owner.Reset()
	Same("0  0 4", Of.Left() . " " . Of.Owner.Intervals.Locked . " " . Of.Owner.Intervals.Generation)
}

Case_OwnerRefusals() {
	Run_(OnAppend) {
		Of := Fake(), Of.OnAppend := OnAppend
		return Of.Owner.Observe("lock") . " " . Of.Left() . " " . Of.Owner.Draining
	}
	Same("0 1 append-exception 0", Run_((*) => Broken("disk")))
	Same("0 0 append-exception 0", Run_((Entry, Guard, Commit) => (Commit(), Broken("disk"))))
	Same("0 1 publication-invalidated 0", Run_((*) => 2))
	Same("0 1 append-contract 0", Run_((*) => 1))
	Same("0 0 append-contract 0", Run_((Entry, Guard, Commit) => (Commit(), 0)))
	Same("0 1 append-contract 0", Run_((*) => ""))
	Same("1 0  0", Run_((*) => 0))
	; A row that asks for another delivery while it is written
	Of := Fake()
	Of.OnAppend := (Entry, Guard, Commit) => (Of.Inner := Of.Owner.Drain() . " " . Of.Owner.Stop() . " " . Of.Owner.Stopped, Commit(), 1)
	Same("1 1 0 0", Of.Owner.Observe("lock") . " " . Of.Inner)
	Of.OnAppend := (*) => 2
	Same("1 1", Of.Owner.Stop() . " " . Of.Owner.Stop())
	Of := Fake(), Of.Owner.Observe("lock"), Of.OnAppend := (*) => 2
	Same("0 1 0 1 publication-invalidated", Of.At(4).Stop() . " " . Of.Owner.Stopping . " " . Of.Owner.Stopped . " " . Of.Left())
	Same("Error: A stopped system event owner cannot observe transitions.", Refusal(() => Of.Owner.Observe("lock")))
	Of := Fake(), Of.Owner.Stopped := true
	Same("Error: A stopped system event owner cannot observe transitions.", Refusal(() => Of.Owner.Observe("lock")))
	Same("Error: A stopped system event owner cannot record a measurement.", Refusal(() => Of.Owner.RecordCompleted(Map("kind", "awake", "duration_ms", 1))))
}

Case_OwnerRecord() {
	Of := Fake(), Of.Owner.Enqueue("lock", Map(), "t")
	Record := Of.Owner.Pending[1]
	Ask(Generation := 1, Which := Record) => Of.Owner.IsCurrent(Which, Generation)
	Same("1 0 0", Ask() . " " . Ask(2) . " " . Ask(1, Map()))
	Of.Allowed := false
	Same(false, Ask())
	Of.Allowed := true, Of.Owner.Stopped := true
	Same(false, Ask())
	Of.Owner.Stopped := false
	Same("Error: An invalidated system event cannot commit. 0", Refusal(() => Of.Owner.Commit(Record, 2)) . " " . Record["committed"])
	Of.Owner.Commit(Record, 1)
	Same(1, Record["committed"])
	Of.Owner.RemoveHead(Record), Of.Owner.RemoveHead(Record)
	Same("0 0", Of.Owner.Pending.Length . " " . Ask())
}





; =========================
; =========================
; ======= 3/ Driver =======
; =========================
; =========================

Case_Start() {
	Child.clock := "2026-01-02 03:04:05.006"
	Same(1, KL_Watchers_ResetSystemIntervals())
	KLWatch.system_failure_reported := true
	Owner := Started()
	Same("0 1 1", KLWatch.system_failure_reported . " " . _KL_Watchers_SystemStart() . " " . (KLWatch.system_events == Owner))
	Frame := Owner.Capture(), Now := DllCall("GetTickCount64", "UInt64")
	Same("2026-01-02 03:04:05.006 Integer", Frame["timestamp"] . " " . Type(Frame["tick"]))
	Same(1, Frame["tick"] <= Now && Now - Frame["tick"] < 5000)
	Same(1, Owner.AllowedFn.Call())
	Suspend(true)
	try {
		Same(0, Owner.AllowedFn.Call())
		Keystats._shutting_down := true
		Same(1, Owner.AllowedFn.Call())
	} finally Suspend(false)
	Owner.Stopping := true
	Same("0 1", _KL_Watchers_SystemStart() . " " . (KLWatch.system_events == Owner))
	Owner.Stopped := true
	Same("1 0", _KL_Watchers_SystemStart() . " " . (KLWatch.system_events == Owner))
	KLWatch.system_events.Intervals.Observe("lock", 5), KLHook.passive := Map("system", true)
	Same("1 0 0 2", KL_Watchers_ResetSystemIntervals() . " " . KLHook.passive.Count . " " . KLWatch.system_events.Intervals.Locked . " "
		. KLWatch.system_events.Intervals.Generation)
}

Case_Append() {
	Told := ""
	Try_(Entry, Guard := () => true) => _KL_SystemEventAppend(Entry, Guard, () => Told .= "commit ")
	Same("1 commit  lock", Try_(Map("type", "system_event", "action", "lock")) . " " . Told . " " . Wrote())
	Same("2 commit  ", Try_(Map("type", "system_event"), () => false) . " " . Told . " " . Wrote(), "a pause: later")
	Same("0 commit  ", Try_(Map("action", "lock")) . " " . Told . " " . Wrote(), "no event: never")
}

Case_Result() {
	Same("1 1 0", _KL_Watchers_SystemResult(true) . " " . _KL_Watchers_SystemResult(1, "x") . " " . Logged(""))
	Same("0 1", _KL_Watchers_SystemResult(false, "why") . " " . KLWatch.system_failure_reported)
	Same(1, Incomplete("why"))
	Same("0 0", _KL_Watchers_SystemResult(false, "other") . " " . Child.logs.Length, "told once")
	Same("1 0", _KL_Watchers_SystemResult(true) . " " . KLWatch.system_failure_reported)
	Same("0 1", _KL_Watchers_SystemResult(false) . " " . Incomplete(""))
}

Case_Observe() {
	Same("0 1", _KL_Watchers_SystemObserve("lock") . " " . Incomplete("owner-uninitialized"))
	Owner := Started()
	Same("1 1 lock", _KL_Watchers_SystemObserve("lock") . " " . KLHook.passive.Count . " " . Wrote())
	Same("1 0", _KL_Watchers_SystemObserve("unlock") . " " . KLHook.passive.Count)
	Same("0 1", _KL_Watchers_SystemObserve("nap") . " " . Incomplete("observation-exception"))
	Same(1, _KL_Watchers_SystemObserve("lock"))
	Owner.AppendFn := (*) => 2
	Same("0 1 1", _KL_Watchers_SystemObserve("unlock") . " " . KLWatch.system_failure_reported . " " . Incomplete("publication-invalidated"))
}

Case_Awake() {
	Refused := "ValueError: A keep-awake session needs a non-negative integer duration."
	Same(Refused . Refused, Refusal(() => KL_RecordAwakeSession("5")) . Refusal(() => KL_RecordAwakeSession(-1)))
	Same("0 1", KL_RecordAwakeSession(5) . " " . Incomplete("owner-uninitialized"))
	Keystats.initialized := false
	Same("1 0", KL_RecordAwakeSession(5) . " " . Child.logs.Length)
	Keystats.initialized := true
	Owner := Started()
	Same("1 passive_period awake", KL_RecordAwakeSession(0) . " " . Wrote())
	Suspend(true)
	try Same("1 1 0 0", KL_RecordAwakeSession(5) . " " . Owner.Pending.Length . " " . KLWatch.system_failure_reported . " " . Child.logs.Length, "a pause is no failure")
	finally Suspend(false)
	Owner.AppendFn := (*) => 2
	Same("0 1", KL_RecordAwakeSession(5) . " " . Incomplete("publication-invalidated"))
	KLWatch.system_failure_reported := false, Owner.ClockFn := (*) => Broken("no clock")
	Same("0 1", KL_RecordAwakeSession(5) . " " . Incomplete("record-exception"))
}

Case_Drain() {
	Same("1 1", _KL_Watchers_SystemDrain() . " " . _KL_Watchers_SystemDrain(true))
	Owner := Started()
	Owner.Enqueue("lock", Map(), "t")
	Same("1 lock 0", _KL_Watchers_SystemDrain() . " " . Wrote() . " " . Owner.Stopping, "a drain ends nothing")
	Owner.Draining := true
	Same("0 1", _KL_Watchers_SystemDrain(true) . " " . Incomplete("active-drain"))
	Owner.Draining := false
	Same("1 1 0", _KL_Watchers_SystemDrain(true) . " " . Owner.Stopped . " " . KLWatch.system_failure_reported)
	Owner := Started(), Owner.AppendFn := (*) => 2, Owner.Enqueue("lock", Map(), "t")
	Same("0 1", _KL_Watchers_SystemDrain() . " " . Incomplete("publication-invalidated"))
	Owner := Started(), Owner.AllowedFn := (*) => Broken("no")
	Same("0 1", _KL_Watchers_SystemDrain() . " " . Incomplete("drain-exception"))
}

; An exit during a pause writes what ended before it and measures nothing of it.
Case_DrainPaused() {
	Stop_(Stopping, Paused) {
		Keystats._shutting_down := false
		Owner := Started()
		_KL_Watchers_SystemObserve("lock"), Wrote()
		Owner.Intervals.Since -= 10, Owner.Stopping := Stopping
		Keystats._shutting_down := true
		Suspend(Paused)
		try return _KL_Watchers_SystemDrain(true) . " " . Owner.Intervals.Generation . " " . Wrote()
		finally Suspend(false)
	}
	Same("1 2 ", Stop_(false, true))
	Same("1 1 passive_period lock", Stop_(false, false))
	Same("1 1 ", Stop_(true, true))
	; A plain look in a pause keeps the rows for later
	Owner := Started(), Keystats._shutting_down := false, Owner.Enqueue("lock", Map(), "t")
	Suspend(true)
	try Same("0 1", _KL_Watchers_SystemDrain() . " " . Incomplete("collection-paused"))
	finally Suspend(false)
}





; =======================
; =======================
; ======= 4/ Exit =======
; =======================
; =======================

Case_Health() {
	Keystats.health_events_session := 4, Keystats.health_privacy_hits := 6
	KL_RecordPrivacyHit()
	Text(Args*) {
		Snapshot := KL_HealthSnapshot(Args*), Said := ""
		for Name, Value in Snapshot
			Said .= Name . "=" . (Name == "today_log" ? Value == Keystats.today_log_path : Value) . " "
		return Said
	}
	Same("enabled=1 events_session=4 privacy_hits=7 today_log=1 wpm=n/a ", Text())
	Keystats.initialized := false
	Same("enabled=0 events_session=4 privacy_hits=7 today_log=1 wpm=62.5 ", Text(() => Map("wpm", 62.5)))
	Same("n/a n/a", KL_HealthSnapshot(() => 62)["wpm"] . " " . KL_HealthSnapshot(() => Map("speed", 62))["wpm"])
}

Case_Lease() {
	State() => " " . Keystats._shutting_down . " " . Keystats.lifecycle_generation
	Same("1 0 5", KL_CancelShutdown() . State())
	Same("1 1 6", KL_BeginShutdown() . State())
	Same("1 1 6", KL_BeginShutdown() . State())
	Keystats.initialized := false
	Same("0 1 6", KL_CancelShutdown() . State())
	Keystats._shutting_down := false
	Same("0 0 6", KL_BeginShutdown() . State())
	Keystats.initialized := true, Keystats._shutting_down := true
	Same("1 0 7", KL_CancelShutdown() . State())
}

Case_Timers() {
	Owner := {}, Told := ""
	Specs := [Map("property", "a", "callback", () => 1, "period", 50), Map("property", "b", "callback", () => 2, "period", 0, "arm", false)]
	Port := (Callback, Period) => Told .= Callback() . ":" . Period . " "
	Same("1 0 1:50 ", KL_TimerGroupStart(Owner, Specs, Port) . " " . KL_TimerGroupStart(Owner, Specs, Port) . " " . Told)
	Refuse := (*) => Broken("busy")
	Same(false, KL_TimerGroupStop(Owner, ["a"], Refuse))
	Same(1, Logged("error Keystats Cannot stop keystats timer group (a: busy)."))
	Same("1 1 1:50 1:0 2:0 ", KL_TimerGroupStop(Owner, ["a", "b", "c"], Port) . " " . KL_TimerGroupStop(Owner, ["a"], Port) . " " . Told)
	Same("Error: busy", Refusal(() => KL_TimerGroupStart(Owner, [Specs[1]], Refuse)))
	Same(1, Logged("error Keystats Cannot roll back keystats timer group (a: busy)."))
	Same("0 1", KL_TimerGroupStop({x: 5}, ["x"], Port) . " " . Logged("(x: owned value is not callable)."))
}

Case_OpenInterval() {
	Owner := {on: true, name: "vpn"}
	Close() => _KL_StopObservedInterval(Owner, "on", "name", "vpn_disconnected", "adapter")
	Commit(Name) => _KL_CommitObservedIntervalClose(Owner, "on", "name", Name)
	Current(Name) => _KL_ObservedIntervalCloseCurrent(Owner, "on", "name", Name)
	Same("1 0 0", Current("vpn") . " " . Current("VPN") . " " . Commit("VPN"))
	Suspend(true)
	try Same("0 1", Close() . " " . Owner.on)
	finally Suspend(false)
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same("1 0  ", Close() . " " . Owner.on . " " . Owner.name . " " . Wrote(), "an app the user left out writes nothing")
	MetricsFilters.disabled_apps := Map(), Owner := {on: true, name: "vpn"}
	Same("1 0 vpn_disconnected 1", Close() . " " . Owner.on . " " . Wrote() . " " . Close())
	Owner := {on: true, name: "vpn"}
	Same("1 0  0", Commit("vpn") . " " . Owner.on . " " . Owner.name . " " . Current("vpn"))
	Owner := {on: true, name: "vpn"}, Keystats._pending_entries := 0
	Same("0 1", Close() . " " . Logged("error Keystats Cannot close vpn_disconnected interval during shutdown: "))
}

Child_Main([Case_Intervals, Case_Owner, Case_OwnerRefusals, Case_OwnerRecord, Case_Start, Case_Append, Case_Result, Case_Observe, Case_Awake,
	Case_Drain, Case_DrainPaused, Case_Health, Case_Lease, Case_Timers, Case_OpenInterval])
ExitApp(0)
