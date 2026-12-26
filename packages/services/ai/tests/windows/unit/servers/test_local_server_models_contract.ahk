; tests/unit/ai/servers/test_local_server_models_contract.ahk

; ==============================================================================
; MODULE: Owned Models Request Contract Tests
; DESCRIPTION:
; Drives LocalServerModelsOwner through a scripted request adapter, clock, timer
; and ticket, and checks what the discovery sees: the refusals, the exact
; receipts, which request is sent or stopped, and that a provider slot is freed
; once and only by the request that holds it.
; test_local_server_models.ahk checks the same owner over the real curl request.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Scripted Ports =======
; =================================
; =================================

; The request adapter with its transport replaced by fields the test sets.
class _LSMC_Http extends CurlAsyncRequest {
	__New(World) {
		super.__New()
		this.World := World
		this.Log := ""
		this.SendVerdict := true
		this.AbortSettles := true
		this.AbortThrows := false
		this.CleanupWorks := true
	}

	Open(Method, Url, Async := true) {
		this.Log .= "open "
		super.Open(Method, Url, Async)
		this.World.Fire("open")
	}

	SetTimeouts(Limits*) {
		this.Timeouts := Limits
	}

	SetManagedRouting(SettingsReader := 0, OwnerCurrent := 0) {
		this.Routing := [SettingsReader, OwnerCurrent]
	}

	SetDeadline(StartTick, TimeoutMs) {
		this.Deadline := [StartTick, TimeoutMs]
	}

	Send(Body := "") {
		this.Log .= "send "
		this.World.Fire("send")
		if this.DispatchPort is Map
			this.DispatchPort["before_launch"].Call(this)
		return this.Aborted ? false : this.SendVerdict
	}

	WaitForResponse(TimeoutSeconds := 0) {
		this.World.Waits.Push(TimeoutSeconds)
		this.World.Fire("wait")
		return this.Completed
	}

	Abort() {
		this.Log .= "abort "
		this.Aborted := true
		this.World.Fire("abort")
		if this.AbortThrows
			throw Error("controlled stop failure")
		if this.AbortSettles
			this.Completed := true
		return this.Completed
	}

	_Cleanup() {
		this.Log .= "cleanup "
		if this.CleanupWorks
			this.CleanupPending := false
		return this.CleanupWorks
	}

	Answer(Status, Body) {
		this.Status := Status
		this.ResponseText := Body
		this.Completed := true
	}
}

class _LSMC_World {
	__New(Changes := 0) {
		this.Hooks := Map()
		this.Now := 500
		this.Valid := true
		this.TicketCalls := 0
		this.Factories := 0
		this.Requests := []
		this.Results := []
		this.Errors := []
		this.TimerCalls := []
		this.Armed := 0
		this.Waits := []
		this.Critical := []
		Options := Map("servers", Map("alpha", Map("auth", "optional"), "locked", Map("auth", "required"), "custom", Map()),
			"timeout_ms", 1000, "poll_ms", 20,
			"clock", ObjBindMethod(this, "Clock"), "timer", ObjBindMethod(this, "Timer"),
			"request", ObjBindMethod(this, "Factory"), "on_error", ObjBindMethod(this, "Error"))
		if Changes is Map
			for Name, Value in Changes
				Options[Name] := Value
		this.Owner := LocalServerModelsOwner(Options)
	}

	; Runs Action once, at the Nth call of a port from now.
	Arm(Port, Nth, Action) {
		this.Hooks[Port] := {Left: Nth, Action: Action}
	}

	Fire(Port) {
		if !this.Hooks.Has(Port)
			return
		Hook := this.Hooks[Port]
		Hook.Left -= 1
		if Hook.Left != 0
			return
		this.Hooks.Delete(Port)
		Hook.Action.Call()
	}

	Clock() {
		this.Critical.Push(A_IsCritical)
		this.Fire("clock")
		return this.Now
	}

	Timer(Callback, Period) {
		this.Critical.Push(A_IsCritical)
		this.TimerCalls.Push(Map("callback", Callback, "period", Period))
		this.Armed := Period == 0 ? 0 : Callback
		this.Fire("timer")
		return true
	}

