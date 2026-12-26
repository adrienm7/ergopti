; tests/unit/ai/prediction/bridge/test_bridge_buffer_edits.ahk

; ==============================================================================
; MODULE: LLM Bridge Buffer Edits and Output Admission
; DESCRIPTION:
; Every change of the rolling AI context goes through one editor, and an output
; is admitted only into the exact text, target and request it was made for.
; These cases check the edits at their bounds, the half characters a surrogate
; pair leaves behind, and each fact an admission compares.
; ==============================================================================

#Requires AutoHotkey v2.0

; The first and second half of a character outside the basic plane.
global LBE_HIGH := Chr(0xD83D)
global LBE_LOW := Chr(0xDE00)





; =================================
; =================================
; ======= 1/ The one editor =======
; =================================
; =================================

_LBE_EditTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_BufferAgentSafe
		for Row in [[0, "", "abcdef"], [0, "g", "abcdefg"], [1, "", "abcde"], [2, "XY", "abcdXY"],
			[5, "", "a"], [6, "", ""], [6, "z", "z"], [9, "", ""], [9, "z", "z"], [-2, "!", "abcdef!"]] {
			_LLM_Bridge_Buffer := "abcdef", _LLM_Bridge_ContentGeneration := 5, _LLM_Bridge_BufferAgentSafe := false
			Label := "delete " . Row[1] . ", insert <" . Row[2] . ">"
			AssertEqual(Row[3], _LLM_Bridge_ApplyBufferEdit(Row[1], Row[2]), Label . ": the answer")
			AssertEqual(Row[3], _LLM_Bridge_Buffer, Label . ": the context")
			AssertEqual(6, _LLM_Bridge_ContentGeneration, Label . ": one new generation")
			AssertFalse(_LLM_Bridge_BufferAgentSafe, Label . ": an edit does not launder a private context")
		}
		_LLM_Bridge_Buffer := "abcdef", _LLM_Bridge_ContentGeneration := 5
		AssertEqual("new", _LLM_Bridge_ApplyBufferEdit(, "new"), "without a count the whole context goes")
		AssertTrue(_LLM_Bridge_BufferAgentSafe, "and with it what the agent could not read")
		AssertEqual("", _LLM_Bridge_ApplyBufferEdit(), "a bare clear leaves nothing")
		AssertEqual(7, _LLM_Bridge_ContentGeneration, "clearing an empty context is still an edit")
		_LBF_AssertInterruptible(() => _LLM_Bridge_ApplyBufferEdit(0, "x"), "the editor gives the thread back")
	}
}
Test("LLM bridge buffer: one edit deletes, inserts and advances the generation", _LBE_EditTable)

_LBE_CapTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, LLM_BRIDGE_BUFFER_MAX_CHARS
		LLM_BRIDGE_BUFFER_MAX_CHARS := 4
		for Row in [["abc", "", "abc"], ["abc", "d", "abcd"], ["abc", "de", "bcde"], ["", "abcdef", "cdef"]] {
			_LLM_Bridge_Buffer := Row[1]
			AssertEqual(Row[3], _LLM_Bridge_ApplyBufferEdit(0, Row[2]), "the newest four characters stay")
		}
	}
}
Test("LLM bridge buffer: the cap keeps the newest text", _LBE_CapTable)

_LBE_ClearRetiresTheObserver() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_PrefixObserver
		Callback := () => 0
		Owner := {Timer: Callback}
		_LLM_Bridge_PrefixObserver := Owner, _LLM_Bridge_Buffer := "text"
		AssertEqual("", _LLM_Bridge_ClearBuffer())
		AssertEqual("", _LLM_Bridge_Buffer)
		AssertEqual(0, _LLM_Bridge_PrefixObserver, "the text it would have reported is gone")
		AssertEqual(0, Owner.Timer), AssertTrue(_LBF_Args(State, "TimerSetCallback")[1] == Callback)
		AssertEqual(0, _LBF_Args(State, "TimerSetCallback")[2], "its timer is cancelled, not armed")
	}
}
Test("LLM bridge buffer: clearing it retires the pending observer", _LBE_ClearRetiresTheObserver)





; ==================================
; ==================================
; ======= 2/ Half characters =======
; ==================================
; ==================================

