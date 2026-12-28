; tests/unit/platform/input/dispatch/test_hook_dispatcher_counters.ahk

; ==============================================================================
; MODULE: Hook dispatcher counters, wheel record and teardown
; DESCRIPTION:
; Under which name a subscriber's sampled cost is added up, how often a wheel
; message is recorded, what a stop leaves behind and which fault a wheel tick
; reports. The log capture is that of
; test_text_sender_output_guards.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



_HDCN_CostIsAddedUnderTheSubscriber() {
	Evt := "test_evt_cost_" . A_TickCount
	Named := ((*) => 0).Bind()
	HookDispatcher.Register(Evt, Named, "CostOwner")
	Counts := _PerfCountersOwner().Counts
	try {
		loop 8
			HookDispatcher.Dispatch(Evt)
		AssertTrue(Counts.Has("hook.sub_us." . Evt . ".CostOwner"),
			"the time is counted under event and subscriber, as the samples are")
	} finally
		HookDispatcher.Unregister(Evt, Named)
}
Test("HookDispatcher.Dispatch adds a sampled cost under event and subscriber",
	_HDCN_CostIsAddedUnderTheSubscriber)

; A wheel message 121 ms after the last record is past the 120 ms interval. The
; counter is read in the same millisecond on most passes, never before it.
_HDCN_Pass(Recorded) {
	Previous := A_TickCount - 121
	HookDispatcher._last_wheel_msg_log_tick := Previous
	HookDispatcher._OnWheelMessage(0, 0, 0x020A, 0)
	Recorded.Push(HookDispatcher._last_wheel_msg_log_tick != Previous)
}

_HDCN_WheelRecordEveryInterval() {
	Saved := HookDispatcher._last_wheel_msg_log_tick
	Recorded := []
	try {
		_INTS_LogOf(() => _HDCN_Passes(Recorded))
	} finally
		HookDispatcher._last_wheel_msg_log_tick := Saved
	for Index, Value in Recorded
		AssertTrue(Value, "pass " . Index . " is past the interval and is recorded")
}
_HDCN_Passes(Recorded) {
	loop 40
		_HDCN_Pass(Recorded)
}
Test("HookDispatcher records a wheel message once its interval has passed",
	_HDCN_WheelRecordEveryInterval)

_HDCN_StopForgetsEveryBinding() {
	Names := ["_hk_ldown", "_hk_lup", "_hk_rdown", "_hk_rup", "_hk_mdown", "_hk_mup", "_hk_x1down",
		"_hk_x1up", "_hk_x2down", "_hk_x2up", "_hk_wup", "_hk_wdn", "_hk_wright", "_hk_wleft"]
	AssertFalse(HookDispatcher._started, "fixture refuses a running dispatcher")
	try {
		; A start that only got as far as these references: no hotkey is installed.
		for Name in Names
			if Name != "_hk_ldown"
				HookDispatcher.%Name% := ((*) => 0).Bind()
		HookDispatcher._started := true
		HookDispatcher.Stop()
		for Name in Names
			AssertTrue(HookDispatcher.%Name% == false, Name . " is forgotten by the stop")
		AssertFalse(HookDispatcher._started)
	} finally {
		for Name in Names
			HookDispatcher.%Name% := false
		HookDispatcher._started := false
	}
}
Test("HookDispatcher.Stop forgets every mouse binding", _HDCN_StopForgetsEveryBinding)

; The fault cache keeps one warning per message and minute, so each wheel edge
; fails with its own.
class _HDCN_BrokenTrackState {
	__New(Edge) {
		this.Edge := Edge
	}

	__Enum(Count) {
		throw Error("hdcn: track state unreadable on " . this.Edge)
	}
}

_HDCN_EveryWheelEdgeReportsItsTrackerFault() {
	global _TH_TapHoldTrackState
	Saved := _TH_TapHoldTrackState
	try {
		for Edge in ["_OnWheelUp", "_OnWheelDown", "_OnWheelRight", "_OnWheelLeft"] {
			_TH_TapHoldTrackState := _HDCN_BrokenTrackState(Edge)
			Log := _INTS_LogOf(_HDCN_Wheel.Bind(Edge))
			AssertContains(Log, "Tap-hold tracker 'TapHoldTrackScrollCancel' threw: "
				. "hdcn: track state unreadable on " . Edge,
				"a wheel tick that could not cancel a held tap says so: " . Edge)
		}
	} finally
		_TH_TapHoldTrackState := Saved
}
_HDCN_Wheel(Edge) {
	HookDispatcher.%Edge%()
}
Test("HookDispatcher reports a tracker fault from every wheel edge",
	_HDCN_EveryWheelEdgeReportsItsTrackerFault)
