; tests/unit/ai/api/test_backboard_exchange_ownership.ahk

; ==============================================================================
; MODULE: Backboard Exchange, Who Owns What
; DESCRIPTION:
; The owner that keeps one cancellation handle over Backboard's two requests,
; step by step: who is current, whom the requester still admits, which request
; belongs to which stage, what an ending releases, and which callback hears of
; it. The requests are real reservations of the remote registry; no transport is
; opened, since what each step does to a reservation is the whole question.
;
; ROOT CAUSE ENCODED:
; A step that keeps a retired owner delivers a prediction for text the user has
; already changed; one that forgets its request leaves it running unseen.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

; Runs Body() on empty registries, with no transport, and puts everything back.
_LBBO_Run(Body) {
	global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges, _LLM_Remote_RetryOf, _LLM_Remote_PostBodyFn
	Saved := { Async: _LLM_Remote_Async, Exchanges: _LLM_Remote_BackboardExchanges, Retry: _LLM_Remote_RetryOf,
		Post: _LLM_Remote_PostBodyFn, Critical: Critical("Off") }
	try {
		_LLM_Remote_Async := Map(), _LLM_Remote_BackboardExchanges := Map(), _LLM_Remote_RetryOf := Map()
		_LLM_Remote_PostBodyFn := (*) => Assert(false, "no request was to be sent")
		Body()
		AssertEqual(0, A_IsCritical, "the thread is interruptible again")
	} finally {
		_LLM_Remote_Async := Saved.Async, _LLM_Remote_BackboardExchanges := Saved.Exchanges
		_LLM_Remote_RetryOf := Saved.Retry, _LLM_Remote_PostBodyFn := Saved.Post
		Critical(Saved.Critical)
	}
}

; An owner whose callbacks write what they hear in Heard.
_LBBO_Owner(Heard := [], CurrentFn := 0, Kind := "prediction") {
	return _LLMRemote_BackboardBegin((Text, Usage) => Heard.Push("ok " . Text . "/" . Usage),
		(Info) => Heard.Push("failed " . Info), Kind, CurrentFn)
}

_LBBO_Stage(Owner) {
	Owner["stage"] := Map("owner", Owner, "child", 0, "child_id", 0)
	return Owner["stage"]
}

global _LBBO_Success := (*) => 0
global _LBBO_Failure := (*) => 0

; A reservation of the registry.
_LBBO_Request(Id) {
	global _LBBO_Success, _LBBO_Failure
	return _LLMRemote_ReserveRequest(Id, _LBBO_Success, _LBBO_Failure, 1000, A_TickCount)
}

; An owner with a stage and its running request.
_LBBO_Bound(Id, Heard := [], CurrentFn := 0, Kind := "prediction") {
	global _LBBO_Success, _LBBO_Failure
	Owner := _LBBO_Owner(Heard, 0, Kind), Stage := _LBBO_Stage(Owner), Entry := _LBBO_Request(Id)
	AssertTrue(_LLMRemote_BackboardBindChild(Owner, Stage, Id, Entry, _LBBO_Success, _LBBO_Failure), "the request is bound")
	Owner["requester_current"] := CurrentFn
	return { Owner: Owner, Stage: Stage, Entry: Entry, Id: Id }
}

_LBBO_Throw(*) {
	throw Error("requester gone")
}

_LBBO_AssertThrows(Work, Text, Message) {
	Heard := ""
	try Work()
	catch as Err
		Heard := Err.Message
	AssertEqual(Text, Heard, Message)
}

_LBBO_AssertRetired(Pair, Message) {
	global _LLM_Remote_BackboardExchanges
	AssertFalse(_LLM_Remote_BackboardExchanges.Has(Pair.Owner["id"]), Message . ": the owner is gone")
	AssertEqual(true, Pair.Entry["cancelled"], Message . ": its request is cancelled")
}

