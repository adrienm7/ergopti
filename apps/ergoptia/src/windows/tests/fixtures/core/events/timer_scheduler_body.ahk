; tests/fixtures/core/events/timer_scheduler_body.ahk

; ==============================================================================
; MODULE: Timer Scheduler Over Fake Timers
; DESCRIPTION:
; Arms, re-arms, cancels and fires the timers of the scheduler over a stand-in
; of SetTimer that is refused, raises and tells what it was given.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

class FakeTimers {
	static Trace := "", Armed := Map(), Raised := Map(), Count := 0, Rank := 0
	static Reset(Raised := "") {
		this.Trace := "", this.Armed := Map(), this.Raised := Map(), this.Count := 0
		for Rank in StrSplit(Raised, " ")
			this.Raised[Integer(Rank)] := true
	}
	; The timer armed last among those that still are.
	static Last() {
		Found := 0
		for , Row in this.Armed
			Found := !Found || Row.rank > Found.rank ? Row : Found
		return Found.fn
	}
}
SetTimer(Fn, Period := "none", Priority := "none") {
	FakeTimers.Count += 1, FakeTimers.Trace .= " timer(" . Period . (Priority == "none" ? "" : "," . Priority) . ")" . (A_IsCritical ? "" : " open")
	if FakeTimers.Raised.Has(FakeTimers.Count)
		throw Error("timer " . FakeTimers.Count . " refused")
	if Period == 0
		(FakeTimers.Armed.Has(ObjPtr(Fn)) ? FakeTimers.Armed.Delete(ObjPtr(Fn)) : 0)
	else
		FakeTimers.Armed[ObjPtr(Fn)] := {fn: Fn, rank: ++FakeTimers.Rank}
}
LoggerError(Owner, Text, Values*) => FakeTimers.Trace .= " E[" . Owner . "] " . Format(Text, Values*)
LoggerWarn(Owner, Text, Values*) => FakeTimers.Trace .= " W[" . Owner . "] " . Format(Text, Values*)
TimingsGet(Section, Name) => Section == "ui" && Name == "suspended_timer_requeue_ms" ? 250 : 0
#Include ..\..\..\..\core\events\timer_scheduler.ahk

Told(Label, Work) {
	try Answer := Work.Call()
	catch as Err
		Answer := Type(Err) . " " . Err.Message . " at " . Err.What . (Err.Extra == "" ? "" : " [" . Err.Extra . "]")
	FileAppend(Label . ": " . (Answer is Map ? "handle " . Shown(Answer) : Answer) . " |" . FakeTimers.Trace . " | live " . TimerActiveCount() . "/" . _TIMER_ADAPTER_REGISTRY.Count . " critical " . A_IsCritical . "`n", A_Args[1], "UTF-8-RAW")
	return Answer
}
; What a handle keeps, except its number and its callbacks.
Shown(Handle) {
	Text := ""
	for Name, Value in Handle
		Text .= Name == "Id" ? "" : " " . Name . "=" . (IsObject(Value) ? "set" : Value)
	return Trim(Text)
}
Work() => FakeTimers.Trace .= " fired"
Clear() => (_TIMER_ADAPTER_REGISTRY.Clear(), FakeTimers.Reset())
First := Told("first timer of the process", () => TimerAfter(10, Work)), Told("first timer of the process cancelled", () => TimerCancel(First))
; One armed timer, whose trace starts after it was armed.
Armed(Priority := 0, Raised := "") {
	Clear(), Handle := TimerAfter(2, Work, Priority), Fired := FakeTimers.Armed
	FakeTimers.Reset(Raised), FakeTimers.Armed := Fired
	return Handle
}

