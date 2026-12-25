; tests/unit/diagnostics/ui/healthcheck/test_probe_lifecycle_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics And Network Check Polling Behaviour Tests (Windows)
; DESCRIPTION:
; The probes of the diagnostics window and the native bindings of the network
; check, driven with in-memory requests: who may start or cancel a run, when a
; silent request is given up, what an answer publishes and which outcome a
; finished request reports. Nothing leaves this machine.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_PLB_Run(Published) {
	return { Epoch: 7, Cancelled: false, Requests: [],
		Publish: (Epoch, Id, Result, Sections) => Published.Push(Map("epoch", Epoch, "id", Id, "result", Result,
			"sections", Sections)) }
}

_PLB_Request(Done, Status := 200, Text := "", Aborts := 0) {
	Request := {Status: Status, ResponseText: Text}
	Request.DefineProp("WaitForResponse", { Call: (Self, Timeout) => Done })
	Request.DefineProp("Abort", { Call: (Self) => (IsObject(Aborts) ? Aborts.Push(1) : 0, 1) })
	return Request
}

; Saves and restores the published run around Body.
_PLB_Isolated(Body) {
	global _HC_ProbeRun
	Saved := IsSet(_HC_ProbeRun) ? _HC_ProbeRun : 0
	try Body.Call()
	finally _HC_ProbeRun := Saved
}





; ================================
; ================================
; ======= 2/ Run Ownership =======
; ================================
; ================================

_PLB_Owners() {
	_PLB_Isolated(_PLB_OwnersBody)
}
_PLB_OwnersBody() {
	global _HC_ProbeRun
	Aborts := []
	Run := _PLB_Run([])
	Run.Requests := [_PLB_Request(false, 0, "", Aborts), _PLB_Request(false, 0, "", Aborts)]
	_HC_ProbeRun := Run
	AssertThrows(() => HealthCheck_CancelProbes("nope"))
	AssertThrows(() => HealthCheck_StartProbes(1, Map(), (*) => 0, true, 0, "nope"))
	AssertFalse(HealthCheck_CancelProbes(() => false), "a page that lost ownership cancels nothing")
	AssertTrue(_HC_ProbeRun == Run && !Run.Cancelled)
	AssertFalse(HealthCheck_StartProbes(1, Map(), (*) => 0, true, 0, () => false), "nor may it start")
	AssertTrue(_HC_ProbeRun == Run)
	AssertTrue(_HC_ManagedRunCurrent(Run))
	AssertFalse(_HC_ManagedRunCurrent(_PLB_Run([])), "another run is not current")
	AssertTrue(HealthCheck_CancelProbes(() => true))
	AssertTrue(Run.Cancelled)
	AssertEqual(2, Aborts.Length, "every child of the run is stopped")
	AssertEqual(0, _HC_ProbeRun)
	AssertFalse(_HC_ManagedRunCurrent(Run), "a cancelled run is never current")
	AssertTrue(HealthCheck_CancelProbes(), "cancelling nothing succeeds")
	AssertEqual(2, Aborts.Length)
}
Test("diagnostics probes: only the owning page starts or cancels, and cancel stops every child (healthcheck-probe-owner)",
	_PLB_Owners)

_PLB_Finish() {
	Published := []
	Run := _PLB_Run(Published)
	_HC_ProbeFinish(Run, "github_api", 1000, Map("state", "ok"), Map("network", Map()), 1250)
	AssertEqual(250, Published[1]["result"]["ms"])
	AssertEqual(7, Published[1]["epoch"])
	AssertEqual("github_api", Published[1]["id"])
	AssertTrue(Published[1]["sections"].Has("network"))
	_HC_ProbeFinish(Run, "x", 1000, Map("state", "ok"), 0, 1000)
	AssertEqual(0, Published[2]["sections"].Count, "no sections publish as an empty map")
	Run.Cancelled := true
	_HC_ProbeFinish(Run, "x", 1000, Map("state", "ok"), 0, 1000)
	AssertEqual(2, Published.Length, "a cancelled run is never answered")
}
Test("diagnostics probes: one answer is published with its duration and dropped once cancelled (healthcheck-probe-finish)",
	_PLB_Finish)

