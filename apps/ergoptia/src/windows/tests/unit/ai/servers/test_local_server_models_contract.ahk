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





; ==================================
; ==================================
; ======= 3/ Probe Admission =======
; ==================================
; ==================================

_LSMC_ProbeArguments(World) {
	Ticket := Map("is_current", (*) => true)
	for Index, Arguments in [[0, (*) => 0, Ticket], [World.Target(), 0, Ticket],
		[World.Target(), (*) => 0, 0], [World.Target(), (*) => 0, Map()], [World.Target(), (*) => 0, Map("is_current", 5)]] {
		Err := _LSMC_Refusal(ObjBindMethod(World.Owner, "Probe", Arguments*))
		AssertEqual("TypeError", Type(Err), "refused arguments " . Index)
		AssertContains(Err.Message, "captured target, observer and ticket", "refused arguments " . Index)
	}
	AssertEqual(0, World.Factories)
}
Test("local models contract: a probe needs a target, an observer and a ticket", _LSMC_With.Bind(_LSMC_ProbeArguments))

_LSMC_ProbeTargets(World) {
	for Index, Changes in [
		["id", "locked"],
		["id", "ghost", "provider", "alpha"],
		["token", "line`nbreak"],
		["base_url", "http://127.0.0.1:9/" . Chr(1)],
		["base_url", "ftp://127.0.0.1:9/v1"],
		["base_url", "http://127.0.0.1:9/a b"],
		["base_url", ""],
		["id", ""]
	]
		AssertEqual(false, World.Probe(Changes*), "refused target " . Index)
	Missing := Map()
	AssertEqual(false, World.Owner.Probe(Missing, (*) => 0, Map("is_current", (*) => true)), "a target without an address")
	AssertEqual(0, World.TicketCalls, "a refused target is not worth a ticket check")
	AssertEqual(0, World.Factories, "nor a request")
	AssertEqual(0, World.TimerCalls.Length)
	World.Pause()
	AssertEqual(false, World.Probe(), "a paused driver probes nothing")
	AssertEqual(0, World.TicketCalls)
}
Test("local models contract: an unusable target is refused before any request", _LSMC_With.Bind(_LSMC_ProbeTargets))

_LSMC_ProbeTicketVerdict(World) {
	for Verdict in [false, "1", 2, "", 1.0] {
		World.Valid := Verdict
		AssertEqual(false, World.Probe(), "only an exact true admits a probe")
	}
	AssertEqual(0, World.Factories)
	AssertEqual(5, World.TicketCalls)
}
Test("local models contract: a ticket must answer an exact true", _LSMC_With.Bind(_LSMC_ProbeTicketVerdict))

_LSMC_ProbeSends(World) {
	Critical("On")
	Accepted := World.Probe("base_url", "HTTPS://127.0.0.1:9/v1//", "token", "k")
	Restored := A_IsCritical
	Critical("Off")
	AssertEqual(true, Accepted)
	AssertTrue(Restored > 0, "the caller's Critical is given back")
	Http := World.Requests[1]
	AssertEqual("open send ", Http.Log, "one request is opened then sent")
	AssertEqual("GET", Http.Method)
	AssertEqual("HTTPS://127.0.0.1:9/v1/models", Http.Url)
	AssertEqual("Bearer k", Http.Headers["Authorization"])
	AssertEqual(4, Http.Timeouts.Length)
	for Limit in Http.Timeouts
		AssertEqual(1000, Limit)
	AssertFalse(Http.HasOwnProp("Routing"), "an injected request keeps its own route")
	AssertFalse(Http.HasOwnProp("Deadline"))
	AssertEqual(true, World.Owner.HasPending("alpha"))
	AssertEqual(1, World.TimerCalls.Length)
	AssertEqual(-20, World.TimerCalls[1]["period"], "the first poll is armed at once")
	AssertEqual(false, World.Owner.RetryPending(), "one request is owed")
	AssertEqual(true, World.Owner.Cancel("alpha"))
	AssertEqual(true, World.Owner.RetryPending(), "nothing is owed")
	_LSMC_AssertFree(World)
	AssertEqual(0, World.Results.Length, "a cancelled probe is silent")
}
Test("local models contract: an admitted probe sends one bounded GET and arms its poll", _LSMC_With.Bind(_LSMC_ProbeSends))

