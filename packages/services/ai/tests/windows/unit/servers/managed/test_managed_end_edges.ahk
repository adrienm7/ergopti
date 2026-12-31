; tests/unit/ai/servers/managed/test_managed_end_edges.ahk

; ==============================================================================
; MODULE: Managed Ollama End Edges (Windows)
; DESCRIPTION:
; How a managed flow ends: what it still owes, when its poll stops, whom a
; failure is told to. The rigs are those of test_ollama_managed_install_steps.ahk
; and test_ollama_managed_window.ahk.
;
; ROOT CAUSE ENCODED:
; A flow that stops its poll while it still owes a process or a file leaves that
; debt to nobody; one that tells a failure after its cancellation reopens a
; window the user closed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Receipts and Debts =======
; =====================================
; =====================================

_MEE_LateReceipt(Rig) {
	_MFE_WithTimers(_Body)
	_Body(Timers) {
		Text := '{"ok":true,"ticket":"t1"}'
		AssertEqual(true, Rig.Flow._Physical("publish", Map("TicketId", "t1"), _NBC_Terminal(Text)))
		AssertEqual(0, Timers.Length, "a running flow is not canceled by a receipt")
		Rig.Flow.Cancelled := true
		AssertEqual(true, Rig.Flow._Physical("publish", Map("TicketId", "t1"), _NBC_Terminal(Text)))
		AssertEqual(1, Timers.Length)
		AssertEqual(-1, Timers[1][2], "a canceled one settles on the next turn")
		Rig.Flow.DefineProp("Cancel", {Call: (*) => "settled"})
		AssertEqual("settled", Timers[1][1].Call())
		Rig.Flow.DeleteProp("Cancel")
		AssertEqual(false, Rig.Flow._Physical("publish", Map(), _NBC_Terminal(Text)), "a request without a ticket adopts nothing")
	}
}
Test("managed end edges: a receipt that comes after the cancellation settles it", _NBF_With.Bind(_MEE_LateReceipt))

_MEE_DebtAlreadyPaid(Rig) {
	Rig.Flow.Debts["t1"] := Map("TicketId", "t1")
	Told := 0
	Rig.Flow._Drain((*) => (Told += 1, "drained"))
	Rig.Flow.Debts.Delete("t1")
	AssertEqual("drained", Rig.Finish(Map("ok", true)), "the receipt itself may already have paid the debt")
	AssertEqual(1, Told)
}
Test("managed end edges: a debt already paid is not paid twice", _NBF_With.Bind(_MEE_DebtAlreadyPaid))

_MEE_RuntimeReceipt(Rig) {
	Rig.MakeReady()
	Target := Rig.Flow.Target
	_MFE_WithTimers(_Body)
	_Body(Timers) {
		AssertEqual(false, Rig.Flow._RuntimeRetired(Target))
		AssertEqual(1, Timers.Length)
		AssertEqual(-1, Timers[1][2], "the receipt is retired once, on the next turn")
		Timers[1][1].Call()
		AssertEqual("inspect retire_runtime", Rig.Actions())
		Rig.Finish(Map("ok", true))
		AssertTrue(Rig.Flow.RuntimeRetired)
		AssertEqual(1, Rig.Runtime.Stops, "and the runtime owner asked to end")
	}
}
Test("managed end edges: a retired receipt ends its runtime once", _NBF_With.Bind(_MEE_RuntimeReceipt))





; ===========================
; ===========================
; ======= 2/ The Poll =======
; ===========================
; ===========================

_MEE_Arm() {
	for Row in [["", true], ["Cancelled", false], ["Failed", false], ["Timer", false]] {
		Rig := _NBF_Rig()
		try {
			if Row[1] != ""
				Rig.Flow.%Row[1]% := Row[1] == "Timer" ? 0 : true
			_MFE_WithTimers(_Body.Bind(Rig, Row))
		} finally Rig.Close()
	}
	_Body(Rig, Row, Timers) {
		AssertEqual(Row[2], Rig.Flow._ArmPolling(), "arming, " . Row[1])
		AssertEqual(Row[2] ? 1 : 0, Timers.Length, Row[1])
		if Row[2] {
			AssertTrue(Timers[1][1] == Rig.Flow.Timer)
			AssertEqual(TimingsGet("llm", "managed_session_poll_ms"), Timers[1][2])
			Timers.Length := 0
			AssertEqual(true, Rig.Flow.Cancel())
			AssertEqual(1, Timers.Length)
			AssertEqual(0, Timers[1][2], "and its end stops it")
		}
	}
}
Test("managed end edges: only a live flow is polled", _MEE_Arm)

