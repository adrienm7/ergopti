; tests/unit/diagnostics/ui/healthcheck/core/test_probe_edges.ahk

; ==============================================================================
; MODULE: Diagnostics Probe Edge Tests
; DESCRIPTION:
; A probe that is canceled, refused or loses its page halfway: what it publishes,
; what the log says of it, and the proxy script read from a file that changes.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

_HPRE_Child() {
	Key := "read HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings AutoConfigURL"
	PlatformChildExpect("probes.ahk", "script", Key, "<http://pac/x.pac>", Key, "<>")
	PlatformChildExpect("probes.ahk", "counters", "_HC_CpuTimes GetSystemTimes 5", "_HC_CpuTimes GetProcessTimes 5")
}
Test("probes: the proxy script and the counters are asked of Windows (probes-native)", _HPRE_Child)

; Runs Body(Run, Published) with a current run and its answers recorded.
_HPRE_Run(Body) {
	_LEX_Isolated(_PLB_Isolated.Bind(_HPRE_RunBody.Bind(Body)))
}
_HPRE_RunBody(Body) {
	global _HC_ProbeRun
	Published := []
	_HC_ProbeRun := _PLB_Run(Published)
	Body.Call(_HC_ProbeRun, Published)
}
_HPRE_Double(Stubs, Body) {
	if !Stubs.Length
		return Body.Call()
	Rest := Stubs.Clone(), First := Rest.RemoveAt(1)
	return _LXO_With(First[1], (Self, Args*) => First[2].Call(Args*), _HPRE_Double.Bind(Rest, Body))
}





; ===========================
; ===========================
; ======= 1/ Starting =======
; ===========================
; ===========================

_HPRE_Start(Run, Published) {
	Asked := []
	Note(Name, Args*) => Asked.Push([Name, Args*])
	Schema := HealthCheck_Config()["schema"]
	Stubs := [[_HC_ProbeConfiguration, Note.Bind("configuration")], [_HC_ProbeHttp, Note.Bind("http")],
		[_HC_ProbePac, Note.Bind("pac")], [_HC_ProbeAi, Note.Bind("ai")], [_HC_ProbeCpu, Note.Bind("cpu")]]
	Start(CurrentFn := 0) => _HPRE_Double(Stubs, HealthCheck_StartProbes.Bind(9, Schema, (*) => 0, false, 0, CurrentFn))
	AssertEqual(true, Start())
	Names := ""
	for Row in Asked
		Names .= Row[1] . " "
	AssertEqual("configuration http pac ai cpu ", Names)
	Headers := Asked[2][5]
	AssertEqual("application/vnd.github+json", Headers["Accept"])
	AssertEqual(HC_PROBE_USER_AGENT, Headers["User-Agent"])
	AssertTrue(RegExMatch(HC_PROBE_USER_AGENT, "^\w+-Diagnostics$") > 0)
	AssertEqual(100, HC_PROBE_POLL_MS)
	AssertEqual("The diagnostics probe owner must be callable or zero.", _LXO_Message(Start.Bind(5)))
	Asked.Length := 0
	Calls := 0
	AssertEqual(false, Start(() => (Calls += 1) < 4), "a page lost while the last run was canceled")
	AssertEqual(4, Calls)
	AssertEqual(0, Asked.Length, "starts nothing")
}
Test("probes: a run starts each probe once, for the page that asked (probes-start)", _HPRE_Run.Bind(_HPRE_Start))

_HPRE_Stop(Run, Published) {
	global _HC_ProbeRun
	Refusing := false
	Request := { Abort: (*) => !Refusing }
	Said := "A diagnostics probe child refused to stop; its cleanup is retained."
	Run.Requests := [Request]
	HealthCheck_CancelProbes()
	AssertFalse(InStr(_ENR_Logged(), Said))
	Refusing := true, _HC_ProbeRun := Run
	HealthCheck_CancelProbes()
	AssertContains(_ENR_Logged(), Said)
}
Test("probes: only a child that stays is logged (probes-stop)", _HPRE_Run.Bind(_HPRE_Stop))





; ==========================
; ==========================
; ======= 2/ Sending =======
; ==========================
; ==========================

