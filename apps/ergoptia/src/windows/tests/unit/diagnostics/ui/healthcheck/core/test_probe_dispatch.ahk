; tests/unit/diagnostics/ui/healthcheck/core/test_probe_dispatch.ahk

; ==============================================================================
; MODULE: Diagnostics Probe Dispatch Tests
; DESCRIPTION:
; Which probes one run starts, what each of them answers when it cannot or need
; not ask anything, and what a finished request hands to the page. Every native
; call is replaced by a recorder: nothing leaves this machine.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../fixtures/diagnostics_page_host.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Published, Run) on one current probe run that records its answers.
_HCPD_Run(Body, Page) {
	global _HC_ProbeRun
	Published := []
	Run := { Epoch: 3, Cancelled: false, Requests: [], Publish: (Epoch, Id, Result, Sections) =>
		Published.Push(Map("id", Id, "result", Result, "sections", Sections)) }
	_HC_ProbeRun := Run
	try Body.Call(Published, Run, Page)
	finally _HC_ProbeRun := 0
}

_HCPD_Case(Body) {
	return _HCPW_Page.Bind(_HCPD_Run.Bind(Body))
}





; ================================
; ================================
; ======= 2/ Run Lifecycle =======
; ================================
; ================================

_HCPD_Schema() {
	return Map("probes", Map("configuration", 1, "github_api", Map("url", "https://probe.invalid", "timeout_ms", 7),
		"proxy_pac", 2, "ai_health", 3, "cpu_load", 4))
}

; The stubs record which probe started and with which configuration.
_HCPD_Starters(Seen) {
	return [[_HC_ProbeConfiguration, (Run, Config, Overrides) => Seen.Push("configuration " . Config)],
		[_HC_ProbeHttp, (Run, Id, Url, Headers, Args*) => Seen.Push(Id . " " . Url . " " . Headers["User-Agent"])],
		[_HC_ProbePac, (Run, Config) => Seen.Push("proxy_pac " . Config)],
		[_HC_ProbeAi, (Run, Config) => Seen.Push("ai_health " . Config)],
		[_HC_ProbeCpu, (Run, Config) => Seen.Push("cpu_load " . Config)]]
}

_HCPD_Starts(Published, Run, Page) {
	global _HC_ProbeRun, HC_PROBE_USER_AGENT
	Seen := []
	_HC_ProbeRun := 0
	_HCPW_WithStubs(_HCPD_Starters(Seen), () => AssertTrue(HealthCheck_StartProbes(3, _HCPD_Schema(), (*) => 0)))
	AssertEqual("configuration 1,github_api https://probe.invalid " . HC_PROBE_USER_AGENT . ",proxy_pac 2,ai_health 3,cpu_load 4",
		_HC_Join(Seen, ","), "an extensive run starts every probe of the schema")
	AssertEqual(3, _HC_ProbeRun.Epoch)
	Seen := []
	_HCPW_WithStubs(_HCPD_Starters(Seen), () => AssertTrue(HealthCheck_StartProbes(3, _HCPD_Schema(), (*) => 0, true)))
	AssertEqual("configuration 1", _HC_Join(Seen, ","), "a local run asks the network nothing")
}
Test("diagnostics probes: a run starts each probe once (healthcheck-probe-dispatch)", _HCPD_Case(_HCPD_Starts))

; An owner that has refused once never starts or cancels anything, even if a
; later answer of its predicate would accept.
_HCPD_Refused(Published, Run, Page) {
	global _HC_ProbeRun
	Seen := []
	Answers := [false, true, true, true]
	_HCPW_WithStubs(_HCPD_Starters(Seen), () => AssertFalse(
		HealthCheck_StartProbes(3, _HCPD_Schema(), (*) => 0, false, 0, () => Answers.RemoveAt(1))))
	AssertEqual("", _HC_Join(Seen, ","))
	AssertTrue(_HC_ProbeRun == Run && !Run.Cancelled, "the live run is left alone")
	for Refused in [() => HealthCheck_CancelProbes("page"), () => HealthCheck_StartProbes(3, _HCPD_Schema(), (*) => 0, true, 0, "page")] {
		Message := ""
		try Refused.Call()
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("The diagnostics probe owner must be callable or zero.", Message)
	}
}
Test("diagnostics probes: a refusing owner starts nothing (healthcheck-probe-dispatch)", _HCPD_Case(_HCPD_Refused))