Clear(), Told("after", () => TimerAfter(1.5, Work)), Clear(), Told("after with a priority", () => TimerAfter(1.5, Work, -3)), Clear(), Told("every", () => TimerEvery(0.25, Work))
for Name, Arm in Map("after", TimerAfter, "every", TimerEvery) {
	Clear(), FakeTimers.Reset("1"), Told(Name . " refused", Arm.Bind(1, Work))
	; The timer may be armed all the same: it stays reachable to be cancelled again.
	Clear(), FakeTimers.Reset("1 2"), Told(Name . " refused twice", Arm.Bind(1, Work))
	for Value in ["x", 0, -1, 4294968, 0.0001, 9007199254740.5, 1e300]
		Clear(), Told(Name . " for " . Value, Arm.Bind(Value, Work))
	Clear(), Told(Name . " longest", Arm.Bind(4294967.295, Work)), Clear(), Told(Name . " without a callback", Arm.Bind(1, "x"))
}
Clear(), Told("after priority not a number", () => TimerAfter(1, Work, "x"))
; A handle refused while another one holds its number leaves that one alone.
Clear(), Foreign := Map("Fired", false), Refused := Map("Id", 7, "Fn", Work, "Fired", false), _TIMER_ADAPTER_REGISTRY[7] := Foreign, FakeTimers.Reset("1")
Told("refused beside another", () => _TimerAdapterCommitNative(Refused, Work, 5)), Told("another kept", () => _TIMER_ADAPTER_REGISTRY[7] == Foreign)
; A native port of its own takes the priority only when there is one.
Clear(), Told("two arguments", () => _TimerAdapterCommitNative(Map("Id", 7, "Fired", false), Work, 5, (Fn, Period) => FakeTimers.Trace .= " port(" . Period . ")"))
Told("three arguments", () => _TimerAdapterCommitNative(Map("Id", 8, "Fired", false, "Priority", 1), Work, 5, (Fn, Period, Priority) => FakeTimers.Trace .= " port(" . Period . "," . Priority . ")"))
_TIMER_ADAPTER_REGISTRY[7] := Refused, FakeTimers.Reset("1"), Told("refused itself", () => _TimerAdapterCommitNative(Refused, Work, 5))

Handle := Armed(), Told("restart", () => TimerRestartAfter(Handle, 3)), Handle := Armed(4), Told("restart with a priority", () => TimerRestartAfter(Handle, 3))
Handle := Armed(, "1"), Told("restart refused", () => TimerRestartAfter(Handle, 3))
Handle := Armed(), Told("restart for x", () => TimerRestartAfter(Handle, "x")), Told("restart of nothing", () => TimerRestartAfter(0, 1)), Told("restart of another map", () => TimerRestartAfter(Map("Fn", 1, "Id", 2), 1))
Clear(), Handle := TimerEvery(1, Work), Told("restart of a repeating timer", () => TimerRestartAfter(Handle, 1))
Handle := Armed(), Handle["UserCallback"] := 0, Told("restart without a callback", () => TimerRestartAfter(Handle, 1)), Handle := Armed(), Handle["Fn"] := 5, Told("restart without an owner", () => TimerRestartAfter(Handle, 1))
Handle := Armed(), FakeTimers.Last()(), Told("fired", () => Handle), FakeTimers.Reset(), Told("restart after it fired", () => TimerRestartAfter(Handle, 3)), FakeTimers.Last()(), Told("fired again", () => Handle)

; Suspended: the timer waits for the script to resume, with the priority it had.
Asleep(Label, Priority := 0, Raised := "") {
	global First := 0
	Handle := Armed(Priority, Raised), First := FakeTimers.Last(), Suspend(true)
	try First(), Told(Label, () => Handle)
	finally Suspend(false)
	return Handle
}
Asleep("asleep"), Asleep("asleep with the first priority", 1), Handle := Asleep("asleep with a priority", 6), FakeTimers.Reset(), Told("asleep, restarted", () => TimerRestartAfter(Handle, 3))
Handle := Asleep("asleep once"), Next := FakeTimers.Last(), First(), Told("awake, by the timer that slept", () => Handle), Next(), Told("awake", () => Handle), Next(), Told("awake once", () => Handle)
Handle := Asleep("asleep then cancelled"), FakeTimers.Reset(), Told("cancelled asleep", () => TimerCancel(Handle)), Told("cancelled", () => Handle)
Asleep("asleep refused", , "1"), Asleep("asleep refused twice", , "1 2"), Asleep("asleep refused with a priority", 6, "1")
Handle := Asleep("asleep, then refused"), FakeTimers.Reset("1"), Told("asleep, restart refused", () => TimerRestartAfter(Handle, 3)), Told("asleep, kept", () => Handle)
Clear(), Handle := TimerEvery(1, Work), Fire := FakeTimers.Last(), FakeTimers.Reset(), Suspend(true), Fire(), Suspend(false), Told("repeating asleep", () => Handle), Fire(), Fire(), Told("repeating awake", () => Handle)
Throwing(*) {
	throw Error("callback")
}
Clear(), TimerAfter(1, Throwing), FakeTimers.Last()(), Told("callback raised", () => 0), Clear(), TimerEvery(1, Throwing), FakeTimers.Last()(), Told("repeating callback raised", () => 0)