_PLB_Poll() {
	Published := [], Armed := [], Aborts := []
	Run := _PLB_Run(Published)
	Arm := (Args*) => Armed.Push(Args[2])
	Interpret := (Status, Body) => Map("result", Map("state", "ok", "seen", Status . ":" . Body),
		"sections", Map("s", 1))
	_HC_ProbePoll(Run, "p", _PLB_Request(true, 201, "body"), Interpret, 1000, 500, 1100, Arm)
	AssertEqual("201:body", Published[1]["result"]["seen"])
	AssertEqual(1, Published[1]["sections"]["s"])
	AssertEqual(0, Armed.Length)
	_HC_ProbePoll(Run, "p", _PLB_Request(false, 0, "", Aborts), Interpret, 1000, 500, 2500, Arm)
	AssertEqual(1, Armed.Length, "at its budget plus one second the child may still report")
	AssertEqual(1, Published.Length)
	_HC_ProbePoll(Run, "p", _PLB_Request(false, 0, "", Aborts), Interpret, 1000, 500, 2501, Arm)
	AssertEqual(1, Armed.Length)
	AssertEqual(1, Aborts.Length, "a silent child is stopped")
	AssertEqual("timeout", Published[2]["result"]["state"])
	Run.Cancelled := true
	_HC_ProbePoll(Run, "p", _PLB_Request(true), Interpret, 1000, 500, 1100, Arm)
	AssertEqual(2, Published.Length)
	AssertEqual(1, Armed.Length, "a cancelled run stops polling")
}
Test("diagnostics probes: a poll publishes, waits or gives up at its bound (healthcheck-probe-poll)", _PLB_Poll)





; ==========================
; ==========================
; ======= 3/ Answers =======
; ==========================
; ==========================

_PLB_Answers() {
	AssertEqual("HTTP 1", _HC_HttpFailure(1)["detail"])
	AssertEqual("no HTTP response (network, proxy or timeout)", _HC_HttpFailure(0)["detail"])
	AssertEqual("error", _HC_HttpFailure(500)["state"])
	for Status in [199, 300, 404]
		AssertEqual("error", _HC_AiAnswer(Status, '{"version":"1"}')["result"]["state"], String(Status))
	Ok := _HC_AiAnswer(200, '{"version":"0.5.1"}')
	AssertEqual("ok", Ok["result"]["state"])
	AssertEqual("ollama 0.5.1", Ok["sections"]["ai"]["ai_health"])
	AssertEqual("HTTP 299", _HC_AiAnswer(299, "not json")["sections"]["ai"]["ai_health"])

	AssertEqual("PAC download: HTTP 404", _HC_PacAnswer(404, "x")["result"]["detail"])
	AssertEqual("PAC download failed", _HC_PacAnswer(0, "")["result"]["detail"])
	AssertEqual("PAC is empty", _HC_PacAnswer(200, "")["result"]["detail"])
	AssertEqual("PAC does not define FindProxyForURL", _HC_PacAnswer(200, "findproxyforurl")["result"]["detail"])
	Body := "function FindProxyForURL(){}"
	AssertEqual("HTTP 200, " . StrLen(Body) . " characters, FindProxyForURL found",
		_HC_PacAnswer(200, Body)["sections"]["network"]["proxy_pac"])
}
Test("diagnostics probes: each HTTP answer is judged by its status and body (healthcheck-probe-answers)", _PLB_Answers)

_PLB_PacInterpret() {
	Interpret := (Status, Body) => _HC_PacAnswer(Status, Body)
	Source := Map("body", "function FindProxyForURL(){}", "raw_bytes", 40, "normalized_bytes", 28, "encoding", "UTF-16LE")
	Request := {_HC_PacSource: Source, Completed: true, Aborted: false}
	Answer := _HC_PacInterpret(Request, Interpret, 200, "ignored")
	AssertEqual("HTTP 200, 40 source bytes, UTF-16LE, 28 UTF-8 bytes, FindProxyForURL found",
		Answer["sections"]["network"]["proxy_pac"], "the admitted bytes are judged, not the response text")
	for Scenario in [{_HC_PacSource: Source, Completed: false, Aborted: false},
			{_HC_PacSource: Source, Completed: true, Aborted: true},
			{_HC_PacSource: 0, Completed: true, Aborted: false}]
		AssertEqual("PAC source bytes were not admitted",
			_HC_PacInterpret(Scenario, Interpret, 200, "function FindProxyForURL(){}")["result"]["detail"])
	Request._HC_PacSource := Map("error", "PAC encoding is invalid")
	AssertEqual("PAC encoding is invalid", _HC_PacInterpret(Request, Interpret, 200, "x")["result"]["detail"])
	AssertEqual("PAC download: HTTP 500", _HC_PacInterpret(Request, Interpret, 500, "x")["result"]["detail"])
	AssertThrows(() => _HC_PacBindRequest({}, Interpret), "only the managed request can be bound")
}
Test("diagnostics probes: a PAC is judged only from admitted source bytes (healthcheck-probe-pac)", _PLB_PacInterpret)

