; tests/unit/core/network/refusals/test_request_during_pause.ahk

; ==============================================================================
; MODULE: Request During A Pause
; DESCRIPTION:
; A pause stops every request, except the one its owner allowed because a person
; asked for it. These tests take such a request from its dispatch to its answer,
; with the child played by the test as in the exchange tests. The runner holds back
; the end of a child during a pause, so the child must be allowed before it starts.
; ==============================================================================

#Requires AutoHotkey v2.0

; The child of one request, which writes down what its owner asks of it.
class _ReqPauseWorker extends _ReqExWorker {
	__New() {
		super.__New()
		this.Asked := ""
	}

	Spawn(Request, Args*) {
		Handle := super.Spawn(Request, Args*)
		Start := Handle.start
		Handle.start := (*) => (this.Asked .= "start ", Start(Handle))
		Handle.allowWhileSuspended := (*) => (this.Asked .= "allow ", true)
		return Handle
	}

	; Writes a whole answer and ends, as the runner says it.
	Answer(Request) {
		FileAppend("HTTP/1.1 200 OK`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
		FileAppend("the answer", Request.BodyPath, "UTF-8-RAW")
		this.OnDone.Call(0, _ReqEx_Receipt(200), "")
	}
}

; Runs Body over the request state of its own, awake before it and as it was after it.
_ReqPause_In(Body) {
	Was := A_IsSuspended
	Suspend(false)
	try _ReqEx_In((*) => Body.Call())
	finally Suspend(Was)
}

_ReqPause_New(Worker, Allowed) {
	Request := _ReqEx_New(Worker)
	if Allowed
		Request.SetAllowWhileSuspended()
	return Request
}

; The request is taken to its answer, the pause beginning before the step named.
_ReqPause_Finishes() {
	for PauseBefore in ["dispatch", "admission", "answer"] {
		Suspend(false)
		Worker := _ReqPauseWorker(), Request := _ReqPause_New(Worker, true)
		if PauseBefore == "dispatch"
			Suspend(true)
		AssertEqual(true, Request.Send(), "leaves, paused before " . PauseBefore)
		AssertEqual("allow start ", Worker.Asked, "its child is allowed before it starts")
		if PauseBefore == "admission"
			Suspend(true)
		Worker.Admit(Request)
		AssertTrue(Request.ManagedPayloadPublished, "its child is given what to send, paused before " . PauseBefore)
		if PauseBefore == "answer"
			Suspend(true)
		Worker.Answer(Request)
		AssertTrue(A_IsSuspended, "the pause goes on")
		AssertTrue(Request.WaitForResponse(), "complete, paused before " . PauseBefore)
		AssertFalse(Request.Aborted)
		AssertEqual(200, Request.Status)
		AssertEqual("the answer", Request.ResponseText)
		AssertEqual(1, _HTTP_ManagedWait(Request), "its owner takes the answer, paused before " . PauseBefore)
		AssertFalse(Request.ManagedPauseRevoked)
	}
}
Test("request during a pause: the one allowed leaves, runs and answers (http-allow-while-suspended)",
	() => _ReqPause_In(_ReqPause_Finishes))

_ReqPause_Refused() {
	Suspend(true)
	Worker := _ReqPauseWorker(), Request := _ReqPause_New(Worker, false)
	AssertEqual(false, Request.Send(), "does not leave")
	AssertEqual(0, Worker.Spawns, "no child starts")
	AssertTrue(Request.Aborted && Request.ManagedPauseRevoked, "the pause is the cause")
	Suspend(false)

	Request := _ReqPause_New(Worker, false)
	AssertEqual(true, Request.Send())
	AssertEqual("start ", Worker.Asked, "nothing more is asked of its child")
	Worker.Admit(Request)
	Suspend(true)
	Worker.Answer(Request)
	AssertTrue(Request.Aborted, "an answer that comes during the pause is dropped")
	AssertEqual(0, Request.Status)
	AssertTrue(Request.ManagedPauseRevoked)
	Suspend(false)

	Request := _ReqPause_New(Worker, false), Request.Send()
	Suspend(true)
	AssertEqual(false, _HTTP_ManagedWait(Request), "an owner that waits is told no")
	AssertTrue(Request.Aborted && Request.ManagedPauseRevoked)
}
Test("request during a pause: any other one is stopped as before (http-allow-while-suspended)",
	() => _ReqPause_In(_ReqPause_Refused))

_ReqPause_OwnOption() {
	First := _ReqPauseWorker(), Second := _ReqPauseWorker()
	Allowed := _ReqPause_New(First, true), Next := _ReqPause_New(Second, false)
	AssertTrue(Allowed.AllowWhileSuspended)
	AssertFalse(Next.AllowWhileSuspended, "the next request has its own")
	Suspend(true)
	AssertEqual(true, Allowed.Send())
	AssertEqual(false, Next.Send(), "and is refused beside the allowed one")
	AssertEqual("1 0", First.Spawns . " " . Second.Spawns)
	AssertEqual("Whether a pause stops the request must be set before dispatch.",
		_ReqRef_Words(() => Allowed.SetAllowWhileSuspended(false)))
	AssertTrue(Allowed.AllowWhileSuspended, "a request under way keeps its own")
	Allowed.Abort()

	Taken := _ReqPause_New(Second, true)
	Taken.SetAllowWhileSuspended(false)
	AssertEqual(false, Taken.Send(), "the option can be taken back before")
	AssertEqual("Whether a pause stops the request must be true or false.",
		_ReqRef_Words(() => _ReqPause_New(Second, false).SetAllowWhileSuspended("yes")))
}
Test("request during a pause: the option belongs to one request (http-allow-while-suspended)",
	() => _ReqPause_In(_ReqPause_OwnOption))

_ReqPause_OtherEnds() {
	Wanted := true
	Worker := _ReqPauseWorker(), Request := _ReqPause_New(Worker, true)
	Request.SetManagedRouting(0, () => Wanted)
	Suspend(true)
	AssertEqual(true, Request.Send())
	Wanted := false
	AssertEqual(false, _HTTP_ManagedWait(Request), "its owner still ends it")
	AssertTrue(Request.Aborted)
	AssertFalse(Request.ManagedPauseRevoked, "and the pause is not blamed")
	Spent := _ReqPause_New(Worker, true)
	Spent.SetDeadline(A_TickCount - 100, 100)
	AssertEqual(false, Spent.Send(), "so does its deadline")
	AssertFalse(Spent.ManagedPauseRevoked)
}
Test("request during a pause: its owner and its deadline still end the allowed one (http-allow-while-suspended)",
	() => _ReqPause_In(_ReqPause_OtherEnds))