; ===============================
; ===============================
; ======= 3/ HTTP Answers =======
; ===============================
; ===============================

_HCPD_Request(Settings) {
	return {SetManagedRouting: (This, Value, Current) => Settings.Push(Value), SetDeadline: (*) => 0, Open: (*) => 0,
		SetRequestHeader: (*) => 0, SetTimeouts: (*) => 0, Send: (*) => true, Abort: (*) => true}
}

_HCPD_Send(Published, Run, Page) {
	Settings := []
	Port := Map("create_http", () => _HCPD_Request(Settings), "arm_poll", (*) => 0)
	_HC_ProbeSend(Run, "github_api", "https://probe.invalid", Map(), 10, (*) => 0, A_TickCount, Port)
	Chosen := Map("fixture", true)
	Port["managed_settings"] := Chosen
	_HC_ProbeSend(Run, "github_api", "https://probe.invalid", Map(), 10, (*) => 0, A_TickCount, Port)
	AssertEqual(0, Settings[1], "the production route settings unless a test names others")
	AssertTrue(Settings[2] == Chosen)
	Run.Cancelled := true
	_HC_ProbeSend(Run, "github_api", "https://probe.invalid", Map(), 10, (*) => 0, A_TickCount, Port)
	AssertEqual(2, Settings.Length, "a canceled run creates no request")
	AssertTrue(_HCPW_HasLine(Page.Lines, "DONE", "Probe 'github_api' answered: cancelled"),
		"the probe's start is closed in the log")
	AssertEqual(0, Published.Length)
	; Without a test port the request is the production one
	Run.Cancelled := false
	_HCPW_WithStubs([[CurlAsyncRequest, (*) => _HCPD_Request(Settings)], [_HC_ProbeArmPoll, (*) => 0]],
		() => _HC_ProbeSend(Run, "github_api", "https://probe.invalid", Map(), 10, (*) => 0, A_TickCount))
	AssertEqual(0, Settings[3])
}
Test("diagnostics probes: a send routes by default and closes its log when canceled (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Send))

_HCPD_Explained(Published, Run, Page) {
	Request := {Status: 407, ResponseText: ""}
	Request.DefineProp("WaitForResponse", { Call: (Self, Timeout) => true })
	Asked := [], Key := "healthcheck.value.unknown"
	Transport(Http, IsCurrentFn) {
		Asked.Push([Http, IsCurrentFn.Call()])
		return Map("fixture", "report")
	}
	Interpret := (Status, Body) => Map("result", Map("state", "error", "detail", "HTTP " . Status))
	_HCPW_WithStubs([[ManagedNetworkFailureWindows_FromTransport, Transport],
		[ManagedNetworkFailureWindows_MessageKey, (Report) => Report["fixture"] == "report" ? Key : ""]],
		() => _HC_ProbePoll(Run, "github_api", Request, Interpret, A_TickCount, 500))
	AssertTrue(Asked[1][1] == Request && Asked[1][2], "the failure of this very request, while its run is current")
	AssertEqual(t(Key), Published[1]["result"]["detail"], "a known network failure replaces the status line")
	AssertEqual("report", Published[1]["result"]["network_report"]["fixture"])
}
Test("diagnostics probes: a failed answer carries its network explanation (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Explained))

_HCPD_NoPac(Published, Run, Page) {
	Sent := []
	_HCPW_WithStubs([[_HC_PacUrl, (*) => ""], [_HC_ProbeHttp, (Args*) => Sent.Push(1)]],
		() => _HC_ProbePac(Run, Map("timeout_ms", 5)))
	AssertEqual(0, Sent.Length, "without a PAC nothing is downloaded")
	AssertEqual("proxy_pac", Published[1]["id"])
	AssertEqual("ok", Published[1]["result"]["state"])
	AssertEqual("No PAC configured", Published[1]["sections"]["network"]["proxy_pac"])
	_HCPW_WithStubs([[_HC_PacUrl, (*) => "http://pac.invalid/p.pac"],
		[_HC_ProbeHttp, (Run, Id, Url, Headers, Timeout, Interpret) => Sent.Push(Id . " " . Url . " " . Timeout)]],
		() => _HC_ProbePac(Run, Map("timeout_ms", 5)))
	AssertEqual("proxy_pac http://pac.invalid/p.pac 5", Sent[1])
}
Test("diagnostics probes: a PAC is downloaded only when one is configured (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_NoPac))





; =============================
; =============================
; ======= 4/ PAC Source =======
; =============================
; =============================

; The settlement of one PAC request: its source is read only for a clean, live,
; managed request that wrote no output file, and the transport always settles.
_HCPD_Settlement(Published, Run, Page) {
	Read := [], Settled := []
	Stubs := [[_HC_PacReadSource, (Path) => (Read.Push(Path), Map("body", "FindProxyForURL"))],
		[CurlAsyncRequest.Prototype._OnManagedDone, (Args*) => Settled.Push(Args.Length)]]
	Settle(Change, Exit := 0, Errors := "") {
		Request := CurlAsyncRequest()
		Interpret := _HC_PacBindRequest(Request, (Status, Body) => Map("result", Map("state", "error", "detail", Body)))
		Request.ManagedTransport := true, Request.Completed := false, Request.Aborted := false, Request.OutputPath := ""
		if Change != ""
			Request.%Change% := Change == "OutputPath" ? "C:\elsewhere" : Change != "ManagedTransport"
		_HC_PacManagedDone(Request, Exit, "", Errors)
		return Request
	}
	Run_() {
		Clean := Settle("")
		AssertEqual(1, Read.Length)
		AssertEqual(Clean.BodyPath, Read[1])
		AssertEqual("FindProxyForURL", Clean._HC_PacSource["body"])
		for Change in ["Completed", "Aborted", "ManagedTransport", "OutputPath"]
			AssertEqual(0, Settle(Change)._HC_PacSource, Change)
		AssertEqual(0, Settle("", 1)._HC_PacSource, "a failed worker")
		AssertEqual(0, Settle("", 0, "warning")._HC_PacSource, "a worker that complained")
		AssertEqual(1, Read.Length)
		AssertEqual(7, Settled.Length, "the transport settles every request exactly once")
	}
	_HCPW_WithStubs(Stubs, Run_)
}
Test("diagnostics probes: a PAC source is captured only from a clean managed settlement (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Settlement))

_HCPD_Unsettled(Published, Run, Page) {
	Request := CurlAsyncRequest()
	Interpret := _HC_PacBindRequest(Request, (Status, Body) => Map("result", Map("state", "ok")))
	Request.Completed := true, Request.Aborted := false
	AssertEqual("PAC source bytes were not admitted", Interpret.Call(200, "FindProxyForURL")["result"]["detail"],
		"a bound request that never settled admits nothing")
}
Test("diagnostics probes: a PAC answer without its source is refused (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Unsettled))





; Every probe opens in the log with the one line its answer closes.
_HCPD_Logged(Published, Run, Page) {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED
	try {
		_LOGGER_DEBUG_ENABLED := true
		_HCPW_WithStubs([[_HC_ProbeSend, (*) => 0]],
			() => _HC_ProbeHttp(Run, "github_api", "https://probe.invalid", Map(), 12, (*) => 0))
		_HCPW_WithStubs([[SetTimer, (*) => 0]],
			() => _HC_ProbeConfiguration(Run, Map("timeout_ms", 34)))
	} finally _LOGGER_DEBUG_ENABLED := Saved
	AssertTrue(_HCPW_HasLine(Page.Lines, "TRACE", "Probe 'github_api' started (timeout 12 ms)"))
	AssertTrue(_HCPW_HasLine(Page.Lines, "TRACE", "Probe 'configuration' started (timeout 34 ms)"))
}
Test("diagnostics probes: a started probe states what it waits for (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Logged))

_HCPD_CpuFails(Published, Run, Page) {
	_HCPW_WithStubs([[_HC_CpuTimes, _HCPD_Throw]], () => _HC_ProbeCpu(Run, Map("sample_ms", 5)))
	_HCPW_WithStubs([[_HC_CpuTimes, _HCPD_Throw]], () => _HC_ProbeCpuSample(Run, Map(), A_TickCount))
	AssertEqual(2, Published.Length, "both samples answer their failure")
	for Answer in Published {
		AssertEqual("cpu_load", Answer["id"])
		AssertEqual("error", Answer["result"]["state"])
		AssertEqual("fixture read failure", Answer["result"]["detail"])
	}
}
Test("diagnostics probes: an unreadable processor time is answered as an error (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_CpuFails))

_HCPD_PacLimit(Published, Run, Page) {
	Path := A_Temp . "\hc-pac-limit-" . A_ScriptHwnd . ".pac"
	Maximum := NetworkCheck_PacMaxBytes()
	try {
		Handle := FileOpen(Path, "w", "UTF-8-RAW")
		Body := Buffer(Maximum, 0x20)
		Handle.RawWrite(Body)
		Handle.Close()
		AssertEqual(Maximum, _HC_PacReadSource(Path)["raw_bytes"], "a PAC of exactly the limit is read")
	} finally FileDelete(Path)
}
Test("diagnostics probes: a PAC file at the byte limit is read (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_PacLimit))





; ===============================
; ===============================
; ======= 5/ Local Probes =======
; ===============================
; ===============================

_HCPD_Ai(Published, Run, Page) {
	global LLM_OLLAMA_BASE_URL
	Sent := [], Owner := Map("enabled", 1, "backend", "ollama")
	Config := Map("paths", Map("ollama", "/api/version", "remote", "/v1"), "timeout_ms", 9)
	Stubs := [[_HealthCheck_LlmOwner, (*) => Owner],
		[_HC_ProbeHttp, (Run, Id, Url, Headers, Timeout, Interpret) => Sent.Push(Id . " " . Url . " " . Timeout)]]
	Ask() => _HC_ProbeAi(Run, Config)
	_HCPW_WithStubs(Stubs, Ask)
	AssertEqual("ai_health " . LLM_OLLAMA_BASE_URL . "/api/version 9", Sent[1], "the local Ollama is asked its version")
	AssertEqual(0, Published.Length)
	for Backend in ["remote", "unlisted"] {
		Owner["backend"] := Backend
		_HCPW_WithStubs(Stubs, Ask)
		AssertEqual("unsupported", Published[Published.Length]["result"]["state"], Backend)
	}
	Owner["enabled"] := 0
	_HCPW_WithStubs(Stubs, Ask)
	AssertEqual("disabled", Published[Published.Length]["result"]["state"])
	AssertEqual(1, Sent.Length, "no other case sends a request")
}
Test("diagnostics probes: only an enabled local AI backend is asked (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_Ai))

_HCPD_ConfigurationFails(Published, Run, Page) {
	_HCPW_WithStubs([[HealthCheck_ConfigurationProbe, _HCPD_Throw]],
		() => _HC_ProbeConfigurationRun(Run, A_TickCount, 0))
	AssertEqual("error", Published[1]["result"]["state"])
	AssertEqual("settled", Published[1]["result"]["cleanup"], "a local probe leaves nothing behind")
}
_HCPD_Throw(*) {
	throw Error("fixture read failure")
}
Test("diagnostics probes: a failed configuration collection is a settled error (healthcheck-probe-dispatch)",
	_HCPD_Case(_HCPD_ConfigurationFails))