_HPRE_Send(Run, Published) {
	Asked := []
	_LXO_With(_HC_ProbeSend, (Self, Args*) => Asked.Push(Args),
		_HC_ProbeHttp.Bind(Run, "p", "http://x", Map(), 9, "interpret"))
	AssertEqual("p", Asked[1][2])
	AssertEqual("http://x", Asked[1][3])
	AssertEqual("interpret", Asked[1][6])
	AssertContains(_ENR_Logged(), "Probe 'p' started (timeout 9 ms)…")
	Port := Map("create_http", _CWRU_Throw.Bind("no request"))
	_HC_ProbeSend(Run, "p", "http://x", Map(), 9, 0, A_TickCount, Port)
	AssertEqual("managed probe refused", Published[1]["result"]["detail"], "a request that was never made has nothing to stop")
	Log := [], Bound := []
	Port := Map("create_http", () => _HCPT_Request(Log), "arm_poll", (Args*) => Bound.Push(Args[4]))
	for Id in ["proxy_pac", "github_api"]
		_LXO_With(_HC_PacBindRequest, (Self, Request, Interpret) => "bound " . Interpret,
			_HC_ProbeSend.Bind(Run, Id, "http://x", Map(), 9, "own", A_TickCount, Port))
	AssertEqual("bound own|own|", _CWL_Join(Bound), "only the proxy script is judged by its bytes")
}
Test("probes: a request that cannot be made is an answer (probes-send)", _HPRE_Run.Bind(_HPRE_Send))

_HPRE_Poll(Run, Published) {
	Polls := []
	Body() {
		_HC_ProbeArmPoll(Run, "p", "request", "interpret", 1, 2)
		AssertTrue(_CRWT_WaitUntil(() => Polls.Length > 0))
		Sleep(HC_PROBE_POLL_MS * 2) ; host-bound: a second run could only be seen over a window
	}
	_LXO_With(_HC_ProbePoll, (Self, Args*) => Polls.Push(Args), Body)
	AssertEqual(1, Polls.Length, "each arming polls once")
	AssertEqual("p", Polls[1][2])
	Armed := []
	Waiting := _PLB_Request(false)
	_LXO_With(_HC_ProbeArmPoll, (Self, Args*) => Armed.Push(Args),
		_HC_ProbePoll.Bind(Run, "p", Waiting, 0, 1000, 500, 1100))
	AssertEqual(1, Armed.Length, "a request still running is looked at again")
	Refusing := _PLB_Request(false)
	Refusing.DefineProp("Abort", { Call: (*) => false })
	Said := "The timed-out probe 'p' refused to stop; its cleanup is retained."
	_HC_ProbePoll(Run, "p", Waiting, 0, 1000, 500, 9000)
	AssertFalse(InStr(_ENR_Logged(), Said))
	_HC_ProbePoll(Run, "p", Refusing, 0, 1000, 500, 9000)
	AssertContains(_ENR_Logged(), Said)
	Run.Cancelled := true
	_HC_ProbePoll(Run, "p", Waiting, 0, 1000, 500, 1100)
	AssertTrue(RegExMatch(_ENR_Logged(), "Probe 'p' answered: \w+ \(100 ms\)\.") > 0, "a canceled probe still ends in the log")
}
Test("probes: a poll arms the next one or says why it stops (probes-poll)", _HPRE_Run.Bind(_HPRE_Poll))

_HPRE_Failure(Run, Published) {
	Answer(State, Key) {
		Interpret := (*) => Map("result", Map("state", State, "detail", "own"))
		_HPRE_Double([[ManagedNetworkFailureWindows_FromTransport, (*) => "report"],
			[ManagedNetworkFailureWindows_MessageKey, (*) => Key]],
			_HC_ProbePoll.Bind(Run, "p", _PLB_Request(true), Interpret, 1000, 500, 1100))
		return Published[Published.Length]["result"]
	}
	AssertEqual("own", Answer("error", "")["detail"], "a failure the network cannot explain keeps its own words")
	Explained := Answer("error", "common.ok")
	AssertEqual(t("common.ok"), Explained["detail"])
	AssertEqual("report", Explained["network_report"])
	AssertEqual("own", Answer("ok", "common.ok")["detail"], "a success is not explained")
}
Test("probes: a failed request is explained when the network can (probes-failure)", _HPRE_Run.Bind(_HPRE_Failure))





; ===================================
; ===================================
; ======= 3/ The Proxy Script =======
; ===================================
; ===================================

