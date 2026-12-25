; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_engine_keystroke_timing.ahk

; ==============================================================================
; MODULE: Prediction Engine Keystroke Timing (Windows)
; DESCRIPTION:
; What a keystroke does to the prediction waiting to be sent
; (ai/engine/prediction/keystats.ahk): the delay armed, the text and the control
; it is bound to, and what a caller that lost its turn leaves untouched. The
; fixture also serves test_engine_chain_and_cancellation.ahk.
;
; FEATURES & RATIONALE:
; 1. The engine runs on a copy of its state with its timer and network ports
;    recorded, so an armed prediction is fired by the test, never by the clock.
; 2. LLM_Engine_FirePrediction is recorded: what it does with a request is
;    exec.ahk's own subject.
;
; ROOT CAUSE ENCODED:
; A superseded request kept the loading tooltip alive and held Ollama's single
; slot for seconds after the user stopped typing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The Fixture =======
; ==============================
; ==============================

; Records the timers armed and cancelled.
class _LEKT_Timer {
	__New(World) {
		this.World := World
	}

	After(Callback, DelayMs) {
		this.World.Armed.Push({ Fn: Callback, DelayMs: DelayMs })
		return "armed"
	}

	Cancel(Callback) {
		this.World.CancelledTimers.Push(Callback)
	}
}

; Records which kind each network cancellation spares.
class _LEKT_Http {
	__New(World) {
		this.World := World
	}

	Post(Args*) {
		throw Error("no request may leave during a keystroke")
	}

	Cancel(SpareKind := "") {
		this.World.Spared.Push(SpareKind)
	}
}

; Runs Body(World) on a copy of the engine with every outside effect recorded.
_LEKT_Run(Body) {
	global _LLM_Engine, _LLM_Live, _LLM_Bridge_Buffer
	global _LLM_Ollama_ActiveStreams, _LLM_Ollama_Async, _LLM_Remote_Async
	Saved := { Engine: _LLM_Engine, Live: _LLM_Live, Buffer: _LLM_Bridge_Buffer,
		Streams: _LLM_Ollama_ActiveStreams, Ollama: _LLM_Ollama_Async, Remote: _LLM_Remote_Async }
	World := { Armed: [], CancelledTimers: [], Spared: [], Fired: [], Streams: 0, Async: 0, Observers: 0,
		Hwnd: 11, Control: 12 }
	Boundaries := [
		[LLM_Engine_FirePrediction, (Self, Args*) => (World.Fired.Push(Args), "fired")],
		[LLM_OllamaCancelStreams, (Self) => World.Streams += 1],
		[LLM_OllamaCancelAllAsync, (Self) => World.Async += 1],
		[LLM_Bridge_CancelPrefixObserver, (Self) => World.Observers += 1],
		[WinGetID, (Self, Args*) => World.Hwnd],
		[WIGetFocusedControlToken, (Self) => World.Control],
	]
	for Boundary in Boundaries
		AssertFalse(Boundary[1].HasOwnProp("Call"), "boundary " . A_Index . " must be the real one before the fixture")
	Timer := LLM_Engine_SetPort("timer", _LEKT_Timer(World))
	Http := LLM_Engine_SetPort("http", _LEKT_Http(World))
	try {
		Engine := Saved.Engine.Clone()
		if Engine.Has("request_plan")
			Engine.Delete("request_plan")
		for Key, Value in Map("enabled", true, "debounce_ms", 500, "instant_on_word_end", false,
				"min_request_interval_ms", 300, "request_id", 7, "active_request_signature", "signature",
				"pending_timer", "", "timer_active", false, "last_buffer", "before", "last_ctx", "context",
				"last_results", ["shown"], "last_result", "shown", "last_semantic_signature", "semantic")
			Engine[Key] := Value
		_LLM_Engine := Engine
		_LLM_Live := Map("active", false, "profile_id", "", "num_predictions", 0)
		_LLM_Bridge_Buffer := ""
		_LLM_Ollama_ActiveStreams := []
		_LLM_Ollama_Async := Map()
		_LLM_Remote_Async := Map()
		for Boundary in Boundaries
			Boundary[1].DefineProp("Call", { Call: Boundary[2] })
		Body(World)
	} finally {
		for Boundary in Boundaries
			if Boundary[1].HasOwnProp("Call")
				Boundary[1].DeleteProp("Call")
		LLM_Engine_SetPort("http", Http)
		LLM_Engine_SetPort("timer", Timer)
		_LLM_Remote_Async := Saved.Remote
		_LLM_Ollama_Async := Saved.Ollama
		_LLM_Ollama_ActiveStreams := Saved.Streams
		_LLM_Bridge_Buffer := Saved.Buffer
		_LLM_Live := Saved.Live
		_LLM_Engine := Saved.Engine
	}
}