_LSMC_ProbeWithoutToken(World) {
	Target := World.Target()
	Target.Delete("token")
	AssertEqual(true, World.Owner.Probe(Target, ObjBindMethod(World, "Done"), Map("is_current", ObjBindMethod(World, "Ticket"))))
	AssertEqual(0, World.Requests[1].Headers.Count, "no key, no Authorization header")
	AssertEqual(true, World.Probe("id", "custom", "provider", "openai"),
		"a generic local entry is judged by its provider, not by its view id")
	AssertEqual(0, World.Requests[2].Headers.Count)
}
Test("local models contract: a keyless target sends no authorization", _LSMC_With.Bind(_LSMC_ProbeWithoutToken))

_LSMC_NativeFactory(World, Owner) {
	return World.Factory()
}

_LSMC_ProbeNativeRequest() {
	World := _LSMC_World()
	World.Owner.Options.Delete("request")
	World.Owner.DefineProp("_NativeRequest", {Call: _LSMC_NativeFactory.Bind(World)})
	AssertEqual(true, World.Probe())
	Http := World.Requests[1]
	AssertEqual(0, Http.Routing[1], "the signed-in user's own proxy settings are read")
	AssertEqual(500, Http.Deadline[1], "the deadline starts when the probe was asked")
	AssertEqual(1000, Http.Deadline[2])
	Current := Http.Routing[2]
	AssertEqual(true, Current.Call())
	World.Valid := false
	AssertEqual(false, Current.Call(), "the managed route follows the logical ticket")
}
Test("local models contract: the native request is routed and bounded by its owner", _LSMC_ProbeNativeRequest)

_LSMC_ProbeSupersedes(World) {
	AssertEqual(true, World.Probe())
	AssertEqual(true, World.Probe(), "a settled cancellation frees the slot for the newer probe")
	AssertEqual("open send abort ", World.Requests[1].Log)
	World.Requests[2].AbortSettles := false
	AssertEqual(false, World.Probe(), "an unsettled request keeps its slot")
	AssertEqual(2, World.Requests.Length)
	World.Requests[2].AbortSettles := true
	AssertEqual(true, World.Owner.RetryPending())
}
Test("local models contract: a newer probe waits for the older request to settle", _LSMC_With.Bind(_LSMC_ProbeSupersedes))





; =========================================
; =========================================
; ======= 4/ Changes While Building =======
; =========================================
; =========================================

_LSMC_ProbeClockTaken(World) {
	World.Arm("clock", 1, () => World.Probe())
	AssertEqual(false, World.Probe(), "a probe admitted meanwhile keeps the slot")
	AssertEqual(1, World.Requests.Length)
	AssertEqual("open send ", World.Requests[1].Log, "the admitted one is untouched")
	AssertTrue(World.Owner.HasPending("alpha"))
}
Test("local models contract: a slot taken while the clock is read is not taken twice", _LSMC_With.Bind(_LSMC_ProbeClockTaken))

_LSMC_ProbeClockPause(World) {
	World.Arm("clock", 1, ObjBindMethod(World, "Pause"))
	AssertEqual(false, World.Probe())
	AssertEqual(0, World.TimerCalls.Length, "a probe paused before it holds the slot leaves nothing to retire")
	AssertEqual(1, World.TicketCalls)
}
Test("local models contract: a pause while the clock is read leaves no request behind", _LSMC_With.Bind(_LSMC_ProbeClockPause))

; Port, call number, what the request had done, and whether a factory ran.
_LSMC_ProbeInterrupted(Port, Nth, Token, Log, Change, World) {
	World.Arm(Port, Nth, ObjBindMethod(World, Change))
	AssertEqual(false, World.Probe("token", Token), "an interrupted probe is refused")
	AssertEqual(Log == "" ? 0 : 1, World.Factories)
	if Log != ""
		AssertEqual(Log, World.Requests[1].Log, "nothing is sent after the change, and the request is stopped")
	AssertEqual(0, World.Results.Length, "an interrupted probe has no verdict")
	AssertEqual(0, World.Errors.Length, "an interruption is no failure")
	_LSMC_AssertFree(World)
}
for Change in ["Expire", "Pause"] {
	for Row in [["ticket", 2, "", ""], ["factory", 1, "", "abort "], ["open", 1, "k", "open abort "],
		["send", 1, "", "open send abort abort "]]
		Test("local models contract: " . Change . " at " . Row[1] . " " . Row[2] . " stops the probe",
			_LSMC_With.Bind(_LSMC_ProbeInterrupted.Bind(Row[1], Row[2], Row[3], Row[4] == "" ? "" : Row[4], Change)))
}

