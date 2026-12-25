; tests/unit/diagnostics/ui/healthcheck/test_probe_answers.ahk

; ==============================================================================
; MODULE: Probe Answers
; DESCRIPTION:
; What each network and processor probe says for a status and a body, the
; decoding of a PAC script and the single publication of each answer.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCPA_Text(Answer) {
	Result := Answer["result"]
	return Result["state"] . "|" . Result.Get("detail", "")
}

_HCPA_Failures() {
	AssertEqual("HTTP 1", _HC_HttpFailure(1)["detail"])
	AssertEqual("no HTTP response (network, proxy or timeout)", _HC_HttpFailure(0)["detail"])
	AssertEqual("error", _HC_HttpFailure(500)["state"])
	Body := '{"resources":{"core":{"remaining":4,"limit":60}}}'
	Ok := _HC_GithubAnswer(200, Body)
	AssertEqual("ok|", _HCPA_Text(Ok))
	AssertEqual("HTTP 200, 4/60", Ok["sections"]["network"]["github_api"])
	Unread := _HC_GithubAnswer(200, "nonsense")
	AssertEqual("HTTP 200", Unread["sections"]["network"]["github_api"])
	AssertEqual("error|HTTP 404", _HCPA_Text(_HC_GithubAnswer(404, Body)))
	for Status in [200, 299] {
		Answer := _HC_AiAnswer(Status, '{"version":"0.5"}')
		AssertEqual("ollama 0.5", Answer["sections"]["ai"]["ai_health"])
		AssertEqual("HTTP " . Status, _HC_AiAnswer(Status, "{}")["sections"]["ai"]["ai_health"])
	}
	AssertEqual("error|HTTP 199", _HCPA_Text(_HC_AiAnswer(199, "{}")))
	AssertEqual("error|HTTP 300", _HCPA_Text(_HC_AiAnswer(300, "{}")))
}
Test("diagnostics probes: the GitHub and AI answers (healthcheck-probe-answers)", _HCPA_Failures)

_HCPA_Pac() {
	AssertEqual("error|PAC download failed", _HCPA_Text(_HC_PacAnswer(0, "x")))
	AssertEqual("error|PAC download: HTTP 500", _HCPA_Text(_HC_PacAnswer(500, "x")))
	AssertEqual("error|PAC is empty", _HCPA_Text(_HC_PacAnswer(200, "")))
	AssertEqual("error|PAC does not define FindProxyForURL", _HCPA_Text(_HC_PacAnswer(200, "findproxyforurl")))
	Ok := _HC_PacAnswer(200, "function FindProxyForURL(){}")
	AssertEqual("ok|", _HCPA_Text(Ok))
	AssertEqual("HTTP 200, 28 characters, FindProxyForURL found", Ok["sections"]["network"]["proxy_pac"])
}
Test("diagnostics probes: a PAC is judged by status and content (healthcheck-pac-answer)", _HCPA_Pac)

_HCPA_Bytes(Values*) {
	Raw := Buffer(Values.Length, 0)
	for Index, Value in Values
		NumPut("UChar", Value, Raw, Index - 1)
	return Raw
}

_HCPA_Decode(Raw, Maximum := 100) {
	Answer := _HC_PacDecodeSource(Raw, Maximum)
	if Answer.Has("error")
		return Answer["error"]
	return Answer["encoding"] . "|" . Answer["body"] . "|" . Answer["raw_bytes"] . "|" . Answer["normalized_bytes"]
}

_HCPA_Encodings() {
	AssertEqual("UTF-8|ab|2|2", _HCPA_Decode(_HCPA_Bytes(97, 98)))
	AssertEqual("UTF-8|a|4|1", _HCPA_Decode(_HCPA_Bytes(0xEF, 0xBB, 0xBF, 97)))
	AssertEqual("UTF-16LE|a|4|1", _HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE, 97, 0)))
	AssertEqual("UTF-16BE|a|4|1", _HCPA_Decode(_HCPA_Bytes(0xFE, 0xFF, 0, 97)))
	AssertEqual("UTF-16BE|" . Chr(0x100) . "|4|2", _HCPA_Decode(_HCPA_Bytes(0xFE, 0xFF, 1, 0)))
	AssertEqual("PAC is empty", _HCPA_Decode(_HCPA_Bytes()))
	AssertEqual("PAC is empty", _HCPA_Decode(_HCPA_Bytes(0xEF, 0xBB, 0xBF)))
	AssertEqual("PAC is empty", _HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE)))
	AssertEqual("PAC UTF-16 has an incomplete code unit", _HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE, 97)))
	AssertEqual("PAC encoding is invalid", _HCPA_Decode(_HCPA_Bytes(0xC3)))
	AssertEqual("PAC encoding is invalid", _HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE, 0, 0xD8)))
	AssertEqual("PAC contains a null character", _HCPA_Decode(_HCPA_Bytes(97, 0)))
	AssertEqual("UTF-8|ab|2|2", _HCPA_Decode(_HCPA_Bytes(97, 98), 2))
	AssertEqual("PAC is over the 1 byte limit", _HCPA_Decode(_HCPA_Bytes(97, 98), 1))
	AssertEqual("UTF-16LE|" . Chr(0x4E00) . Chr(0x4E00) . "|6|6",
		_HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE, 0x00, 0x4E, 0x00, 0x4E), 6), "exactly the normalized bound")
	AssertEqual("PAC is over the 8 byte limit",
		_HCPA_Decode(_HCPA_Bytes(0xFF, 0xFE, 0x00, 0x4E, 0x00, 0x4E, 0x00, 0x4E), 8), "UTF-8 size is bounded too")
}
Test("diagnostics probes: a PAC is decoded by its byte order mark and bounded (healthcheck-pac-decode)",
	_HCPA_Encodings)

