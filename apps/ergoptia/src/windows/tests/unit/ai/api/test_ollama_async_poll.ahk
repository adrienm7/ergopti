; tests/unit/ai/api/test_ollama_async_poll.ahk

; ==============================================================================
; MODULE: Ollama Async Poll Tests
; DESCRIPTION:
; Each poll reads the terminal files of one curl child and ends its request, or
; arms the next poll. The cases give the poll a terminal, a cancellation, a
; deadline or a lost slot at each of its steps, and check the single answer the
; caller gets, the files and process left, and the parked request that follows.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recorded boundaries =======
; ======================================
; ======================================

_OAPO_Terminal(Body, Status := 200, Exit := 0) {
	return Map("complete", true, "exit", Exit, "status", Status, "body_read", true, "body", Body)
}

global _OAPO_ANSWER := '{"message":{"content":"answer"}}'

; One request 7001 with its poll; OnRead and OnCleanup run inside those steps.
class _OAPO_Poll {
	__New(S, Terminal, Fields*) {
		this.S := S, this.Terminal := Terminal, this.OnRead := 0, this.OnCleanup := 0
		this.Owner := S.Owner(Terminal is Map && Terminal["complete"] ? 0 : "")
		this.Entry := S.Entry(7001, "process_owner", this.Owner)
		_OAAD_With(this.Entry, Fields)
		this.Port := Map("read_terminal", ObjBindMethod(this, "Read"), "cleanup", ObjBindMethod(this, "Cleanup"))
	}

	Read(StatusPath, ExitPath, BodyPath) {
		this.S.Events.Push(StatusPath == this.Entry["tmp_status"] && ExitPath == this.Entry["tmp_exit"]
			&& BodyPath == this.Entry["tmp_stdout"] ? "read" : "read elsewhere")
		if this.OnRead
			this.OnRead.Call()
		return this.Terminal ? this.Terminal : Map("complete", false, "exit", -1, "status", 0, "body_read", false, "body", "")
	}

	Cleanup(Entry) {
		this.S.Events.Push(Entry == this.Entry ? "clean" : "clean elsewhere")
		if this.OnCleanup
			this.OnCleanup.Call()
	}

	Go() {
		_LLM_Ollama_PollCurl(7001, this.Port)
	}
}

; Polls once behind a parked request and checks that the slot goes to it.
_OAPO_Ends(S, Poll, Expected, Note) {
	global _LLM_Ollama_Async
	S.Park()
	Poll.Go()
	S.Happened(Expected, Note)
	AssertFalse(_LLM_Ollama_Async.Has(7001), Note . ": the slot is released")
	AssertEqual(true, Poll.Owner["released"], Note . ": the process is released")
	S.AssertDrained(Note)
	S.Timers := [], S.Logs := []
	_LLM_Ollama_Async.Delete(7900)
}





; =================================
; =================================
; ======= 2/ Finished child =======
; =================================
; =================================

_OAPO_FinishedChildAnswersOnce(S) {
	global _OAPO_ANSWER, _LLM_Ollama_IsReady
	_LLM_Ollama_PollCurl(7001)
	S.Armed("", "an unknown request")
	_OAPO_Ends(S, _OAPO_Poll(S, _OAPO_Terminal(_OAPO_ANSWER)), "read | clean | on_success(answer) | named on_success", "an answer")
	AssertEqual(true, _LLM_Ollama_IsReady, "a success marks the model ready")
	; A finished child wins over the deadline.
	_OAPO_Ends(S, _OAPO_Poll(S, _OAPO_Terminal(_OAPO_ANSWER), "start_tick", A_TickCount - 100000, "timeout_ms", 1),
		"read | clean | on_success(answer) | named on_success", "a late answer")
}
Test("Ollama poll: a finished child answers once and frees the slot", _OAAD_In.Bind(_OAPO_FinishedChildAnswersOnce))

_OAPO_FailedChildSaysHow(S) {
	Poll := _OAPO_Poll(S, _OAPO_Terminal("four", 500, 7))
	Poll.Go()
	S.Happened("read | clean | on_fail() | named on_fail", "a failed transfer")
	S.Logged("warn|LLM.ollama|curl terminal failure (exit=7, status=500, body_chars=4).")
	for Terminal in [_OAPO_Terminal("four", 500), _OAPO_Terminal("four", 200, 7), _OAPO_Terminal(""), _OAPO_Terminal("", 500)]
		_OAPO_Ends(S, _OAPO_Poll(S, Terminal), "read | clean | on_fail() | named on_fail", "failure " . A_Index)
}
Test("Ollama poll: a failed child fails once and is logged", _OAAD_In.Bind(_OAPO_FailedChildSaysHow))

