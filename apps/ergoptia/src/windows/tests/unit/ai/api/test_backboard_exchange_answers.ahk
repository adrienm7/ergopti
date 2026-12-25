; tests/unit/ai/api/test_backboard_exchange_answers.ahk

; ==============================================================================
; MODULE: Backboard Exchange, Sending and Answers
; DESCRIPTION:
; How an exchange sends each of its requests and what their answers do to it:
; the one verdict its requester hears, the next step an answer leads to, what a
; transport that fails or is cancelled ends, and the thread given back as found.
; The registries, owners and requests come from
; test_backboard_exchange_ownership.ahk.
;
; ROOT CAUSE ENCODED:
; An answer of a request already replaced, or of an exchange already cancelled,
; would reach the user as a prediction for text they have changed.
; ==============================================================================

#Requires AutoHotkey v2.0






; ===============================
; ===============================
; ======= 1/ Its verdict ========
; ===============================
; ===============================

_LBBA_Verdicts() {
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
Test("Backboard ownership: an exchange gives one verdict, to a requester still there", _LBBA_Verdicts)

; Both answers of a stage follow the same rules; a success also carries its usage.
_LBBA_StageAnswers() {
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
			Fail := _LBBA_BindThenThrow.Bind(Pair, First + 4)
			_LBBO_AssertThrows(() => Answer(Pair.Owner, Pair.Stage, Fail, Given*), "next step", "the fault reaches the caller")
			AssertEqual(false, _LLMRemote_BackboardCurrent(Pair.Owner), "a next step that throws ends the exchange")
			AssertEqual(true, _LLM_Remote_Async[First + 4]["cancelled"], "and the request it had bound")

			Pair := _LBBO_Bound(First + 5)
			Fail := _LBBA_ReplaceThenThrow.Bind(Pair)
			_LBBO_AssertThrows(() => Answer(Pair.Owner, Pair.Stage, Fail, Given*), "next step", "the fault reaches the caller")
			AssertEqual(true, _LLMRemote_BackboardCurrent(Pair.Owner), "a fault after the next stage began does not end it")
		}
	}
}
_LBBA_BindThenThrow(Pair, Id, *) {
	global _LBBO_Success, _LBBO_Failure
	AssertTrue(_LLMRemote_BackboardBindChild(Pair.Owner, Pair.Stage, Id, _LBBO_Request(Id), _LBBO_Success, _LBBO_Failure))
	throw Error("next step")
}
_LBBA_ReplaceThenThrow(Pair, *) {
	_LBBO_Stage(Pair.Owner)
	throw Error("next step")
}
Test("Backboard ownership: the answer of a stage leads to its next step only", _LBBA_StageAnswers)





; ===============================
; ===============================
; ======= 2/ Sending ============
; ===============================
; ===============================

_LBBA_Post(Owner, Resolved := "resolved", Failure := 0) {
	return _LLMRemote_BackboardPost(Owner, Resolved, "https://x.invalid/", "payload", (*) => 0,
		Failure ? Failure : (*) => 0, 1234, "prediction")
}

_LBBA_Sent() {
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

		AssertEqual(Owner["id"], _LBBA_Post(Owner), "a second request")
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
Test("Backboard ownership: a request is sent as a new stage of the exchange", _LBBA_Sent)

_LBBA_NotSent() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_PostBodyFn, _LLM_Remote_Async
		Pair := _LBBO_Bound(9800, , () => false)
		AssertEqual(Pair.Owner["id"], _LBBA_Post(Pair.Owner), "a requester that is gone sends nothing")
		_LBBO_AssertRetired(Pair, "a requester that is gone")

		; A transport that keeps no reservation has nothing to bind
		_LLM_Remote_PostBodyFn := (*) => 9801
		Owner := _LBBO_Owner()
		_LBBA_Post(Owner)
		AssertEqual(0, Owner["stage"]["child"])

		Infos := []
		_LLM_Remote_PostBodyFn := _LBBO_Throw
		Owner := _LLMRemote_BackboardBegin((*) => Infos.Push("ok"), (Info) => Infos.Push(Info), "prediction")
		AssertEqual(Owner["id"], _LBBA_Post(Owner), "a transport that throws still gives the handle")
		AssertEqual(1, Infos.Length, "the requester hears of it once")
		AssertEqual("dispatch", Infos[1]["reason"])
		AssertEqual(false, _LLMRemote_BackboardCurrent(Owner))

		Infos := []
		Owner := _LLMRemote_BackboardBegin((*) => Infos.Push("ok"), (Info) => Infos.Push(Info), "prediction")
		_LLM_Remote_PostBodyFn := (*) => (_LBBO_Stage(Owner), _LBBO_Throw())
		_LBBA_Post(Owner)
		AssertEqual(0, Infos.Length, "a fault of a stage already replaced is no verdict")
		AssertEqual(true, _LLMRemote_BackboardCurrent(Owner))
	}
}
Test("Backboard ownership: a request that is not sent", _LBBA_NotSent)

; Without the test transport the driver's own sender runs: an entry still waiting for
; its access token reserves its request and binds it, before anything is dispatched.
_LBBA_OwnSender() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		Resolved := _LLMRemoteResolveEntry(_LTE_Entry())
		_LBBO_Run(_Body)
		_Body() {
			global _LLM_Remote_PostBodyFn, _LLM_Remote_Async
			_LLM_Remote_PostBodyFn := 0
			Owner := _LBBO_Owner()
			AssertEqual(Owner["id"], _LBBA_Post(Owner, Resolved))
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
Test("Backboard ownership: the driver's own sender binds its request too", _LBBA_OwnSender)





; ===============================
; ===============================
; ======= 3/ Its end ============
; ===============================
; ===============================

_LBBA_ChildRetired() {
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
Test("Backboard ownership: a request that was cancelled ends its exchange, one that ended does not", _LBBA_ChildRetired)

_LBBA_CancelAll() {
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
Test("Backboard ownership: every exchange is cancelled but those of the spared kind", _LBBA_CancelAll)

; A keystroke runs these steps in a thread it made uninterruptible: each gives the
; thread back as it found it, in either state.
_LBBA_Interruptibility() {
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
				"detach", () => _LLMRemote_BackboardDetachChild(Pair.Stage), "send", () => _LBBA_Post(Next),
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
Test("Backboard ownership: each step gives the thread back as it found it", _LBBA_Interruptibility)
