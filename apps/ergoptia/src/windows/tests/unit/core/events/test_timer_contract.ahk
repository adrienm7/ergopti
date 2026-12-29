; tests/unit/core/events/test_timer_contract.ahk

; ==============================================================================
; MODULE: Timer Scheduler Contract Tests
; DESCRIPTION:
; What core/events/timer_scheduler.ahk accepts, refuses and records: the exact
; refusal of each delay, the state of a handle through arming, restart, pause
; and cancellation, and the callbacks that arm a native timer directly.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\timers_due.ahk
#Include %A_LineFile%\..\..\logger\isolated_logger.ahk

_EvTm_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message . (Err.Extra == "" ? "" : " <" . Err.Extra . ">")
	return "accepted"
}

; A callback that counts its calls in Count.Calls.
_EvTm_Counter(Count) {
	return (*) => (Count.Calls += 1)
}

; Waits until Condition() or the settle bound, so a busy host only waits longer.
_EvTm_Until(Condition) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Condition.Call() && A_TickCount < Deadline
		Sleep(5)
	return Condition.Call()
}





; =========================
; =========================
; ======= 1/ Delays =======
; =========================
; =========================

_EvTm_Delays() {
	Infinite := 1.5e308 * 10
	for Row in [[0, 1], [-5, 1], [9007199254740992, 1], [9007199254740993, 0], [9007199254740994.0, 0], [Infinite, 0],
		[-Infinite, 0], [Infinite - Infinite, 0], ["5", 0], [[], 0]]
		AssertEqual(Row[2], TimerDelayWithinCeiling(Row[1]) ? 1 : 0, "ceiling case " . A_Index)
	for Row in [[1.5, 1500.0], [0, 0.0], [-2, -2000.0], [9007199254740.0, 9007199254740000.0]]
		AssertEqual(Row[2], TimerDelayMsFromSeconds(Row[1]))
	for Bad in ["1", Infinite, Infinite - Infinite, 9007199254741, 0x7FFFFFFFFFFFFFFF, []]
		AssertEqual("", TimerDelayMsFromSeconds(Bad), "seconds case " . A_Index)
	for Accepted in [0, 4294967295, -4294967295, 1.5]
		AssertEqual(Accepted, TimerRequireDelayMs(Accepted, "Owner"))
	for Refused in [4294967296, -4294967296]
		AssertEqual("ValueError: Owner refuses a timer delay that is not finite or exceeds the native timer range. <" . Refused . ">",
			_EvTm_Refusal(TimerRequireDelayMs.Bind(Refused, "Owner")))
}
Test("timer contract: a delay is finite and fits the native timer", _EvTm_Delays)

_EvTm_Seconds() {
	for Row in [[0.0005, 1], [1, 1000], ["0.5", 500], [1.2345, 1235], [4294967.295, 4294967295]]
		AssertEqual(Row[2], _TimerAdapterDurationMs(Row[1], "DelaySec"))
	Infinite := 1.5e308 * 10
	for Row in [["abc", "TypeError: P must be numeric."], [Infinite, "ValueError: P is not finite or exceeds the timer ceiling."],
		[9007199254741, "ValueError: P is not finite or exceeds the timer ceiling."],
		[0, "ValueError: P must be greater than zero."], [-1, "ValueError: P must be greater than zero."],
		[4294967.296, "ValueError: P exceeds the native timer range."],
		[0.0004, "ValueError: P must resolve to 1-4294967295 milliseconds."]]
		AssertEqual(Row[2], _EvTm_Refusal(_TimerAdapterDurationMs.Bind(Row[1], "P")))
	Before := TimerActiveCount()
	for Row in [[TimerAfter.Bind(0, () => 0), "ValueError: DelaySec must be greater than zero."],
		[TimerEvery.Bind(0, () => 0), "ValueError: IntervalSec must be greater than zero."],
		[TimerAfter.Bind(1, "f"), "TypeError: TimerAfter requires a callable callback."],
		[TimerEvery.Bind(1, "f"), "TypeError: TimerEvery requires a callable callback."],
		[TimerAfter.Bind(1, () => 0, "low"), "TypeError: TimerAfter priority must be an integer."],
		[TimerRestartAfter.Bind(0, 1), "TypeError: TimerRestartAfter requires a TimerAfter handle."],
		[TimerRestartAfter.Bind(Map("Id", 1), 1), "TypeError: TimerRestartAfter requires a TimerAfter handle."],
		[TimerRestartAfter.Bind(Map("Fn", 1), 1), "TypeError: TimerRestartAfter requires a TimerAfter handle."],
		[TimerRestartAfter.Bind(Map("Fn", 1, "Id", 1), 1), "TypeError: TimerRestartAfter cannot re-arm a repeating timer."],
		[TimerRestartAfter.Bind(Map("Fn", 1, "Id", 1, "Kind", "after", "UserCallback", 0), 1),
			"TypeError: TimerRestartAfter handle has no callable user callback."],
		[TimerRestartAfter.Bind(Map("Fn", 1, "Id", 1, "Kind", "after", "UserCallback", () => 0), 1),
			"TypeError: TimerRestartAfter handle has no callable owner."]]
		AssertEqual(Row[2], _EvTm_Refusal(Row[1]))
	AssertEqual(Before, TimerActiveCount(), "a refusal arms nothing")
}
Test("timer contract: a duration in seconds is refused by the rule it breaks", _EvTm_Seconds)