_LBBO_AssertKept(Pair, Message) {
	AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), Message . ": the owner stays")
	AssertEqual(false, Pair.Entry["cancelled"], Message . ": its request runs on")
}





; ===============================
; ===============================
; ======= 2/ The owner ==========
; ===============================
; ===============================

_LBBO_Begin() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_BackboardExchanges, _LLM_Remote_AsyncCounter
		Last := _LLM_Remote_AsyncCounter
		First := _LBBO_Owner(), Second := _LBBO_Owner([], () => true, "api_test")
		AssertEqual(Last + 1, First["id"], "the next handle of the registry's counter")
		AssertEqual(Last + 2, Second["id"])
		AssertEqual(2, _LLM_Remote_BackboardExchanges.Count)
		AssertTrue(_LLM_Remote_BackboardExchanges[Last + 1] == First, "each under its own handle")
		AssertEqual("prediction", First["kind"])
		AssertEqual(0, First["stage"], "no request yet")
		for Bad in ["", "0", 1, 0.0, Map()]
			_LBBO_AssertThrows(_LBBO_Owner.Bind([], Bad), "Backboard requester admission must be callable or 0.",
				"a requester check that cannot be called: " . Type(Bad))
		AssertEqual(2, _LLM_Remote_BackboardExchanges.Count, "a refused one leaves nothing behind")
		AssertEqual(Last + 2, _LLM_Remote_AsyncCounter)
	}
}
Test("Backboard ownership: an exchange takes the next handle", _LBBO_Begin)

_LBBO_Current() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_BackboardExchanges
		Owner := _LBBO_Owner(), Stage := _LBBO_Stage(Owner), Id := Owner["id"]
		AssertEqual(true, _LLMRemote_BackboardCurrent(Owner))
		AssertEqual(true, _LLMRemote_BackboardStageCurrent(Owner, Stage))
		AssertEqual(false, _LLMRemote_BackboardStageCurrent(Owner, Map()), "another stage")
		AssertEqual(false, _LLMRemote_BackboardCurrent(0), "no owner")
		AssertEqual(false, _LLMRemote_BackboardStageCurrent(0, 0))
		_LLM_Remote_BackboardExchanges[Id] := Map("id", Id)
		AssertEqual(false, _LLMRemote_BackboardCurrent(Owner), "another owner under the same handle")
		AssertEqual(false, _LLMRemote_BackboardStageCurrent(Owner, Stage), "whose stage is no longer current either")
		_LLM_Remote_BackboardExchanges.Delete(Id)
		AssertEqual(false, _LLMRemote_BackboardCurrent(Owner), "a retired owner")
	}
}
Test("Backboard ownership: only the registered owner and its last stage are current", _LBBO_Current)

; Only a genuine true admits; a check that retires the exchange itself does not.
_LBBO_Admission() {
	_LBBO_Run(_Body)
	_Body() {
		Rows := [[0, true, "no requester to ask"], [() => true, true, "a requester still there"], [() => false, false, "one gone"],
			[() => 1.0, false, "a float"], [() => "1", false, "a text"], [() => 2, false, "another number"],
			[() => "", false, "nothing"]]
		for Row in Rows {
			Pair := _LBBO_Bound(9000 + A_Index, , Row[1])
			AssertEqual(Row[2], _LLMRemote_BackboardAdmitted(Pair.Owner), Row[3])
			_LBBO_AssertKept(Pair, Row[3] . ", only asked")
			AssertEqual(Row[2], _LLMRemote_BackboardRequireAdmission(Pair.Owner), Row[3] . ", required")
			if Row[2]
				_LBBO_AssertKept(Pair, Row[3])
			else
				_LBBO_AssertRetired(Pair, Row[3])
		}
		Pair := _LBBO_Bound(9100)
		Pair.Owner["requester_current"] := () => _LLMRemote_BackboardRetire(Pair.Owner)
		AssertEqual(false, _LLMRemote_BackboardAdmitted(Pair.Owner), "a check that answers true but ends the exchange")
		Asked := []
		Pair.Owner["requester_current"] := () => (Asked.Push(1), true)
		AssertEqual(false, _LLMRemote_BackboardAdmitted(Pair.Owner), "a retired exchange")
		AssertEqual(0, Asked.Length, "its requester is not asked")
		Pair := _LBBO_Bound(9101, , _LBBO_Throw)
		_LBBO_AssertThrows(() => _LLMRemote_BackboardRequireAdmission(Pair.Owner), "requester gone", "the fault reaches the caller")
		_LBBO_AssertRetired(Pair, "a check that throws")
	}
}
Test("Backboard ownership: a requester that is gone ends the exchange and its request", _LBBO_Admission)