_LBE_IncompleteTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, LBE_HIGH, LBE_LOW
		for Row in [["", "", false], ["ab", "cd", false], [LBE_HIGH . LBE_LOW, "", false],
			["ab" . LBE_HIGH, "", true], ["", LBE_HIGH, true], ["ab", LBE_HIGH, true], [LBE_HIGH, "cd", true]] {
			_LLM_Bridge_Buffer := Row[1], _LLM_Bridge_AgentBuffer := Row[2]
			AssertEqual(Row[3], LLM_Bridge_HasIncompleteInput() ? true : false, "case " . A_Index)
		}
	}
}
Test("LLM bridge half character: either context can hold one", _LBE_IncompleteTable)

_LBE_InvalidateIncomplete() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_PrefixObserver, _LLM_Engine
		_LLM_Bridge_PrefixObserver := {Timer: 0}
		_LLM_Bridge_InvalidateIncompleteTyping(false)
		AssertEqual(0, _LLM_Bridge_PrefixObserver, "the observer goes")
		AssertEqual("LLM_Agent_InvalidateTyping", _LBF_Order(State), "with the agent's pause alone")
		AssertEqual(10, _LLM_Engine["request_id"])
		_LLM_Bridge_Active := false
		_LLM_Bridge_InvalidateIncompleteTyping()
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "a stopped bridge has no prediction to withdraw")
		AssertEqual(10, _LLM_Engine["request_id"])
		_LLM_Bridge_Active := true, State.Calls := []
		_LLM_Bridge_InvalidateIncompleteTyping()
		AssertEqual("LLM_Engine_CancelTimer,LLM_Agent_InvalidateTyping", _LBF_Order(State), "a running one withdraws both")
		AssertEqual(11, _LLM_Engine["request_id"]), AssertEqual("", _LLM_Engine["active_request_signature"])
		_LLM_Engine.Delete("request_id")
		_LLM_Bridge_InvalidateIncompleteTyping()
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that never asked starts at one")
	}
}
Test("LLM bridge half character: work derived from it is withdrawn", _LBE_InvalidateIncomplete)

_LBE_NextCharacterTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, LBE_HIGH
		for Row in [["a", ""], [Chr(0xDBFF), ""], [Chr(0xE000), ""], [Chr(0xDC00), "kept"], [Chr(0xDFFF), "kept"], ["", "kept"]] {
			_LLM_Bridge_Buffer := "ab" . LBE_HIGH
			_LLM_Bridge_PrepareInput(Row[1])
			AssertEqual(Row[2] == "kept" ? "ab" . LBE_HIGH : "", _LLM_Bridge_Buffer, "next unit, case " . A_Index)
		}
		_LLM_Bridge_Buffer := "ab"
		Generation := _LLM_Bridge_ContentGeneration
		_LLM_Bridge_PrepareInput("c"), _LLM_Bridge_PrepareInput("")
		AssertEqual("ab", _LLM_Bridge_Buffer, "a whole context waits for nothing")
		AssertEqual(Generation, _LLM_Bridge_ContentGeneration)
	}
}
Test("LLM bridge half character: only its second half may follow it", _LBE_NextCharacterTable)

_LBE_DiscardTable() {
	global LBE_HIGH
	for Row in [["ab", "cd", "ab", "cd", false], ["", "", "", "", false], ["ab" . LBE_HIGH, "cd", "", "cd", true],
		["ab", "cd" . LBE_HIGH, "ab", "", true], [LBE_HIGH, LBE_HIGH, "", "", true], ["", LBE_HIGH, "", "", true]]
		_LBF_Run(_Body.Bind(Row))
	_Body(Row, State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer
		_LLM_Bridge_Buffer := Row[1], _LLM_Bridge_AgentBuffer := Row[2]
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := LLM_Bridge_DiscardIncompleteInput(), "discarding gives the thread back")
		AssertEqual(Row[5], Answer.Value, "whether something was discarded")
		AssertEqual(Row[3], _LLM_Bridge_Buffer, "the prediction context")
		AssertEqual(Row[4], _LLM_Bridge_AgentBuffer, "the agent context")
		AssertEqual(Row[5] ? 1 : 0, _LBF_Count(State, "LLM_Agent_InvalidateTyping"), "derived work goes with it")
	}
}
Test("LLM bridge half character: only the context that holds one is dropped", _LBE_DiscardTable)