_OAPO_RemovedModelIsNamed(S) {
	Removed := _OAPO_Terminal('{"error":"model ' . "'M:2B'" . ' not found"}', 404)
	Before := "read | clean | "
	Named := "on_fail({base_url=http://127.0.0.1:11,model=m:2b,reason=model_missing}) | named on_fail"
	_OAPO_Ends(S, _OAPO_Poll(S, Removed, "presence_admitted", true, "presence_model", "m:2b"), Before . Named,
		"the requested model, in the spelling of the request")
	_OAPO_Ends(S, _OAPO_Poll(S, Removed, "presence_admitted", true, "presence_model", "other"),
		Before . "on_fail({reason=model_identity_mismatch}) | named on_fail", "another model")
	_OAPO_Ends(S, _OAPO_Poll(S, Removed), Before . "on_fail() | named on_fail", "a request that never checked its model")
	_OAPO_Ends(S, _OAPO_Poll(S, _OAPO_Terminal('{"error":"no such path"}', 404), "presence_admitted", true, "presence_model", "m:2b"),
		Before . "on_fail() | named on_fail", "another refusal")
}
Test("Ollama poll: only the requested model can be reported missing", _OAAD_In.Bind(_OAPO_RemovedModelIsNamed))

; A child that finished is released without being killed, whatever became of its request.
_OAPO_FinishedAfterAStop(S) {
	global _OAPO_ANSWER, _LLM_Ollama_Async
	for Terminal in [_OAPO_Terminal(_OAPO_ANSWER), _OAPO_Terminal("four", 500)] {
		Note := A_Index == 1 ? "answer" : "failure"
		_OAPO_Ends(S, _OAPO_Poll(S, Terminal, "cancelled", true), "read | clean", "cancelled before the " . Note)
		_OAPO_Ends(S, _OAPO_Poll(S, Terminal, "requester_current", (*) => false), "read | clean", "withdrawn before the " . Note)
		; The requester is asked twice before the read and twice after it.
		_OAPO_Ends(S, _OAPO_Poll(S, Terminal, "requester_current", S.Script(true, true, false, true)), "read | clean",
			"withdrawn during the read of the " . Note)
		Poll := _OAPO_Poll(S, Terminal)
		Poll.OnRead := (*) => Poll.Entry["cancelled"] := true
		_OAPO_Ends(S, Poll, "read | clean", "cancelled during the read of the " . Note)
		Poll := _OAPO_Poll(S, Terminal)
		Poll.OnCleanup := (*) => Poll.Entry["cancelled"] := true
		_OAPO_Ends(S, Poll, "read | clean", "cancelled during the cleanup of the " . Note)
		Poll := _OAPO_Poll(S, Terminal)
		Poll.OnCleanup := (*) => _LLM_Ollama_Async.Delete(7001)
		_OAPO_Ends(S, Poll, "read | clean", "removed during the cleanup of the " . Note)
		; A successor keeps the slot, so the parked request keeps waiting.
		Poll := _OAPO_Poll(S, Terminal), Successor := Map()
		Poll.OnCleanup := (*) => _LLM_Ollama_Async[7001] := Successor
		S.Park()
		Poll.Go()
		S.Happened("read | clean", "replaced during the cleanup of the " . Note)
		AssertEqual(Successor, _LLM_Ollama_Async[7001])
		S.AssertParked("a successor holds the slot")
	}
}
Test("Ollama poll: a stopped request gets no answer from its child", _OAAD_In.Bind(_OAPO_FinishedAfterAStop))





; ================================
; ================================
; ======= 3/ Running child =======
; ================================
; ================================

_OAPO_RunningChildIsPolledAgain(S) {
	global _LLM_Ollama_Async, _OAPO_ANSWER
	Poll := _OAPO_Poll(S, 0)
	Poll.Go()
	S.Happened("read", "a running child")
	S.Armed("-37", "one poll later")
	AssertTrue(_LLM_Ollama_Async.Has(7001))
	Poll.Terminal := _OAPO_Terminal(_OAPO_ANSWER)
	Poll.Owner["terminal"] := Map("exit", 0)
	S.Fire()
	S.Happened("read | clean | on_success(answer) | named on_success", "the next poll keeps the same boundaries")
	; A request without all its files or without a deadline is polled on.
	for Key in ["tmp_status", "tmp_exit", "tmp_stdout"] {
		Poll := _OAPO_Poll(S, _OAPO_Terminal(_OAPO_ANSWER), Key, unset)
		Poll.Go()
		S.Happened("", "without " . Key . " nothing is read")
		S.Armed("-37", "without " . Key)
		S.Timers := []
	}
	for Key in ["start_tick", "timeout_ms"] {
		Poll := _OAPO_Poll(S, 0, "start_tick", A_TickCount - 100000, "timeout_ms", 1, Key, unset)
		Poll.Go()
		S.Happened("read", "without " . Key)
		S.Armed("-37", "without " . Key . " there is no deadline")
		S.Timers := []
	}
}
Test("Ollama poll: a running child is polled again", _OAAD_In.Bind(_OAPO_RunningChildIsPolledAgain))