; ===============================
; ===============================
; ======= 3/ Its request ========
; ===============================
; ===============================

_LBBO_Bind() {
	_LBBO_Run(_Body)
	_Body() {
		global _LBBO_Success, _LBBO_Failure, _LLM_Remote_Async
		Bind(Owner, Stage, Id, Entry, Success := _LBBO_Success, Failure := _LBBO_Failure) {
			return _LLMRemote_BackboardBindChild(Owner, Stage, Id, Entry, Success, Failure)
		}
		Pair := _LBBO_Bound(9200)
		AssertEqual(9200, Pair.Stage["child_id"])
		AssertTrue(Pair.Stage["child"] == Pair.Entry, "the stage knows its request")
		AssertTrue(Pair.Entry["backboard_exchange"] == Pair.Owner && Pair.Entry["backboard_stage"] == Pair.Stage, "and the request its stage")
		AssertEqual(true, Bind(Pair.Owner, Pair.Stage, 9200, Pair.Entry), "the same request again")
		_LBBO_AssertKept(Pair, "bound twice")

		Second := _LBBO_Request(9201)
		AssertEqual(false, Bind(Pair.Owner, Pair.Stage, 9201, Second), "a second request of one stage")
		AssertEqual(true, Second["cancelled"], "is cancelled")
		AssertTrue(Pair.Stage["child"] == Pair.Entry, "the first one stays")
		AssertFalse(Second.Has("backboard_exchange"))
		_LBBO_AssertKept(Pair, "a second request refused")

		Owner := _LBBO_Owner(), Stage := _LBBO_Stage(Owner)
		for Row in [[(*) => 0, _LBBO_Failure, "another success callback"], [_LBBO_Success, (*) => 0, "another failure callback"]] {
			Foreign := _LBBO_Request(9210 + A_Index)
			AssertEqual(false, Bind(Owner, Stage, 9210 + A_Index, Foreign, Row[1], Row[2]), Row[3])
			AssertEqual(false, Foreign["cancelled"], Row[3] . ": that request belongs to someone else")
		}
		AssertEqual(false, Bind(Owner, Stage, 9213, 0), "no request")
		AssertEqual(0, Stage["child"])

		Late := _LBBO_Request(9220)
		AssertEqual(false, Bind(Owner, Map("child", 0), 9220, Late), "a stage already replaced")
		AssertEqual(true, Late["cancelled"], "leaves no request running")

		Lost := _LBBO_Request(9221), Heir := _LBBO_Request(9221)
		AssertEqual(false, Bind(Owner, Stage, 9221, Lost), "a request another one replaced in the registry")
		AssertEqual(false, Heir["cancelled"], "whose heir is left alone")
		AssertEqual(0, Stage["child"])
		AssertEqual(true, _LLMRemote_BackboardCurrent(Owner), "none of this ends the exchange")

		Owner["requester_current"] := () => false
		Refused := _LBBO_Request(9222)
		AssertEqual(false, Bind(Owner, Stage, 9222, Refused), "a requester that is gone")
		AssertEqual(true, Refused["cancelled"])
		AssertEqual(false, _LLMRemote_BackboardCurrent(Owner))
	}
}
Test("Backboard ownership: a stage binds one request, its own", _LBBO_Bind)

