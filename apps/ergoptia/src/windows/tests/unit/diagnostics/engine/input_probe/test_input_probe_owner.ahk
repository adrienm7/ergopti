; tests/unit/diagnostics/engine/input_probe/test_input_probe_owner.ahk

; ==============================================================================
; MODULE: Input Probe Ownership Tests
; DESCRIPTION:
; The check window and a repetition over stand-ins: what retires, refuses or
; stops them. No key is sent.
; ==============================================================================

#Requires AutoHotkey v2.0

; A stand-in window recording what the probe does to it.
_IPO_Gui(Log, Hwnd := -5) {
	Window := {Hwnd: Hwnd}
	Window.DefineProp("OnEvent", {Call: (Self, Name, Callback, Mode := 1) => Log.Push(Name . ":" . Mode)})
	Window.DefineProp("Hide", {Call: (Self) => Log.Push("hide")})
	Window.DefineProp("Destroy", {Call: (Self) => Log.Push("destroy")})
	return Window
}

_IPO_Target(Log := unset) {
	Log := IsSet(Log) ? Log : []
	Window := _IPO_Gui(Log), Edit := {Hwnd: -6}
	Owner := {Active: true, Retired: false, Skipped: false, Gui: Window, Edit: Edit, Hwnd: -5,
		CloseCallback: 0, SkipCallback: 0}
	return Map("gui", Window, "edit", Edit, "owner", Owner)
}

_IPO_Close() {
	Log := [], Target := _IPO_Target(Log), Owner := Target["owner"]
	AssertFalse(_IP_TargetClose(Owner, _IPO_Gui(Log)), "another window's event")
	AssertFalse(Owner.Retired)
	AssertTrue(_IP_TargetClose(Owner, Owner.Gui))
	AssertTrue(Owner.Retired)
	AssertEqual("hide", Log[1])
	Owner.Active := false, Owner.Retired := false
	AssertFalse(_IP_TargetClose(Owner, Owner.Gui), "a disposed target")
	AssertEqual(1, Log.Length)
}
Test("input probe owner: closing its window retires it and hides it", _IPO_Close)

_IPO_Skip() {
	Owner := _IPO_Target()["owner"]
	AssertTrue(_IP_TargetOwnerCurrent(Owner))
	AssertTrue(_IP_TargetSkip(Owner))
	AssertTrue(Owner.Skipped)
	AssertTrue(Owner.Retired)
	AssertFalse(_IP_TargetOwnerCurrent(Owner))
	AssertFalse(_IP_TargetSkip(Owner), "skipped once")
	Gone := _IPO_Target()["owner"]
	Gone.Active := false
	AssertFalse(_IP_TargetOwnerCurrent(Gone))
	AssertFalse(_IP_TargetSkip(Gone))
	AssertFalse(Gone.Skipped)
}
Test("input probe owner: the skip control retires the check once", _IPO_Skip)

_IPO_SkippedReason() {
	Target := _IPO_Target()
	Result := Map("state", "aborted", "reason", "foreground", "pass", true)
	_IP_SkippedReason(Target, Result)
	AssertEqual("foreground", Result["reason"], "not skipped")
	_IP_SkippedReason(0, Result)
	AssertEqual("foreground", Result["reason"])
	Target["owner"].Skipped := true
	_IP_SkippedReason(Target, Result)
	AssertEqual("skipped", Result["reason"])
	AssertFalse(Result["pass"])
	Done := Map("state", "done", "reason", "", "pass", true)
	_IP_SkippedReason(Target, Done)
	AssertEqual("", Done["reason"], "a finished check keeps its result")
	AssertTrue(Done["pass"])
}
Test("input probe owner: a skipped unfinished check says skipped", _IPO_SkippedReason)

_IPO_Destroy() {
	Log := [], Target := _IPO_Target(Log), Owner := Target["owner"]
	Skip := _IPO_Gui(Log)
	Target["skip"] := Skip
	Owner.CloseCallback := (*) => 0, Owner.SkipCallback := (*) => 0
	_IP_DestroyTarget(Target)
	AssertFalse(Owner.Active)
	AssertEqual(0, Owner.CloseCallback)
	AssertEqual(0, Owner.SkipCallback)
	AssertEqual("Close:0|Click:0|destroy", Log[1] . "|" . Log[2] . "|" . Log[3], "handlers removed, then destroyed")
	Bare := [], Without := _IPO_Target(Bare)
	_IP_DestroyTarget(Without)
	AssertEqual(1, Bare.Length)
	AssertEqual("destroy", Bare[1])
}
Test("input probe owner: disposing removes its handlers then destroys", _IPO_Destroy)

