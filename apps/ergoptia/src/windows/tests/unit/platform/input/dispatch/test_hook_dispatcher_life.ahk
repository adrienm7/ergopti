; tests/unit/platform/input/dispatch/test_hook_dispatcher_life.ahk

; ==============================================================================
; MODULE: Hook dispatcher life, faults and wheel bounds
; DESCRIPTION:
; What a fresh dispatcher holds, what a start does and gives up when Windows
; refuses a part of it, under which names costs are counted, how often one fault
; is reported, and at which millisecond a wheel stops being recent. The natives
; are recorded in a child process (fixtures/platform_child_dispatcher_life.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk

; The lines of a stop: those it releases, between its start and its success.
_HDLF_Stop(Released*) {
	Lines := ["[START] [HookDispatcher] Stopping unified hook dispatcher…"]
	Lines.Push(Released*)
	Lines.Push("[SUCCESS] [HookDispatcher] Unified hook dispatcher stopped.")
	return Lines
}

_HDLF_Fresh() {
	PlatformChildExpect("dispatcher_life.ahk", "fresh", "0000000000000000 0", "0 0", "nothing to stop")
}
Test("hook dispatcher: a fresh dispatcher holds nothing and stops in silence (hook-dispatcher-life)", _HDLF_Fresh)

_HDLF_Life() {
	Lines := ["[DEBUG] [HookDispatcher] Subscriber registered for 'probe' (total: 1).",
		"[START] [HookDispatcher] Starting unified hook dispatcher…", "hook V L0 I1", "hook keys {All} +N", "hook start",
		"message 522 callback 1", "message 526 callback 1",
		"[SUCCESS] [HookDispatcher] Unified hook dispatcher started (1 event type(s) with subscribers).",
		"1 xxxxxxxxxxxxxxxx 1"]
	Released := ["hook stop"]
	for Key in ["LButton", "LButton Up", "RButton", "RButton Up", "MButton", "MButton Up", "XButton1", "XButton1 Up",
			"XButton2", "XButton2 Up", "WheelUp", "WheelDown", "WheelRight", "WheelLeft"]
		Released.Push("off ~*" . Key)
	Released.Push("message 522 callback 0", "message 526 callback 0")
	Lines.Push(_HDLF_Stop(Released*)*)
	Lines.Push("0000000000000000 0")
	PlatformChildExpect("dispatcher_life.ahk", "life", Lines*)
}
Test("hook dispatcher: a stop gives back all a start took (hook-dispatcher-life)", _HDLF_Life)

_HDLF_Halfway() {
	Lines := ["[START] [HookDispatcher] Starting unified hook dispatcher…", "message 522 callback 1", "message 526 callback 1",
		"[SUCCESS] [HookDispatcher] Unified hook dispatcher started (0 event type(s) with subscribers).", "1"]
	Released := ["hook stop"]
	for Key in ["LButton", "LButton Up", "RButton", "RButton Up", "MButton", "MButton Up", "XButton1", "XButton1 Up",
			"XButton2", "XButton2 Up", "WheelUp", "WheelDown", "WheelRight", "WheelLeft"]
		Released.Push("off ~*" . Key)
	Lines.Push(_HDLF_Stop(Released*)*)
	Lines.Push("0000000000000000 0")
	Lines.Push(_HDLF_Stop("message 522 callback 0", "message 526 callback 0")*)
	Lines.Push("0000000000000000 0")
	PlatformChildExpect("dispatcher_life.ahk", "halfway", Lines*)
}
Test("hook dispatcher: what a failed start left is used again, or released (hook-dispatcher-life)", _HDLF_Halfway)

_HDLF_RefusedStarts() {
	PlatformChildExpect("dispatcher_life.ahk", "refused", "[START] [HookDispatcher] Starting unified hook dispatcher…", "hook V L0 I1",
		"[ERROR] [HookDispatcher] InputHook construction failed: no hook — hook-dependent features unavailable this session.",
		"0 0000000000000000 0", "[START] [HookDispatcher] Starting unified hook dispatcher…", "hook V L0 I1",
		"hook keys {All} +N", "hook start", "message 522 callback 1", "message 526 callback 1", "message 522 callback 0",
		"message 526 callback 0", "[WARNING] [HookDispatcher] Failed to register WM_MOUSEWHEEL message hook: no such message.",
		"[SUCCESS] [HookDispatcher] Unified hook dispatcher started (0 event type(s) with subscribers).", "1 10")
}
Test("hook dispatcher: without an input hook there is no start, without wheel messages there is (hook-dispatcher-life)",
	_HDLF_RefusedStarts)

_HDLF_Costs() {
	PlatformChildExpect("dispatcher_life.ahk", "costs", "timed 0", "timed 0", "timed 1", "timed 2",
		"hook.sub_samples.probe.Named 2", "hook.sub_samples.probe.owner 2",
		"hook.sub_samples.probe.unnamed 2", "hook.sub_us.probe.Named 2", "hook.sub_us.probe.owner 2",
		"hook.sub_us.probe.unnamed 2", "clock readings 6",
		"timed 0", "timed 0", "timed 1", "closed Hook.KeyDown from 77 8",
		"closed Hook.KeyUp from 77 1", "hook.char 1", "hook.keydown 8", "hook.keydown_pre_samples 1",
		"hook.keydown_pre_us 1", "hook.keyup 1", "clock readings 1")
}
Test("hook dispatcher: one event in eight is timed, under its subscribers' names (hook-dispatcher-life)", _HDLF_Costs)

_HDLF_Renamed() {
	PlatformChildExpect("dispatcher_life.ahk", "renamed", "[START] [HookDispatcher] Stopping unified hook dispatcher…",
		"[SUCCESS] [HookDispatcher] Unified hook dispatcher stopped.", "hook.sub_samples.probe.Named 1",
		"hook.sub_us.probe.Named 1")
}
Test("hook dispatcher: a stop forgets who each subscriber was (hook-dispatcher-life)", _HDLF_Renamed)

_HDLF_Silent() {
	PlatformChildExpect("dispatcher_life.ahk", "silent", "Up 0", "Down 0", "Right 0", "Left 0")
}
Test("hook dispatcher: a wheel builds no record the log would drop (hook-dispatcher-life)", _HDLF_Silent)

_HDLF_Subscribers() {
	PlatformChildExpect("dispatcher_life.ahk", "subscribers", "[DEBUG] [HookDispatcher] Subscriber registered for 'probe' (total: 1).",
		"[DEBUG] [HookDispatcher] Subscriber registered for 'probe' (total: 2).",
		"[DEBUG] [HookDispatcher] Subscriber removed from 'probe'.", "second", "paused",
		"[DEBUG] [HookDispatcher] Subscriber registered for 'ab' (total: 1).",
		"[DEBUG] [HookDispatcher] Subscriber registered for 'a' (total: 1).",
		"[WARNING] [HookDispatcher] Subscriber for 'ab' threw: c.", "[WARNING] [HookDispatcher] Subscriber for 'a' threw: bc.",
		"[WARNING] [HookDispatcher] Tap-hold tracker 'ab' threw: c.", "[WARNING] [HookDispatcher] Tap-hold tracker 'a' threw: bc.")
}
Test("hook dispatcher: each subscriber and each fault is its own, and a pause hears nothing (hook-dispatcher-life)",
	_HDLF_Subscribers)

; A tick is a number of this very run: the text around it is compared.
_HDLF_Wheels() {
	Text := RegExReplace(PlatformChildRun("dispatcher_life.ahk", "wheels"), "tick=\d+", "tick=now")
	Expected := ""
	for Edge in ["Up", "Down", "Right", "Left", "Message"] {
		Expected .= "[WARNING] [HookDispatcher] Tap-hold tracker 'TapHoldTrackScrollCancel' threw: no tracker on " . Edge . ".`n"
		Expected .= Edge == "Message"
			? "[DEBUG] [HookDispatcher] Mouse/trackpad wheel message msg=0, delta=0, lparam=0, hwnd=0.`n"
			: "[DEBUG] [HookDispatcher] Mouse wheel " . StrLower(Edge) . " hotkey at tick=now.`n"
		Expected .= Edge . " 1`n"
	}
	; The second message of a burst is not recorded, nor one of a quiet log.
	Expected .= "last recorded 5`ncancel <> mouse button during hold`n"
	AssertEqual(Expected, Text)
}
Test("hook dispatcher: every wheel is remembered and a burst recorded once (hook-dispatcher-life)", _HDLF_Wheels)

; What Ask(Now) answers within one tick of the clock, Now being that tick.
_HDLF_WithinOneTick(Ask) {
	loop 10000 {
		Now := A_TickCount
		Answer := Ask(Now)
		if (A_TickCount == Now)
			return Answer
	}
	throw Error("the clock never stood still")
}

_HDLF_RecentWheel() {
	SavedWheel := HookDispatcher._last_wheel_tick, SavedLog := HookDispatcher._last_wheel_msg_log_tick
	; Whether a wheel Age ms ago is recent, by the question Method asked with Args.
	Aged(Age, Method, Args*) {
		Ask(Now) {
			HookDispatcher._last_wheel_tick := Now - Age
			return HookDispatcher.%Method%(Args*)
		}
		return _HDLF_WithinOneTick(Ask)
	}
	Since(Now, Wheel, Start, Guard) {
		HookDispatcher._last_wheel_tick := Wheel
		return HookDispatcher.WasWheelSince(Start & 0xFFFFFFFF, Guard)
	}
	Always := 0xFFFFFFFF
	try {
		AssertEqual(true, Aged(50, "WasWheelRecently", 50), "the guard includes its last millisecond")
		AssertEqual(false, Aged(51, "WasWheelRecently", 50))
		AssertEqual(true, Aged(180, "WasCtrlWheelRecently"))
		AssertEqual(false, Aged(181, "WasCtrlWheelRecently"), "the guard is 180 ms")
		AssertEqual(true, Aged(180, "WasWheelSince", 1))
		AssertEqual(false, Aged(181, "WasWheelSince", 1))
		HookDispatcher._last_wheel_tick := 0
		AssertEqual(false, HookDispatcher.WasWheelRecently(Always), "no wheel is never recent")
		HookDispatcher._last_wheel_tick := 1
		AssertEqual(true, HookDispatcher.WasWheelRecently(Always), "the first tick is a wheel like any other")
		; [wheel, key press, whether the wheel came after it]
		for Row in [[0, 0x90000000, false], [1, 0x90000000, true], [5000, 5000, false], [5001, 5000, true],
				[5000, 5000 + 0x80000000, false], [5000, 5001 + 0x80000000, true], [5000, 5001, false]]
			AssertEqual(Row[3], Since(0, Row[1], Row[2], Always), "row " . A_Index)
		; A wheel message is recorded when the last record is more than 120 ms old.
		for Row in [[120, false], [121, true]] {
			Record(Age, Now) {
				HookDispatcher._last_wheel_msg_log_tick := Now - Age
				HookDispatcher._OnWheelMessage(0, 0, 0, 0)
				return HookDispatcher._last_wheel_msg_log_tick == Now
			}
			Answer := ["unset"]
			Ask := Record.Bind(Row[1])
			_INTS_LogOf(() => Answer[1] := _HDLF_WithinOneTick(Ask))
			AssertEqual(Row[2], Answer[1], "a record " . Row[1] . " ms old")
		}
	} finally
		HookDispatcher._last_wheel_tick := SavedWheel, HookDispatcher._last_wheel_msg_log_tick := SavedLog
}
Test("hook dispatcher: a wheel is recent to the millisecond (hook-dispatcher-life)", _HDLF_RecentWheel)

; Which faults are reported again, by age; and when the cache forgets them all.
_HDLF_FaultsAMinuteApart() {
	Evt := "hdlf_faults"
	Fault := (*) => _TSAR_Fails("hdlf fault")
	; One is raised by a subscriber, the other by a tap-hold tracker.
	Rows := [[HookDispatcher._err_cache, Evt . ":hdlf fault", () => HookDispatcher.Dispatch(Evt), "Subscriber for"],
		[HookDispatcher._track_err_cache, "Hdlf:hdlf fault", () => HookDispatcher._TrackFault("Hdlf", Error("hdlf fault")),
			"Tap-hold tracker"]]
	Raised(Row) => InStr(_INTS_LogOf(Row[3]), Row[4]) > 0
	Reported(Row, Age) {
		Raise(Now) {
			Row[1][Row[2]] := Now - Age
			return Raised(Row)
		}
		return _HDLF_WithinOneTick(Raise)
	}
	HookDispatcher.Register(Evt, Fault)
	Saved := [Rows[1][1].Clone(), Rows[2][1].Clone()]
	try {
		for Row in Rows {
			Row[1].Clear()
			AssertEqual(false, Reported(Row, 60000), Row[4] . ": the same fault within a minute is one fault")
			AssertEqual(true, Reported(Row, 60001), Row[4] . ": and a new one after it")
			Row[1].Clear()
			loop 254
				Row[1]["other " . A_Index] := A_TickCount
			AssertEqual(false, Reported(Row, 0), Row[4] . ": 255 faults are remembered")
			Row[1]["one more"] := A_TickCount
			AssertEqual(256, Row[1].Count)
			AssertEqual(true, Raised(Row), Row[4] . ": the next one forgets them all")
			AssertEqual(1, Row[1].Count)
		}
	} finally {
		HookDispatcher.Unregister(Evt, Fault)
		for Index, Row in Rows {
			Row[1].Clear()
			for Signature, Tick in Saved[Index]
				Row[1][Signature] := Tick
		}
	}
}
Test("hook dispatcher: a fault is reported once a minute, and the memory is bounded (hook-dispatcher-life)",
	_HDLF_FaultsAMinuteApart)