_LBBO_DetachAndCancel() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_RetryOf
		Pair := _LBBO_Bound(9300)
		_LLMRemote_BackboardDetachChild(Pair.Stage)
		AssertEqual(0, Pair.Stage["child"])
		AssertFalse(Pair.Entry.Has("backboard_stage") || Pair.Entry.Has("backboard_exchange"), "the request forgets its stage")
		_LBBO_AssertKept(Pair, "detached")

		Pair := _LBBO_Bound(9301)
		Other := Map("child", Pair.Entry)
		_LLMRemote_BackboardDetachChild(Other)
		AssertEqual(0, Other["child"])
		AssertTrue(Pair.Entry["backboard_stage"] == Pair.Stage && Pair.Entry["backboard_exchange"] == Pair.Owner,
			"a request bound to another stage keeps it")
		Childless := Map()
		_LLMRemote_BackboardDetachChild(Childless)
		AssertEqual(0, Childless["child"], "a stage without a request")

		Entry := _LBBO_Request(9302)
		_LLMRemote_BackboardCancelChild(9302, 0)
		_LLMRemote_BackboardCancelChild(9302, Entry.Clone())
		AssertEqual(false, Entry["cancelled"], "only the very request is cancelled")
		_LLMRemote_BackboardCancelChild(9302, Entry)
		AssertEqual(true, Entry["cancelled"])
		; A cancellation also follows the request that was sent again in its place
		Heir := _LBBO_Request(9303)
		_LLM_Remote_RetryOf[9302] := 9303
		_LLMRemote_BackboardCancelChild(9302, Entry)
		AssertEqual(false, Heir["cancelled"], "a request already cancelled is not cancelled again")
	}
}
Test("Backboard ownership: a request is detached or cancelled only by its own stage", _LBBO_DetachAndCancel)

_LBBO_Retire() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_BackboardExchanges
		Pair := _LBBO_Bound(9400)
		AssertEqual(true, _LLMRemote_BackboardRetire(Pair.Owner), "a current owner retires")
		AssertEqual(0, _LLM_Remote_BackboardExchanges.Count)
		AssertEqual(false, Pair.Entry["cancelled"], "its request runs on unless asked otherwise")
		for Name in ["stage", "success", "failure", "requester_current"]
			AssertEqual(0, Pair.Owner[Name], "the owner lets go of its " . Name)
		AssertEqual(0, Pair.Stage["owner"], "the stage of its owner")
		AssertEqual(0, Pair.Stage["child"], "and of its request")
		AssertFalse(Pair.Entry.Has("backboard_exchange"), "and the request of the exchange")
		AssertEqual(false, _LLMRemote_BackboardRetire(Pair.Owner, true), "only once")
		AssertEqual(false, Pair.Entry["cancelled"])

		Pair := _LBBO_Bound(9401)
		AssertEqual(true, _LLMRemote_BackboardRetire(Pair.Owner, true))
		_LBBO_AssertRetired(Pair, "asked to cancel")

		AssertEqual(true, _LLMRemote_BackboardRetire(_LBBO_Owner(), true), "an exchange that sent nothing yet")
	}
}
Test("Backboard ownership: a retired exchange lets go of everything, once", _LBBO_Retire)





; ===============================
; ===============================
; ======= 4/ Its verdict ========
; ===============================
; ===============================

