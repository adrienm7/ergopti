; tests/fixtures/ai/ollama_dependency_state_body.ahk

; ==============================================================================
; MODULE: Ollama Dependency State Child
; DESCRIPTION:
; Runs the shipped dependency checker over recording stand-ins of the timer,
; the reachability probe and the process priority. A managed bootstrap double
; answers the cancellations; nothing is installed, started or asked.
; ==============================================================================

#Requires AutoHotkey v2.0

global DRIVER_BASELINE_PRIORITY_CLASS := "Baseline"
global _LODV_Set := 0
; What the module holds before anything was checked.
global _LODV_AtLoad := _LODV_State() . " " . LLM_DEPS_POLL_TIMEOUT_MS





; ============================
; ============================
; ======= 1/ Stand-Ins =======
; ============================
; ============================

SetTimer(Callback, Period, *) {
	_LOCH_Note("timer " . Period)
	_LODV_Set.Timer := Callback
}

ProcessSetPriority(Level, *) {
	_LOCH_Note("priority " . Level)
	_LODV_Set.OnPriority.Call()
}

LLM_OllamaIsRunning_Async(Done, *) {
	_LOCH_Note("probe")
	_LODV_Set.Answer := Done
}

TickElapsed(Started) => 0
t(Key) => "<" . Key . ">"
LoggerInfo(Tag, Text, *) => InStr(Text, "Deps failure") ? _LODV_Logged("info", Text) : _LODV_Lines.Push(Text)
LoggerWarn(Tag, Text, *) => _LOCH_Note("warned")
LoggerError(Tag, Text, *) => _LODV_Logged("error", Text)

; The steps the journal told since the last question.
global _LODV_Lines := []
_LODV_Said(Needles*) {
	global _LODV_Lines
	for Needle in Needles {
		Count := 0
		for Line in _LODV_Lines
			Count += InStr(Line, Needle, true) > 0
		_LOCH_Equal(1, Count, "the journal says: " . Needle)
	}
	_LODV_Lines := []
}

_LODV_Logged(Level, Text) {
	_LOCH_Note(Level . " " . Text)
	_LODV_Set.OnLog.Call()
}

_LODV_Reset(State := "pending", Checking := false) {
	global _LODV_Set, _LLM_Deps_State, _LLM_Deps_FailureMessage, _LLM_Deps_Checking, _LLM_Deps_Epoch, _LLM_ManagedBootstrap
	_LODV_Set := {Timer: 0, Answer: 0, OnPriority: () => 0, OnLog: () => 0}
	_LLM_Deps_State := State, _LLM_Deps_FailureMessage := "earlier", _LLM_Deps_Checking := Checking, _LLM_Deps_Epoch := 7
	_LLM_ManagedBootstrap := 0
	_LOCH_Take()
}

_LODV_State() {
	return _LLM_Deps_State . " " . _LLM_Deps_FailureMessage . " " . _LLM_Deps_Checking . " " . _LLM_Deps_Epoch
}

/** A managed bootstrap that only answers what the checker asks. */
_LODV_Flow(Owned := true, Stopped := true) {
	Flow := {Runtime: {HasOwner: (*) => Owned}, CanReplace: (*) => false}
	Flow.Cancel := (*) => (_LOCH_Note("cancel"), Stopped)
	ObjSetBase(Flow, OllamaManagedBootstrap.Prototype)
	return Flow
}

_LODV_NextEpoch() {
	global _LLM_Deps_Epoch
	_LLM_Deps_Epoch += 1
}

; Another check starts as soon as the short lock is given back.
_LODV_CancelledAtRelease(Self, Value) {
	if Value != "On"
		_LODV_NextEpoch()
	return (Func.Prototype.Call)(Self, Value)
}

_LODV_Fail(*) {
	throw OSError("refused")
}

_LODV_Told(Name) => (Values*) => _LOCH_Note(Name . (Values.Length ? " " . Values[1] : ""))

