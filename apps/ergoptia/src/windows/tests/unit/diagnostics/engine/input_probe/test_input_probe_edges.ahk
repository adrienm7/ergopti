; tests/unit/diagnostics/engine/input_probe/test_input_probe_edges.ahk

; ==============================================================================
; MODULE: Input Probe Edge Tests (Windows)
; DESCRIPTION:
; The figures at their limits, what a check answers when it is paused or loses its
; window while it looks at it, and what a repetition leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Figures =======
; ==========================
; ==========================

_IPX_Judged(Expected, Actual, Rival) {
	Judged := InputProbe_ClassifyText(Expected, Actual, Rival)
	return Judged["kind"] . ":" . Judged["lost"]
}

_IPX_Figures() {
	AssertEqual("lost:2", _IPX_Judged("abcd", "ab#", "#"), "the rival key arrived, two letters did not")
	AssertEqual("garbled:0", _IPX_Judged("ab", "abc", "##"), "a longer text is no clean loss")
	Values := []
	Loop 101
		Values.Push(A_Index)
	AssertEqual(101, InputProbe_Percentile(Values, 100), "the last of a hundred and one")
	AssertEqual("Integer", Type(InputProbe_SortedCopy([1, 1.0])[1]), "equal numbers keep their places")
	Reps := []
	Loop 8
		Reps.Push(Map("kind", "ok", "lost", 0, "settle_us", A_Index * 10, "ret_us", A_Index))
	Row := InputProbe_SummarizeRow("paste", "Input", Reps)
	AssertEqual("40:80:80:4", Row["settle_med_us"] . ":" . Row["settle_p95_us"] . ":" . Row["settle_max_us"] . ":" . Row["ret_med_us"])
	AssertEqual("100.0", _IP_Millis(100000))
	AssertEqual("Collé €12 — texte de vérification", _IP_Scenarios()[2]["spec"]["expected"])
}
Test("input probe: losses, medians and maxima at their limits (input-probe-edges)", _IPX_Figures)





; =========================
; =========================
; ======= 2/ Midway =======
; =========================
; =========================

; Body with the driver left as it was, whatever Body paused.
_IPX_Paused(Body) {
	WasSuspended := A_IsSuspended
	try return Body.Call()
	finally Suspend(WasSuspended)
}

; What Ask answers when Act happens while the focus is read, the focus being ours.
_IPX_While(Act, Ask) {
	return _IPX_Paused(() => _LXO_With(InputProbeNativeOwnsKeyboard, (*) => (Act.Call(), true), Ask))
}

_IPX_Admission() {
	Ask := (Act) => (Target := _IPO_Target(), _IPX_While(Act.Bind(Target), () => _IP_TargetAdmission(Target)))
	AssertEqual("", Ask((Target) => 0))
	AssertEqual("paused", Ask((Target) => Suspend(true)))
	AssertEqual("foreground", Ask((Target) => Target["owner"].Gui := {}))
	AssertEqual("foreground", Ask((Target) => Target["owner"].Edit := {}))
	; What was lost before the question is told as such, whatever happens during the reading.
	for Lose in [(Owner) => Owner.Retired := true, (Owner) => Owner.Gui := {}, (Owner) => Owner.Edit := {}] {
		Lost := _IPO_Target()
		Lose.Call(Lost["owner"])
		AssertEqual("foreground", _IPX_While(() => Suspend(true), () => _IP_TargetAdmission(Lost)), "loss " . A_Index)
	}
	Work := _IPO_Work()
	AssertEqual("paused", _IPX_While(() => Suspend(true), () => _IP_RepAdmission(Work)))
	AssertEqual("paused", Work.Refusal)
	Failing := (Act) => _IPX_Paused(() => _IP_TargetAdmission(_IPX_Broken(Act)))
	AssertEqual("paused", Failing((Owner) => Suspend(true)), "a pause explains the failure")
	AssertEqual("foreground", Failing((Owner) => Owner.Retired := true), "so does a closed window")
}
; A target whose window fails to tell its handle, once Act happened.
_IPX_Broken(Act) {
	Target := _IPO_Target()
	Window := {}, Owner := Target["owner"]
	Window.DefineProp("Hwnd", {get: (*) => (Act.Call(Owner), _CWRU_Throw("gone"))})
	Target["gui"] := Window, Owner.Gui := Window
	return Target
}
Test("input probe: a pause or another window while the focus is read (input-probe-edges)", _IPX_Admission)

_IPX_Owners() {
	for Missing in ["Active", "Retired", "Gui", "Edit", "Hwnd"] {
		Work := _IPO_Work(true)
		Work.Parent.DeleteProp(Missing)
		AssertEqual("foreground", _IP_RepAuthority(Work), "an owner without " . Missing)
	}
}
Test("input probe: a repetition refuses an incomplete owner (input-probe-edges)", _IPX_Owners)

