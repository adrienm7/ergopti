; tests/unit/ai/api/test_backboard_owner_release.ahk

; ==============================================================================
; MODULE: Backboard Owner Release (Windows)
; DESCRIPTION:
; What a finished exchange lets go, and what its steps say when the transport
; gives nothing more than the answer.
;
; ROOT CAUSE ENCODED:
; An owner that kept its requester held the closed page's closure alive, and an
; answer of a replaced request asked a requester that may already be gone.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ What Is Let Go =======
; =================================
; =================================

_LBOR_Release() {
	_LBBO_Run(_Body)
	_Body() {
		Pair := _LBBO_Bound(9900, [], () => true)
		AssertEqual(true, _LLMRemote_BackboardRetire(Pair.Owner))
		for Name in ["stage", "success", "failure", "requester_current"]
			AssertEqual(0, Pair.Owner[Name], "the retired exchange no longer holds its " . Name)
		AssertEqual(6, Pair.Owner.Count, "and gained nothing")
	}
}
Test("Backboard ownership: a retired exchange lets its requester go", _LBOR_Release)

_LBOR_StaleAnswers() {
	_LBBO_Run(_Body)
	_Body() {
		for Answer in [_LLMRemote_BackboardStageSucceeded, _LLMRemote_BackboardStageFailed] {
			State := { Asked: 0 }
			Pair := _LBBO_Bound(9910 + A_Index, [], () => (State.Asked += 1, false))
			Answer(Pair.Owner, Map(), (*) => Assert(false, "a replaced request leads nowhere"), "text")
			AssertEqual(0, State.Asked, "a replaced request asks nothing of the requester")
			_LBBO_AssertKept(Pair, "a replaced request")
		}
	}
}
Test("Backboard ownership: the answer of a replaced request ends nothing", _LBOR_StaleAnswers)

_LBOR_KindlessOwner() {
	_LBBO_Run(_Body)
	_Body() {
		Pair := _LBBO_Bound(9920, [], 0, "")
		_LLMRemote_BackboardCancelAll("")
		_LBBO_AssertRetired(Pair, "an exchange without a kind is cancelled with all the others")
	}
}
Test("Backboard ownership: cancelling all spares no exchange", _LBOR_KindlessOwner)





; ===============================
; ===============================
; ======= 2/ What Is Said =======
; ===============================
; ===============================

_LBOR_BareAnswers() {
	_LBBO_Run(_Body)
	_Body() {
		Heard := []
		Keep(Args*) {
			for Arg in Args
				Heard.Push(Arg)
		}
		_LLMRemote_BackboardStageSucceeded((Pair := _LBBO_Bound(9930)).Owner, Pair.Stage, Keep, "body")
		_LLMRemote_BackboardStageFailed((Pair := _LBBO_Bound(9931)).Owner, Pair.Stage, Keep)
		_LLMRemote_BackboardSucceeded(_LLMRemote_BackboardBegin(Keep, 0, "prediction"), "body")
		_LLMRemote_BackboardFailed(_LLMRemote_BackboardBegin(0, Keep, "prediction"))
		AssertEqual("<body><><><body><><>", _LCMN_Joined(Heard), "what the transport did not tell is empty")
	}
}
Test("Backboard ownership: an answer without its details leaves them empty", _LBOR_BareAnswers)

_LBOR_FaultyRequester() {
	_LBBO_Run(_Body)
	_Body() {
		Lines := _LACN_Logged(() => _LLMRemote_BackboardSucceeded(_LLMRemote_BackboardBegin(_LBBO_Throw, 0, "prediction"), "body"))
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "on_success"), "the log names the callback that failed")
	}
}
Test("Backboard ownership: a requester that fails on its answer is named in the log", _LBOR_FaultyRequester)