; ==========================
; ==========================
; ======= 2/ Handles =======
; ==========================
; ==========================

_EvTm_Handles() {
	global _TIMER_ADAPTER_REGISTRY
	Count := { Calls: 0 }
	Callback := _EvTm_Counter(Count)
	Before := TimerActiveCount()
	After := TimerAfter(60, Callback, -3), Every := TimerEvery(90.5, Callback)
	try {
		for Field, Value in Map("Interval", -60000, "Fired", false, "Kind", "after", "UserCallback", Callback, "WrapperEpoch", 1,
			"ArmEpoch", 1, "RequeueSerial", 0, "PrimaryArmed", true, "Priority", -3)
			AssertEqual(Value, After[Field], "after " . Field)
		for Field, Value in Map("Interval", 90500, "Fired", false, "Kind", "every", "UserCallback", Callback, "WrapperEpoch", 1, "ArmEpoch", 1)
			AssertEqual(Value, Every[Field], "every " . Field)
		AssertEqual(After["Id"] + 1, Every["Id"], "each handle has its own number")
		AssertEqual(After, _TIMER_ADAPTER_REGISTRY[After["Id"]])
		AssertEqual(Before + 2, TimerActiveCount())
		After["Fired"] := true
		AssertEqual(Before + 1, TimerActiveCount(), "a fired handle is not live")
		After["Fired"] := false
		; An active restart keeps the wrapper; one after a cancellation makes a new one.
		Wrapper := After["Fn"]
		AssertEqual(After, TimerRestartAfter(After, 30))
		AssertEqual(Wrapper, After["Fn"])
		for Field, Value in Map("Interval", -30000, "WrapperEpoch", 1, "ArmEpoch", 2, "RequeueSerial", 1)
			AssertEqual(Value, After[Field], "restarted " . Field)
		AssertEqual(true, TimerCancel(After))
		AssertEqual(0, After["Fn"])
		AssertEqual(true, After["Fired"])
		AssertFalse(_TIMER_ADAPTER_REGISTRY.Has(After["Id"]))
		TimerRestartAfter(After, 20)
		for Field, Value in Map("Interval", -20000, "WrapperEpoch", 2, "ArmEpoch", 3, "RequeueSerial", 2, "Fired", false, "PrimaryArmed", true)
			AssertEqual(Value, After[Field], "rearmed " . Field)
		AssertTrue(After["Fn"] != 0 && After["Fn"] != Wrapper)
		AssertTrue(_TIMER_ADAPTER_REGISTRY.Has(After["Id"]))
	} finally {
		TimerCancel(After), TimerCancel(Every)
	}
	AssertEqual(Before, TimerActiveCount())
	AssertEqual(0, Count.Calls)
	AssertEqual(true, TimerCancel(0), "no handle, nothing to cancel")
}
Test("timer contract: a handle records its arming, restart and cancellation", _EvTm_Handles)