	Factory() {
		this.Critical.Push(A_IsCritical)
		this.Factories += 1
		Http := _LSMC_Http(this)
		this.Requests.Push(Http)
		this.Fire("factory")
		return Http
	}

	Ticket() {
		this.Critical.Push(A_IsCritical)
		this.TicketCalls += 1
		this.Fire("ticket")
		return this.Valid
	}

	Done(Receipt) {
		this.Critical.Push(A_IsCritical)
		this.Results.Push(Receipt)
		this.Fire("done")
	}

	Error(Kind, Err, Id) {
		this.Critical.Push(A_IsCritical)
		this.Errors.Push(Map("kind", Kind, "error", Err, "id", Id))
		this.Fire("error")
	}

	Expire() {
		this.Valid := false
	}

	Pause() {
		Suspend(true)
	}

	Target(Changes*) {
		Target := Map("id", "alpha", "base_url", "http://127.0.0.1:9/v1/", "token", "")
		Target.Set(Changes*)
		return Target
	}

	Probe(Changes*) {
		return this.Owner.Probe(this.Target(Changes*), ObjBindMethod(this, "Done"),
			Map("is_current", ObjBindMethod(this, "Ticket")))
	}
}

; Every port runs outside Critical, never blocks, and only sees live callbacks.
_LSMC_With(Body, Changes := 0) {
	Suspended := A_IsSuspended
	PreviousCritical := Critical("Off")
	try {
		Suspend(false)
		World := _LSMC_World(Changes)
		Body.Call(World)
		for Seconds in World.Waits
			AssertEqual(0, Seconds, "the owner polls a request, it never waits for it")
		for Level in World.Critical
			AssertEqual(0, Level, "a port runs outside Critical")
		for Call in World.TimerCalls {
			AssertTrue(HasMethod(Call["callback"], "Call"), "a timer operation names a live callback")
			AssertTrue(Call["period"] == 0 || Call["period"] == -20, "a timer is a one-shot at the polling cadence or a stop")
		}
	} finally {
		Suspend(Suspended)
		Critical(PreviousCritical)
	}
}

; The receipt of a probe that got no answer; Native marks a request that could not start.
_LSMC_AssertNoAnswer(World, Native) {
	AssertEqual(1, World.Results.Length, "the observer hears one verdict")
	Receipt := World.Results[1]
	AssertEqual(false, Receipt["ok"])
	AssertEqual(0, Receipt["status"])
	AssertEqual("", Receipt["body"])
	AssertEqual(0, Receipt["models"].Length)
	AssertEqual(Native, Receipt.Get("probe_error", false), "only a request that could not start is an infrastructure failure")
}

_LSMC_AssertFree(World) {
	AssertFalse(World.Owner.HasPending("alpha"), "the provider slot is free")
	AssertEqual(0, World.Armed, "no poll outlives the request")
}

_LSMC_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err
	throw Error("the call was accepted")
}





; ===============================
; ===============================
; ======= 2/ Construction =======
; ===============================
; ===============================

_LSMC_Limits(Changes*) {
	Options := Map("servers", Map(), "timeout_ms", 1000, "poll_ms", 20)
	Options.Set(Changes*)
	return Options
}

_LSMC_Without(Name) {
	Options := _LSMC_Limits()
	Options.Delete(Name)
	return Options
}