_HPRE_Pac(Run, Published) {
	_LXO_With(_HC_PacUrl, (*) => "", _HC_ProbePac.Bind(Run, Map("timeout_ms", 9)))
	AssertEqual("proxy_pac", Published[1]["id"])
	AssertContains(_ENR_Logged(), "Probe 'proxy_pac' started (no PAC configured)…")
	Asked := []
	_HPRE_Double([[_HC_PacUrl, (*) => "http://x"], [_HC_ProbeHttp, (Args*) => Asked.Push(Args)]],
		_HC_ProbePac.Bind(Run, Map("timeout_ms", 9)))
	AssertEqual(HC_PROBE_USER_AGENT, Asked[1][4]["User-Agent"])
	AssertEqual("PAC download: HTTP 1", _HC_PacAnswer(1, "")["result"]["detail"])
	_HC_GithubAnswer(200, "not json")
	AssertContains(_ENR_Logged(), "GitHub's rate limit answer could not be read: ")
}
Test("probes: no proxy script is an answer of its own (probes-pac)", _HPRE_Run.Bind(_HPRE_Pac))

_HPRE_PacOwner() {
	Taken := "The PAC request completion already has another owner."
	Request := CurlAsyncRequest()
	_HC_PacBindRequest(Request, 0)
	AssertTrue(Request.HasOwnProp("_OnManagedDone"), "its end is watched")
	AssertEqual(Taken, _LXO_Message(_HC_PacBindRequest.Bind(Request, 0)))
	Owned := CurlAsyncRequest()
	Owned.DefineProp("_OnManagedDone", { Call: (*) => 0 })
	AssertEqual(Taken, _LXO_Message(_HC_PacBindRequest.Bind(Owned, 0)))
	Marked := CurlAsyncRequest()
	Marked._HC_PacSource := 0
	AssertEqual(Taken, _LXO_Message(_HC_PacBindRequest.Bind(Marked, 0)))
	AssertEqual(Taken, _LXO_Message(_HC_PacBindRequest.Bind({}, 0)))
}
Test("probes: a proxy script request has one owner (probes-pac-owner)", _HPRE_PacOwner)

_HPRE_PacDone() {
	Finish(Read) {
		Request := { Completed: false, Aborted: false, ManagedTransport: true, OutputPath: "", BodyPath: "x", _HC_PacSource: 0 }
		_HPRE_Double([[CurlAsyncRequest.Prototype._OnManagedDone, (*) => 0], [_HC_PacReadSource, Read.Bind(Request)]],
			_HC_PacManagedDone.Bind(Request, 0, "", ""))
		return Request._HC_PacSource
	}
	AssertEqual("source", Finish((*) => "source"))
	AssertEqual("PAC source bytes could not be read", Finish(_CWRU_Throw.Bind("gone"))["error"])
	AssertEqual(0, Finish((Request, *) => (Request.Aborted := true, "source")), "a request stopped meanwhile")
	AssertEqual(0, Finish((Request, *) => (Request.Completed := true, "source")), "or ended meanwhile keeps nothing")
}
Test("probes: a proxy script is kept only while its request runs (probes-pac-done)", _HPRE_PacDone)

_HPRE_PacJudged() {
	Request := { _HC_PacSource: Map("body", "nothing", "raw_bytes", 7, "normalized_bytes", 7, "encoding", "UTF-8"),
		Completed: true, Aborted: false }
	AssertEqual("PAC does not define FindProxyForURL",
		_HC_PacInterpret(Request, _HC_PacAnswer, 200, "x")["result"]["detail"])
	Path := A_Temp . "\probe-pac-" . A_TickCount . "-" . Random(1000, 9999)
	try {
		Reads := []
		Read(Size) => _LXO_With(FSReadBytesStrict, (Self, From) => (Reads.Push(From), Buffer(Size, 65)),
			_HC_PacReadSource.Bind(Path))
		FileAppend("abc", Path, "UTF-8-RAW")
		AssertEqual("PAC source changed during validation", Read(2)["error"])
		AssertEqual("AAA", Read(3)["body"])
		FileAppend(Format("{:" . NetworkCheck_PacMaxBytes() . "}", "x"), Path, "UTF-8-RAW")
		AssertContains(Read(3)["error"], "PAC is over the ")
		AssertEqual(2, Reads.Length, "a file over the limit is not read")
	} finally FileDelete(Path)
	Bytes(Values*) {
		Raw := Buffer(Values.Length)
		for Index, Value in Values
			NumPut("UChar", Value, Raw, Index - 1)
		return _HC_PacDecodeSource(Raw, 100)["error"]
	}
	for Marks in [[0xFF, 0x41, 0x41, 0], [0x41, 0xFE, 0x41, 0], [0xFE, 0x41, 0, 0x41], [0x41, 0xFF, 0, 0x41]]
		AssertEqual("PAC encoding is invalid", Bytes(Marks*), "half a byte order mark " . A_Index)
}
Test("probes: a proxy script that changed or is too large is refused (probes-pac-judged)", _HPRE_PacJudged)