_EvTm_NativeDelivery() {
	Once := { Calls: 0 }, Repeated := { Calls: 0 }, Waiting := { Calls: 0 }
	; Declared first: this test's own thread runs at priority 0, which it cannot interrupt.
	Low := TimerAfter(0.005, _EvTm_Counter(Waiting), -1)
	After := TimerAfter(0.005, _EvTm_Counter(Once))
	Every := TimerEvery(0.005, _EvTm_Counter(Repeated))
	try {
		AssertTrue(_EvTm_Until(() => Once.Calls >= 1 && Repeated.Calls >= 3), "each timer is delivered")
		AssertEqual(1, Once.Calls, "a one-shot runs once")
		AssertEqual(0, Waiting.Calls, "a low priority waits for the running thread")
		AssertTrue(After["Fired"] && !After["PrimaryArmed"] && After["Fn"] == 0)
		AssertFalse(Every["Fired"])
		TimerCancel(Every)
		Calls := Repeated.Calls
		TestTimersDue(30)
		AssertEqual(Calls, Repeated.Calls, "a cancelled timer is silent")
		TimerRestartAfter(After, 0.005)
		AssertTrue(_EvTm_Until(() => Once.Calls >= 2), "a fired one-shot can be armed again")
	} finally
		TimerCancel(After), TimerCancel(Low), TimerCancel(Every)
}
Test("timer contract: the native timer runs a one-shot once and a repeating one until cancelled", _EvTm_NativeDelivery)

_EvTm_StaleDeliveries() {
	global _TIMER_ADAPTER_REGISTRY
	Count := { Calls: 0 }
	for Kind in ["after", "every"] {
		Handle := Kind == "after" ? TimerAfter(60, _EvTm_Counter(Count)) : TimerEvery(60, _EvTm_Counter(Count))
		Wrapper := Handle["Fn"]
		try {
			Handle["Fired"] := true, Wrapper.Call()
			AssertEqual(0, Count.Calls, Kind . " already fired")
			Handle["Fired"] := false, Handle["WrapperEpoch"] := 2, Wrapper.Call()
			AssertEqual(0, Count.Calls, Kind . " of an older wrapper")
			Handle["WrapperEpoch"] := 1, _TIMER_ADAPTER_REGISTRY.Delete(Handle["Id"]), Wrapper.Call()
			AssertEqual(0, Count.Calls, Kind . " no longer registered")
			_TIMER_ADAPTER_REGISTRY[Handle["Id"]] := Map("Kind", Kind), Wrapper.Call()
			AssertEqual(0, Count.Calls, Kind . " replaced in the registry")
			_TIMER_ADAPTER_REGISTRY[Handle["Id"]] := Handle
			if (Kind == "after") {
				Handle["PrimaryArmed"] := false, Wrapper.Call()
				AssertEqual(0, Count.Calls, "a primary already handed over")
				Handle["PrimaryArmed"] := true
			}
			SetTimer(Wrapper, 0)
			Wrapper.Call()
			AssertEqual(1, Count.Calls, Kind . " current")
			Count.Calls := 0
		} finally {
			_TIMER_ADAPTER_REGISTRY[Handle["Id"]] := Handle
			SetTimer(Wrapper, 0)
			TimerCancel(Handle)
		}
	}
}
Test("timer contract: only the current wrapper of a registered handle may run", _EvTm_StaleDeliveries)

_EvTm_CallbackErrors(Probe) {
	Fail(Message) {
		throw Error(Message)
	}
	After := TimerAfter(60, () => Fail("first")), Every := TimerEvery(60, () => Fail("second"))
	OnceFn := After["Fn"], EveryFn := Every["Fn"]
	try {
		SetTimer(OnceFn, 0), OnceFn.Call(), EveryFn.Call()
		_LogIso_Lines(["[ERROR] [TimerScheduler] one-shot callback threw: first",
			"[ERROR] [TimerScheduler] repeating callback threw: second"], Probe.Lines, "each error is logged")
		AssertFalse(Every["Fired"], "a repeating timer survives its callback's error")
	} finally
		TimerCancel(After), TimerCancel(Every)
}
Test("timer contract: a callback's error is logged under its kind", () => _LogIso_Run(_EvTm_CallbackErrors))





; =====================================
; =====================================
; ======= 3/ Pause and refusals =======
; =====================================
; =====================================