; A guard that holds for its first Admitted calls, then refuses for good.
_LEKT_Guard(Admitted) {
	State := { Calls: 0, Critical: 0 }
	return { State: State, Fn: () => (State.Calls += 1, State.Critical := A_IsCritical, State.Calls <= Admitted) }
}

; Asserts the one armed prediction: its delay, then what firing it asks for.
; @returns {Map|Integer} The prompt override it carries, 0 for none.
_LEKT_AssertArmed(World, DelayMs, Text, Hwnd, Control, Message) {
	global _LLM_Engine
	AssertEqual(1, World.Armed.Length, Message . ": one timer is armed")
	AssertEqual(DelayMs, World.Armed[1].DelayMs, Message . ": delay")
	AssertTrue(_LLM_Engine["timer_active"], Message . ": the engine says so")
	AssertTrue(_LLM_Engine["pending_timer"] == World.Armed[1].Fn, Message . ": and holds its handle")
	AssertEqual(Text, _LLM_Engine["last_buffer"], Message . ": the text is recorded")
	World.Armed[1].Fn.Call()
	AssertEqual(1, World.Fired.Length, Message . ": the timer asks one prediction")
	AssertEqual(Text, World.Fired[1][1], Message . ": on the text of the keystroke")
	AssertEqual(Hwnd, World.Fired[1][2]["hwnd"], Message . ": for its window")
	AssertEqual(Control, World.Fired[1][2]["control"], Message . ": and its control")
	return World.Fired[1][3]
}





; ================================
; ================================
; ======= 2/ The Keystroke =======
; ================================
; ================================

_LEKT_KeystrokeArms() {
	_LEKT_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		Previous := Critical(37)
		try {
			LLM_Engine_OnKeystroke("bonjour ")
			AssertEqual(37, A_IsCritical, "the caller's critical setting is given back")
		} finally Critical(Previous)
		AssertEqual(8, _LLM_Engine["request_id"], "the keystroke retires the request in flight")
		AssertEqual("", _LLM_Engine["active_request_signature"], "and its signature")
		AssertEqual(1, World.Streams, "its stream is cancelled")
		AssertEqual(1, World.Async, "so is its Ollama request")
		AssertEqual("api_test", World.Spared[1], "the remote ones too, but the user's own test of an entry")
		AssertEqual(0, _LEKT_AssertArmed(World, 500, "bonjour ", 11, 12, "a completed word"),
			"with no prompt of its own")
		World.Armed[1].Fn.Call()
		AssertEqual(1, World.Fired.Length, "a timer that already fired asks nothing more")
	}
}
Test("LLM engine typing: a completed word arms one prediction on its own text and control", _LEKT_KeystrokeArms)

_LEKT_NextKeystrokeSupersedes() {
	_LEKT_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		LLM_Engine_OnKeystroke("un ")
		First := World.Armed[1].Fn
		LLM_Engine_OnKeystroke("un d")
		AssertEqual(1, World.CancelledTimers.Length, "the next letter cancels the armed timer")
		AssertTrue(World.CancelledTimers[1] == First, "that very one")
		AssertEqual(1, World.Armed.Length, "and arms nothing inside a word")
		AssertFalse(_LLM_Engine["timer_active"], "the engine waits for nothing")
		AssertEqual("", _LLM_Engine["pending_timer"], "and holds no handle")
		AssertEqual("un d", _LLM_Engine["last_buffer"], "the text typed so far is recorded")
		First.Call()
		AssertEqual(0, World.Fired.Length, "a timer that escaped its cancellation sends nothing")
	}
}
Test("LLM engine typing: a letter inside the next word withdraws the armed prediction",
	_LEKT_NextKeystrokeSupersedes)