_OAPO_RunningChildIsStopped(S) {
	global _LLM_Ollama_Async
	Stopped := "read | terminate | clean"
	Late := ["start_tick", A_TickCount - 100000, "timeout_ms", 1]
	_OAPO_Ends(S, _OAPO_Poll(S, 0, "cancelled", true), Stopped, "cancelled")
	_OAPO_Ends(S, _OAPO_Poll(S, 0, "requester_current", (*) => false), Stopped, "withdrawn")
	Poll := _OAPO_Poll(S, 0, Late*)
	Poll.Go()
	S.Happened(Stopped . " | on_fail() | named on_fail", "past its deadline")
	AssertEqual(1, S.Logs.Length)
	AssertTrue(RegExMatch(S.Logs[1], "^warn\|LLM\.ollama\|curl request timed out after 1\d{5} ms\.$") > 0, "logged: " . S.Logs[1])
	_OAPO_Ends(S, _OAPO_Poll(S, 0, Late*), Stopped . " | on_fail() | named on_fail", "past its deadline")
	Poll := _OAPO_Poll(S, 0, Late*)
	Poll.OnCleanup := (*) => Poll.Entry["cancelled"] := true
	_OAPO_Ends(S, Poll, Stopped, "cancelled during the cleanup")
	Poll := _OAPO_Poll(S, 0, Late*)
	Poll.OnCleanup := (*) => _LLM_Ollama_Async.Delete(7001)
	_OAPO_Ends(S, Poll, Stopped, "removed during the cleanup")
}
Test("Ollama poll: a stopped or late child is killed and told once", _OAAD_In.Bind(_OAPO_RunningChildIsStopped))





; ==============================
; ==============================
; ======= 4/ Answer text =======
; ==============================
; ==============================

_OAPO_Parse(S, Body, Entry := "") {
	_LLM_OllamaParseAsyncBody(Body, S.Cb("on_success"), S.Cb("on_fail"), Entry)
}

_OAPO_AnswerTextIsDelivered(S) {
	global _LLM_Ollama_IsReady, _OAPO_ANSWER
	_OAPO_Parse(S, _OAPO_ANSWER)
	S.Happened("on_success(answer) | named on_success", "without an entry")
	AssertEqual(true, _LLM_Ollama_IsReady)
	S.Logs := []
	Text := ""
	loop 7
		Text .= "0123456789"
	for Length in [60, 61] {
		_OAPO_Parse(S, '{"response":"' . SubStr(Text, 1, Length) . '"}', Map("requester_current", 0))
		S.Happened("on_success(" . SubStr(Text, 1, Length) . ") | named on_success", Length . " characters")
		S.Logged("info|LLM.ollama|Prediction received (" . Length . " chars): «" . SubStr(Text, 1, 60) . (Length == 61 ? "…" : "") . "».")
	}
	_OAPO_Parse(S, _OAPO_ANSWER, Map("requester_current", 0, "redact", true))
	S.Happened("on_success(answer) | named on_success", "a private answer")
	S.Logged("info|LLM.ollama|Prediction received (6 chars): «…».")
}
Test("Ollama answer: the text is delivered and quoted within bounds", _OAAD_In.Bind(_OAPO_AnswerTextIsDelivered))

_OAPO_EmptyAnswerIsAFailure(S) {
	global _LLM_Ollama_IsReady
	Failure := "on_fail({error=1,message=empty prediction}) | named on_fail"
	Head := "warn|LLM.ollama|Ollama returned an empty prediction (parse miss"
	Body := '{"pad":"'
	while StrLen(Body) < 118
		Body .= "x"
	for Length in [120, 121] {
		Reply := Body . (Length == 121 ? "x" : "") . '"}'
		AssertEqual(Length, StrLen(Reply), "the fixture has the length it says")
		_OAPO_Parse(S, Reply)
		S.Happened(Failure, Length . " characters")
		S.Logged(Head . "). Body: «" . SubStr(Reply, 1, 120) . (Length == 121 ? "…" : "") . "».")
	}
	_OAPO_Parse(S, "{}", Map("requester_current", 0))
	S.Logged(Head . "). Body: «{}».")
	_OAPO_Parse(S, "{}", Map("requester_current", 0, "payload_snip", "sent"))
	S.Logged(Head . "). Body: «{}». Payload: «sent».")
	S.Happened(Failure . " | " . Failure, "short answers")
	_OAPO_Parse(S, "{}", Map("requester_current", 0, "payload_snip", "sent", "redact", true))
	S.Happened(Failure, "a private answer")
	S.Logged(Head . "; body_chars=2).")
	_OAPO_Parse(S, '{"error":"model failed"}')
	S.Happened("on_fail({error=1,message=Ollama error: model failed}) | named on_fail", "a provider error")
	S.Logged("warn|LLM.ollama|Ollama response parse failed: Ollama error: model failed.")
	AssertEqual(false, _LLM_Ollama_IsReady, "a failure does not mark the model ready")
}
Test("Ollama answer: an empty or refused text is a typed failure", _OAAD_In.Bind(_OAPO_EmptyAnswerIsAFailure))