; The focus goes just before the burst, whatever else Also does then.
_IPX_LostBetween(Also) {
	Window := Gui(), Asked := []
	try {
		Target := Map("gui", Window, "edit", Window.AddEdit())
		Rep := _LXO_With(InputProbeNativeOwnsKeyboard, (*) => (Asked.Push(1), Asked.Length < 2 || (Also.Call(), false)), () =>
			_IP_RunRep(Target, Map("prefill", "", "expected", "x", "rival", "", "send", (*) => 0), "Input", 1000))
		AssertEqual("foreground:0:0:-1", Rep["kind"] . ":" . Rep["lost"] . ":" . Rep["ret_us"] . ":" . Rep["settle_us"])
	} finally Window.Destroy()
}
Test("input probe: a focus lost before the burst measures nothing (input-probe-edges)", _IPX_LostBetween.Bind(() => 0))
Test("input probe: it is still what stopped the burst when the driver is paused too (input-probe-edges)",
	() => _IPX_Paused(_IPX_LostBetween.Bind(() => Suspend(true))))

; A repetition whose rival timer refuses it at the Nth time its authority is read.
_IPX_RefusedAt(Nth) {
	Work := _IPO_Work(), Reads := []
	Work.DefineProp("Active", {get: (Self) => (Reads.Push(1), Reads.Length == Nth ? Self.Refusal := "foreground" : 0, true)})
	return Work
}

_IPX_RivalRefusal() {
	Work := _IPX_RefusedAt(1)
	AssertEqual("", _IP_RepAuthority(Work))
	AssertEqual("foreground", Work.Refusal, "the refusal the rival key met is kept for the next look")
	Work := _IPX_RefusedAt(2)
	AssertEqual("", _LXO_With(InputProbeNativeOwnsKeyboard, (*) => true, () => _IP_RepAdmission(Work)))
	AssertEqual("foreground", Work.Refusal)
}
Test("input probe: a refusal met by the rival key is not forgotten (input-probe-edges)", _IPX_RivalRefusal)





; ==============================
; ==============================
; ======= 3/ Left Behind =======
; ==============================
; ==============================

class _IPX_Witness {
	__New(Gone) {
		this.Gone := Gone
		this.Hwnd := -5
	}
	__Delete() {
		this.Gone.Push(1)
	}
}

_IPX_Released() {
	Gone := [], Field := {Hwnd: -6}
	Armed := []
	Field.DefineProp("Value", {get: (*) => "x#", set: (*) => 0})
	Run := () => _IP_RunRep(Map("gui", _IPX_Witness(Gone), "edit", Field), Map("prefill", "", "expected", "x",
		"rival", "#", "send", (*) => 0), "Input", 1000)
	Rep := _LXO_With(_IP_Reset, (*) => 0, () => _LXO_With(TimerSetCallback, (Self, Callback, Period) => Armed.Push(Period),
		() => _LXO_With(InputProbeNativeOwnsKeyboard, (*) => true, Run)))
	AssertEqual("ok", Rep["kind"])
	AssertEqual("-1|0|", _CWL_Join(Armed))
	AssertEqual(1, Gone.Length, "a finished repetition holds nothing of its window")
}
Test("input probe: a repetition with a rival key lets its window go (input-probe-edges)", _IPX_Released)

_IPX_Kept() {
	Previous := Critical("On")
	try {
		_IP_Send("", "Input", false)
		AssertTrue(A_IsCritical, "a send that is not held leaves its caller's thread as it was")
	} finally Critical(Previous)
	Bare := [], Target := _IPO_Target(Bare)
	Target["owner"].SkipCallback := (*) => 0
	_IP_DestroyTarget(Target)
	AssertEqual("destroy|", _CWL_Join(Bare), "a window without the skip text is closed too")
	Progress := {Target: Map("status", {Value: ""}), Plan: [1000], Done: 0, StepStart: A_TickCount, Shown: ""}
	AssertEqual(true, _IP_ProgressShow(Progress), "the line was redrawn")
	Data := Buffer(32, 0)
	AssertEqual(7, _LXO_With(InputProbeNativeCallNext, (*) => 7, () => _IP_HookProc(-1, 0, Data.Ptr)), "every key is passed on")
	Hook := 0, Callback := 4, Freed := []
	AssertTrue(_IP_ReleaseHookResources(&Hook, &Callback, 0, (Address) => Freed.Push(Address)))
	AssertEqual("4|0", Freed[1] . "|" . Callback, "a freed callback is forgotten")
	_IP_TargetSkip(_IPO_Target()["owner"])
	AssertContains(_ENR_Logged(), "The person skipped the input probe from its window.")
}
Test("input probe: each helper leaves what it found (input-probe-edges)", _LEX_Isolated.Bind(_IPX_Kept))
