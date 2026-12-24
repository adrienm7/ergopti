; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_request_latency.ahk

; ==============================================================================
; MODULE: LLM Request Latency (Windows)
; DESCRIPTION:
; The log line of one finished prediction request
; (ai/engine/prediction/request_latency.ahk): the family a model id is grouped
; under, what makes a request local, and the budget each kind is judged against.
;
; ROOT CAUSE ENCODED:
; tools/dev/field-log-analyse.py reads this line. A name outside the closed
; grammar could carry a user's own model or provider name into a field report,
; and a local request judged against the cloud budget hides a slow machine.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Closed Names =======
; ===============================
; ===============================

_LRLA_Repeat(Text, Count) {
	Result := ""
	loop Count
		Result .= Text
	return Result
}

_LRLA_Families() {
	for Row in [
		["qwen3.5:2b", "qwen3.5", "an Ollama tag is dropped"],
		["mlx-community/Qwen3.5-4B-MLX-4bit", "qwen3.5", "so are the path and everything from the size"],
		["org/team/Gemma_2.5b", "gemma", "a decimal size after an underscore"],
		["smollm 360M instruct", "smollm", "a size in millions after a space"],
		["llama-3.1-8b", "llama-3.1", "a version is no size"],
		["gpt-4bis", "gpt-4bis", "a longer word is no size"],
		["gpt-4o-mini", "gpt-4o-mini", "a cloud model keeps its name"],
		["mon modele", "other", "a space is outside the grammar"],
		["modèle", "other", "so is an accent"],
		["", "other", "an empty id"],
		[_LRLA_Repeat("a", 48), _LRLA_Repeat("a", 48), "forty-eight characters are kept"],
		[_LRLA_Repeat("a", 49), "other", "forty-nine are not"],
	]
		AssertEqual(Row[2], LLM_RequestLatency_Family(Row[1]), Row[3])
	AssertEqual("other", LLM_RequestLatency_Family(Map()), "a model id that is no text")
	AssertEqual("other", _LLMRequestLatency_Code(12), "a provider id that is no text")
	AssertEqual("openai", _LLMRequestLatency_Code("OpenAI"), "a provider id is logged in lower case")
	AssertEqual("a_b.c:d-9", _LLMRequestLatency_Code("a_b.c:d-9"), "every character of the grammar")
}
Test("LLM request latency: a model id is cut to its family, a closed code", _LRLA_Families)





; ===========================
; ===========================
; ======= 2/ The Line =======
; ===========================
; ===========================