_LBBO_Verdicts() {
	_LBBO_Run(_Body)
	_Body() {
		Heard := []
		Pair := _LBBO_Bound(9500, Heard)
		_LLMRemote_BackboardSucceeded(Pair.Owner, "text", "usage")
		_LLMRemote_BackboardSucceeded(Pair.Owner, "text", "usage")
		_LLMRemote_BackboardFailed(Pair.Owner, "late")
		AssertEqual(1, Heard.Length, "one verdict an exchange")
		AssertEqual("ok text/usage", Heard[1])
		AssertEqual(false, Pair.Entry["cancelled"], "a success cancels nothing")
		AssertEqual(false, _LLMRemote_BackboardCurrent(Pair.Owner))

		Heard := []
		Pair := _LBBO_Bound(9501, Heard)
		_LLMRemote_BackboardFailed(Pair.Owner, "why")
		AssertEqual(1, Heard.Length)
		AssertEqual("failed why", Heard[1])
		_LBBO_AssertRetired(Pair, "a failure")

		for Settle in [_LLMRemote_BackboardSucceeded, _LLMRemote_BackboardFailed] {
			Heard := []
			Pair := _LBBO_Bound(9510 + A_Index, Heard, () => false)
			Settle(Pair.Owner, "x")
			AssertEqual(0, Heard.Length, "a requester that is gone hears nothing")
			_LBBO_AssertRetired(Pair, "a verdict nobody waits for")
		}

		; The callback may start the next exchange: the finished one is gone by then
		Seen := []
		Owner := _LLMRemote_BackboardBegin((*) => Seen.Push(_LLMRemote_BackboardCurrent(Owner)), 0, "prediction")
		_LLMRemote_BackboardSucceeded(Owner, "x")
		AssertEqual(1, Seen.Length)
		AssertEqual(false, Seen[1])
	}
}
Test("Backboard ownership: an exchange gives one verdict, to a requester still there", _LBBO_Verdicts)

; Both answers of a stage follow the same rules; a success also carries its usage.
_LBBO_StageAnswers() {
	_LBBO_Run(_Body)
	_Body() {
		for Row in [[_LLMRemote_BackboardStageSucceeded, ["body", "usage"], "body/usage"], [_LLMRemote_BackboardStageFailed, ["info"], "info"]] {
			Answer := Row[1], Given := Row[2], First := 9600 + A_Index * 10, Heard := []
			Continue_(Args*) {
				Text := ""
				for Arg in Args
					Text .= (A_Index == 1 ? "" : "/") . Arg
				Heard.Push(Text)
			}
			Pair := _LBBO_Bound(First)
			Answer(Pair.Owner, Map(), Continue_, Given*)
			AssertEqual(0, Heard.Length, "an answer of a replaced stage")
			_LBBO_AssertKept(Pair, "an answer of a replaced stage")
			Detached := (Args*) => (Heard.Push(Pair.Entry.Has("backboard_stage")), Continue_(Args*))
			Answer(Pair.Owner, Pair.Stage, Detached, Given*)
			AssertEqual(2, Heard.Length, "the next step runs once")
			AssertEqual(false, Heard[1], "the finished request is detached first")
			AssertEqual(Row[3], Heard[2], "with the whole answer")
			_LBBO_AssertKept(Pair, "the next step decides the end")

			Heard := []
			Pair := _LBBO_Bound(First + 1, , () => false)
			Answer(Pair.Owner, Pair.Stage, Continue_, Given*)
			AssertEqual(0, Heard.Length, "a requester that is gone")
			_LBBO_AssertRetired(Pair, "a requester that is gone")

			Pair := _LBBO_Bound(First + 2)
			Pair.Owner["requester_current"] := () => (Pair.Owner["stage"] := Map(), true)
			Answer(Pair.Owner, Pair.Stage, Continue_, Given*)
			AssertEqual(0, Heard.Length, "a stage replaced while its requester was asked")
			AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "leaves the new one alone")

			; A next step that fails after binding a request leaves none running
			Pair := _LBBO_Bound(First + 3)
			Fail := _LBBO_BindThenThrow.Bind(Pair, First + 4)
			_LBBO_AssertThrows(() => Answer(Pair.Owner, Pair.Stage, Fail, Given*), "next step", "the fault reaches the caller")
			AssertEqual(false, _LLMRemote_BackboardCurrent(Pair.Owner), "a next step that throws ends the exchange")
			AssertEqual(true, _LLM_Remote_Async[First + 4]["cancelled"], "and the request it had bound")

			Pair := _LBBO_Bound(First + 5)
			Fail := _LBBO_ReplaceThenThrow.Bind(Pair)
			_LBBO_AssertThrows(() => Answer(Pair.Owner, Pair.Stage, Fail, Given*), "next step", "the fault reaches the caller")
			AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "a fault after the next stage began does not end it")
		}
	}
}
_LBBO_BindThenThrow(Pair, Id, *) {
	global _LBBO_Success, _LBBO_Failure
	AssertTrue(_LLMRemote_BackboardBindChild(Pair.Owner, Pair.Stage, Id, _LBBO_Request(Id), _LBBO_Success, _LBBO_Failure))
	throw Error("next step")
}
_LBBO_ReplaceThenThrow(Pair, *) {
	_LBBO_Stage(Pair.Owner)
	throw Error("next step")
}
Test("Backboard ownership: the answer of a stage leads to its next step only", _LBBO_StageAnswers)





