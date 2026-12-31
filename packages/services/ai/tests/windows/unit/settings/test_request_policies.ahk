; tests/unit/ai/settings/test_request_policies.ahk

; ==============================================================================
; MODULE: Shared Request Policies (Windows)
; DESCRIPTION:
; The decisions every AI backend shares: which failure is a refused key, the
; temperature of each candidate, which candidate is a duplicate, how a canceled
; request is ended and what becomes of an error raised by an answer's handler.
;
; ROOT CAUSE ENCODED:
; A refused key retried is refused again and costs a second wait; a canceled
; request left running holds the backend for the next one. Both look like a slow
; model, so each limit is held on its two sides.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ A refused key =======
; ================================
; ================================

_LRPC_RefusedKeys() {
	for Failure in [
		"HTTP 401", "HTTP 403: no", "HTTP 500 Unauthorized", "Invalid API key", "error invalid_api_key.",
		"Incorrect API key provided", "API key not valid", "the API key is invalid", "API key is missing",
		"invalid x-api-key", "Invalid authentication", "authentication_error", "Authentication failed", "UNAUTHORIZED",
		"missing api key", "No API key", "API key is missing or invalid", "invalid token", "PERMISSION_DENIED",
		"The token exchange answered HTTP 400",
		Map("status", 401), Map("status", 403), Map("status", "401"), Map("status", 401.0),
		Map("reason", "no_credential"), Map("reason", "missing_credential"), Map("reason", "invalid_credential"),
		Map("reason", "http_401"), Map("reason", "http_403", "status", 0), Map("status", 400, "message", "invalid api key"),
		Map("reason", Map(), "message", "unauthorized"),
	]
		AssertEqual(true, LLM_ApiCommon_IsAuthenticationFailure(Failure), "refused key, case " . A_Index)
}
Test("request policy: a refused key is known by its status, reason or words", _LRPC_RefusedKeys)

_LRPC_OtherFailures() {
	for Failure in [
		"", "HTTP 400", "HTTP 402", "HTTP 404", "HTTP 40", "at HTTP 401", "timeout", 0, 401, "",
		Map(), Map("status", 400), Map("status", 402), Map("status", 404), Map("status", 500), Map("status", "x"),
		Map("status", ""), Map("status", Map()), Map("reason", ""), Map("reason", "timeout"), Map("reason", "http_500"),
		Map("reason", "http_4011"), Map("reason", "xhttp_401"), Map("reason", Map()), Map("message", ""),
		Map("message", "rate limited"), Map("message", Map()), Map("message", 12), [401],
	]
		AssertEqual(false, LLM_ApiCommon_IsAuthenticationFailure(Failure), "another failure, case " . A_Index)
}
Test("request policy: another failure may be retried", _LRPC_OtherFailures)





; =================================================
; =================================================
; ======= 2/ The temperature of a candidate =======
; =================================================
; =================================================

; Six decimals, so a rounding of the last bit is not a difference.
_LRPC_AssertHeat(Expected, Actual, Message) {
	AssertEqual(Format("{:.6f}", Expected), Format("{:.6f}", Actual), Message)
}

_LRPC_Temperatures() {
	_LCMN_WithConstants(Body, Map("diversity_temperature", Map("step_when_base_le_0_15", 0.1, "step_when_base_le_0_35", 0.2,
		"step_default", 0.3, "effective_base_floor", 0.5, "max_temperature", 1.3)))
	Body() {
		for Row in [
			[0.1, 1, "", 0.1], [0.1, 0, "", 0.1], [0.1, -3, "", 0.1], [0.4, 1, "", 0.4], [2, 1, "", 1.3],
			[0.15, 2, "", 0.6], [0.16, 2, "", 0.7], [0.35, 2, "", 0.7], [0.36, 2, "", 0.8],
			[0.1, 3, "", 0.7], [0.6, 2, "", 0.9], [0.6, 3, "", 1.2], [0.6, 4, "", 1.3],
			[0.1, 2, 0, 0.6], [0.1, 2, 0.05, 0.55], [0.1, 3, 0.05, 0.6], [0.1, 2, 1, 1.3], [0.1, 2, 0.6, 1.1], [0.1, "3", "", 0.7],
		]
			_LRPC_AssertHeat(Row[4], LLM_ApiCommon_GetDiversityTemp(Row[1], Row[2], Row[3]),
				"candidate " . Row[2] . " from " . Row[1] . " by <" . Row[3] . ">")
		_LRPC_AssertHeat(0.7, LLM_ApiCommon_CandidateTemp(0.1, 3, true), "a warmer third candidate")
		_LRPC_AssertHeat(0.1, LLM_ApiCommon_CandidateTemp(0.1, 3, false), "or the user's own value")
		AssertTrue(LLM_ApiCommon_CandidateTemp(1, 3, false) is Float, "as a decimal")
		AssertEqual("0.0", String(LLM_ApiCommon_CandidateTemp(-0.0, 1, false)), "a zero is sent without a sign")
		for Raise in [2, -1, "1", "", Map()]
			AssertEqual("auto_raise must be a boolean", _LNQF_Refusal(LLM_ApiCommon_CandidateTemp.Bind(0.1, 1, Raise)),
				"case " . A_Index)
	}
}
Test("request policy: each candidate is warmer than the one before, within the limit", _LRPC_Temperatures)





; =============================
; =============================
; ======= 3/ Duplicates =======
; =============================
; =============================

_LRPC_Counts(Stats) {
	return Stats["candidates"] . "/" . Stats["duplicates"] . "/" . Stats["kept"]
}

