; tests/unit/ai/api/remote/test_remote_request_edges.ahk

; ==============================================================================
; MODULE: Remote Request Edges (Windows)
; DESCRIPTION:
; What a request keeps of the caller that asked for it: its withdrawal at any
; step, the shared budget when it names none, and the end of a Backboard
; exchange. The fixtures are those of test_remote_fixtures.ahk.
;
; ROOT CAUSE ENCODED:
; A caller that left must hear nothing: an answer painted for a prediction the
; user typed over looks like the assistant ignoring them.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ A caller that left =======
; =====================================
; =====================================

; A caller that is there when it asks, and gone right after.
_RRE_LeavesAfterAsking() {
	State := { Asked: 0 }
	return () => (State.Asked += 1) == 1
}

_RRE_LeftBeforeTheRefusal() {
	_LRL_Run(_Unknown)
	_LRL_Run(_Paused)
	_Unknown(Fx) {
		global _LLM_Remote_Async
		Id := _LRL_Generate(Fx, _LRL_Entry("no such provider"), "", "", "", 0, _RRE_LeavesAfterAsking())
		AssertTrue(Id > 0, "the prediction was taken")
		AssertFalse(_LLM_Remote_Async.Has(Id), "and given up")
		AssertEqual(0, Fx.Calls.Length, "its caller, gone, is not told")
	}
	; A paused driver starts no transport: the request fails on the spot.
	_Paused(Fx) {
		global _LLM_Remote_Async
		Suspend(true)
		try Id := _LRL_PostBody(Fx, _LRL_Resolved(), 0, "", 0, _RRE_LeavesAfterAsking())
		finally Suspend(false)
		AssertFalse(_LLM_Remote_Async.Has(Id), "a body sent during a pause is given up")
		AssertEqual(0, Fx.Calls.Length, "and its caller, gone, is not told")
	}
}
Test("remote edge: a caller that left hears nothing of a request refused at once", _RRE_LeftBeforeTheRefusal)

; Each reason to refuse is enough, and is found before the caller is asked.
_RRE_AdmissionOrder() {
	for Mode in ["unowned", "cancelled", "paused"]
		_LRL_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async
		State := { Asked: 0 }
		Entry := _LRL_Reserve(Fx, 401, 1000, () => (State.Asked += 1, true))
		AssertTrue(_LLMRemote_RequestAdmitted(401, Entry), "a live request")
		AssertEqual(1, State.Asked)
		if Mode == "unowned"
			_LLM_Remote_Async.Delete(401)
		if Mode == "cancelled"
			Entry["cancelled"] := true
		Suspend(Mode == "paused")
		try AssertFalse(_LLMRemote_RequestAdmitted(401, Entry), Mode)
		finally Suspend(false)
		AssertEqual(1, State.Asked, Mode . ": the caller is not asked for a request that is over")
	}
}
Test("remote edge: a request that is over does not ask its caller", _RRE_AdmissionOrder)

; An exchange hears that its request is over, unless the answer is on its way.
_RRE_RetiredChild() {
	_LRL_Run(_Body)
	_Body(Fx) {
		Told := []
		_LTSO_With([[_LLMRemote_BackboardChildRetired, (Self, Id, Entry) => Told.Push(Id)]], _Deletes)
		AssertEqual("501|503", _LMCT_Joined(Told))
		_Deletes() {
			_LLMRemote_DeleteOwned(501, _LRL_Reserve(Fx, 501))
			_LLMRemote_DeleteOwned(502, _LRL_Reserve(Fx, 502), true)
			Cancelled := _LRL_Reserve(Fx, 503)
			Cancelled["cancelled"] := true
			_LLMRemote_DeleteOwned(503, Cancelled, true)
		}
	}
}
Test("remote edge: an exchange is told of a request that ends without an answer", _RRE_RetiredChild)

; Runs Body with every retirement recorded: whether an answer was still owed.
_RRE_Owed(Body) {
	Owed := []
	_LTSO_With([[_LLMRemote_DeleteOwned, (Self, Id, Entry, Pending := false) => (Owed.Push(Pending),
		(Func.Prototype.Call)(Self, Id, Entry, Pending))]], Body)
	return _LMCT_Joined(Owed)
}

_RRE_OwedAnswers() {
	for Row in [["refused", 22, 500, "{}"], ["empty", 0, 200, "{}"], ["answered", 0, 200, _LRP_ANSWER], ["late", 0, 0, ""]]
		_LRL_Run(_Curl.Bind(Row))
	_LRL_Run(_Access)
	_Curl(Row, Fx) {
		_LRP_Curl(Fx, Row[1] == "late" ? 5000 : 0, Row[1] == "late" ? 1 : 100000)
		if Row[1] != "late"
			_LRP_Receipt(Fx, Row[2], Row[3], true, Row[4])
		AssertEqual("1", _RRE_Owed(() => _LLMRemote_PollCurl(301, Fx.Port)), Row[1] . ": the caller is still owed an answer")
		AssertEqual(1, Fx.Calls.Length, Row[1] . ": which it gets")
	}
	_Access(Fx) {
		Entry := _LRL_Reserve(Fx, 402)
		AssertEqual("1", _RRE_Owed(() => _LLMRemote_ResumeAfterAccess(402, Entry, Entry["on_fail"], (*) => 0, false, Map("status", 401))))
		_LRL_AssertFailed(Fx, "token_exchange", "a refused access token", 401)
	}
}
Test("remote edge: a request ends with its answer still owed to the caller", _RRE_OwedAnswers)