_EvTm_Paused(Probe) {
	global _TimingsCache, _TIMER_ADAPTER_REGISTRY
	SavedTimings := _TimingsCache
	Count := { Calls: 0 }
	Handles := []
	try {
		_TimingsCache := Map("ui", Map("suspended_timer_requeue_ms", 5))
		Handle := TimerAfter(60, _EvTm_Counter(Count)), Handles.Push(Handle)
		Primary := Handle["Fn"]
		Requeued := 0
		Suspend(true)
		TestTimersHeld(FirstDelivery)
		FirstDelivery() {
			SetTimer(Primary, 0), Primary.Call()
			AssertEqual(0, Count.Calls, "nothing runs while paused")
			AssertFalse(Handle["PrimaryArmed"])
			AssertEqual(1, Handle["RequeueSerial"])
			Requeued := Handle["RequeuedFn"]
		}
		AssertTrue(_EvTm_Until(() => Handle["RequeueSerial"] >= 2), "the paused re-queue polls again")
		Critical("On")
		Suspend(false)
		Requeued.Call(), Primary.Call()
		AssertEqual(0, Count.Calls, "neither the primary nor an older re-queue has authority")
		Critical("Off")
		AssertTrue(_EvTm_Until(() => Count.Calls >= 1), "the callback runs once resumed")
		TestTimersDue(20)
		AssertEqual(1, Count.Calls, "once")
		AssertFalse(Handle.Has("RequeuedFn"))
		Count.Calls := 0
		; The re-queue keeps the low priority, which waits for this very thread.
		Low := TimerAfter(60, _EvTm_Counter(Count), -1), Handles.Push(Low)
		LowFn := Low["Fn"]
		Suspend(true)
		SetTimer(LowFn, 0), LowFn.Call()
		TestTimersDue(40)
		Suspend(false)
		AssertEqual(1, Low["RequeueSerial"])
		AssertTrue(TimerCancel(Low))
		Every := TimerEvery(60, _EvTm_Counter(Count)), Handles.Push(Every)
		Suspend(true)
		Every["Fn"].Call()
		Suspend(false)
		AssertEqual(0, Count.Calls, "a repeating tick is skipped while paused")
		; Without its delay, the re-queue is given up and said so.
		_TimingsCache := Map("ui", Map())
		Lost := TimerAfter(60, _EvTm_Counter(Count)), Handles.Push(Lost)
		LostFn := Lost["Fn"]
		Suspend(true)
		SetTimer(LostFn, 0), LostFn.Call()
		Suspend(false)
		AssertTrue(Lost["Fired"] && Lost["Fn"] == 0 && !Lost.Has("RequeuedFn"))
		AssertFalse(_TIMER_ADAPTER_REGISTRY.Has(Lost["Id"]))
		_LogIso_Lines(["[ERROR] [TimerScheduler] suspended one-shot re-queue failed: "
			. "_shared/core/timing/data/constants.toml — missing or non-integer key [ui] suspended_timer_requeue_ms"], Probe.Lines, "the refusal")
	} finally {
		Critical("Off")
		Suspend(false)
		_TimingsCache := SavedTimings
		for Handle in Handles
			TimerCancel(Handle)
	}
}
Test("timer contract: a one-shot due while paused runs once after the pause", () => _LogIso_Run(_EvTm_Paused))