_LODV_Installer(Model, Epoch, OnReady?, OnFailed?, Silent := "unset") {
	_LOCH_Note("install " . Model . " " . Epoch . " " . (IsSet(OnReady) ? "ready" : "none") . " "
		. (IsSet(OnFailed) ? "failed" : "none") . " " . Silent)
	return "installing"
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

_LODV_Read() {
	_LOCH_Equal("pending  0 0 0", _LODV_AtLoad, "nothing is checked, failed or ready at the start")
	for Row in [["pending", "0 0"], ["ready", "1 0"], ["failed", "0 1"]] {
		_LODV_Reset(Row[1])
		_LOCH_Equal(Row[1], LLM_Deps_GetState())
		_LOCH_Equal(Row[2], LLM_Deps_IsReady() . " " . LLM_Deps_HasFailed())
	}
	_LOCH_Equal("0 earlier", LLM_Deps_IsChecking() . " " . LLM_Deps_GetFailureMessage())
	_LODV_Reset("pending", true)
	_LOCH_Equal(1, LLM_Deps_IsChecking())
}

_LODV_Checked() {
	global _LLM_ManagedBootstrap, _LLM_Deps_Epoch, _LODV_Lines
	for Row in [["pending", "pending"], ["failed", "pending"], ["ready", "ready"]] {
		_LODV_Reset(Row[1])
		LLM_Deps_CheckAndInstall("m", _LODV_Told("ready"))
		_LOCH_Equal("timer -50", _LOCH_Take(), "the caller is not held")
		_LOCH_Equal(Row[2] . " earlier 1 8", _LODV_State(), Row[1])
	}
	_LODV_Lines := []
	_LODV_Set.Timer.Call()
	_LOCH_Equal("probe", _LOCH_Take())
	_LLM_ManagedBootstrap := _LODV_Flow()
	_LODV_Set.Answer.Call(true)
	_LODV_Said("checking if Ollama is running", "took 0 ms, result=running.", "fast path")
	_LOCH_Equal("ready", _LOCH_Take(), "the owned server answers")
	_LOCH_Equal("ready earlier 0 8", _LODV_State())
	; A silent check never disturbs a running one; a visible one replaces it.
	_LODV_Reset("pending", true)
	_LLM_ManagedBootstrap := _LODV_Flow()
	_LODV_Lines := []
	LLM_Deps_CheckAndInstall("m", , , false)
	_LODV_Said("already in progress, skipping")
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal("pending earlier 1 7", _LODV_State())
	LLM_Deps_CheckAndInstall("m", , _LODV_Told("failed"))
	_LODV_Said("Preempting silent check", "Scheduling async")
	_LOCH_Equal("cancel | priority Baseline | timer -50", _LOCH_Take())
	_LOCH_Equal("pending earlier 1 9", _LODV_State())
	; By default the check is visible, so an absent server reaches the installer.
	_LODV_Set.Timer.Call()
	_LODV_Set.Answer.Call(false)
	_LOCH_Equal("probe | error Deps failure: <ollama.deps_failed> | priority Baseline | failed <ollama.deps_failed>", _LOCH_Take())
	_LODV_Reset("pending", true)
	_LLM_ManagedBootstrap := _LODV_Flow()
	_LLM_ManagedBootstrap.Cancel := _LODV_Fail
	LLM_Deps_CheckAndInstall()
	_LOCH_Equal("timer -50", _LOCH_Take(), "a cancellation that throws does not stop the new check")
	_LOCH_Equal("pending earlier 1 8", _LODV_State())
	; A check that names no model passes none on.
	LLM_Deps_AsyncCheck.DefineProp("Call", {Call: (Self, Model, *) => _LOCH_Note("check <" . Model . ">")})
	try _LODV_Set.Timer.Call()
	finally LLM_Deps_AsyncCheck.DeleteProp("Call")
	_LOCH_Equal("check <>", _LOCH_Take())
	; A superseded check does nothing, at its timer and at its probe.
	_LODV_NextEpoch()
	_LODV_Set.Timer.Call()
	_LOCH_Equal("", _LOCH_Take())
	_LODV_Reset("pending", true)
	_LOCH_Equal(false, LLM_Deps_AsyncCheck("m", , , true, 6))
	_LOCH_Equal(false, LLM_Deps_DoCheck("m", 6))
	for Epoch in [7, 1] {
		_LLM_Deps_Epoch := Epoch
		_LOCH_Equal(false, LLM_Deps_AsyncCheck("m"), "without an epoch it is superseded")
	}
	_LOCH_Equal("", _LOCH_Take())
	; A check that does not say so is a visible one.
	_LLM_Deps_Epoch := 7
	_LLM_ManagedBootstrap := _LODV_Flow(false)
	LLM_Deps_AsyncCheck("m", , , , 7)
	_LODV_Set.Answer.Call(true)
	_LOCH_Equal("probe | warned | error Deps failure: <ollama.deps_failed> | priority Baseline", _LOCH_Take())
	_LODV_Reset("pending", true)
	_LOCH_Equal(true, LLM_Deps_AsyncCheck("m", , , true, 7))
	_LOCH_Equal(true, LLM_Deps_DoCheck("m", 7))
	_LOCH_Equal("probe | probe", _LOCH_Take())
	_LODV_NextEpoch()
	_LODV_Set.Answer.Call(true)
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal("pending earlier 1 8", _LODV_State())
}

_LODV_Answered() {
	global _LLM_ManagedBootstrap, _LODV_Lines
	Ready := _LODV_Told("ready"), Failed := _LODV_Told("failed")
	; [running, owned, visible, recorded, state afterwards]
	for Row in [[true, true, true, "ready", "ready earlier 0 7"], [true, true, false, "ready", "ready earlier 0 7"],
			[true, false, false, "warned", "pending earlier 0 7"],
			[true, false, true, "warned | install m 7 ready failed unset", "pending earlier 1 7"],
			[false, true, true, "install m 7 ready failed unset", "pending earlier 1 7"],
			[false, false, true, "install m 7 ready failed unset", "pending earlier 1 7"],
			[false, false, false, "install m 7 ready failed 1", "pending earlier 1 7"]] {
		_LODV_Reset("pending", true)
		Owned := Row[2]
		Result := _LLM_Deps_DoCheck_Result(Row[1], 0, 7, "m", Ready, Failed, Row[3], _LODV_Installer, () => Owned)
		_LOCH_Equal(Row[4], _LOCH_Take(), "answer " . A_Index)
		_LOCH_Equal(Row[5], _LODV_State(), "answer " . A_Index)
		_LOCH_Equal(InStr(Row[4], "install") ? "installing" : "", Result ?? "", "answer " . A_Index)
	}
	; Without callbacks or a visibility, the check is a visible one.
	_LODV_Reset("pending", true)
	_LLM_Deps_DoCheck_Result(true, 0, 7, "m", , , , _LODV_Installer, () => false)
	_LOCH_Equal("warned | install m 7 none none unset", _LOCH_Take())
	_LODV_Lines := []
	_LLM_Deps_DoCheck_Result(false, 0, 7, "m", , , , _LODV_Installer, () => false)
	_LODV_Said("result=not running.", "launching installer")
	_LOCH_Equal("install m 7 none none unset", _LOCH_Take())
	_LLM_Deps_DoCheck_Result(false, 0, 7, "m", , , false, _LODV_Installer, () => false)
	_LODV_Said("restarting the owned runtime silently")
	_LOCH_Equal("install m 7 none none 1", _LOCH_Take())
	_LLM_Deps_DoCheck_Result(true, 0, 7, "m", , , , _LODV_Installer, () => true)
	_LOCH_Equal("ready earlier 0 7", _LODV_State())
	_LOCH_Equal("", _LOCH_Take())
	; The shipped owner and installer: no managed runtime means nothing is owned.
	for Row in [[0, "warned"], [_LODV_Flow(false), "warned"], [_LODV_Flow(true), "ready"]] {
		_LODV_Reset("pending", true)
		_LLM_ManagedBootstrap := Row[1]
		_LLM_Deps_DoCheck_Result(true, 0, 7, "m", Ready, Failed, false)
		_LOCH_Equal(Row[2], _LOCH_Take(), "owner " . A_Index)
	}
	_LODV_Reset("pending", true)
	_LLM_ManagedBootstrap := _LODV_Flow()
	_LLM_Deps_DoCheck_Result(false, 0, 7, "m", Ready, Failed, true)
	_LOCH_Equal("error Deps failure: <ollama.deps_failed> | priority Baseline | failed <ollama.deps_failed>", _LOCH_Take())
	_LODV_Reset("pending", true)
	_LODV_Lines := []
	for Epoch in [6, 8]
		_LLM_Deps_DoCheck_Result(true, 0, Epoch, "m", Ready, Failed, true, _LODV_Installer, () => true)
	_LODV_Said("stale epoch 6 (current=7)", "stale epoch 8 (current=7)")
	_LOCH_Equal("", _LOCH_Take(), "a superseded answer")
	_LOCH_Equal("pending earlier 1 7", _LODV_State())
}

_LODV_Cancelled() {
	global _LLM_ManagedBootstrap
	for State in ["ready", "failed", "pending"] {
		_LODV_Reset(State, true)
		_LOCH_Equal(true, LLM_Deps_Cancel(), "nothing is installed")
		_LOCH_Equal("priority Baseline", _LOCH_Take())
		_LOCH_Equal("pending earlier 0 8", _LODV_State())
	}
	_LLM_ManagedBootstrap := _LODV_Flow(true, false)
	_LODV_Set.OnPriority := _LODV_Fail
	_LOCH_Equal(false, LLM_Deps_Cancel(), "an owner that did not settle is told")
	_LOCH_Equal("cancel | priority Baseline", _LOCH_Take())
	_LOCH_Equal("pending earlier 0 9", _LODV_State())
	_LOCH_Equal(false, LLM_Deps_PrepareShutdown())
	_LOCH_Equal("cancel", _LOCH_Take())
	_LOCH_Equal("pending earlier 0 9", _LODV_State(), "a shutdown changes no state")
	_LLM_ManagedBootstrap := 0
	_LOCH_Equal(true, LLM_Deps_PrepareShutdown())
}

_LODV_Failed() {
	Failed := _LODV_Told("failed")
	for Epoch in [0, 7] {
		_LODV_Reset("ready", true)
		_LOCH_Equal(true, LLM_Deps_Fail("why", Failed, Epoch))
		_LOCH_Equal("error Deps failure: why | priority Baseline | failed why", _LOCH_Take())
		_LOCH_Equal("failed why 0 7", _LODV_State())
		_LOCH_Equal(0, A_IsCritical)
	}
	for Epoch in [6, 8] {
		_LODV_Reset("ready", true)
		_LOCH_Equal(false, LLM_Deps_Fail("why", Failed, Epoch))
		_LOCH_Equal(false, _LLM_Deps_PublishFailure("why", Failed, Epoch))
		_LOCH_Equal("", _LOCH_Take(), "another check's failure")
		_LOCH_Equal("ready earlier 1 7", _LODV_State())
	}
	_LODV_Reset("ready", true)
	_LOCH_Equal(true, LLM_Deps_Fail("alone"))
	_LOCH_Equal("error Deps failure: alone | priority Baseline", _LOCH_Take())
	_LOCH_Equal(true, _LLM_Deps_PublishFailure("calm", Failed, , (Level) => _LOCH_Note("own " . Level), "info"))
	_LOCH_Equal("info Deps failure: calm | own Baseline | failed calm", _LOCH_Take(), "a missing network is no error")
	_LOCH_Equal(true, _LLM_Deps_PublishFailure("plain"))
	_LOCH_Equal("error Deps failure: plain | priority Baseline", _LOCH_Take(), "a failure is an error by default")
	_LOCH_Equal(true, _LLM_Deps_PublishFailure("held", Failed, 7, _LODV_Fail))
	_LOCH_Equal("error Deps failure: held | failed held", _LOCH_Take(), "a refused priority changes no outcome")
	; A cancellation at the very end of the published state.
	_LODV_Reset("ready", true)
	Critical.DefineProp("Call", {Call: _LODV_CancelledAtRelease})
	try Told := _LLM_Deps_PublishFailure("late", Failed, 7)
	finally Critical.DeleteProp("Call")
	_LOCH_Equal(false, Told)
	_LOCH_Equal("error Deps failure: late", _LOCH_Take(), "the next check's priority is not touched")
	; A cancellation while the failure is logged, then while the priority is restored.
	for Epoch in [7, 0] {
		_LODV_Reset("ready", true)
		_LODV_Set.OnLog := _LODV_NextEpoch
		_LOCH_Equal(!Epoch, LLM_Deps_Fail("late", Failed, Epoch))
		_LOCH_Equal("error Deps failure: late" . (Epoch ? "" : " | priority Baseline | failed late"), _LOCH_Take())
		_LOCH_Equal(Epoch ? "ready earlier 1 8" : "failed late 0 8", _LODV_State())
		_LOCH_Equal(0, A_IsCritical)
		_LODV_Reset("ready", true)
		_LODV_Set.OnPriority := _LODV_NextEpoch
		_LOCH_Equal(!Epoch, LLM_Deps_Fail("late", Failed, Epoch))
		_LOCH_Equal("error Deps failure: late | priority Baseline" . (Epoch ? "" : " | failed late"), _LOCH_Take())
	}
}

for _LODV_Row in [["read", _LODV_Read], ["checked", _LODV_Checked], ["answered", _LODV_Answered],
	["cancelled", _LODV_Cancelled], ["failed", _LODV_Failed]]
	_LOCH_Case(_LODV_Row*)
_LOCH_RunAll()