; ===================================
; ===================================
; ======= 3/ Output admission =======
; ===================================
; ===================================

_LBE_Admission(Changes*) {
	Facts := Map("hwnd", 101, "control", 102, "physical_generation", 11, "content_generation", 5,
		"context_generation", 13, "request_id", 10, "suspended", false)
	loop Changes.Length // 2 {
		if Changes[A_Index * 2] == "missing"
			Facts.Delete(Changes[A_Index * 2 - 1])
		else
			Facts[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	}
	return Facts
}

_LBE_AdmissionTable() {
	Matches(Expected, Live) => _LLM_Bridge_TextAdmissionMatches(Expected, Live) ? true : false
	AssertTrue(Matches(_LBE_Admission(), _LBE_Admission()), "the same facts admit")
	AssertTrue(Matches(_LBE_Admission("hwnd", 1, "control", 1), _LBE_Admission("hwnd", 1, "control", 1)), "the smallest handles too")
	AssertFalse(Matches(0, _LBE_Admission())), AssertFalse(Matches(_LBE_Admission(), 0))
	for Key in ["hwnd", "control", "physical_generation", "content_generation", "context_generation", "request_id"] {
		AssertFalse(Matches(_LBE_Admission(), _LBE_Admission(Key, 999)), Key . " changed")
		AssertFalse(Matches(_LBE_Admission(Key, "missing"), _LBE_Admission()), Key . " never expected")
		AssertFalse(Matches(_LBE_Admission(), _LBE_Admission(Key, "missing")), Key . " unknown now")
		AssertFalse(Matches(_LBE_Admission(Key, "7"), _LBE_Admission(Key, 7)), Key . " expected as text")
		AssertFalse(Matches(_LBE_Admission(Key, 7), _LBE_Admission(Key, "7")), Key . " read as text")
	}
	for Key in ["hwnd", "control"]
		AssertFalse(Matches(_LBE_Admission(Key, 0), _LBE_Admission(Key, 0)), "no " . Key . ", nowhere to type")
	AssertFalse(Matches(_LBE_Admission(), _LBE_Admission("suspended", true)), "paused")
	AssertFalse(Matches(_LBE_Admission(), _LBE_Admission("suspended", "missing")), "a pause never read")
	AssertFalse(Matches(_LBE_Admission(), _LBE_Admission("suspended", "")), "a pause read as text")
}
Test("LLM bridge admission: every fact must be known, typed and equal", _LBE_AdmissionTable)

_LBE_SeedStatesTheMoment() {
	_LBF_Run(_Body)
	_Body(State) {
		global _PrefixInputContextGeneration
		Seed := _LLM_Bridge_CaptureAdmissionSeed(Map("hwnd", 101, "control", 102))
		for Key, Value in Map("hwnd", 101, "control", 102, "physical_generation", 11, "content_generation", 5, "context_generation", 13)
			AssertEqual(Value, Seed[Key], Key)
		for Source in [Map(), 0, ""] {
			Seed := _LLM_Bridge_CaptureAdmissionSeed(Source)
			AssertEqual(0, Seed["hwnd"], "an unknown window"), AssertEqual(0, Seed["control"], "an unknown control")
		}
		_PrefixInputContextGeneration := unset
		AssertEqual(-1, _LLM_Bridge_CaptureAdmissionSeed(Map())["context_generation"], "no prefix watcher, no context of its own")
	}
}
Test("LLM bridge admission: a seed records where and when", _LBE_SeedStatesTheMoment)