; ===============================
; ===============================
; ======= 5/ Sending ============
; ===============================
; ===============================

_LBBO_Post(Owner, Resolved := "resolved", Failure := 0) {
	return _LLMRemote_BackboardPost(Owner, Resolved, "https://x.invalid/", "payload", (*) => 0,
		Failure ? Failure : (*) => 0, 1234, "prediction")
}

_LBBO_Sent() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_PostBodyFn, _LLM_Remote_Async
		Heard := [], Calls := []
		Owner := _LBBO_Owner()
		Send(Resolved, Url, Payload, Success, Failure, TimeoutMs, Kind) {
			Calls.Push({ Line: Resolved . " " . Url . " " . Payload . " " . TimeoutMs . " " . Kind, Stage: Owner["stage"],
				Child: Owner["stage"]["child"], ChildId: Owner["stage"]["child_id"], Success: Success, Failure: Failure })
			Id := 9700 + Calls.Length
			_LLMRemote_ReserveRequest(Id, Success, Failure, TimeoutMs, A_TickCount)
			return Id
		}
		_LLM_Remote_PostBodyFn := Send
		AssertEqual(Owner["id"], _LLMRemote_BackboardPost(Owner, "resolved", "https://x.invalid/", "payload",
			(Body, Usage) => Heard.Push("ok " . Body . "/" . Usage), (Info) => Heard.Push("failed " . Info), 1234, "prediction"),
			"the exchange's own handle, not the request's")
		AssertEqual(1, Calls.Length)
		AssertEqual("resolved https://x.invalid/ payload 1234 prediction", Calls[1].Line)
		AssertTrue(Calls[1].Stage["owner"] == Owner, "a stage of this exchange was there before the request")
		AssertEqual(0, Calls[1].Child, "without a request yet")
		AssertEqual(0, Calls[1].ChildId)
		AssertTrue(Calls[1].Stage["child"] == _LLM_Remote_Async[9701], "the request sent is the stage's")
		AssertEqual(9701, Calls[1].Stage["child_id"])

		AssertEqual(Owner["id"], _LBBO_Post(Owner), "a second request")
		AssertEqual(0, Calls[1].Stage["owner"], "replaces the first stage")
		AssertTrue(Owner["stage"] == Calls[2].Stage && Owner["stage"]["owner"] == Owner)
		Calls[1].Success.Call("late", "u"), Calls[1].Failure.Call("late")
		AssertEqual(0, Heard.Length, "whose answers no longer count")

		_LLMRemote_BackboardPost(Owner, "r", "u", "p", (Body, Usage) => Heard.Push("ok " . Body . "/" . Usage),
			(Info) => Heard.Push("failed " . Info), 1, "prediction")
		Calls[3].Success.Call("body", "usage"), Calls[3].Failure.Call("info")
		AssertEqual(2, Heard.Length, "each callback leads to its own next step")
		AssertEqual("ok body/usage", Heard[1])
		AssertEqual("failed info", Heard[2])
	}
}
Test("Backboard ownership: a request is sent as a new stage of the exchange", _LBBO_Sent)