; ===============================
; ===============================
; ======= 4/ Local Probes =======
; ===============================
; ===============================

_HPRE_Ai(Run, Published) {
	Config := Map("paths", Map("ollama", "/v"), "timeout_ms", 9)
	Ask(Owner) => _HPRE_Double([[_HealthCheck_LlmOwner, (*) => Owner], [_HC_ProbeHttp, (*) => 0]],
		_HC_ProbeAi.Bind(Run, Config))
	Ask(0)
	AssertContains(_ENR_Logged(), "Probe 'ai_health' started…")
	AssertFalse(InStr(_ENR_Logged(), "handed to its HTTP request"))
	Ask(Map("enabled", true, "backend", "other"))
	Ask(Map("enabled", true, "backend", "ollama"))
	AssertContains(_ENR_Logged(), "Probe 'ai_health' handed to its HTTP request.")
	AssertEqual(2, Published.Length)
	for Index, State in ["disabled", "unsupported"] {
		AssertEqual("ai_health", Published[Index]["id"])
		AssertEqual(State, Published[Index]["result"]["state"])
	}
}
Test("probes: an AI server that cannot be asked is named (probes-ai)", _HPRE_Run.Bind(_HPRE_Ai))

_HPRE_Local(Run, Published) {
	_LXO_With(_HC_CpuTimes, _CWRU_Throw.Bind("no counter"), _HC_ProbeCpu.Bind(Run, Map("sample_ms", 7)))
	AssertContains(_ENR_Logged(), "Probe 'cpu_load' started (sampling 7 ms)…")
	_LXO_With(HealthCheck_ConfigurationProbe, _CWRU_Throw.Bind("no file"),
		_HC_ProbeConfigurationRun.Bind(Run, A_TickCount, 0))
	AssertContains(_ENR_Logged(), "The configuration probe failed: no file")
	AssertEqual("configuration", Published[2]["id"])
	AssertEqual("error", Published[2]["result"]["state"])
	Run.Cancelled := true
	Read := []
	Note := (*) => (Read.Push(1), Map())
	_HPRE_Double([[_HC_CpuTimes, Note], [HealthCheck_ConfigurationProbe, Note]], () => (
		_HC_ProbeCpuSample(Run, Map(), A_TickCount), _HC_ProbeConfigurationRun(Run, A_TickCount, 0)))
	AssertEqual(0, Read.Length, "a canceled run reads nothing more")
	for Id in ["cpu_load", "configuration"]
		AssertTrue(RegExMatch(_ENR_Logged(), "Probe '" . Id . "' answered: cancel\w+ \(") > 0, Id)
}
Test("probes: a local probe that fails or is canceled ends in the log (probes-local)", _HPRE_Run.Bind(_HPRE_Local))

_HPRE_Shares() {
	Before := Map("idle", 0, "kernel", 0, "user", 0, "process", 0)
	AssertEqual(100.0, HealthCheck_CpuShares(Before, Map("idle", 0, "kernel", 1, "user", 0, "process", 1))["process"])
	AssertEqual("No processor time elapsed between the two samples.",
		_LXO_Message(HealthCheck_CpuShares.Bind(Before, Before)))
}
Test("probes: one tick of processor time is enough for a share (probes-shares)", _HPRE_Shares)

_HPRE_Order(Run, Published) {
	Order := []
	Body() {
		PreviousCritical := Critical("On")
		_HC_ProbeConfiguration(Run, Map("timeout_ms", 9))
		SetTimer(() => Order.Push("later"), -1)
		Critical(PreviousCritical)
		AssertTrue(_CRWT_WaitUntil(() => Order.Length > 1))
	}
	_LXO_With(_HC_ProbeConfigurationRun, (*) => Order.Push("configuration"), Body)
	AssertEqual("configuration|later|", _CWL_Join(Order))
}
Test("probes: the configuration is read before anything asked later (probes-order)", _HPRE_Run.Bind(_HPRE_Order))
