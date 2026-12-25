; tests/unit/ai/servers/test_local_server_models_answers.ahk

; ==============================================================================
; MODULE: Owned Models Request Answer Tests
; DESCRIPTION:
; Checks the exact receipt of each outcome of a models request: a request that never
; runs, an answer, a refusal, the time limit and a failing poll, each also when the
; probe is superseded or the driver paused at the verdict.
; The scripted ports load from test_local_server_models_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ Requests That Never Run =======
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
; ======= 2/ Answers =======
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