_MEE_Retained() {
	; Each thing still owed keeps the poll that will settle it.
	Owed := Map("a running flow", (Flow, Rig) => Flow.Cancelled := false, "a file helper", (Flow, Rig) => Rig.Files.Owned := true,
		"a runtime", (Flow, Rig) => Rig.Runtime.Owned := true, "a download", (Flow, Rig) => Flow.PullTask := Map("task", 0, "building", false),
		"a private file", (Flow, Rig) => Flow.Debts["t"] := Map())
	for Label, Owe in Owed {
		Rig := _NBF_Rig()
		try {
			Rig.Flow.Cancelled := true
			Owe.Call(Rig.Flow, Rig)
			AssertEqual(false, Rig.Flow._RetirePolling(), Label)
			AssertTrue(IsObject(Rig.Flow.Timer), Label . " keeps the poll")
		} finally Rig.Close()
	}
	for Name, Class in Map("Files", OllamaInstallFilesPort, "Runtime", OllamaRuntimeOwner) {
		Rig := _NBF_Rig()
		try {
			Rig.Flow.Cancelled := true, Held := Rig.Flow.%Name%
			Port := {base: Class.Prototype}
			Port.DefineProp("HasOwner", {Call: (*) => false}), Port.DefineProp("RetireCallbacks", {Call: (*) => false})
			Rig.Flow.%Name% := Port
			AssertEqual(false, Rig.Flow._RetirePolling(), Name . " that keeps its observers")
			AssertTrue(IsObject(Rig.Flow.Timer))
			Rig.Flow.%Name% := Held
			AssertEqual(true, Rig.Flow._RetirePolling())
			AssertEqual(0, Rig.Flow.Timer)
		} finally Rig.Close()
	}
}
Test("managed end edges: the poll stays while anything is owed", _MEE_Retained)

_MEE_AuxiliaryDebt(Rig, Native) {
	; A probe that still holds a process is asked to end even when files are owed.
	Asked := []
	Rig.Files.Owned := true, Rig.Files.CancelAnswer := false
	_LTSO_With([[LLM_AuxRetirePrefix, (Self, Prefix) => Asked.Push(Prefix)],
		[LLM_AuxRetryCleanupDebt, (*) => (Asked.Push("retry"), false)]], _Body)
	_Body() {
		AssertEqual(false, Rig.Flow.Cancel())
		AssertEqual(2, Asked.Length)
		AssertEqual("nbw_managed_", Asked[1]), AssertEqual("retry", Asked[2])
		Rig.Files.CancelAnswer := true
		AssertEqual(false, Rig.Flow.Cancel(), "and its debt alone keeps the flow")
		AssertTrue(IsObject(Rig.Flow.Timer))
	}
}
Test("managed end edges: a probe that did not end keeps the flow", _NBW_With.Bind(_MEE_AuxiliaryDebt))

_MEE_Declined(Rig) {
	global _LLM_Deps_State, _LLM_Deps_Checking
	_LLM_Deps_State := "checking"
	Rig.Flow._Declined()
	AssertEqual("pending", _LLM_Deps_State, "a refusal leaves the install to be asked again")
	AssertEqual(false, _LLM_Deps_Checking)
}
Test("managed end edges: a refusal leaves the install pending", _NBF_With.Bind(_MEE_Declined))





; ===========================
; ===========================
; ======= 3/ Failures =======
; ===========================
; ===========================

_MEE_FailureUntold() {
	global _LLM_Deps_Epoch
	Previous := A_IsSuspended
	for Name in ["Cancelled", "Failed", "paused", "replaced"] {
		Rig := _NBF_Rig()
		try {
			Rig.Runtime.Owned := true
			switch Name {
				case "paused": Suspend(true)
				case "replaced": _LLM_Deps_Epoch += 1
				default: Rig.Flow.%Name% := true
			}
			AssertEqual(false, Rig.Flow._Fail("fixture"), Name)
			AssertEqual(0, Rig.Logged("Managed bootstrap failed", "ERROR"), Name . ": no failure is logged")
			AssertEqual(0, Rig.Failures.Length, Name . ": nobody is told")
			AssertEqual(1, Rig.Runtime.Stops, Name . ": the runtime is stopped all the same")
		} finally {
			Suspend(Previous)
			Rig.Close()
		}
	}
}
Test("managed end edges: a flow already ended, paused or replaced fails nobody", _MEE_FailureUntold)