_IPO_Admission() {
	Target := _IPO_Target()
	AssertEqual("foreground", _IP_TargetAdmission(Target), "a window that does not own the keyboard")
	Target["owner"].Retired := true
	AssertEqual("foreground", _IP_TargetAdmission(Target))
	Other := _IPO_Target()
	Other["owner"].Gui := _IPO_Gui([])
	AssertEqual("foreground", _IP_TargetAdmission(Other))
	Broken := _IPO_Target()
	Broken["gui"] := {}, Broken["owner"].Gui := Broken["gui"]
	AssertThrows(() => _IP_TargetAdmission(Broken), "a native failure is not swallowed")
	WasSuspended := A_IsSuspended
	Suspend(true)
	try {
		Reason := _IP_TargetAdmission(_IPO_Target())
		Admission := _IP_Admission()
		Opened := _IP_OpenTarget()
		Send := InputProbe_RunSendComparison()
		Hook := InputProbe_RunHookOrder()
	} finally
		Suspend(WasSuspended)
	AssertEqual("paused", Reason)
	AssertEqual("paused", Admission)
	AssertEqual(0, Opened, "a paused driver opens no window")
	AssertEqual("aborted:paused:0:0", Send["state"] . ":" . Send["reason"] . ":" . Send["rows"].Length . ":" . Send["pass"])
	AssertEqual("aborted:paused:0", Hook["state"] . ":" . Hook["reason"] . ":" . Hook["pass"])
}
Test("input probe owner: a pause or a lost focus stops the check", _IPO_Admission)

_IPO_Work(HasParent := false) {
	Target := _IPO_Target()
	return {Active: true, HasParent: HasParent, Parent: HasParent ? Target["owner"] : 0, Target: Target,
		Hwnd: -5, EditHwnd: -6, Callback: 0, Refusal: "", Failure: 0}
}

_IPO_Authority() {
	AssertEqual("", _IP_RepAuthority(_IPO_Work()))
	AssertEqual("", _IP_RepAuthority(_IPO_Work(true)))
	Failed := _IPO_Work()
	Failed.Failure := Error("timer")
	AssertThrows(() => _IP_RepAuthority(Failed), "a timer failure is rethrown")
	Sticky := _IPO_Work()
	Sticky.Refusal := "paused"
	AssertEqual("paused", _IP_RepAuthority(Sticky))
	Idle := _IPO_Work()
	Idle.Active := false
	AssertEqual("foreground", _IP_RepAuthority(Idle))
	AssertEqual("foreground", Idle.Refusal)
	for Change in [(W) => W.Parent := 0, (W) => W.Parent := {Active: true}, (W) => W.Parent.Retired := true,
			(W) => W.Parent.Gui := {}, (W) => W.Parent.Edit := {}, (W) => W.Parent.Hwnd := 1] {
		Work := _IPO_Work(true)
		Change.Call(Work)
		AssertEqual("foreground", _IP_RepAuthority(Work), "parent change " . A_Index)
	}
}
Test("input probe owner: a repetition keeps authority only over its own target", _IPO_Authority)

_IPO_Repetition() {
	Work := _IPO_Work()
	AssertEqual("foreground", _IP_RepAdmission(Work))
	AssertEqual("foreground", Work.Refusal)
	AssertEqual("foreground", _IP_RepAdmission(_IPO_Work(true)))
	Abort := _IP_RepAbort("paused")
	AssertEqual("paused:0:0:-1", Abort["kind"] . ":" . Abort["lost"] . ":" . Abort["ret_us"] . ":" . Abort["settle_us"])
	Sent := []
	Target := _IPO_Target()
	Rep := _IP_RunRep(Target, Map("prefill", "", "expected", "x", "rival", "",
		"send", (Mode) => Sent.Push(Mode)), "Input", 1000)
	AssertEqual("foreground", Rep["kind"])
	AssertEqual(-1, Rep["settle_us"])
	AssertEqual(0, Sent.Length, "nothing is typed without the focus")
	AssertFalse(_IP_RivalFire())
	AssertFalse(_IP_RivalFire(_IPO_Work()), "no rival key without the focus")
	Failed := _IPO_Work()
	First := Error("first")
	Failed.Failure := First
	AssertFalse(_IP_RivalFire(Failed))
	AssertTrue(Failed.Failure == First, "the first failure is kept")
}
Test("input probe owner: nothing is typed into a window without the focus", _IPO_Repetition)

