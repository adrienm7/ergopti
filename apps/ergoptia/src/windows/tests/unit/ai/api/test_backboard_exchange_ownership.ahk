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