_MEE_FailureInterrupted(Rig, Native) {
	; The user can cancel while the failure is being logged, then while it is shown.
	global OllamaWV_SetError
	Flow := Rig.Flow, Flow.UiShown := true
	LoggerSetTestSink((Line) => InStr(Line, "Managed bootstrap failed") ? Flow.Cancelled := true : 0)
	AssertEqual(false, Flow._Fail("fixture"))
	AssertFalse(InStr(Native.Shown(), "setError("), "a canceled failure is not shown")
	AssertEqual(0, Rig.Failures.Length)
	LoggerSetTestSink((Line) => Rig.Lines.Push(Line))
	Flow.Cancelled := false, Flow.Failed := false, Flow.UiShown := true
	OllamaWV_SetError := (Text) => (Native.Lines .= "setError(" . Text . ")`n", Flow.Cancelled := true)
	AssertEqual(false, Flow._Fail("fixture"))
	AssertTrue(InStr(Native.Shown(), "setError("))
	AssertEqual(0, Rig.Failures.Length, "one canceled from its window is told to nobody else")
}
Test("managed end edges: a cancellation stops the telling of a failure", _NBW_With.Bind(_MEE_FailureInterrupted))

; The log can take longer to write than one poll lasts, and the poll then runs inside it.
_MEE_FailurePolled(Rig) {
	Rig.Runtime.Owned := true
	Polls := 0
	LoggerSetTestSink((Line) => InStr(Line, "Managed bootstrap failed") ? (Polls += 1, Rig.Flow._Tick()) : 0)
	AssertEqual(false, Rig.Flow._Fail("fixture"))
	AssertEqual(1, Polls)
	AssertEqual(1, Rig.Failures.Length, "a poll during the log takes the failure from nobody")
	AssertEqual(1, Rig.Runtime.Stops, "the failure ends the flow once")
	AssertTrue(Rig.Flow.Cancelled)
	Rig.Flow.Cancelled := false, Rig.Flow.Failed := false
	Rig.Flow.OnFailed := (*) => _MEE_Throw()
	AssertThrows(() => Rig.Flow._Fail("fixture"))
	AssertTrue(Rig.Flow.Cancelled, "a listener that raises leaves no failed flow behind")
}
_MEE_Throw() {
	throw Error("listener fixture")
}
Test("managed end edges: a poll during the log of a failure leaves it told (failure-poll-race)",
	_NBF_With.Bind(_MEE_FailurePolled))

_MEE_FailureWithoutWindow(Rig, Native) {
	Rig.Flow.Silent := true
	Rig.Flow._Fail("fixture")
	AssertEqual("", Native.Shown(), "a silent restart fails without a window")
	AssertEqual(1, Rig.Failures.Length)
}
Test("managed end edges: a silent failure opens no window", _NBW_With.Bind(_MEE_FailureWithoutWindow))

_MEE_FailureWithoutListener(Rig) {
	global _LLM_Deps_State
	Rig.Flow.OnFailed := 0, Rig.Flow.UiShown := true
	AssertEqual(false, Rig.Flow._Fail("fixture"), "a failure may have nobody to tell")
	AssertEqual("failed", _LLM_Deps_State)
}
Test("managed end edges: a failure without a listener is still published", _NBF_With.Bind(_MEE_FailureWithoutListener))

_MEE_FreeSpaceLogged(Rig) {
	Rig.FreeBytes := Error("volume gone")
	Rig.Reach("inspect")
	Rig.Finish(Map("ok", true, "phase", "missing"))
	AssertEqual(1, Rig.Logged("The managed root's free space is unreadable: volume gone.", "ERROR"))
}
Test("managed end edges: an unreadable volume is logged with its reason", _NBF_With.Bind(_MEE_FreeSpaceLogged))

_MEE_RetryCallbacks(Rig) {
	Seen := 0
	Check(Self, Model, Ready := unset, Failed := unset, Shown := false) {
		Seen := [IsSet(Ready) ? Ready : "none", IsSet(Failed) ? Failed : "none", Shown]
		return "checked"
	}
	_LTSO_With([[LLM_Deps_CheckAndInstall, Check]], _Body)
	_Body() {
		AssertEqual("checked", Rig.Flow._Retry())
		AssertTrue(Seen[1] == Rig.Flow.OnReady && Seen[2] == Rig.Flow.OnFailed, "a retry tells the same callers")
		AssertEqual(true, Seen[3])
		Rig.Flow.OnReady := 0, Rig.Flow.OnFailed := 0
		Rig.Flow._Retry()
		AssertEqual("none", Seen[1]), AssertEqual("none", Seen[2], "callers already told are left out")
	}
}
Test("managed end edges: a retry keeps the callers still waiting", _NBF_With.Bind(_MEE_RetryCallbacks))

_MEE_WindowWithoutPoll(Rig, Native) {
	Rig.Flow.Timer := 0
	Rig.Flow._Ui("ollama.deps_step_installing")
	AssertEqual(_NBW_Opening("ollama.install_subtitle"), Native.Shown(), "a flow nobody can poll shows no step")
}
Test("managed end edges: a window without a poll shows no step", _NBW_With.Bind(_MEE_WindowWithoutPoll))