; The requester is asked twice at each step: before the parse, after it, after the ready mark.
_OAPO_WithdrawnAnswerIsSilent(S) {
	global _LLM_Ollama_IsReady, _OAPO_ANSWER
	for Vector in [[[false, true], false], [[true, true, false, true], false], [[true, true, true, true, false], true]] {
		_LLM_Ollama_IsReady := false
		_OAPO_Parse(S, _OAPO_ANSWER, Map("requester_current", S.Script(Vector[1]*)))
		S.Happened("", "withdrawn at step " . A_Index)
		AssertEqual(Vector[2], _LLM_Ollama_IsReady, "ready after step " . A_Index)
	}
	_OAPO_Parse(S, "{}", Map("requester_current", (*) => false))
	S.Happened("", "a withdrawn failure")
}
Test("Ollama answer: a withdrawn requester receives nothing", _OAAD_In.Bind(_OAPO_WithdrawnAnswerIsSilent))





; ==============================
; ==============================
; ======= 5/ Health poll =======
; ==============================
; ==============================

; A WinHTTP-like request whose readiness and answer are given.
class _OAPO_Http {
	__New(S, Ready) {
		this.S := S, this.Ready := Ready
	}

	WaitForResponse(Seconds) {
		this.S.Events.Push("wait " . Seconds)
		if this.Ready is String
			throw Error(this.Ready)
		return this.Ready
	}

	Abort() {
		this.S.Events.Push("abort")
	}

	Status => 204

	ResponseText {
		get {
			if this.HasOwnProp("Unreadable")
				throw Error("no body")
			return "body"
		}
	}
}

_OAPO_HealthPollAnswersOnce(S) {
	Ok := S.Cb("on_ok"), Err := S.Cb("on_err")
	_LLM_Ollama_PollGeneric(_OAPO_Http(S, true), Ok, Err)
	S.Happened("wait 0 | on_ok(204,body) | named on_ok", "a ready answer")
	Http := _OAPO_Http(S, true), Http.Unreadable := true
	_LLM_Ollama_PollGeneric(Http, Ok, Err)
	S.Happened("wait 0 | on_err() | named on_err", "an unreadable answer")
	_LLM_Ollama_PollGeneric(_OAPO_Http(S, "dropped"), Ok, Err)
	S.Happened("wait 0 | abort | on_err() | named on_err", "a dropped connection")
	S.Logged("warn|LLM.ollama|WaitForResponse threw COM error in poll — abandoning: dropped")
	_LLM_Ollama_PollGeneric(_OAPO_Http(S, false), Ok, Err, A_TickCount - 100000, 1)
	S.Happened("wait 0 | abort | on_err() | named on_err", "a late answer")
	S.Armed("", "an answered poll arms nothing")
}
Test("Ollama health poll: every end is told once", _OAAD_In.Bind(_OAPO_HealthPollAnswersOnce))

; The deadline is observed where it is judged: which start and which limit it is given.
_OAPO_HealthPollDefaults(S) {
	Judged := []
	S.Replace(_LLM_DeadlineExpired, (Self, Start, Limit) => (Judged.Push({Start: Start, Limit: Limit}), false))
	Http := _OAPO_Http(S, false)
	Before := A_TickCount
	_LLM_Ollama_PollGeneric(Http, 0, 0)
	AssertTrue(Judged[1].Start >= Before && Judged[1].Start <= A_TickCount, "the wait starts now")
	AssertEqual(3000, Judged[1].Limit, "three seconds at most")
	S.Armed("-37", "at the common pace")
	S.Fire()
	AssertEqual(Judged[1].Start, Judged[2].Start, "the next poll keeps the start")
	AssertEqual(3000, Judged[2].Limit, "and the limit")
	S.Armed("-37", "and the pace")
	S.Timers := []
	_LLM_Ollama_PollGeneric(Http, 0, 0, 1, 1, 1)
	AssertEqual(1, Judged[3].Start, "a given start is kept")
	AssertEqual(1, Judged[3].Limit, "a given limit is kept")
	S.Armed("-1", "a given pace is kept")
}
Test("Ollama health poll: the start, the limit and the pace have defaults", _OAAD_In.Bind(_OAPO_HealthPollDefaults))