_IPO_HookCounters() {
	global _InputProbeHookSeen, _InputProbeHookFired
	SavedSeen := _InputProbeHookSeen, SavedFired := _InputProbeHookFired
	Data := Buffer(32, 0)
	try {
		_InputProbeHookSeen := 0, _InputProbeHookFired := 0
		NumPut("UInt", 0x87, Data)
		_IP_HookProc(0, 0x100, Data.Ptr)
		_IP_HookProc(0, 0x104, Data.Ptr)
		AssertEqual(2, _InputProbeHookSeen, "key down and system key down")
		_IP_HookProc(0, 0x101, Data.Ptr)
		_IP_HookProc(-1, 0x100, Data.Ptr)
		NumPut("UInt", 0x86, Data)
		_IP_HookProc(0, 0x100, Data.Ptr)
		AssertEqual(2, _InputProbeHookSeen, "another message, code or key counts nothing")
		_IP_HookHotkey()
		AssertEqual(1, _InputProbeHookFired)
		Result := _IP_HookInject(_IPO_Target(), "Event")
		AssertEqual("0:0:foreground", Result["seen"] . ":" . Result["fired"] . ":" . Result["reason"])
		AssertEqual(0, _InputProbeHookSeen, "each injection starts from zero")
	} finally
		_InputProbeHookSeen := SavedSeen, _InputProbeHookFired := SavedFired
}
Test("input probe owner: the test hook counts only the probe key going down", _IPO_HookCounters)

; An injection whose window loses the focus at its Nth look; the hotkey fired that often.
_IPO_InjectLost(Nth, Fired := 2) {
	Looks := []
	Sent(*) {
		global _InputProbeHookSeen += 1, _InputProbeHookFired += Fired
	}
	Result := _LXO_With(TextSender_SendBatch, Sent, () => _LXO_With(_IP_TargetAdmission,
		(*) => (Looks.Push(1), Looks.Length == Nth ? "foreground" : ""), () => _IP_HookInject(_IPO_Target(), "Input")))
	return Result["seen"] . ":" . Result["fired"] . ":" . Result["reason"]
}
_IPO_InjectCounts() {
	global _InputProbeHookSeen, _InputProbeHookFired
	Saved := [_InputProbeHookSeen, _InputProbeHookFired]
	try {
		AssertEqual("0:0:foreground", _IPO_InjectLost(2), "before the key")
		AssertEqual("1:0:foreground", _IPO_InjectLost(3, 0), "while the hotkey is waited for")
		AssertEqual("1:2:foreground", _IPO_InjectLost(3), "once it fired")
		AssertEqual("1:2:foreground", _IPO_InjectLost(4), "while a late one was waited for")
	} finally _InputProbeHookSeen := Saved[1], _InputProbeHookFired := Saved[2]
}
Test("input probe owner: a lost focus still tells what each side counted", _IPO_InjectCounts)

; A hotkey that never fires is waited for half a second and not a tick more.
_IPO_InjectWait() {
	global _InputProbeHookSeen, _InputProbeHookFired
	Saved := [_InputProbeHookSeen, _InputProbeHookFired]
	Ticks := [0, 499999, 500000], Looks := []
	Doubles := [[TextSender_SendBatch, (*) => 0], [PerfClockFrequency, (*) => 1000000],
		[_IP_Now, (*) => Ticks.RemoveAt(1)], [_IP_TargetAdmission, (*) => (Looks.Push(1), "")]]
	try {
		Result := _HCPW_WithStubs(Doubles, () => _IP_HookInject(_IPO_Target(), "Input"))
		AssertEqual("0:0:", Result["seen"] . ":" . Result["fired"] . ":" . Result["reason"])
		AssertEqual("0 ticks, 5 looks", Ticks.Length . " ticks, " . Looks.Length . " looks")
	} finally _InputProbeHookSeen := Saved[1], _InputProbeHookFired := Saved[2]
}
Test("input probe owner: a hotkey that never fires is waited for half a second", _IPO_InjectWait)

_IPO_Busy() {
	global _InputProbeBusy
	Saved := _InputProbeBusy
	try {
		_InputProbeBusy := true
		AssertEqual("busy", _IP_Admission())
	} finally _InputProbeBusy := Saved
}
Test("input probe owner: a check does not start while another one runs", _IPO_Busy)

_IPO_FunnelRestores() {
	global _AHK_SendBatch
	Saved := _AHK_SendBatch, Critically := A_IsCritical
	Mine := (Keys) => 0
	try {
		_AHK_SendBatch := Mine
		_IP_SendThroughFunnel("", "Input")
		AssertTrue(_AHK_SendBatch == Mine, "the driver's send is put back")
		AssertEqual(Critically, A_IsCritical)
	} finally
		_AHK_SendBatch := Saved
	AssertTrue(_IP_ReleaseClipboard("") == "", "nothing held, nothing restored")
	AssertEqual("", _IP_HoldClipboard(Map()), "a scenario without a clipboard holds none")
	Hook := 0, Callback := 0
	AssertTrue(_IP_ReleaseHookResources(&Hook, &Callback))
}
Test("input probe owner: the funnel and clipboard leave the driver as found", _IPO_FunnelRestores)