Handle := Armed(), Told("cancel", () => TimerCancel(Handle)), Told("cancel again", () => TimerCancel(Handle)), Told("cancel nothing", () => TimerCancel(0)), Told("cancel an empty handle", () => TimerCancel(Map()))
Handle := Armed(, "1"), Told("cancel refused", () => TimerCancel(Handle)), Handle := Asleep("asleep, cancel refused"), FakeTimers.Reset("2"), Told("second cancel refused", () => TimerCancel(Handle))
; The owner changes while Windows cancels.
Turned(Handle, Name) => (Fn) => Handle[Name] := 99
for Name in ["Fn", "RequeuedFn", "ArmEpoch"]
	Handle := Armed(), Told("cancel while its " . Name . " changes", TimerCancel.Bind(Handle, Turned(Handle, Name)))
Clear(), _TIMER_ADAPTER_REGISTRY[0] := Map(), Told("cancel without a number", () => TimerCancel(Map("Id", 0, "Fn", Work))), Clear(), _TIMER_ADAPTER_REGISTRY[7] := Map(), Told("cancel beside another", () => TimerCancel(Map("Id", 7, "Fn", Work)))
Clear(), TimerAfter(1, Work), TimerEvery(1, Work), FakeTimers.Reset(), Told("cancel all", TimerCancelAll), Clear(), TimerAfter(1, Work), TimerEvery(1, Work), FakeTimers.Reset("1"), Told("cancel all but one", TimerCancelAll)

for Value in [250, -250, 0, 0.4, "x", 4294967296]
	Clear(), Told("one shot " . Value, TimerArmOneShotMs.Bind(Work, Value))
FakeTimers.Reset("1"), Told("one shot refused", () => TimerArmOneShotMs(Work, 5)), Clear(), Told("one shot of nothing", () => TimerArmOneShotMs(0, 5))
Told("next moment", () => TimerArmNextTick(Work)), Clear(), Told("next moment cancelled", () => TimerCancelNextTick(Work)), Told("next moment of nothing", () => TimerArmNextTick(0)), Told("next moment of nothing cancelled", () => TimerCancelNextTick(0))
for Value in [5, -5, 0, 4294967295, 1.5, "x", 4294967296]
	Clear(), Told("callback every " . Value, TimerSetCallback.Bind(Work, Value))
Clear(), Told("callback of nothing", () => TimerSetCallback(0, 5))
for Name, Owner in Map("models", _LocalServerModelsTimerNativeAdapter, "servers", _LocalServersTimerNativeAdapter)
	for Value in [0, -40, 40, "x", -4294967296]
		Clear(), Told(Name . " " . Value, ObjBindMethod(Owner.Prototype, "_NativeTimer", Work, Value))
Delayed(Value) => "<" . TimerDelayMsFromSeconds(Value) . ">"
for Value in ["x", 1.5, 1e306, -1e306]
	Clear(), Told("seconds " . Value, Delayed.Bind(Value))
Text := ""
for Name, Port in ADAPTER_TIMER_SCHEDULER
	Text .= " " . Name . "=" . Port.Name
FileAppend("adapter:" . Text . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