_LBE_LiveAdmission() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_ContentGeneration, _KS_PhysicalInputGeneration, _PrefixInputContextGeneration, _LLM_Engine
		Current(Changes*) => _LLM_Bridge_TextAdmissionStillCurrent(_LBE_Admission(Changes*)) ? true : false
		AssertTrue(Current(), "nothing changed")
		State.Focus["hwnd"] := 100
		AssertFalse(Current(), "another window"), State.Focus["hwnd"] := 101
		State.Focus["control"] := 103
		AssertFalse(Current(), "another control"), State.Focus["control"] := 102
		_LLM_Bridge_ContentGeneration := 6
		AssertFalse(Current(), "typed text"), _LLM_Bridge_ContentGeneration := 5
		_KS_PhysicalInputGeneration := 12
		AssertFalse(Current(), "a key or a click"), _KS_PhysicalInputGeneration := 11
		_PrefixInputContextGeneration := 14
		AssertFalse(Current(), "a moved caret"), _PrefixInputContextGeneration := 13
		_LLM_Engine["request_id"] := 11
		AssertFalse(Current(), "a newer request"), _LLM_Engine["request_id"] := 10
		Suspend(true)
		AssertFalse(Current(), "a pause"), Suspend(false)
		AssertTrue(Current(), "everything back in place")
		_LLM_Engine.Delete("request_id")
		for RequestId in [1, -2]
			AssertFalse(Current("request_id", RequestId), "an engine that never asked owns no request")
		_LLM_Engine := 0
		for RequestId in [10, 1, -2]
			AssertFalse(Current("request_id", RequestId), "no engine owns no request")
		_LLM_Engine := Map("request_id", 10)
		_PrefixInputContextGeneration := unset
		for Generation in [1, -2]
			AssertFalse(Current("context_generation", Generation), "no prefix watcher")
		AssertTrue(Current("context_generation", -1), "is its own context")
	}
}
Test("LLM bridge admission: the live state is read again before the output", _LBE_LiveAdmission)

_LBE_AdmissionPredicate() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		Seed := _LLM_Bridge_CaptureAdmissionSeed(State.Focus)
		Admission := _LLM_Bridge_MakeTextAdmission(Seed, 10)
		AssertFalse(Seed.Has("request_id"), "the seed is not edited")
		AssertEqual(10, Admission.Expected["request_id"]), AssertEqual(5, Admission.Expected["content_generation"])
		AssertTrue(Admission.Predicate.Call(), "the request it was made for")
		_LLM_Engine["request_id"] := 11
		AssertFalse(Admission.Predicate.Call(), "and no other")
		AssertEqual("TypeError: LLM text admission requires an immutable seed Map.",
			_LBF_Raised(() => _LLM_Bridge_MakeTextAdmission(0, 10)), "no seed, no admission")
	}
}
Test("LLM bridge admission: a predicate belongs to one seed and one request", _LBE_AdmissionPredicate)





; ====================================
; ====================================
; ======= 4/ The focus receipt =======
; ====================================
; ====================================

_LBE_FocusReceipt() {
	_LBF_Run(_Body)
	_Body(State) {
		Probe := {Asked: [], Conclusive: "untouched", Secure: false}
		_LBF_Stub(State, "WIGetForegroundHwnd", "WIGetFocusedControlToken")
		_LBF_StubDirect(State, "SFD_DetectNative", _Detect.Bind(Probe))
		State.Answers["WIGetForegroundHwnd"] := 101
		for Control in [0, ""] {
			State.Answers["WIGetFocusedControlToken"] := Control
			Focus := _LLM_Bridge_ReadFocusReceipt()
			AssertEqual(101, Focus["hwnd"]), AssertEqual(Control, Focus["control"])
			AssertEqual(2, Focus.Count, "no control, no native verdict")
		}
		AssertEqual(0, Probe.Asked.Length)
		State.Answers["WIGetFocusedControlToken"] := 1
		for Row in [[true, false, false], [true, true, true], [false, false, true], ["untouched", false, true]] {
			Probe.Conclusive := Row[1], Probe.Secure := Row[2]
			Focus := _LLM_Bridge_ReadFocusReceipt()
			AssertEqual(1, Focus["control"]), AssertEqual(A_Index, Probe.Asked.Length), AssertEqual(1, Probe.Asked[A_Index])
			AssertEqual(Row[1] == "untouched" ? 0 : Row[1], Focus["NativeConclusive"], "whether the class decides, case " . A_Index)
			AssertEqual(Row[3], Focus["NativeSecure"], "an undecided field is private, case " . A_Index)
		}
	}
	_Detect(Probe, Self, Hwnd, &Decided) {
		Probe.Asked.Push(Hwnd)
		if Probe.Conclusive != "untouched"
			Decided := Probe.Conclusive
		return Probe.Secure
	}
}
Test("LLM bridge admission: the focus receipt carries a verdict only for a control", _LBE_FocusReceipt)