; The change lands after curl started: the accepted child is still stopped.
_LSMC_ProbeChangedAfterLaunch(Change, World) {
	World.Arm("ticket", 6, ObjBindMethod(World, Change))
	AssertEqual(false, World.Probe(), "an accepted send of a changed probe is withdrawn")
	AssertEqual("open send abort ", World.Requests[1].Log)
	AssertEqual(0, World.Results.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a ticket lost after the launch withdraws the request", _LSMC_With.Bind(_LSMC_ProbeChangedAfterLaunch.Bind("Expire")))
Test("local models contract: a pause after the launch withdraws the request", _LSMC_With.Bind(_LSMC_ProbeChangedAfterLaunch.Bind("Pause")))

_LSMC_ProbePollWhileBuilding(World) {
	World.Arm("factory", 1, () => World.Owner.RetryPending())
	AssertEqual(true, World.Probe(), "a poll cannot retire a request under construction")
	AssertEqual("open send ", World.Requests[1].Log)
	AssertEqual(1, World.TimerCalls.Length)
}
Test("local models contract: a poll during construction leaves the request alone", _LSMC_With.Bind(_LSMC_ProbePollWhileBuilding))

; The adapter's own launch boundary still runs, before the ownership check.
_LSMC_LaunchBoundary(World) {
	Seen := []
	World.Arm("factory", 1, () => World.Requests[1].DispatchPort := Map(
		"before_launch", (Http) => Seen.Push(Http), "other", 7))
	AssertEqual(true, World.Probe())
	AssertEqual(1, Seen.Length, "the adapter's boundary is kept")
	AssertTrue(Seen[1] == World.Requests[1])
	AssertEqual(7, World.Requests[1].DispatchPort["other"], "its other ports are kept")
	World.Owner.Cancel("alpha")
	AssertEqual(true, World.Probe(), "a request without a boundary launches")
}
Test("local models contract: the adapter's launch boundary is composed, not replaced", _LSMC_With.Bind(_LSMC_LaunchBoundary))





; ==========================================
; ==========================================
; ======= 5/ Requests That Never Run =======
; ==========================================
; ==========================================

_LSMC_SendRefused(Flagged, World) {
	World.Arm("send", 1, () => (World.Requests[1].SendVerdict := false,
		Flagged ? World.Requests[1].NativeDispatchRefused := true : 0))
	AssertEqual(false, World.Probe())
	if Flagged
		_LSMC_AssertNoAnswer(World, true)
	else
		AssertEqual(0, World.Results.Length, "a plain refusal is left to the caller")
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a request the system refused to start is unavailable", _LSMC_With.Bind(_LSMC_SendRefused.Bind(true)))
Test("local models contract: a send refused without a cause gives no verdict", _LSMC_With.Bind(_LSMC_SendRefused.Bind(false)))

_LSMC_ThrowingFactory(*) {
	throw OSError(5)
}

_LSMC_FactoryFails(Factory, ErrorType, Text, World) {
	World.Owner.Options["request"] := Factory
	AssertEqual(false, World.Probe())
	_LSMC_AssertNoAnswer(World, true)
	AssertEqual(1, World.Errors.Length)
	AssertEqual("dispatch", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertEqual(ErrorType, Type(World.Errors[1]["error"]))
	AssertContains(World.Errors[1]["error"].Message, Text)
	_LSMC_AssertFree(World)
}
Test("local models contract: a request that cannot be built is unavailable",
	_LSMC_With.Bind(_LSMC_FactoryFails.Bind(_LSMC_ThrowingFactory, "OSError", "(5)")))
Test("local models contract: a foreign request object is refused",
	_LSMC_With.Bind(_LSMC_FactoryFails.Bind((*) => {}, "TypeError", "require the owned curl request adapter")))

_LSMC_ThrowNow(*) {
	throw ValueError("controlled reporter failure")
}

_LSMC_DispatchReporterFails(World) {
	World.Owner.Options["request"] := _LSMC_ThrowingFactory
	World.Arm("error", 1, _LSMC_ThrowNow)
	Err := _LSMC_Refusal(ObjBindMethod(World, "Probe"))
	AssertEqual("ValueError", Type(Err), "a failing reporter is not hidden")
	_LSMC_AssertNoAnswer(World, true)
	_LSMC_AssertFree(World)
}
Test("local models contract: a failing reporter hides neither the verdict nor the slot", _LSMC_With.Bind(_LSMC_DispatchReporterFails))

_LSMC_PausedFactoryFailure(World) {
	World.Owner.Options["request"] := (*) => (Suspend(true), {})
	AssertEqual(false, World.Probe())
	AssertEqual(0, World.Results.Length, "a pause defers every verdict")
	_LSMC_AssertFree(World)
}
Test("local models contract: a construction failure during a pause gives no verdict", _LSMC_With.Bind(_LSMC_PausedFactoryFailure))





; ==========================
; ==========================
; ======= 6/ Answers =======
; ==========================
; ==========================

_LSMC_Poll(World) {
	Critical("On")
	Callback := World.Armed
	Callback.Call()
	Critical("Off")
}

_LSMC_AnswerDelivered(World) {
	World.Probe()
	World.Requests[1].Answer(200, '{"data":[{"id":"b"},{"id":"a"}]}')
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length)
	Receipt := World.Results[1]
	AssertEqual(true, Receipt["ok"])
	AssertEqual(200, Receipt["status"])
	AssertEqual('{"data":[{"id":"b"},{"id":"a"}]}', Receipt["body"])
	AssertEqual("b", Receipt["models"][1])
	AssertEqual("a", Receipt["models"][2])
	AssertFalse(Receipt.Has("probe_error"))
	AssertEqual("open send ", World.Requests[1].Log, "an answered request is neither stopped nor cleaned twice")
	AssertEqual(0, World.TimerCalls[World.TimerCalls.Length]["period"], "its poll is stopped")
	_LSMC_AssertFree(World)
}
Test("local models contract: an answer is delivered once and frees the slot", _LSMC_With.Bind(_LSMC_AnswerDelivered))

; A body whose bytes were not UTF-8 was repaired by the reader: it names no model.
_LSMC_AnswerMisencoded(World) {
	World.Probe()
	World.Requests[1].ResponseEncodingValid := false
	World.Requests[1].Answer(200, '{"data":[{"id":"b"}]}')
	_LSMC_Poll(World)
	AssertEqual(false, World.Results[1]["ok"])
	AssertEqual(200, World.Results[1]["status"])
	AssertEqual(0, World.Results[1]["models"].Length)
}
Test("local models contract: a misencoded answer lists no model", _LSMC_With.Bind(_LSMC_AnswerMisencoded))

; The transport can report its refusal together with its end.
_LSMC_AnswerRefusedAtEnd(Status, Flagged, Expected, World) {
	World.Probe()
	World.Requests[1].Answer(Status, "")
	if Flagged
		World.Arm("wait", 1, () => World.Requests[1].NativeDispatchRefused := true)
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length)
	AssertEqual(Status, World.Results[1]["status"])
	AssertEqual(Expected, World.Results[1].Get("probe_error", false))
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a refusal seen with the end of the request is unavailable", _LSMC_With.Bind(_LSMC_AnswerRefusedAtEnd.Bind(0, true, true)))
Test("local models contract: a closed port is no infrastructure failure", _LSMC_With.Bind(_LSMC_AnswerRefusedAtEnd.Bind(0, false, false)))
Test("local models contract: an answered status outweighs a late refusal", _LSMC_With.Bind(_LSMC_AnswerRefusedAtEnd.Bind(401, true, false)))

_LSMC_LateRefusal(World) {
	World.Probe()
	World.Requests[1].NativeDispatchRefused := true
	World.Pause()
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length, "a pause defers the verdict")
	AssertEqual("open send ", World.Requests[1].Log, "and the retirement of the request")
	AssertTrue(World.Owner.HasPending("alpha"))
	Suspend(false)
	_LSMC_Poll(World)
	_LSMC_AssertNoAnswer(World, true)
	AssertEqual("open send abort ", World.Requests[1].Log)
	_LSMC_AssertFree(World)
}
Test("local models contract: a refusal after the send is unavailable and stops the request", _LSMC_With.Bind(_LSMC_LateRefusal))

_LSMC_UnflaggedRefusal(World) {
	World.Probe()
	World.Requests[1].NativeDispatchRefused := false
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length, "a cleared flag is no refusal")
	AssertTrue(World.Owner.HasPending("alpha"))
}
Test("local models contract: a cleared refusal flag keeps the request running", _LSMC_With.Bind(_LSMC_UnflaggedRefusal))

; Start 500, limit 1000: the elapsed time counts, also over a 32-bit clock's wrap.
_LSMC_Deadline(Start, Before, At, World) {
	World.Now := Start
	World.Probe()
	World.Now := Before
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length, "the limit is not reached")
	AssertTrue(World.Owner.HasPending("alpha"))
	AssertEqual(-20, World.TimerCalls[World.TimerCalls.Length]["period"], "the next poll is armed")
	World.Now := At
	_LSMC_Poll(World)
	_LSMC_AssertNoAnswer(World, false)
	AssertEqual("open send abort ", World.Requests[1].Log)
	_LSMC_AssertFree(World)
}
Test("local models contract: a silent server is given up at the limit", _LSMC_With.Bind(_LSMC_Deadline.Bind(500, 1499, 1500)))
Test("local models contract: the limit survives a wrapping clock", _LSMC_With.Bind(_LSMC_Deadline.Bind(4294967040, 743, 744)))

