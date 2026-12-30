; tests/unit/platform/focus/test_secure_field_detector_probe.ahk

; ==============================================================================
; MODULE: Secure-Field Deferred Provider Probe
; DESCRIPTION:
; How the password detector asks the disposable UIA worker about a field no
; native style can classify: when it asks, what it publishes when the worker
; answers, and when it silences a process or drops a stale answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Field read-ahead ========
; ====================================
; ====================================

_SFDP2_ReadFocusedCases() {
	global SFD_FIELD_WATCH
	State := { Token: 81, Secure: false, Conclusive: false, Later: [] }
	Wanted := true
	SFD_FIELD_WATCH := () => Wanted
	Detect(Self, Hwnd, &Conclusive) {
		Conclusive := State.Conclusive
		return false
	}
	Stubs := [[WIGetFocusedControlToken, (Self) => State.Token],
		[SFD_IsSecureAppWindow, (Self, *) => State.Secure],
		[SFD_DetectNative, Detect],
		[SFD_ReadFieldLater, (Self, Hwnd) => State.Later.Push(Hwnd)]]
	Check() {
		SFD_ReadFocusedField()
		AssertEqual(1, State.Later.Length, "an unreadable field is asked about")
		AssertEqual(81, State.Later[1])
		State.Conclusive := true
		SFD_ReadFocusedField()
		State.Conclusive := false, State.Secure := true
		SFD_ReadFocusedField()
		State.Secure := false, State.Token := 0
		SFD_ReadFocusedField()
		State.Token := 81, Wanted := false
		SFD_ReadFocusedField()
		AssertEqual(1, State.Later.Length,
			"a native answer, a password manager, no focus or no consumer asks nothing")
		Wanted := true
		WasSuspended := A_IsSuspended
		Suspend(1)
		try SFD_ReadFocusedField()
		finally Suspend(WasSuspended ? 1 : 0)
		AssertEqual(1, State.Later.Length, "a paused driver asks nothing")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: a focus change asks about an unreadable field only (secure-field-read-ahead)",
	_SFDM_WithState.Bind(_SFDP2_ReadFocusedCases))

; A native read that never says whether it is conclusive is an unread field for its
; three callers, whatever it returned.
_SFDP2_UnansweredNativeRead() {
	global SFD_FIELD_WATCH
	Later := [], Probed := []
	SFD_FIELD_WATCH := () => true
	Stubs := [[WIGetFocusedControlToken, (Self) => 81],
		[SFD_IsSecureAppWindow, (Self, *) => false],
		[SFD_EnsureFocusTracking, (Self) => true],
		[SFD_DetectNative, (Self, Hwnd, &Conclusive) => Hwnd == 82],
		[SFD_TryGetCachedVerdict, (Self, *) => false],
		[SFD_ScheduleUiaProbe, (Self, Hwnd, Generation) => Probed.Push(Hwnd)],
		[SFD_ReadFieldLater, (Self, Hwnd) => Later.Push(Hwnd)]]
	Check() {
		SFD_ReadFocusedField()
		AssertEqual(1, Later.Length, "a focus change asks the worker")
		AssertEqual(81, Later[1])
		AssertFalse(SFD_WithholdsExpansion(82), "an unread field withholds no expansion")
		AssertEqual(2, Later.Length, "an expansion asks the worker for the next time")
		AssertEqual(82, Later[2])
		AssertTrue(SFD_IsSecureField(81), "an unread field is secure until it is read")
		AssertEqual(1, Probed.Length, "and is probed")
		AssertEqual(81, Probed[1])
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: a native read that answers nothing leaves the field unread (secure-field-read-ahead)",
	_SFDM_WithState.Bind(_SFDP2_UnansweredNativeRead))

_SFDP2_ReadLaterCases() {
	global SFD_FIELD_CACHE
	Scheduled := []
	State := { Tracking: false }
	Stubs := [[SFD_EnsureFocusTracking, (Self) => State.Tracking],
		[SFD_ScheduleUiaProbe, (Self, Hwnd, Generation) => Scheduled.Push([Hwnd, Generation])]]
	Check() {
		SFD_ReadFieldLater(81)
		AssertEqual(0, Scheduled.Length, "a verdict nothing can invalidate is worth no probe")
		State.Tracking := true
		SFD_ReadFieldLater(81)
		AssertEqual(1, Scheduled.Length)
		AssertEqual(81, Scheduled[1][1])
		AssertEqual(7, Scheduled[1][2])
		SFD_FIELD_CACHE["current_element_id"] := "uia:known"
		SFD_ReadFieldLater(81)
		AssertEqual(1, Scheduled.Length, "a field read since the last focus change is not asked again")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: a field is probed once per focus change when tracked (secure-field-read-ahead)",
	_SFDM_WithState.Bind(_SFDP2_ReadLaterCases))

_SFDP2_WatchIsSingle() {
	Armed := []
	Stubs := [[SFD_EnsureFocusTracking, (Self) => Armed.Push(1)]]
	Check() {
		AssertThrows(() => SFD_StartFieldWatch("not callable"))
		AssertEqual(0, Armed.Length, "a refused watch installs nothing")
		SFD_StartFieldWatch(() => true)
		AssertEqual(1, Armed.Length, "the watch needs focus tracking")
		AssertThrows(() => SFD_StartFieldWatch(() => true), "a second watch is refused")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: the field watch starts once with a function (secure-field-read-ahead)",
	_SFDM_WithState.Bind(_SFDP2_WatchIsSingle))

_SFDP2_FocusEvent() {
	global SFD_FIELD_WATCH, SFD_UIA_IDLE_REQUIRED_MS
	Seen := { Noted: 0, Read: 0 }
	Stubs := [[HotPath_NoteWinEvent, (Self) => (Seen.Noted += 1)],
		[SFD_ReadFocusedField, (Self) => (Seen.Read += 1)]]
	Check() {
		SFD_FIELD_WATCH := () => true
		SFD_UIA_IDLE_REQUIRED_MS := 1
		Before := SFD_FocusSnapshot().Generation
		SFD_FocusEventCallback()
		AssertEqual(1, Seen.Noted, "the event is counted for the hot path")
		AssertTrue(SFD_FocusSnapshot().Generation != Before, "the old field is forgotten")
		Started := A_TickCount
		while !Seen.Read && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10) ; host-bound: waits for the one-shot the callback armed
		AssertEqual(1, Seen.Read, "and the new one is read after the idle wait")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: a focus event forgets the verdict and reads the new field (secure-field-focus-event)",
	_SFDM_WithState.Bind(_SFDP2_FocusEvent))





; ========================================
; ========================================
; ======= 2/ One probe in flight =========
; ========================================
; ========================================

_SFDP2_Pending() {
	global SFD_FIELD_CACHE
	return SFD_FIELD_CACHE["pending_hwnd"] . ":" . SFD_FIELD_CACHE["pending_generation"]
}

_SFDP2_Scheduling() {
	Armed := []
	State := { Ok: true }
	Stubs := [[_SFD_ArmUiaProbeTimer,
		(Self, Hwnd, Generation, Delay) => (Armed.Push([Hwnd, Generation, Delay]), State.Ok)]]
	Check() {
		SFD_ScheduleUiaProbe(81, 7)
		SFD_ScheduleUiaProbe(81, 7)
		AssertEqual(1, Armed.Length, "typing in one unknown field arms one probe")
		AssertEqual("81:7", _SFDP2_Pending())
		SFD_ScheduleUiaProbe(81, 8)
		AssertEqual(2, Armed.Length, "a new focus generation arms its own")
		State.Ok := false
		SFD_ScheduleUiaProbe(82, 8)
		AssertEqual("0:0", _SFDP2_Pending(), "a timer that cannot be armed frees the slot")
		SFD_ScheduleUiaProbe(82, 8)
		AssertEqual(4, Armed.Length, "so the next key retries")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: one probe is pending per focused field (secure-field-probe-slot)",
	_SFDM_WithState.Bind(_SFDP2_Scheduling))

_SFDP2_RealTimer() {
	Got := []
	Stubs := [[SFD_ProbeFocusedUia, (Self, Hwnd, Generation, *) => Got.Push([Hwnd, Generation])]]
	Check() {
		AssertTrue(_SFD_ArmUiaProbeTimer(81, 7, 0), "the one-shot is armed")
		Started := A_TickCount
		while !Got.Length && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10) ; host-bound: waits for the armed one-shot
		AssertEqual(1, Got.Length, "it fires once, even for a zero delay")
		AssertEqual(81, Got[1][1])
		AssertEqual(7, Got[1][2])
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: the probe one-shot carries its focus owner (secure-field-probe-slot)",
	_SFDM_WithState.Bind(_SFDP2_RealTimer))

_SFDP2_Idle() {
	global SFD_UIA_IDLE_REQUIRED_MS
	SFD_UIA_IDLE_REQUIRED_MS := 250
	AssertEqual(250, SFD_UiaProbeIdleRemainingMs(0))
	AssertEqual(250, SFD_UiaProbeIdleRemainingMs(-5), "a negative idle counts as none")
	AssertEqual(1, SFD_UiaProbeIdleRemainingMs(249))
	AssertEqual(0, SFD_UiaProbeIdleRemainingMs(5000))
}
Test("secure field: a probe waits only the missing quiet time (secure-field-probe-idle)",
	_SFDM_WithState.Bind(_SFDP2_Idle))





; ================================
; ================================
; ======= 3/ Hostile cache =======
; ================================
; ================================

class _SFDP2_HostileMap extends Map {
	Seen := []
	Has(Key) {
		this.Seen.Push(A_IsCritical)
		return super.Has(Key)
	}
}

_SFDP2_Hostile() {
	global SFD_UIA_HOSTILE_CACHE, SFD_UIA_HOSTILE_TTL_MS
	SFD_UIA_HOSTILE_CACHE := _SFDP2_HostileMap()
	_SFD_MarkUiaHostile("")
	AssertEqual(0, SFD_UIA_HOSTILE_CACHE.Count, "an unknown process is never silenced")
	_SFD_MarkUiaHostile("slow.exe")
	Critical("Off")
	AssertTrue(_SFD_UiaProcessIsHostile("slow.exe"))
	Seen := SFD_UIA_HOSTILE_CACHE.Seen
	AssertTrue(Seen[Seen.Length] > 0, "the lookup cannot be interrupted by a renewal")
	AssertFalse(_SFD_UiaProcessIsHostile("other.exe"))
	AssertFalse(_SFD_UiaProcessIsHostile(""))
	Later := SFD_UIA_HOSTILE_CACHE["slow.exe"].Tick + SFD_UIA_HOSTILE_TTL_MS + 1
	AssertFalse(_SFD_UiaProcessIsHostile("slow.exe", Later), "the quiet window ends")
	AssertEqual(0, SFD_UIA_HOSTILE_CACHE.Count, "and its entry is dropped")
}
Test("secure field: a silent process is skipped for a bounded time (secure-field-hostile)",
	_SFDM_WithState.Bind(_SFDP2_Hostile))





; ================================
; ================================
; ======= 4/ Worker answer =======
; ================================
; ================================

_SFDP2_Parse() {
	Good(Text) => SFD_ParsePasswordWorkerVerdict("ok", Map("Text", Text))
	Secure := Good("1`nuia:81")
	AssertTrue(Secure["Secure"])
	AssertEqual("uia:81", Secure["ElementId"])
	AssertFalse(Good("0`nuia:81")["Secure"])
	for _, Bad in ["1", "2`nuia", "`nuia", "1`n", "1`nui`na", "1`nui`ra"]
		AssertEqual(0, Good(Bad), "a malformed payload is no verdict: " . Bad)
	AssertEqual(0, SFD_ParsePasswordWorkerVerdict("timeout", Map("Text", "1`nuia")))
	AssertEqual(0, SFD_ParsePasswordWorkerVerdict("ok", "1`nuia"), "a result must be a Map")
	AssertEqual(0, SFD_ParsePasswordWorkerVerdict("ok", Map()), "an empty result is no verdict")
}
Test("secure field: only a well-formed worker answer is a verdict (secure-field-worker-answer)", _SFDP2_Parse)

; Runs one terminal with a pending owner 81:7 and reports what it published.
_SFDP2_Terminal(Spec) {
	global SFD_FIELD_CACHE, SFD_UIA_HOSTILE_CACHE
	SFD_FIELD_CACHE["pending_hwnd"] := 81
	SFD_FIELD_CACHE["pending_generation"] := Spec.Get("Pending", 7)
	Live := Spec.Get("Live", Map("Hwnd", 1))
	return SFD_OnUiaWorkerTerminal(81, Spec.Get("Generation", 7),
		() => Spec.Get("Current", 81), () => Live,
		(*) => Spec.Get("Matches", true),
		Spec.Get("Status", "ok"), Spec.Get("Context", Map("ProcName", "slow.exe")),
		Spec.Get("Result", Map("Text", "0`nuia:81")))
}

_SFDP2_Publishes() {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["focus_tracking_active"] := true
	AssertTrue(_SFDP2_Terminal(Map()), "a current answer is published")
	Secure := true
	AssertTrue(SFD_TryGetCachedVerdict(81, 7, "uia:81", &Secure))
	AssertFalse(Secure, "the field reads public")
	AssertEqual("0:0", _SFDP2_Pending(), "the slot is released")
}
Test("secure field: a current worker answer is published for its field (secure-field-worker-answer)",
	_SFDM_WithState.Bind(_SFDP2_Publishes))

_SFDP2_Refuses() {
	global SFD_FIELD_CACHE, SFD_UIA_HOSTILE_CACHE
	Cases := [
		Map("Generation", 6),
		Map("Current", 82),
		Map("Matches", false),
		Map("Live", 0),
		Map("Context", 0)]
	for _, Spec in Cases {
		SFD_FIELD_CACHE["hwnd"] := 0
		AssertFalse(_SFDP2_Terminal(Spec), "a stale answer is dropped")
		AssertEqual(0, SFD_FIELD_CACHE["hwnd"], "and publishes nothing")
	}
	AssertEqual(0, SFD_UIA_HOSTILE_CACHE.Count, "a stale answer does not blame the process")
	AssertEqual("0:0", _SFDP2_Pending())
	WasSuspended := A_IsSuspended
	Suspend(1)
	try AssertFalse(_SFDP2_Terminal(Map()), "a paused driver publishes nothing")
	finally Suspend(WasSuspended ? 1 : 0)
	AssertEqual(0, SFD_FIELD_CACHE["hwnd"])
}
Test("secure field: a stale or paused worker answer publishes nothing (secure-field-worker-answer)",
	_SFDM_WithState.Bind(_SFDP2_Refuses))

_SFDP2_Silences() {
	global SFD_UIA_HOSTILE_CACHE
	for _, Status in ["timeout", "failed"] {
		SFD_UIA_HOSTILE_CACHE := Map()
		AssertFalse(_SFDP2_Terminal(Map("Status", Status)))
		AssertTrue(SFD_UIA_HOSTILE_CACHE.Has("slow.exe"), Status . " silences the process")
		AssertEqual("0:0", _SFDP2_Pending())
	}
	SFD_UIA_HOSTILE_CACHE := Map()
	_SFDP2_Terminal(Map("Status", "cancelled"))
	_SFDP2_Terminal(Map("Result", Map("Text", "bad")))
	AssertEqual(0, SFD_UIA_HOSTILE_CACHE.Count, "a cancel or an odd payload is not a silent process")
}
Test("secure field: only a timed-out or failed worker silences its process (secure-field-hostile)",
	_SFDM_WithState.Bind(_SFDP2_Silences))





; =============================
; =============================
; ======= 5/ Dispatch =========
; =============================
; =============================

_SFDP2_Context() {
	Stubs := [[WIGetForegroundHwnd, (Self) => A_ScriptHwnd],
		[WIGetFocusedControlToken, (Self) => 82],
		[KS_GetPhysicalInputEpoch, (Self) => 41]]
	Check() {
		Context := SFD_CurrentUiaContext()
		AssertEqual(A_ScriptHwnd, Context["Hwnd"])
		AssertEqual(82, Context["Control"])
		AssertEqual(41, Context["InputEpoch"])
		PreviousHidden := DetectHiddenWindows(true)
		try AssertEqual(WinGetProcessName("ahk_id " . A_ScriptHwnd), Context["ProcName"])
		finally DetectHiddenWindows(PreviousHidden)
	}
	DetectHidden := DetectHiddenWindows(true)
	try _SFDM_Stubbed(Stubs, Check)
	finally DetectHiddenWindows(DetectHidden)
	_SFDM_Stubbed([[WIGetForegroundHwnd, (Self) => 0], [WIGetFocusedControlToken, (Self) => 82]],
		() => AssertEqual(0, SFD_CurrentUiaContext(), "no window in front, no context"))
	_SFDM_Stubbed([[WIGetForegroundHwnd, (Self) => 5], [WIGetFocusedControlToken, (Self) => 0]],
		() => AssertEqual(0, SFD_CurrentUiaContext(), "no focused control, no context"))
}
Test("secure field: the worker context names the window, control and input (secure-field-worker-context)",
	_SFDP2_Context)

; One probe of pending owner 81:7 with an idle user; returns what happened.
_SFDP2_Probe(State, ExplicitPorts := true) {
	global SFD_FIELD_CACHE, SFD_UIA_REQUEST_FN, SFD_UIA_START_FN, SFD_UIA_CONTEXT_MATCH_FN
	SFD_FIELD_CACHE["pending_hwnd"] := 81
	SFD_FIELD_CACHE["pending_generation"] := 7
	Request(Context, Terminal) {
		State.Requests += 1
		return State.Accept
	}
	Start() {
		State.Starts += 1
	}
	Current() {
		return State.Current is Error ? _SFDP2_Throw(State.Current) : State.Current
	}
	if ExplicitPorts
		return SFD_ProbeFocusedUia(81, 7, Current, () => State.Context,
			Request, Start, (*) => true)
	SFD_UIA_REQUEST_FN := Request
	SFD_UIA_START_FN := Start
	SFD_UIA_CONTEXT_MATCH_FN := (*) => true
	return SFD_ProbeFocusedUia(81, 7, Current, () => State.Context)
}

_SFDP2_Throw(Err) {
	throw Err
}

_SFDP2_NewState() {
	return { Requests: 0, Starts: 0, Accept: true, Current: 81,
		Context: Map("Control", 81, "ProcName", "app.exe") }
}

_SFDP2_Dispatch() {
	global SFD_UIA_IDLE_REQUIRED_MS
	SFD_UIA_IDLE_REQUIRED_MS := 0
	State := _SFDP2_NewState()
	AssertTrue(_SFDP2_Probe(State))
	AssertEqual("81:7", _SFDP2_Pending(), "an accepted request keeps its slot")
	State := _SFDP2_NewState()
	AssertTrue(_SFDP2_Probe(State, false), "the configured ports serve the deferred probe")
	AssertEqual(1, State.Requests)
	State := _SFDP2_NewState()
	State.Accept := false
	AssertFalse(_SFDP2_Probe(State))
	AssertEqual(1, State.Starts, "a refusing worker is started")
	AssertEqual("0:0", _SFDP2_Pending())
	for _, Bad in [0, Map("Control", 99)] {
		State := _SFDP2_NewState()
		State.Context := Bad
		AssertFalse(_SFDP2_Probe(State), "a context for another control sends nothing")
		AssertEqual(0, State.Requests)
		AssertEqual("0:0", _SFDP2_Pending())
	}
	_SFD_MarkUiaHostile("app.exe")
	State := _SFDP2_NewState()
	AssertFalse(_SFDP2_Probe(State), "a silent process is not asked")
	AssertEqual(0, State.Requests)
}
Test("secure field: the deferred probe sends one request for its own control (secure-field-probe-dispatch)",
	_SFDM_WithState.Bind(_SFDP2_Dispatch))

_SFDP2_StaleOwnerAndErrors() {
	global SFD_UIA_IDLE_REQUIRED_MS, SFD_FIELD_CACHE
	SFD_UIA_IDLE_REQUIRED_MS := 0
	for _, Current in [99, Error("no focus")] {
		State := _SFDP2_NewState()
		State.Current := Current
		AssertFalse(_SFDP2_Probe(State))
		AssertEqual(0, State.Requests)
		AssertEqual("0:0", _SFDP2_Pending(), "a stale or unreadable owner frees the slot")
	}
	SFD_FIELD_CACHE["focus_generation"] := 8
	State := _SFDP2_NewState()
	AssertFalse(_SFDP2_Probe(State), "an older generation is stale")
	AssertEqual("0:0", _SFDP2_Pending())
	SFD_FIELD_CACHE["focus_generation"] := 7
	AssertFalse(SFD_ProbeFocusedUia(81, 7, () => 81, () => Map("Control", 81)),
		"unconfigured ports refuse")
}
Test("secure field: a stale or unreadable probe owner sends nothing (secure-field-probe-dispatch)",
	_SFDM_WithState.Bind(_SFDP2_StaleOwnerAndErrors))

_SFDP2_MidBurstRearms() {
	global SFD_UIA_IDLE_REQUIRED_MS
	SFD_UIA_IDLE_REQUIRED_MS := 2000000000
	State := { Armed: 0, Ok: true }
	Stubs := [[_SFD_ArmUiaProbeTimer, (Self, *) => (State.Armed += 1, State.Ok)]]
	Check() {
		Probe := _SFDP2_NewState()
		AssertFalse(_SFDP2_Probe(Probe), "a probe never starts while the user types")
		AssertEqual(0, Probe.Requests)
		AssertEqual(1, State.Armed)
		AssertEqual("81:7", _SFDP2_Pending(), "it waits, keeping its owner")
		State.Ok := false
		AssertFalse(_SFDP2_Probe(Probe))
		AssertEqual("0:0", _SFDP2_Pending(), "unless the timer cannot be armed")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: a probe during typing waits for the quiet time (secure-field-probe-idle)",
	_SFDM_WithState.Bind(_SFDP2_MidBurstRearms))

_SFDP2_PortsOnce() {
	Request := () => true
	AssertThrows(() => SFD_ConfigureUiaWorker("", Request, Request))
	AssertThrows(() => SFD_ConfigureUiaWorker(Request, "", Request))
	AssertThrows(() => SFD_ConfigureUiaWorker(Request, Request, ""))
	AssertTrue(SFD_ConfigureUiaWorker(Request, Request, Request))
	AssertThrows(() => SFD_ConfigureUiaWorker(Request, Request, Request), "once only")
}
Test("secure field: the worker ports are configured once with callables (secure-field-ports)",
	_SFDM_WithState.Bind(_SFDP2_PortsOnce))