; ==================================
; ==================================
; ======= 2/ Omitted budgets =======
; ==================================
; ==================================

_RRE_SharedBudget() {
	_LRL_Run(_Body)
	_LRB_Run(_Exchanges)
	_Body(Fx) {
		global _LLM_Remote_Async
		Entry := _LLM_Remote_Async[_LRL_PostBody(Fx, _LRL_Resolved())]
		AssertEqual(20000, Entry["timeout_ms"], "a body without a budget")
		AssertEqual("", Entry["kind"], "nor a kind a cancel could spare")
	}
	_Exchanges(Fx) {
		Nothing := (*) => 0
		LLM_RemoteBackboard_Async(_LRB_Resolved(), _LRB_Spec(), Nothing, Nothing)
		LLM_RemoteBackboardChat_Async(_LRB_Resolved("another key"), "s", "t", Nothing, Nothing)
		LLM_RemoteDecisions_Async(_LRL_Resolved("decisions"), "S", Map("q", Map("type", "choice", "instructions", "I")), Nothing, Nothing)
		AssertEqual(3, Fx.Posts.Length)
		for Post in Fx.Posts {
			AssertEqual(0, Post.TimeoutMs, "post " . A_Index . " leaves the budget to the transport")
			AssertEqual("", Post.Kind, "post " . A_Index . " has no kind a cancel could spare")
		}
	}
}
Test("remote edge: a request that names no budget has the shared one", _RRE_SharedBudget)





; =========================================
; =========================================
; ======= 3/ The end of an exchange =======
; =========================================
; =========================================

_RRE_ExchangeEnds() {
	_LRB_Run(_Refused)
	_LRB_Run(_Raised)
	_LRL_Run(_Unbound)
	_Refused(Fx) {
		global _LLM_Remote_BackboardExchanges
		_LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec())
		AssertEqual(1, _LRL_Logged(Fx, "INFO", "Backboard: creating the driver's assistant for this key."))
		AssertEqual(1, _LLM_Remote_BackboardExchanges.Count, "an exchange is open")
		Fx.Posts[1].OnFail.Call(_LLMRemote_FailInfo("timeout"))
		AssertEqual(0, _LLM_Remote_BackboardExchanges.Count, "a creation that fails closes it")
		_LRL_AssertFailed(Fx, "timeout", "the creation")
	}
	_Raised(Fx) {
		Retired := []
		_LTSO_With([[_LLMRemote_BackboardPost, (Self, Args*) => _LRC_Raise("no transport")],
			[_LLMRemote_BackboardRetire, (Self, Owner, Cancel := false) => Retired.Push(Cancel)]],
			() => AssertEqual("no transport", _LRL_Raised(() => _LRB_Send(Fx, _LRB_Resolved(), _LRB_Spec()), "a post that raises").Message))
		AssertEqual("1", _LMCT_Joined(Retired), "its request, if any, is canceled with it")
	}
	; A body whose exchange is already over is dropped before anything leaves.
	_Unbound(Fx) {
		global _LLM_Remote_Async
		Offered := []
		_LTSO_With([[_LLMRemote_BackboardBindChild, (Self, Owner, Stage, Id, Entry, Args*) => (Offered.Push(Entry), false)]],
			() => _LRL_PostBody(Fx, _LRL_Resolved(), 0, "", Map("owner", 0)))
		AssertEqual(true, Offered[1]["cancelled"], "whoever holds it sees it is over")
		AssertEqual(0, _LLM_Remote_Async.Count + Fx.Https.Length, "nothing is kept or sent")
	}
}
Test("remote edge: an exchange that cannot go on is closed with its request", _RRE_ExchangeEnds)

; The log names the callback that raised, whoever called it.
_RRE_NamedCallbacks() {
	_LRL_Run(_Body)
	_Body(Fx) {
		OnSuccess := _LRL_Heard.Bind(Fx, "on_success"), OnFail := _LRL_Heard.Bind(Fx, "on_fail")
		_LLMRemote_OnBackboardAssistant(0, _LRB_Resolved(), "key", _LRB_Spec(), OnSuccess, OnFail, "", 0, "{}")
		_LRL_AssertFailed(Fx, "backboard_assistant", "a creation without an id")
		Fx.Calls := [], Fx.Lines := []
		_LLMRemote_OnJsonObject(OnSuccess, OnFail, '{"a":1}')
		_LRL_AssertSucceeded(Fx, Fx.Calls[1].Args[1], "an object")
		AssertEqual(1, Fx.Calls[1].Args[1]["a"])
		AssertEqual("", Fx.Calls[1].Args[2], "its usage is unknown when the transport told none")
		Fx.Calls := []
		_LLMRemote_OnDecisions(OnSuccess, OnFail, Map("answers", Map("q", 1)))
		AssertEqual("", Fx.Calls[1].Args[2], "so is that of a decision")
		Fx.Calls := []
		_LLMRemote_OnBackboardChat(OnSuccess, OnFail, Map("content", "oui"))
		AssertEqual("oui|", Fx.Calls[1].Args[1] . "|" . Fx.Calls[1].Args[2], "and of a chat")
	}
}
Test("remote edge: a callback that raises is named in the log", _RRE_NamedCallbacks)