_LSMC_DeadlinePaused(World) {
	World.Probe()
	World.Now := 5000
	World.Pause()
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length)
	AssertTrue(World.Owner.HasPending("alpha"), "a paused driver gives nothing up")
	Suspend(false)
	_LSMC_Poll(World)
	_LSMC_AssertNoAnswer(World, false)
}
Test("local models contract: a limit reached during a pause waits for the resume", _LSMC_With.Bind(_LSMC_DeadlinePaused))

; The verdict's own ticket check is the poll's second one.
_LSMC_Outcome(World, Kind) {
	switch Kind {
		case "answer": World.Requests[1].Answer(200, '{"data":[]}')
		case "refusal": World.Requests[1].NativeDispatchRefused := true
		case "deadline": World.Now := 5000
	}
}

_LSMC_StaleAtVerdict(Kind, World) {
	World.Probe()
	_LSMC_Outcome(World, Kind)
	World.Arm("ticket", 2, ObjBindMethod(World, "Expire"))
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length, "a superseded probe has no verdict")
	_LSMC_AssertFree(World)
}

_LSMC_PausedAtVerdict(Kind, World) {
	World.Probe()
	_LSMC_Outcome(World, Kind)
	World.Arm("ticket", 2, ObjBindMethod(World, "Pause"))
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length)
	AssertTrue(World.Owner.HasPending("alpha"), "the verdict is kept for the resume")
	AssertEqual("open send ", World.Requests[1].Log)
	Suspend(false)
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length)
	_LSMC_AssertFree(World)
}
for Kind in ["answer", "refusal", "deadline"] {
	Test("local models contract: a ticket lost at the verdict drops an " . Kind, _LSMC_With.Bind(_LSMC_StaleAtVerdict.Bind(Kind)))
	Test("local models contract: a pause at the verdict keeps an " . Kind, _LSMC_With.Bind(_LSMC_PausedAtVerdict.Bind(Kind)))
}