_LBBO_NotSent() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_PostBodyFn, _LLM_Remote_Async
		Pair := _LBBO_Bound(9800, , () => false)
		AssertEqual(Pair.Owner["id"], _LBBO_Post(Pair.Owner), "a requester that is gone sends nothing")
		_LBBO_AssertRetired(Pair, "a requester that is gone")

		; A transport that keeps no reservation has nothing to bind
		_LLM_Remote_PostBodyFn := (*) => 9801
		Owner := _LBBO_Owner()
		_LBBO_Post(Owner)
		AssertEqual(0, Owner["stage"]["child"])

		Infos := []
		_LLM_Remote_PostBodyFn := _LBBO_Throw
		Owner := _LLMRemote_BackboardBegin((*) => Infos.Push("ok"), (Info) => Infos.Push(Info), "prediction")
		AssertEqual(Owner["id"], _LBBO_Post(Owner), "a transport that throws still gives the handle")
		AssertEqual(1, Infos.Length, "the requester hears of it once")
		AssertEqual("dispatch", Infos[1]["reason"])
		AssertEqual(false, _LLMRemote_BackboardCurrent(Owner))

		Infos := []
		Owner := _LLMRemote_BackboardBegin((*) => Infos.Push("ok"), (Info) => Infos.Push(Info), "prediction")
		_LLM_Remote_PostBodyFn := (*) => (_LBBO_Stage(Owner), _LBBO_Throw())
		_LBBO_Post(Owner)
		AssertEqual(0, Infos.Length, "a fault of a stage already replaced is no verdict")
		AssertEqual(true, _LLMRemote_BackboardCurrent(Owner))
	}
}
Test("Backboard ownership: a request that is not sent", _LBBO_NotSent)

; Without the test transport the driver's own sender runs: an entry still waiting for
; its access token reserves its request and binds it, before anything is dispatched.
_LBBO_OwnSender() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		Resolved := _LLMRemoteResolveEntry(_LTE_Entry())
		_LBBO_Run(_Body)
		_Body() {
			global _LLM_Remote_PostBodyFn, _LLM_Remote_Async
			_LLM_Remote_PostBodyFn := 0
			Owner := _LBBO_Owner()
			AssertEqual(Owner["id"], _LBBO_Post(Owner, Resolved))
			AssertEqual(1, _LLM_Remote_Async.Count, "one reservation")
			Id := Owner["id"] + 1
			AssertTrue(_LLM_Remote_Async.Has(Id), "under the next handle")
			Entry := _LLM_Remote_Async[Id]
			AssertTrue(Owner["stage"]["child"] == Entry && Entry["backboard_exchange"] == Owner, "bound to the exchange")
			AssertEqual("prediction", Entry["kind"])
			AssertEqual(1234, Entry["timeout_ms"])
			AssertFalse(Entry.Has("http"), "nothing is dispatched before the token")
			AssertEqual(true, _LLMRemote_BackboardRetire(Owner, true))
			AssertEqual(true, Entry["cancelled"])
			_LLMRemote_DeleteOwned(Id, Entry)
		}
	}
}
Test("Backboard ownership: the driver's own sender binds its request too", _LBBO_OwnSender)





; ===============================
; ===============================
; ======= 6/ Its end ============
; ===============================
; ===============================