; Reports one request that took ElapsedMs and returns the lines it logged.
_LRLA_Report(Backend, ProviderId, Model, ElapsedMs, Outcome, Scans := 0) {
	global LLM_LOCAL_SERVER_SCANS, _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := { Scans: LLM_LOCAL_SERVER_SCANS, Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	Lines := []
	Starts := []
	AssertFalse(TickElapsed.HasOwnProp("Call"), "the clock must be the real one before the fixture")
	try {
		LLM_LOCAL_SERVER_SCANS := (Scans is Map) ? Scans : Map()
		_LOGGER_INFO_ENABLED := true
		; The logger drops a line equal to the one before it
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		LoggerSetTestSink((Line) => Lines.Push(Line))
		TickElapsed.DefineProp("Call", { Call: (Self, StartTick, *) => (Starts.Push(StartTick), ElapsedMs) })
		LLM_RequestLatency_Report(Backend, ProviderId, Model, 77, Outcome)
	} finally {
		if TickElapsed.HasOwnProp("Call")
			TickElapsed.DeleteProp("Call")
		LLM_LOCAL_SERVER_SCANS := Saved.Scans
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
	}
	AssertEqual(1, Starts.Length, "the duration is read once")
	AssertEqual(77, Starts[1], "from the tick the request was sent at")
	return Lines
}

; Asserts the information line, then the budget warning ("" for none).
_LRLA_AssertLines(Lines, Request, Overrun, Message) {
	AssertEqual(Overrun == "" ? 1 : 2, Lines.Length, Message . ": line count")
	AssertContains(Lines[1], "[INFO]", Message . ": level")
	AssertContains(Lines[1], "LLM request: " . Request, Message . ": request line")
	if (Overrun != "") {
		AssertContains(Lines[2], "[WARNING] [LLM]", Message . ": overrun level and tag")
		AssertContains(Lines[2], "Over budget: " . Overrun, Message . ": overrun line")
	}
}

_LRLA_LocalRequests() {
	Scans := Map("lmstudio", Map("running", true))
	_LRLA_AssertLines(_LRLA_Report("ollama", "", "qwen3.5:2b", 2000, "ok"),
		"kind=local provider=ollama family=qwen3.5 outcome=ok in 2000 ms.", "", "Ollama on its budget")
	_LRLA_AssertLines(_LRLA_Report("ollama", "", "qwen3.5:2b", 2001, "ok"),
		"kind=local provider=ollama family=qwen3.5 outcome=ok in 2001 ms.",
		"llm.local took 2001 ms (budget 2000 ms).", "Ollama past its budget")
	_LRLA_AssertLines(_LRLA_Report("api", "lmstudio", "gemma-3-4b", 2001, "ok", Scans),
		"kind=local provider=lmstudio family=gemma-3 outcome=ok in 2001 ms.",
		"llm.local took 2001 ms (budget 2000 ms).", "a local server behind the API backend")
}
Test("LLM request latency: Ollama and a local server are judged as local", _LRLA_LocalRequests)

_LRLA_RemoteRequests() {
	Scans := Map("lmstudio", Map("running", true))
	_LRLA_AssertLines(_LRLA_Report("api", "openai", "gpt-4o-mini", 3000, "ok", Scans),
		"kind=remote provider=openai family=gpt-4o-mini outcome=ok in 3000 ms.", "", "a cloud provider on its budget")
	_LRLA_AssertLines(_LRLA_Report("api", "openai", "gpt-4o-mini", 3001, "ok", Scans),
		"kind=remote provider=openai family=gpt-4o-mini outcome=ok in 3001 ms.",
		"llm.remote took 3001 ms (budget 3000 ms).", "a cloud provider past its budget")
	_LRLA_AssertLines(_LRLA_Report("api", "Mon serveur", "Mon modèle", 5, "ok", Scans),
		"kind=remote provider=other family=other outcome=ok in 5 ms.", "", "names of the user's own")
}
Test("LLM request latency: a cloud provider has the cloud budget", _LRLA_RemoteRequests)

; A failure's duration is a timeout, not a speed: it is logged and never judged.
_LRLA_FailedRequests() {
	_LRLA_AssertLines(_LRLA_Report("ollama", "", "qwen3.5:2b", 90000, "failed"),
		"kind=local provider=ollama family=qwen3.5 outcome=failed in 90000 ms.", "", "a failed local request")
	_LRLA_AssertLines(_LRLA_Report("api", "openai", "gpt-4o-mini", 90000, "failed"),
		"kind=remote provider=openai family=gpt-4o-mini outcome=failed in 90000 ms.", "", "a failed cloud request")
}
Test("LLM request latency: a failed request is logged and never judged", _LRLA_FailedRequests)

_LRLA_UnknownOutcome() {
	for Outcome in ["", "OK", "cancelled"] {
		Refusal := ""
		try
			LLM_RequestLatency_Report("ollama", "", "qwen3.5:2b", A_TickCount, Outcome)
		catch ValueError as Err
			Refusal := Err.Message
		AssertEqual("LLM_RequestLatency_Report: unknown outcome " . Outcome, Refusal, "<" . Outcome . ">")
	}
}
Test("LLM request latency: an outcome outside the two known ones is a caller bug", _LRLA_UnknownOutcome)
