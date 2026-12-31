; tests/unit/diagnostics/ui/healthcheck/test_probe_transport.ahk

; ==============================================================================
; MODULE: Probe Transport
; DESCRIPTION:
; One HTTP probe from send to poll over a recording request: budget split,
; headers, refusals and cancellation.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCPT_Request(Log, SendResult := true) {
	return {
		SetManagedRouting: (This, Settings, Current) => Log.Push(Current.Call() ? "route" : "retired route"),
		SetDeadline: (This, Started, Timeout) => Log.Push("deadline " . Timeout),
		Open: (This, Method, Url, Async) => Log.Push("open " . Method . " " . Url),
		SetRequestHeader: (This, Name, Value) => Log.Push("header " . Name . "=" . Value),
		SetTimeouts: (This, A, B, C, D) => Log.Push("timeouts " . A . " " . B . " " . C . " " . D),
		Send: (This) => (Log.Push("send"), SendResult),
		Abort: (This) => (Log.Push("abort"), true)
	}
}

; Sends one probe on a current run; returns the log and the published answers.
_HCPT_Send(SendResult := true, Cancelled := false, Current := true) {
	global _HC_ProbeRun
	Saved := _HC_ProbeRun
	Log := [], Published := []
	Run := { Epoch: 1, Cancelled: Cancelled, Requests: [],
		Publish: (Epoch, Id, Result, Sections) => Published.Push(Result) }
	try {
		_HC_ProbeRun := Current ? Run : 0
		Port := Map("create_http", () => _HCPT_Request(Log, SendResult),
			"arm_poll", (R, Id, Request, Interpret, Started, Timeout) => Log.Push("arm " . Timeout))
		_HC_ProbeSend(Run, "probe", "http://x", Map("A", "b"), 9, (*) => 0, A_TickCount, Port)
	} finally {
		_HC_ProbeRun := Saved
	}
	return Map("log", _HC_Join(Log, "|"), "published", Published, "requests", Run.Requests.Length)
}

_HCPT_Flow() {
	Sent := _HCPT_Send()
	AssertEqual("route|deadline 9|open GET http://x|header A=b|timeouts 4 0 0 5|send|arm 9", Sent["log"])
	AssertEqual(1, Sent["requests"])
	AssertEqual(0, Sent["published"].Length)
	Refused := _HCPT_Send(false)
	AssertContains(Refused["log"], "send|abort")
	AssertFalse(InStr(Refused["log"], "arm"))
	AssertEqual("error", Refused["published"][1]["state"])
	AssertEqual("managed probe refused", Refused["published"][1]["detail"])
	Cancelled := _HCPT_Send(true, true)
	AssertEqual("", Cancelled["log"])
	AssertEqual(0, Cancelled["requests"])
	Retired := _HCPT_Send(true, false, false)
	AssertContains(Retired["log"], "retired route|", "the route is told whether its run is the live one")
	AssertContains(Retired["log"], "timeouts 4 0 0 5|abort")
	AssertFalse(InStr(Retired["log"], "send"), "a retired run sends nothing")
	AssertEqual(0, Retired["published"].Length)
}
Test("diagnostics probes: a request is configured, sent and polled once (healthcheck-probe-send)", _HCPT_Flow)

_HCPT_Current() {
	global _HC_ProbeRun
	Saved := _HC_ProbeRun
	try {
		Run := { Cancelled: false }
		_HC_ProbeRun := Run
		AssertTrue(_HC_ManagedRunCurrent(Run))
		AssertFalse(_HC_ManagedRunCurrent({ Cancelled: false }))
		AssertFalse(_HC_ManagedRunCurrent(0))
		Run.Cancelled := true
		AssertFalse(_HC_ManagedRunCurrent(Run))
		_HC_ProbeRun := 0
		AssertFalse(_HC_ManagedRunCurrent(Run))
	} finally {
		_HC_ProbeRun := Saved
	}
}
Test("diagnostics probes: only the live run may dispatch (healthcheck-probe-current)", _HCPT_Current)

_HCPT_Cancel() {
	global _HC_ProbeRun
	Saved := _HC_ProbeRun
	Aborted := []
	Run := { Cancelled: false, Requests: [{ Abort: (*) => (Aborted.Push(1), true) },
		{ Abort: (*) => (Aborted.Push(2), false) }] }
	try {
		_HC_ProbeRun := Run
		AssertFalse(HealthCheck_CancelProbes(() => false))
		AssertEqual(0, Aborted.Length)
		AssertFalse(Run.Cancelled)
		AssertThrows(() => HealthCheck_CancelProbes(3))
		Calls := [true, false]
		AssertFalse(HealthCheck_CancelProbes(() => Calls.RemoveAt(1)), "ownership lost before the retirement")
		AssertFalse(Run.Cancelled)
		AssertTrue(HealthCheck_CancelProbes(() => true))
		AssertTrue(Run.Cancelled)
		AssertEqual("12", _HC_Join(Aborted, ""), "every child is stopped")
		AssertEqual(0, _HC_ProbeRun)
		AssertTrue(HealthCheck_CancelProbes())
		AssertThrows(() => HealthCheck_StartProbes(1, Map(), (*) => 0, true, 0, 3))
		AssertFalse(HealthCheck_StartProbes(1, Map(), (*) => 0, true, 0, () => false))
	} finally {
		_HC_ProbeRun := Saved
	}
}
Test("diagnostics probes: cancellation stops every child of its own run (healthcheck-probe-cancel)", _HCPT_Cancel)
