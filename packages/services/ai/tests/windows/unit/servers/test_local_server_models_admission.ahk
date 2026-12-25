; tests/unit/ai/servers/test_local_server_models_admission.ahk

; ==============================================================================
; MODULE: Owned Models Probe Admission Tests
; DESCRIPTION:
; Checks which probes LocalServerModelsOwner sends, how the request is addressed,
; signed and bounded, and that a port which changes the driver while the request is
; built stops it. The scripted ports load from test_local_server_models_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Probe Admission =======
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
; ======= 2/ Changes While Building =======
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