_LRPC_Dedup() {
	Stats := LLM_ApiCommon_NewDedupStats()
	AssertEqual("0/0/0", _LRPC_Counts(Stats))
	AssertEqual(3, Stats.Count)
	Results := []
	for Row in [
		["yes", true, "1/0/1"], ["yes", false, "2/1/1"], ["Yes", true, "3/1/2"], [Map("to_type", "yes"), false, "4/2/2"],
		[{to_type: "no"}, true, "5/2/3"], ["no", false, "6/3/3"],
	] {
		AssertEqual(Row[2], LLM_ApiCommon_InsertPrediction(Results, Row[1], Stats, true), "candidate " . A_Index)
		AssertEqual(Row[3], _LRPC_Counts(Stats), "candidates, duplicates and kept after candidate " . A_Index)
	}
	AssertEqual(3, Results.Length, "each text once")
	AssertEqual(true, LLM_ApiCommon_InsertPrediction(Results, "yes", Stats, false), "duplicates are kept when asked")
	AssertEqual("7/3/4", _LRPC_Counts(Stats))
	AssertEqual(4, Results.Length)
}
Test("request policy: a duplicate is counted and dropped, its case counts", _LRPC_Dedup)

_LRPC_DedupWithoutStats() {
	Results := []
	for Row in [["yes", true, true], ["yes", true, false], ["yes", false, true], ["", true, false], [0, true, false], ["", false, false]]
		AssertEqual(Row[3], LLM_ApiCommon_InsertPrediction(Results, Row[1], 0, Row[2]), "case " . A_Index)
	AssertEqual(2, Results.Length, "an empty candidate is never kept")
	AssertEqual(false, LLM_ApiCommon_InsertPrediction("none", "yes", 0, true), "nor is one without a list")
	for Row in [["a", "a"], [Map("to_type", "b"), "b"], [Map("x", 1), ""], [{to_type: "c"}, "c"], [{x: 1}, ""], [12, ""]]
		AssertEqual(Row[2], _LLM_ApiCommon_PredText(Row[1]), "the text of candidate " . A_Index)
}
Test("request policy: candidates are judged without counters too", _LRPC_DedupWithoutStats)

_LRPC_Summary() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		for Row in [
			[Map("candidates", 5, "duplicates", 2), "candidates=5, duplicates=2, kept=3."],
			[Map(), "candidates=0, duplicates=0, kept=3."], [0, "candidates=0, duplicates=0, kept=3."],
		] {
			Lines.Length := 0
			LLM_ApiCommon_LogSummary("batch " . A_Index, 4, Row[1], 3)
			AssertEqual(1, _LVS_LinesMentioning(Lines, "Prediction summary [batch " . A_Index . "]: requested=4, " . Row[2]))
		}
	}
}
Test("request policy: the summary counts what a request produced", _LRPC_Summary)





; ====================================
; ====================================
; ======= 4/ Canceled requests =======
; ====================================
; ====================================

_LRPC_DeferredKills() {
	Ended := []
	Timers := _LATR_Record(SetTimer, () => LLM_DeferCancelKills([Map("cancel", () => Ended.Push("cancel"))]))
	AssertEqual(1, Timers.Length, "one request to end is enough")
	AssertEqual(-1, Timers[1][2], "once, as soon as the key is handled")
	AssertEqual(0, Ended.Length, "and not on the key's own thread")
	Timers[1][1].Call()
	AssertEqual(1, Ended.Length)
	for Nothing in [0, "", []]
		AssertEqual(0, _LATR_Record(SetTimer, LLM_DeferCancelKills.Bind(Nothing)).Length, "nothing to end, case " . A_Index)
}
Test("request policy: a canceled request is ended off the key's thread", _LRPC_DeferredKills)

_LRPC_Kills() {
	Ended := []
	Http := {Abort: (*) => Ended.Push("abort")}
	Fails := (*) => (Ended.Push("failed"), Refuse())
	Closed := _LATR_Record(ProcessClose, () => _LLM_RunCancelKills([
		Map("cancel", Fails, "pid", 41, "http", Http), Map("pid", 0), Map("pid", 1), Map("http", Http), Map(),
		Map("cancel", (*) => Ended.Push("cancel")),
	]))
	Text := ""
	for Args in Closed
		Text .= Args[1] . " "
	AssertEqual("41 1 ", Text, "every named process, none for a request without one")
	AssertEqual("<failed><abort><abort><cancel>", _LCMN_Joined(Ended), "one that fails does not keep the others")
	Refuse() {
		throw Error("gone")
	}
}
Test("request policy: every transport of a canceled request is ended", _LRPC_Kills)





; ========================================
; ========================================
; ======= 5/ A handler that raises =======
; ========================================
; ========================================

_LRPC_Callbacks() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Heard := []
		_LLM_InvokeCallback((Args*) => Heard.Push(Args), "on_success", "a", 2)
		AssertEqual("<a><2>", _LCMN_Joined(Heard[1]), "the answer reaches its handler")
		_LLM_InvokeCallback(0, "on_success", "a")
		_LLM_InvokeCallback("", "on_success", "a")
		AssertEqual(0, Lines.Length, "no handler is no error")
		_LLM_InvokeCallback(Refuse, "on_success", "private text")
		AssertEqual(1, Lines.Length, "a handler that raises is logged")
		AssertTrue(RegExMatch(Lines[1],
			"Callback 'on_success' raised: broken\. Location: test_request_policies\.ahk:\d+\. ") > 0, Lines[1])
		AssertFalse(InStr(Lines[1], "private text"), "without what it was handed")
		Refuse(Text) {
			throw Error("broken")
		}
	}
}
Test("request policy: an error in an answer's handler is logged with its place", _LRPC_Callbacks)