; Instant word ends stay a timer of one millisecond: a period of 0 deletes it.
_LEKT_Delays() {
	for Row in [["debounce", 500, false, 500], ["zero debounce", 0, false, 1], ["instant", 500, true, 1]]
		_LEKT_Run(_Body.Bind(Row))
	_LEKT_Run(_Never)
	_LEKT_Run(_Live)
	_Body(Row, World) {
		global _LLM_Engine
		_LLM_Engine["debounce_ms"] := Row[2]
		_LLM_Engine["instant_on_word_end"] := Row[3]
		LLM_Engine_OnKeystroke("mot ")
		_LEKT_AssertArmed(World, Row[4], "mot ", 11, 12, Row[1])
	}
	_Never(World) {
		global _LLM_Engine
		_LLM_Engine["debounce_ms"] := -1
		LLM_Engine_OnKeystroke("mot ")
		AssertEqual(0, World.Armed.Length, "a debounce of never arms nothing")
		AssertEqual("mot ", _LLM_Engine["last_buffer"], "the text is recorded all the same")
	}
	_Live(World) {
		global _LLM_Live
		_LLM_Live := Map("active", true, "profile_id", "translate_en", "num_predictions", 2)
		LLM_Engine_OnKeystroke("mot ")
		Override := _LEKT_AssertArmed(World, 80, "mot ", 11, 12, "live mode")
		AssertEqual("translate_en", Override["profile_id"], "live mode's own prompt")
		AssertEqual(2, Override["num_predictions"], "and count")
		AssertTrue(Override["live"], "marked as live")
	}
}
Test("LLM engine typing: the delay is the user's, live mode's, or a word end's", _LEKT_Delays)

_LEKT_DisabledEngine() {
	_LEKT_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		_LLM_Engine["enabled"] := false
		LLM_Engine_OnKeystroke("mot ")
		AssertEqual(false, LLM_Engine_StartTimer(0, "mot "), "a hotstring chain is refused")
		AssertEqual(0, World.Armed.Length, "nothing is armed")
		AssertEqual(7, _LLM_Engine["request_id"], "nothing is retired")
		AssertEqual("before", _LLM_Engine["last_buffer"], "nothing is recorded")
	}
}
Test("LLM engine typing: a disabled engine ignores the keystroke", _LEKT_DisabledEngine)

; The bridge defers a keystroke; by then a newer one may own the engine. Each
; row is how many checks still pass, and what the keystroke may have done by then.
_LEKT_GuardWithdraws() {
	for Row in [
		{ Admitted: 0, Timers: 0, RequestId: 7, Cancels: 0 },
		{ Admitted: 1, Timers: 1, RequestId: 7, Cancels: 0 },
		{ Admitted: 2, Timers: 1, RequestId: 8, Cancels: 1 },
		{ Admitted: 3, Timers: 1, RequestId: 8, Cancels: 1 },
	]
		_LEKT_Run(_Refused.Bind(Row))
	_LEKT_Run(_Admitted)
	_Refused(Row, World) {
		global _LLM_Engine
		Label := Row.Admitted . " check(s) passed"
		Waiting := () => 0
		_LLM_Engine["pending_timer"] := Waiting
		Guard := _LEKT_Guard(Row.Admitted)
		AssertEqual(false, LLM_Engine_OnKeystroke("mot ", 0, Guard.Fn), Label . ": refused")
		AssertTrue(Guard.State.Critical > 0, Label . ": no other callback may slip between the check and the effect")
		AssertEqual(Row.Timers, World.CancelledTimers.Length, Label . ": timers cancelled")
		AssertEqual(Row.RequestId, _LLM_Engine["request_id"], Label . ": request id")
		AssertEqual(Row.Cancels, World.Spared.Length, Label . ": requests cancelled")
		AssertEqual(0, World.Armed.Length, Label . ": nothing is armed")
		AssertEqual("before", _LLM_Engine["last_buffer"], Label . ": the text is not recorded")
	}
	_Admitted(World) {
		LLM_Engine_OnKeystroke("mot ", 0, _LEKT_Guard(4).Fn)
		_LEKT_AssertArmed(World, 500, "mot ", 11, 12, "every check passed")
	}
}
Test("LLM engine typing: a keystroke that lost its turn stops where it lost it", _LEKT_GuardWithdraws)