_LBBO_ChildRetired() {
	_LBBO_Run(_Body)
	_Body() {
		_LLMRemote_BackboardChildRetired(9900, _LBBO_Request(9900))

		Pair := _LBBO_Bound(9901)
		_LLMRemote_BackboardChildRetired(9901, Pair.Entry)
		_LBBO_AssertKept(Pair, "a request that ended by itself")

		Pair.Entry["cancelled"] := true
		_LLMRemote_BackboardChildRetired(9999, Pair.Entry)
		AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "another handle than the stage's")
		Twin := Pair.Entry.Clone()
		_LLMRemote_BackboardChildRetired(9901, Twin)
		AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "another request than the stage's")
		Stage := Pair.Stage, Pair.Owner["stage"] := Map()
		_LLMRemote_BackboardChildRetired(9901, Pair.Entry)
		AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "a request of a replaced stage")
		Pair.Owner["stage"] := Stage
		_LLMRemote_BackboardChildRetired(9901, Pair.Entry)
		AssertEqual(false, _LLMRemote_BackboardCurrent(Pair.Owner), "a cancelled request ends its exchange")

		for Row in [[true, true, "a transport that was aborted"], [false, false, "a transport that was not"]] {
			Pair := _LBBO_Bound(9910 + A_Index)
			Http := CurlAsyncRequest()
			Http.Aborted := Row[1]
			Pair.Entry["http"] := Http
			_LLMRemote_BackboardChildRetired(Pair.Id, Pair.Entry)
			AssertEqual(!Row[2], _LLMRemote_BackboardCurrent(Pair.Owner), Row[3])
			AssertEqual(Row[2], Pair.Entry["cancelled"], Row[3] . ": its reservation")
		}
		Pair := _LBBO_Bound(9920)
		Pair.Entry["http"] := { Aborted: true }
		_LLMRemote_BackboardChildRetired(Pair.Id, Pair.Entry)
		_LBBO_AssertKept(Pair, "a transport of another kind")
	}
}
Test("Backboard ownership: a request that was cancelled ends its exchange, one that ended does not", _LBBO_ChildRetired)

_LBBO_CancelAll() {
	_LBBO_Run(_Body)
	_Body() {
		First := _LBBO_Bound(9950), Second := _LBBO_Bound(9951), Probe := _LBBO_Bound(9952, , , "api_test")
		_LLMRemote_BackboardCancelAll("api_test")
		_LBBO_AssertRetired(First, "the first prediction")
		_LBBO_AssertRetired(Second, "the second prediction")
		_LBBO_AssertKept(Probe, "the kind that is spared")
		_LLMRemote_BackboardCancelAll("")
		_LBBO_AssertRetired(Probe, "every kind")
	}
}
Test("Backboard ownership: every exchange is cancelled but those of the spared kind", _LBBO_CancelAll)

; A keystroke runs these steps in a thread it made uninterruptible: each gives the
; thread back as it found it, in either state.
_LBBO_Interruptibility() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_PostBodyFn
		_LLM_Remote_PostBodyFn := (*) => 0
		for Level in ["Off", "On"] {
			; The steps below read this copy: a closure does not keep the loop's own variable
			State := Level
			Pair := _LBBO_Bound(9960 + A_Index), Free := _LBBO_Request(9970 + A_Index), Owner := _LBBO_Owner(), Next := _LBBO_Owner()
			Steps := Map("begin", () => _LBBO_Owner(), "bind", () => _LBBO_Bound(9980 + (State == "On")),
				"cancel a request", () => _LLMRemote_BackboardCancelChild(9970 + (State == "On") + 1, Free),
				"detach", () => _LLMRemote_BackboardDetachChild(Pair.Stage), "send", () => _LBBO_Post(Next),
				"retire", () => _LLMRemote_BackboardRetire(Owner), "retire again", () => _LLMRemote_BackboardRetire(Owner),
				"cancel all", () => _LLMRemote_BackboardCancelAll("none"))
			for Name in ["begin", "bind", "cancel a request", "detach", "send", "retire", "retire again", "cancel all"] {
				Critical(State)
				Steps[Name].Call()
				Critical_ := A_IsCritical
				Critical("Off")
				AssertEqual(State == "On", Critical_ > 0, Name . ", from Critical " . State)
			}
		}
	}
}
Test("Backboard ownership: each step gives the thread back as it found it", _LBBO_Interruptibility)