_PLB_PacFile() {
	Root := A_Temp . "\lw_plb_pac_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Root)
	try {
		Path := Root . "\p.pac"
		FileAppend("abc", Path, "UTF-8-RAW")
		AssertEqual("abc", _HC_PacReadSource(Path)["body"])
		Large := Buffer(NetworkCheck_PacMaxBytes() + 1, 0x20)
		Handle := FileOpen(Path, "w", "UTF-8-RAW")
		Handle.RawWrite(Large)
		Handle.Close()
		AssertEqual("PAC is over the " . NetworkCheck_PacMaxBytes() . " byte limit", _HC_PacReadSource(Path)["error"])
	} finally DirDelete(Root, true)
}
Test("diagnostics probes: a PAC file over the policy limit is not read (healthcheck-probe-pac-file)", _PLB_PacFile)

_PLB_CpuShares() {
	Before := Map("idle", 100, "kernel", 200, "user", 100, "process", 10)
	Shares := HealthCheck_CpuShares(Before, Map("idle", 150, "kernel", 300, "user", 200, "process", 30))
	AssertEqual(75.0, Shares["system"])
	AssertEqual(10.0, Shares["process"])
	Third := HealthCheck_CpuShares(Before, Map("idle", 300, "kernel", 500, "user", 100, "process", 110))
	AssertEqual(33.3, Third["system"], "to a tenth")
	AssertEqual(33.3, Third["process"])
	AssertThrows(() => HealthCheck_CpuShares(Before, Before), "no elapsed time has no share")
}
Test("diagnostics probes: processor shares are percentages of the whole machine (healthcheck-probe-cpu)",
	_PLB_CpuShares)





; ================================
; ================================
; ======= 4/ Network Check =======
; ================================
; ================================

_PLB_RouteValue(RouteFn) {
	Report := _TNC_Run(_TNC_Deps(Map("route", RouteFn, "settings", () => Map("kinds", "none", "pac_url", ""))))
	Step := _TNC_ByIdentity(Report)["route_lookup"]
	return Step["state"] . ":" . Step["value"]
}

_PLB_Answering(Route) {
	return (Url, Callback) => (Callback.Call(Route), true)
}

_PLB_Routes() {
	for Scenario in [[Map("ok", true, "source", "system_direct"), "pass:selected_direct"],
			[Map("ok", true, "source", "system_static"), "pass:selected_proxy"],
			[Map("ok", true, "source", "environment"), "pass:selected_environment"],
			[Map("ok", true, "source", "loopback"), "pass:selected_direct"],
			[Map("ok", true, "source", "override", "proxy", ""), "pass:selected_direct"],
			[Map("ok", true, "source", "override", "proxy", "p:1"), "pass:selected_proxy"],
			[Map("ok", true, "source", "other"), "pass:selected"],
			[Map("ok", false, "source", "override_refused"), "fail:override_refused"]]
		AssertEqual(Scenario[2], _PLB_RouteValue(_PLB_Answering(Scenario[1])), Scenario[2])
	AssertEqual("fail:native_refused", _PLB_RouteValue((Url, Callback) => false), "a lookup that did not start")
	AssertEqual("fail:native_refused", _PLB_RouteValue(_TNC_Raise), "a lookup that raised")
	AssertEqual("pass:selected_direct", _PLB_RouteValue((Url, Callback) => (
		Callback.Call(Map("ok", true, "source", "system_direct")),
		Callback.Call(Map("ok", false, "source", "native_refused")), true)), "the first answer wins")
}
Test("NetworkCheck: the route source is reported as a closed token (network-check-route)", _PLB_Routes)

_PLB_RequestOutcome(Request, Started) {
	Seen := []
	State := { Poll: 0 }
	_NetworkCheck_PollRequest(Request, Started, (Result) => Seen.Push(Result), State)
	AssertEqual(1, Seen.Length)
	return Seen[1]
}

_PLB_PollRequest() {
	Result := _PLB_RequestOutcome({Completed: true, Aborted: false, Status: 100, NativeReceipt: 0}, A_TickCount)
	AssertTrue(Result["ok"])
	AssertEqual(100, Result["status"])
	AssertEqual("", Result["stage"])
	AssertFalse(Result["timed_out"])
	AssertFalse(_PLB_RequestOutcome({Completed: true, Aborted: false, Status: 99, NativeReceipt: 0}, A_TickCount)["ok"])
	Result := _PLB_RequestOutcome({Completed: true, Aborted: true, Status: 200, NativeReceipt: 0}, A_TickCount)
	AssertFalse(Result["ok"])
	AssertTrue(Result["timed_out"])
	Result := _PLB_RequestOutcome({Completed: true, Aborted: false, Status: 0,
		NativeReceipt: Map("stage", "tls", "tls_status", "bad")}, A_TickCount)
	AssertEqual("tls", Result["stage"])
	AssertEqual("bad", Result["tls_status"])
	Result := _PLB_RequestOutcome({Completed: false, Aborted: false, Status: 200, NativeReceipt: 0},
		A_TickCount - NETWORK_CHECK_REQUEST_TIMEOUT_MS - 2000)
	AssertFalse(Result["ok"], "a request that never reported is not a success")
	AssertFalse(Result["timed_out"])
}
Test("NetworkCheck: a finished request reports its status, stage and abort (network-check-request)",
	_PLB_PollRequest)