_EvTm_CancelRefusals(Probe) {
	global _TIMER_ADAPTER_REGISTRY
	Handle := TimerAfter(60, () => 0)
	Primary := Handle["Fn"], Requeued := () => 0
	Handle["RequeuedFn"] := Requeued
	Seen := []
	Refuse(Fn) {
		Seen.Push(Fn)
		throw Error(Fn == Primary ? "p" : "r")
	}
	try {
		AssertEqual(false, TimerCancel(Handle, Refuse))
		AssertTrue(Seen.Length == 2 && Seen[1] == Primary && Seen[2] == Requeued, "both native timers are asked")
		AssertTrue(Handle["Fn"] == Primary && Handle["RequeuedFn"] == Requeued && !Handle["Fired"], "a refused cancellation keeps the owner")
		AssertTrue(_TIMER_ADAPTER_REGISTRY.Has(Handle["Id"]))
		AssertEqual(false, TimerCancel(Handle, (Fn) => Handle["ArmEpoch"] += 1))
		AssertFalse(Handle["Fired"], "a handle armed again meanwhile is not retired")
		_LogIso_Lines(["[WARNING] [TimerScheduler] timer cancellation failed: p",
			"[WARNING] [TimerScheduler] re-queued timer cancellation failed: r",
			"[WARNING] [TimerScheduler] timer ownership changed during cancellation"], Probe.Lines, "each refusal is logged")
	} finally
		Cancelled := TimerCancel(Handle)
	AssertEqual(true, Cancelled)
	AssertFalse(Handle.Has("RequeuedFn"))
	Other := Map("Id", Handle["Id"], "Fn", 0)
	_TIMER_ADAPTER_REGISTRY[Handle["Id"]] := Other
	try {
		AssertEqual(true, TimerCancel(Handle))
		AssertEqual(Other, _TIMER_ADAPTER_REGISTRY.Get(Handle["Id"], 0), "an old handle cannot evict its successor")
	} finally
		_TIMER_ADAPTER_REGISTRY.Delete(Handle["Id"])
}
Test("timer contract: a refused cancellation keeps the handle and is logged", () => _LogIso_Run(_EvTm_CancelRefusals))

_EvTm_ArmingRefusals() {
	global _TIMER_ADAPTER_REGISTRY
	Fn := () => 0
	Calls := []
	Accept(Args*) {
		Calls.Push(Args)
	}
	Handle := Map("Id", _TimerAdapterNextId(), "Fired", false, "Fn", Fn)
	try {
		AssertEqual(Handle, _TimerAdapterCommitNative(Handle, Fn, -7, Accept))
		AssertEqual(Handle, _TIMER_ADAPTER_REGISTRY[Handle["Id"]])
		Handle["Priority"] := -2
		_TimerAdapterCommitNative(Handle, Fn, -8, Accept)
		AssertEqual(2, Calls[1].Length, "the default priority is not passed")
		AssertEqual(-7, Calls[1][2])
		AssertEqual(3, Calls[2].Length)
		AssertEqual(-2, Calls[2][3])
		RefuseArming(BoundFn, Period, Priority := 0) {
			if Period
				throw Error("no timer.")
		}
		RefuseBoth(BoundFn, Period, Priority := 0) {
			throw Error(Period ? "no timer." : "no rollback.")
		}
		AssertEqual("Error: no timer. Native rollback also failed: no rollback.",
			_EvTm_Refusal(() => _TimerAdapterCommitNative(Handle, Fn, -9, RefuseBoth)))
		AssertTrue(Handle["Fired"] && Handle["Fn"] == Fn && _TIMER_ADAPTER_REGISTRY.Has(Handle["Id"]), "still cancellable")
		Handle["Fired"] := false
		AssertEqual("Error: no timer.", _EvTm_Refusal(() => _TimerAdapterCommitNative(Handle, Fn, -9, RefuseArming)))
		AssertTrue(Handle["Fired"] && Handle["Fn"] == 0 && !_TIMER_ADAPTER_REGISTRY.Has(Handle["Id"]), "rolled back")
	} finally
		if _TIMER_ADAPTER_REGISTRY.Has(Handle["Id"])
			_TIMER_ADAPTER_REGISTRY.Delete(Handle["Id"])
}
Test("timer contract: a refused arming is rolled back or stays cancellable", _EvTm_ArmingRefusals)





; =========================================
; =========================================
; ======= 4/ Caller-owned callbacks =======
; =========================================
; =========================================