_LSMC_ObserverPauses(World) {
	World.Probe()
	World.Requests[1].Answer(200, '{"data":[]}')
	World.Arm("done", 1, ObjBindMethod(World, "Pause"))
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: an observer that pauses the driver still frees the slot", _LSMC_With.Bind(_LSMC_ObserverPauses))

_LSMC_ThrowClock(World) {
	World.Probe()
	World.Arm("clock", 1, _LSMC_ThrowNow)
	_LSMC_Poll(World)
	AssertEqual("poll", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertEqual("ValueError", Type(World.Errors[1]["error"]))
	_LSMC_AssertNoAnswer(World, false)
	AssertEqual("open send abort ", World.Requests[1].Log)
	_LSMC_AssertFree(World)
}
Test("local models contract: a failing poll is reported, answered and retired", _LSMC_With.Bind(_LSMC_ThrowClock))

_LSMC_PollReporterFails(World) {
	World.Probe()
	World.Arm("clock", 1, _LSMC_ThrowNow)
	World.Arm("error", 1, _LSMC_ThrowNow)
	Err := _LSMC_Refusal(World.Armed)
	AssertEqual("ValueError", Type(Err))
	_LSMC_AssertFree(World)
}
Test("local models contract: a failing reporter of a poll still frees the slot", _LSMC_With.Bind(_LSMC_PollReporterFails))





; =================================
; =================================
; ======= 7/ Slot Ownership =======
; =================================
; =================================

_LSMC_Cancel(World) {
	AssertEqual(true, World.Owner.Cancel("alpha"), "a provider without a request is settled")
	World.Probe()
	World.Requests[1].AbortSettles := false
	Critical("On")
	Settled := World.Owner.Cancel("alpha")
	Critical("Off")
	AssertEqual(false, Settled, "a request that does not stop is still owed")
	AssertEqual(-20, World.TimerCalls[World.TimerCalls.Length]["period"], "its retry is armed")
	Critical("On")
	Owed := World.Owner.RetryPending()
	Critical("Off")
	AssertEqual(false, Owed)
	AssertEqual("open send abort abort ", World.Requests[1].Log, "each retry stops the same request")
	World.Requests[1].AbortSettles := true
	_LSMC_Poll(World)
	AssertEqual(0, World.Results.Length)
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a cancelled request is owed until it stops", _LSMC_With.Bind(_LSMC_Cancel))

_LSMC_CancelThrows(World) {
	World.Probe()
	World.Requests[1].AbortThrows := true
	AssertEqual(false, World.Owner.Cancel("alpha"))
	AssertEqual("cancellation", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertContains(World.Errors[1]["error"].Message, "controlled stop failure")
	AssertTrue(World.Owner.HasPending("alpha"))
	World.Requests[1].AbortThrows := false
	AssertEqual(true, World.Owner.Cancel("alpha"))
}
Test("local models contract: a stop that fails is reported and retried", _LSMC_With.Bind(_LSMC_CancelThrows))

_LSMC_CleanupDebt(World) {
	World.Probe()
	Http := World.Requests[1]
	Http.Answer(200, '{"data":[]}')
	Http.CleanupPending := true, Http.CleanupWorks := false
	_LSMC_Poll(World)
	AssertEqual(1, World.Results.Length, "the answer does not wait for the files")
	AssertTrue(World.Owner.HasPending("alpha"), "locked private files keep the slot")
	AssertEqual("open send cleanup ", Http.Log)
	Asked := World.TicketCalls
	_LSMC_Poll(World)
	AssertEqual("open send cleanup cleanup ", Http.Log, "an answered request is cleaned, never stopped")
	AssertEqual(1, World.Results.Length)
	AssertEqual(Asked, World.TicketCalls, "a delivered probe needs no ticket")
	Http.CleanupWorks := true
	_LSMC_Poll(World)
	AssertEqual(0, World.Errors.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: locked private files keep the slot after the answer", _LSMC_With.Bind(_LSMC_CleanupDebt))

; A poll that a port reenters leaves the request to the poll already running.
_LSMC_NestedPoll(World) {
	World.Probe()
	World.Requests[1].Answer(200, '{"data":[]}')
	Seen := []
	World.Arm("ticket", 1, () => (World.Owner.RetryPending(), Seen.Push(World.Results.Length, World.Owner.HasPending("alpha"))))
	_LSMC_Poll(World)
	AssertEqual(0, Seen[1], "the nested poll delivers nothing")
	AssertEqual(true, Seen[2])
	AssertEqual(1, World.Results.Length)
	_LSMC_AssertFree(World)
}
Test("local models contract: a nested poll leaves the running one alone", _LSMC_With.Bind(_LSMC_NestedPoll))

; The route callback handed to the transport is the owner's own ownership check.
_LSMC_Managed(World) {
	World.Owner.Options.Delete("request")
	World.Owner.DefineProp("_NativeRequest", {Call: _LSMC_NativeFactory.Bind(World)})
	World.Probe()
	return World.Requests[1].Routing[2]
}

_LSMC_AssertLost(World, Current) {
	Asked := World.TicketCalls
	AssertEqual(false, Current.Call())
	AssertEqual(Asked, World.TicketCalls, "a request that lost its slot does not consult the ticket")
}

_LSMC_CurrentAfterCancel(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].AbortSettles := false
	World.Owner.Cancel("alpha")
	_LSMC_AssertLost(World, Current)
	World.Requests[1].AbortSettles := true
	AssertTrue(World.Owner.Cancel("alpha"))
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a cancelled request is not current", _LSMC_With.Bind(_LSMC_CurrentAfterCancel))

_LSMC_CurrentAfterDelivery(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].CleanupPending := true, World.Requests[1].CleanupWorks := false
	World.Requests[1].Answer(200, '{"data":[]}')
	_LSMC_Poll(World)
	AssertTrue(World.Owner.HasPending("alpha"))
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a delivered request is not current", _LSMC_With.Bind(_LSMC_CurrentAfterDelivery))

_LSMC_CurrentAfterDrop(World) {
	Current := _LSMC_Managed(World)
	World.Requests[1].Answer(200, '{"data":[]}')
	World.Arm("ticket", 2, ObjBindMethod(World, "Expire"))
	_LSMC_Poll(World)
	World.Valid := true
	_LSMC_AssertLost(World, Current)
}
Test("local models contract: a dropped request is not current again", _LSMC_With.Bind(_LSMC_CurrentAfterDrop))

; The ticket itself retires the request, then still answers true.
_LSMC_TicketReenters(Mode, World) {
	Current := _LSMC_Managed(World)
	Http := World.Requests[1]
	switch Mode {
		case "released": World.Arm("ticket", 1, () => World.Owner.Cancel("alpha"))
		case "cancelled":
			Http.AbortSettles := false
			World.Arm("ticket", 1, () => World.Owner.Cancel("alpha"))
		case "delivered":
			Http.CleanupPending := true, Http.CleanupWorks := false
			Http.Answer(200, '{"data":[]}')
			World.Arm("ticket", 1, () => World.Owner.RetryPending())
	}
	AssertEqual(false, Current.Call(), "a true ticket cannot revive a retired request")
	AssertEqual(Mode == "delivered" ? 1 : 0, World.Results.Length)
}
for Mode in ["released", "cancelled", "delivered"]
	Test("local models contract: a ticket that leaves its request " . Mode . " cannot bless it", _LSMC_With.Bind(_LSMC_TicketReenters.Bind(Mode)))

_LSMC_CurrentTypedVerdict(World) {
	Current := _LSMC_Managed(World)
	for Verdict in ["1", 2, 1.0, false] {
		World.Valid := Verdict
		AssertEqual(false, Current.Call() ? true : false, "only an exact true keeps a request current")
	}
	World.Valid := true
	AssertEqual(true, Current.Call())
}
Test("local models contract: a running request needs an exact true ticket", _LSMC_With.Bind(_LSMC_CurrentTypedVerdict))

; Another thread runs between the ticket check of a verdict and its claim.
_LSMC_InterruptedCheck(Calls, Original, Action, Owner, Record) {
	Verdict := Original.Call(Owner, Record)
	Calls[1] += 1
	if Calls[1] == 2 {
		Owner.DeleteProp("_IsCurrent")
		Action.Call()
	}
	return Verdict
}

_LSMC_ClaimInterrupted(Mode, World) {
	World.Probe()
	Http := World.Requests[1]
	Http.Answer(200, '{"data":[]}')
	Http.CleanupPending := true, Http.CleanupWorks := false
	Record := World.Owner.Records["alpha"]
	switch Mode {
		case "released":
			Http.CleanupWorks := true
			Action := () => World.Owner.Cancel("alpha")
		case "cancelled": Action := () => World.Owner.Cancel("alpha")
		case "delivered": Action := () => World.Owner._Deliver(Record, Map("first", true))
		case "paused": Action := ObjBindMethod(World, "Pause")
	}
	Original := LocalServerModelsOwner.Prototype.GetOwnPropDesc("_IsCurrent").Call
	World.Owner.DefineProp("_IsCurrent", {Call: _LSMC_InterruptedCheck.Bind([0], Original, Action)})
	_LSMC_Poll(World)
	AssertEqual(0, World.Errors.Length, "a lost claim is no failure")
	AssertEqual(Mode == "delivered" ? 1 : 0, World.Results.Length, "a lost claim delivers nothing")
	AssertEqual(Mode != "released", World.Owner.HasPending("alpha"))
}
for Mode in ["released", "cancelled", "delivered", "paused"]
	Test("local models contract: a verdict interrupted by a " . Mode . " request is not claimed", _LSMC_With.Bind(_LSMC_ClaimInterrupted.Bind(Mode)))

_LSMC_LateTimer(World) {
	World.Probe()
	Old := World.Armed
	World.Owner.Cancel("alpha")
	Record := 0
	World.Probe()
	Timers := World.TimerCalls.Length, Asked := World.TicketCalls
	Old.Call()
	AssertEqual(Timers, World.TimerCalls.Length, "a retired poll touches no timer")
	AssertEqual(Asked, World.TicketCalls)
	AssertEqual("open send ", World.Requests[2].Log, "nor its successor")
	AssertTrue(World.Owner.HasPending("alpha"))
}
Test("local models contract: a late poll of a retired request leaves its successor alone", _LSMC_With.Bind(_LSMC_LateTimer))

_LSMC_ExactCancel(World) {
	World.Probe()
	Old := World.Owner.Records["alpha"]
	World.Probe()
	AssertEqual(false, World.Owner._CancelRecord(Old), "a retired request has nothing left to cancel")
	AssertEqual("open send ", World.Requests[2].Log)
	AssertEqual("open send abort ", World.Requests[1].Log)
}
Test("local models contract: cancelling a retired request spares its successor", _LSMC_With.Bind(_LSMC_ExactCancel))

_LSMC_AbortReenters(World) {
	World.Probe()
	World.Arm("abort", 1, () => World.Owner.Cancel("alpha"))
	World.Owner.Cancel("alpha")
	_LSMC_AssertFree(World)
	AssertEqual(2, World.TimerCalls.Length, "the poll is armed once and stopped once")
}
Test("local models contract: a stop that settles its own request retires it once", _LSMC_With.Bind(_LSMC_AbortReenters))

_LSMC_TimerStopReenters(World) {
	World.Probe()
	World.Arm("timer", 1, () => (World.Owner.Cancel("alpha"), World.Probe()))
	AssertEqual(false, World.Owner.Cancel("alpha"), "the slot now belongs to the newer request")
	AssertEqual(true, World.Owner.HasPending("alpha"), "an older retirement cannot free it")
	AssertEqual("open send ", World.Requests[2].Log)
}
Test("local models contract: a retirement overtaken by a newer request spares it", _LSMC_With.Bind(_LSMC_TimerStopReenters))

class _LSMC_Witness {
	__New(Counter) {
		this.Counter := Counter
	}

	Call(*) {
		return true
	}

	__Delete() {
		this.Counter.Freed += 1
	}
}

_LSMC_ReleasedMemory(World) {
	Counter := {Freed: 0}
	World.Owner.Probe(World.Target(), (*) => 0, Map("is_current", _LSMC_Witness(Counter)))
	AssertEqual(0, Counter.Freed)
	World.Owner.Cancel("alpha")
	World.Requests := [], World.TimerCalls := [], World.Armed := 0
	AssertEqual(1, Counter.Freed, "a retired request keeps no logical ticket alive")
}
Test("local models contract: a retired request releases what it captured", _LSMC_With.Bind(_LSMC_ReleasedMemory))





; ================================
; ================================
; ======= 8/ Port Failures =======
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