_HCPA_PacInterpret() {
	Seen := []
	Interpret := (Status, Body) => (Seen.Push(Body), _HC_PacAnswer(Status, Body))
	Request := {Completed: true, Aborted: false, _HC_PacSource: Map("body", "FindProxyForURL", "raw_bytes", 9,
		"encoding", "UTF-8", "normalized_bytes", 7)}
	Answer := _HC_PacInterpret(Request, Interpret, 200, "other")
	AssertEqual("FindProxyForURL", Seen[1])
	AssertEqual("HTTP 200, 9 source bytes, UTF-8, 7 UTF-8 bytes, FindProxyForURL found",
		Answer["sections"]["network"]["proxy_pac"])
	AssertEqual("error|PAC download: HTTP 500", _HCPA_Text(_HC_PacInterpret(Request, Interpret, 500, "")))
	Request._HC_PacSource := Map("error", "nope")
	AssertEqual("error|nope", _HCPA_Text(_HC_PacInterpret(Request, Interpret, 200, "")))
	Request._HC_PacSource := 0
	AssertEqual("error|PAC source bytes were not admitted", _HCPA_Text(_HC_PacInterpret(Request, Interpret, 200, "")))
	Request._HC_PacSource := Map("body", "x"), Request.Aborted := true
	AssertEqual("error|PAC source bytes were not admitted", _HCPA_Text(_HC_PacInterpret(Request, Interpret, 200, "")))
	Request.Aborted := false, Request.Completed := false
	AssertEqual("error|PAC source bytes were not admitted", _HCPA_Text(_HC_PacInterpret(Request, Interpret, 200, "")))
	AssertThrows(() => _HC_PacBindRequest({}, Interpret), "only the real request is adapted")
}
Test("diagnostics probes: the PAC verdict uses the admitted bytes (healthcheck-pac-interpret)", _HCPA_PacInterpret)

_HCPA_Cpu() {
	Before := Map("idle", 0, "kernel", 0, "user", 0, "process", 0)
	Shares := HealthCheck_CpuShares(Before, Map("idle", 25, "kernel", 60, "user", 40, "process", 12))
	AssertEqual(75, Shares["system"])
	AssertEqual(12, Shares["process"])
	Third := HealthCheck_CpuShares(Before, Map("idle", 1, "kernel", 2, "user", 1, "process", 1))
	AssertEqual(66.7, Third["system"])
	AssertEqual(33.3, Third["process"])
	AssertThrows(() => HealthCheck_CpuShares(Before, Before))
	Times := _HC_CpuTimes()
	AssertTrue(Times["kernel"] >= Times["idle"] && Times["user"] >= 0 && Times["process"] > 0)
}
Test("diagnostics probes: processor shares are percentages to a tenth (healthcheck-cpu-shares)", _HCPA_Cpu)

_HCPA_Publisher(Published, Cancelled := false) {
	return { Epoch: 9, Cancelled: Cancelled, Requests: [],
		Publish: (Epoch, Id, Result, Sections) => Published.Push([Epoch, Id, Result, Sections]) }
}

_HCPA_Finish() {
	Published := []
	Run := _HCPA_Publisher(Published)
	_HC_ProbeFinish(Run, "x", 100, Map("state", "ok"), 0, 130)
	AssertEqual(1, Published.Length)
	AssertEqual(9, Published[1][1])
	AssertEqual(30, Published[1][3]["ms"])
	AssertEqual(0, Published[1][4].Count, "no sections is an empty map")
	_HC_ProbeFinish(_HCPA_Publisher(Published, true), "x", 0, Map("state", "ok"), 0, 1)
	AssertEqual(1, Published.Length, "a cancelled run publishes nothing")
	_HC_ProbeFinish({ Epoch: 1, Cancelled: false, Publish: (*) => _HCC_Raise() }, "x", 0, Map("state", "ok"), 0, 1)
	Published.Length := 0
	_HC_ProbeCpuSample(_HCPA_Publisher(Published), Map("idle", 0, "kernel", 0, "user", 0, "process", 0), A_TickCount)
	AssertEqual("ok", Published[1][3]["state"])
	AssertTrue(Published[1][4]["system"].Has("cpu_usage") && Published[1][4]["system"].Has("process_cpu"))
	Published.Length := 0
	Huge := Map("idle", 0, "kernel", 0x7FFFFFFFFFFFFFF, "user", 0x7FFFFFFFFFFFFFF, "process", 0)
	_HC_ProbeCpuSample(_HCPA_Publisher(Published), Huge, A_TickCount)
	AssertEqual("error", Published[1][3]["state"])
}
Test("diagnostics probes: each answer is published once and timed (healthcheck-probe-finish)", _HCPA_Finish)