_LEKT_SourceReceipt() {
	_LEKT_Run(_Given)
	_LEKT_Run(_Unusable)
	_Given(World) {
		LLM_Engine_OnKeystroke("mot ", 0, , Map("hwnd", 21, "control", 22))
		_LEKT_AssertArmed(World, 500, "mot ", 21, 22, "the bridge's own receipt")
	}
	_Unusable(World) {
		LLM_Engine_OnKeystroke("mot ", 0, , Map("hwnd", 21))
		_LEKT_AssertArmed(World, 500, "mot ", 0, 0, "half a receipt names no control")
	}
}
Test("LLM engine typing: the prediction belongs to the control the caller captured", _LEKT_SourceReceipt)

_LEKT_CallerScheduler() {
	_LEKT_Run(_Body)
	_Body(World) {
		Scheduled := []
		LLM_Engine_OnKeystroke("mot ", (Fn, Period) => Scheduled.Push([Fn, Period]))
		AssertEqual(1, Scheduled.Length, "the caller's scheduler arms it")
		AssertEqual(-500, Scheduled[1][2], "with SetTimer's one-shot period")
		AssertEqual(0, World.Armed.Length, "the engine's own port stays idle")
		AssertEqual("scheduled", _LLM_Engine_ArmTimer(() => 0, -5, (Fn, Period) => "scheduled"), "its answer is given")
		AssertEqual("armed", _LLM_Engine_ArmTimer(() => 0, -5, 0), "so is the port's")
		AssertEqual(5, World.Armed[1].DelayMs, "the port takes a delay, not a period")
		for Refused in [1, "", {}] {
			Reason := ""
			try
				_LLM_Engine_ArmTimer(() => 0, -5, Refused)
			catch TypeError as Err
				Reason := Err.Message
			AssertEqual("A debounce scheduler must be callable, or 0 for the engine's timer port.", Reason,
				"case " . A_Index)
		}
	}
}
Test("LLM engine typing: a caller may arm the prediction itself", _LEKT_CallerScheduler)





; ===============================================
; ===============================================
; ======= 3/ The Control Being Typed Into =======
; ===============================================
; ===============================================

_LEKT_AcceptSource() {
	_LEKT_Run(_Body)
	_Body(World) {
		for Row in [
			[1, 1, 1, 1, "the smallest handles"],
			[0, 12, 0, 0, "no window"],
			[11, 0, 0, 0, "no control"],
			[-1, 12, 0, 0, "a negative window"],
			[11, -1, 0, 0, "a negative control"],
			["11", 12, 0, 0, "a window that is no handle"],
			[11, "12", 0, 0, "a control that is no token"],
		] {
			World.Hwnd := Row[1]
			World.Control := Row[2]
			Source := _LLM_Engine_CaptureAcceptSource()
			AssertEqual(Row[3], Source["hwnd"], Row[5] . ": window")
			AssertEqual(Row[4], Source["control"], Row[5] . ": control")
		}
	}
}
Test("LLM engine typing: a window and a control are captured together or not at all", _LEKT_AcceptSource)

_LEKT_AcceptSourceProbe() {
	_LEKT_Run(_Body)
	_Body(World) {
		Seen := []
		WIGetFocusedControlToken.DefineProp("Call", { Call: (Self) => (Seen.Push(A_IsCritical), 12) })
		Previous := Critical("Off")
		try {
			_LLM_Engine_CaptureAcceptSource()
			AssertEqual(0, A_IsCritical, "the caller's setting is given back")
			AssertTrue(Seen[1] > 0, "the two probes are one instant")
			WIGetFocusedControlToken.DefineProp("Call", { Call: _Fail })
			Source := _LLM_Engine_CaptureAcceptSource()
			AssertEqual(0, A_IsCritical, "a failed probe gives it back too")
		} finally Critical(Previous)
		AssertEqual(0, Source["hwnd"], "a failed probe names no window")
		AssertEqual(0, Source["control"], "and no control")
	}
	_Fail(Self) {
		throw Error("the control cannot be read")
	}
}
Test("LLM engine typing: a failed focus probe names no control", _LEKT_AcceptSourceProbe)