_LSMC_Construction() {
	Refused := [0, _LSMC_Without("servers"), _LSMC_Limits("servers", []),
		_LSMC_Limits("timeout_ms", 0), _LSMC_Limits("timeout_ms", -1),
		_LSMC_Limits("timeout_ms", "1000"), _LSMC_Limits("timeout_ms", 0.5), _LSMC_Limits("timeout_ms", 2147483648),
		_LSMC_Limits("poll_ms", 0), _LSMC_Limits("poll_ms", -1),
		_LSMC_Limits("poll_ms", "20"), _LSMC_Limits("poll_ms", 0.5)]
	for Index, Options in Refused {
		Err := _LSMC_Refusal(ObjBindMethod(LocalServerModelsOwner, "Call", Options))
		AssertEqual("TypeError", Type(Err), "refused options " . Index)
		AssertContains(Err.Message, "catalogue and positive timing limits", "refused options " . Index)
	}
	for Name in ["timeout_ms", "poll_ms"]
		AssertThrows(ObjBindMethod(LocalServerModelsOwner, "Call", _LSMC_Without(Name)), "a missing " . Name . " is refused")
	for Options in [_LSMC_Limits("timeout_ms", 1), _LSMC_Limits("timeout_ms", 2147483647), _LSMC_Limits("poll_ms", 1)]
		AssertTrue(LocalServerModelsOwner(Options).RetryPending(), "a fresh owner owes nothing")
	for Name in ["request", "timer", "clock", "on_error"] {
		Err := _LSMC_Refusal(ObjBindMethod(LocalServerModelsOwner, "Call", _LSMC_Limits(Name, 1)))
		AssertEqual("TypeError", Type(Err), Name)
		AssertContains(Err.Message, "port must be callable")
		AssertEqual(Name, Err.Extra, "the refusal names the port")
		AssertEqual("LocalServerModelsOwner.Prototype.__New", Err.What, "the refusal is attributed to the constructor")
	}
}
Test("local models contract: construction refuses each unusable limit and port", _LSMC_Construction)





; ================================
; ================================
; ======= 3/ Port Failures =======
; ================================
; ================================

_LSMC_TimerVerdicts() {
	for Verdict in [false, "1", 2, ""] {
		World := _LSMC_World(Map("timer", _LSMC_Constant.Bind(Verdict)))
		Err := _LSMC_Refusal(ObjBindMethod(World, "Probe"))
		AssertEqual("Models timer operation was refused.", Err.Message)
		AssertEqual("timer", World.Errors[1]["kind"])
		AssertEqual("", World.Errors[1]["id"])
		AssertTrue(World.Owner.HasPending("alpha"), "an unarmed request is still owned")
	}
}
_LSMC_Constant(Value, *) {
	return Value
}
Test("local models contract: a timer must acknowledge with an exact true", _LSMC_TimerVerdicts)

_LSMC_NativePorts() {
	World := _LSMC_World()
	World.Owner.Options.Delete("timer"), World.Owner.Options.Delete("clock")
	World.Owner.DefineProp("_NativeTimer", {Call: (Owner, Callback, Period) => World.Timer(Callback, Period)})
	Before := A_TickCount
	AssertEqual(true, World.Probe())
	AssertEqual(1, World.TimerCalls.Length, "the native timer is the default")
	Started := World.Owner.Records["alpha"]["started_at"]
	AssertTrue(Started >= Before && Started <= A_TickCount, "the system clock is the default")
	AssertEqual(true, World.Owner.Cancel("alpha"))
}
Test("local models contract: the native timer and clock are the defaults", _LSMC_NativePorts)

_LSMC_ClockVerdicts() {
	for Verdict in ["5", 1.5] {
		World := _LSMC_World(Map("clock", _LSMC_Constant.Bind(Verdict)))
		Err := _LSMC_Refusal(ObjBindMethod(World, "Probe"))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "clock must return integer milliseconds")
		AssertFalse(World.Owner.HasPending("alpha"))
	}
}
Test("local models contract: a clock must return whole milliseconds", _LSMC_ClockVerdicts)

_LSMC_UnreportedFailure() {
	World := _LSMC_World()
	World.Owner.Options.Delete("on_error")
	World.Owner.Options["request"] := _LSMC_ThrowingFactory
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try AssertEqual(false, World.Probe())
	finally LoggerClearTestSink()
	AssertEqual(1, World.Results.Length, "without a reporter the verdict is still delivered")
	AssertEqual(1, Lines.Length, "and the failure is logged")
	AssertContains(Lines[1], "Models dispatch failed for provider alpha")
}
Test("local models contract: a failure without a reporter is logged", _LSMC_UnreportedFailure)