_EvTm_OwnedCallbacks(Probe) {
	Count := { Calls: 0 }
	Callback := _EvTm_Counter(Count)
	try {
		TestTimersHeld(() => (AssertEqual(true, TimerArmOneShotMs(Callback, 5)),
			AssertEqual(true, TimerArmOneShotMs(Callback, 5), "the same callback coalesces")))
		AssertTrue(_EvTm_Until(() => Count.Calls >= 1))
		TestTimersDue(20)
		AssertEqual(1, Count.Calls)
		for Delay in [0, -5, "5", 0.2] {
			Expected := A_Index + 1
			TimerArmOneShotMs(Callback, Delay)
			AssertTrue(_EvTm_Until(() => Count.Calls >= Expected), "delay " . Delay)
		}
		TestTimersDue(20)
		AssertEqual(5, Count.Calls, "every delay arms a one-shot, never a period")
		Count.Calls := 0
		AssertEqual(true, TimerArmNextTick(Callback))
		AssertTrue(_EvTm_Until(() => Count.Calls >= 1))
		TestTimersHeld(() => (AssertEqual(true, TimerArmNextTick(Callback)),
			AssertEqual(true, TimerCancelNextTick(Callback))))
		AssertEqual(true, TimerCancelNextTick(Callback), "a callback not armed is left as it is")
		TestTimersDue(20)
		AssertEqual(1, Count.Calls, "a cancelled next tick does not run")
		AssertEqual(true, TimerSetCallback(Callback, "5"))
		AssertTrue(_EvTm_Until(() => Count.Calls >= 3), "a positive period repeats")
		AssertEqual(true, TimerSetCallback(Callback, 0))
		Calls := Count.Calls
		TestTimersDue(20)
		AssertEqual(Calls, Count.Calls)
	} finally
		SetTimer(Callback, 0)
	Period := "ValueError: TimerSetCallback requires an integer native timer period"
	for Row in [[TimerArmOneShotMs.Bind("f", 1), "TypeError: TimerArmOneShotMs requires a callable callback"],
		[TimerArmOneShotMs.Bind(Callback, "x"), "TypeError: TimerArmOneShotMs requires a numeric delay"],
		[TimerArmNextTick.Bind(0), "TypeError: TimerArmNextTick requires a callable callback"],
		[TimerCancelNextTick.Bind(0), "TypeError: TimerCancelNextTick requires a callable callback"],
		[TimerSetCallback.Bind(0, 1), "TypeError: TimerSetCallback requires a callable callback"],
		[TimerSetCallback.Bind(Callback, "x"), Period], [TimerSetCallback.Bind(Callback, 1.5), Period],
		[TimerSetCallback.Bind(Callback, 4294967296), Period]]
		AssertEqual(Row[2], _EvTm_Refusal(Row[1]))
	AssertEqual(0, Probe.Lines.Length)
	Refused := "TimerArmOneShotMs refuses a timer delay that is not finite or exceeds the native timer range."
	AssertEqual("ValueError: " . Refused . " <4294967296>", _EvTm_Refusal(TimerArmOneShotMs.Bind(Callback, 4294967296)))
	_LogIso_Lines(["[ERROR] [TimerScheduler] native one-shot schedule failed: " . Refused], Probe.Lines, "the refusal is logged")
}
Test("timer contract: a caller's own callback is armed, coalesced and cancelled", () => _LogIso_Run(_EvTm_OwnedCallbacks))

_EvTm_ServerProducers() {
	Count := { Calls: 0 }
	Callback := _EvTm_Counter(Count)
	for Row in [[_LocalServerModelsTimerNativeAdapter(), "Models timers"], [_LocalServersTimerNativeAdapter(), "Local server queue timers"]] {
		Adapter := Row[1]
		try {
			Count.Calls := 0
			AssertEqual(true, Adapter._NativeTimer(Callback, -5))
			AssertTrue(_EvTm_Until(() => Count.Calls >= 1), Row[2] . " are delivered")
			TestTimersDue(20)
			AssertEqual(1, Count.Calls, Row[2] . " run once")
			TestTimersHeld(() => (AssertEqual(true, Adapter._NativeTimer(Callback, -5)),
				AssertEqual(true, Adapter._NativeTimer(Callback, 0))))
			TestTimersDue(20)
			AssertEqual(1, Count.Calls, Row[2] . " are cancelled by 0")
			for Bad in [1, -1.0, "-1"]
				AssertEqual("TypeError: " . Row[2] . " require cancellation or a negative one-shot period.",
					_EvTm_Refusal(ObjBindMethod(Adapter, "_NativeTimer", Callback, Bad)))
			AssertEqual("ValueError: " . Row[2] . " refuses a timer delay that is not finite or exceeds the native timer range. <-4294967296>",
				_EvTm_Refusal(ObjBindMethod(Adapter, "_NativeTimer", Callback, -4294967296)))
		} finally
			SetTimer(Callback, 0)
	}
}
Test("timer contract: a local server timer is a one-shot or a cancellation", _EvTm_ServerProducers)