_PLB_Waits() {
	Seen := [], Polls := []
	State := { Poll: () => Polls.Push(1) }
	Request := {Completed: false, Aborted: false, Status: 0, NativeReceipt: 0}
	_NetworkCheck_PollRequest(Request, A_TickCount, (Result) => Seen.Push(Result), State)
	Pending := {Poll: () => Polls.Push(2)}
	_NetworkCheck_PollPac(_PLB_Request(false), A_TickCount + 60000, (Args*) => Seen.Push(Args), Pending)
	Sleep(NETWORK_CHECK_POLL_MS * 4)
	AssertEqual(0, Seen.Length, "nothing is answered while the request runs")
	AssertEqual(2, Polls.Length, "each poll arms exactly its next one")
}
Test("NetworkCheck: a running request is polled again, not answered (network-check-wait)", _PLB_Waits)

class _PLB_Body {
	__New(Size) {
		this.Size := Size
	}
	MaxIndex() => this.Size - 1
	__Item[Index] => Mod(65 + Index, 256)
}

_PLB_PacOutcome(Whr, Deadline := 0) {
	Seen := []
	State := { Poll: 1 }
	_NetworkCheck_PollPac(Whr, Deadline, (Status, Bytes) => Seen.Push([Status, Bytes]), State)
	AssertEqual(1, Seen.Length)
	AssertEqual(0, State.Poll)
	return Seen[1]
}

_PLB_PollPac() {
	Whr := _PLB_Request(true, 203)
	Whr.ResponseBody := _PLB_Body(3)
	Answer := _PLB_PacOutcome(Whr)
	AssertEqual(203, Answer[1])
	AssertEqual(3, Answer[2].Size)
	AssertEqual("ABC", StrGet(Answer[2], 3, "UTF-8"))
	Maximum := NetworkCheck_PacMaxBytes()
	Whr.ResponseBody := _PLB_Body(Maximum + 50)
	AssertEqual(Maximum + 1, _PLB_PacOutcome(Whr)[2].Size, "an oversized body keeps just enough to be refused")
	Aborts := []
	Answer := _PLB_PacOutcome(_PLB_Request(false, 0, "", Aborts), A_TickCount - 1)
	AssertEqual(0, Answer[1])
	AssertEqual("", Answer[2])
	AssertEqual(1, Aborts.Length, "a late download is aborted")
	Broken := _PLB_Request(true, 200)
	Answer := _PLB_PacOutcome(Broken)
	AssertEqual(0, Answer[1], "a response without a body is a failure")
	AssertEqual("", Answer[2])
}
Test("NetworkCheck: the PAC download answers once with its bytes or a failure (network-check-pac)", _PLB_PollPac)

_PLB_PacSendRefused() {
	Seen := []
	Request := {}
	Request.DefineProp("SetProxy", { Call: (Self, *) => 0 })
	Request.DefineProp("SetTimeouts", { Call: (Self, *) => 0 })
	Request.DefineProp("Open", { Call: (Self, *) => 0 })
	Request.DefineProp("Send", { Call: _TNC_Raise })
	_NetworkCheck_FetchPac("https://pac.invalid/x.pac", (Status, Bytes) => Seen.Push([Status, Bytes]), () => Request)
	AssertEqual(1, Seen.Length)
	AssertEqual(0, Seen[1][1])
	AssertEqual("", Seen[1][2])
}
Test("NetworkCheck: a PAC request that cannot be sent answers failed at once (network-check-pac-refused)",
	_PLB_PacSendRefused)

_PLB_Override() {
	global _ProxyOverridePublished
	Saved := _ProxyOverridePublished
	NoEnv := (Name) => ""
	Config := Map("auto_detect", true, "pac_url", "", "proxy", "")
	try {
		_ProxyOverridePublished := ""
		AssertFalse(NetworkCheck_OverrideRoutes())
		AssertEqual("discovery", NetworkCheck_ProxyKinds(Config, NoEnv))
		_ProxyOverridePublished := "::not a proxy override::"
		AssertTrue(NetworkCheck_OverrideRoutes(), "a refused override still decides the route")
		AssertEqual("override+discovery", NetworkCheck_ProxyKinds(Config, NoEnv))
		AssertEqual("override+env+discovery", NetworkCheck_ProxyKinds(Config,
			(Name) => Name == "all_proxy" ? "x" : ""))
	} finally _ProxyOverridePublished := Saved
}
Test("NetworkCheck: a chosen or refused override is named first (network-check-override)", _PLB_Override)
