; tests/unit/ai/prediction/bridge/test_bridge_prefix_feed.ahk

; ==============================================================================
; MODULE: LLM Bridge Prefix Feed
; DESCRIPTION:
; The keyboard hook only mirrors a character in memory and leaves one timer behind;
; an editing key changes the same context. These cases check what the mirror admits,
; what drops a character on the way, and where each key goes.
; ==============================================================================

#Requires AutoHotkey v2.0

; Feeds one character as the prefix hook does and returns the answer.
_LBP_Feed(State, Char, FocusFn := unset, WantedFn := unset) {
	State.Scheduled := []
	return LLM_Bridge_FeedCharForPrefix(Char, (Fn, Period) => State.Scheduled.Push([Fn, Period]),
		IsSet(FocusFn) ? FocusFn : () => State.Focus.Clone(), WantedFn?)
}





; ========================================
; ========================================
; ======= 1/ Mirroring a character =======
; ========================================
; ========================================

_LBP_MirrorsPredictions() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentBuffer, _LLM_Bridge_PrefixObserver, _LLM_Engine
		global _LLM_Bridge_BufferAgentSafe
		Previous := Critical("Off")
		try Message := _LBF_Raised(() => _LBP_Feed(State, "a"))
		finally Critical(Previous)
		AssertEqual("Error: Prefix character mirroring requires a serialized input transaction.", Message)
		AssertEqual("", _LLM_Bridge_Buffer)
		AssertEqual(1, _LBP_Feed(State, "a"))
		AssertEqual("a", _LLM_Bridge_Buffer), AssertEqual("", _LLM_Bridge_AgentBuffer)
		AssertEqual(6, _LLM_Bridge_ContentGeneration), AssertEqual(1, _LLM_Bridge_BufferAgentSafe)
		AssertEqual(11, _LLM_Engine["request_id"], "an older answer is refused at once")
		AssertEqual("", _LLM_Engine["active_request_signature"])
		AssertEqual("LLM_Engine_CancelTimer", _LBF_Order(State), "no agent, field or file is read in the hook")
		AssertEqual(1, State.Scheduled.Length), AssertEqual(-1, State.Scheduled[1][2], "one timer, once")
		Owner := _LLM_Bridge_PrefixObserver
		AssertTrue(State.Scheduled[1][1] == Owner.Timer)
		AssertEqual("a", Owner.Char), AssertEqual(1, Owner.Active), AssertEqual(0, Owner.CapturedSecure)
		AssertEqual(11, Owner.PhysicalGeneration), AssertEqual(3, Owner.LifecycleGeneration)
		AssertEqual(102, Owner.Source["control"]), AssertEqual(101, Owner.FocusFn.Call()["hwnd"])
		_LLM_Engine.Delete("request_id")
		AssertEqual(1, _LBP_Feed(State, "b"))
		AssertEqual("ab", _LLM_Bridge_Buffer), AssertEqual(1, _LLM_Engine["request_id"])
		AssertEqual(0, Owner.Timer, "the newer character replaces the older observer")
		AssertEqual(1, LLM_Bridge_FeedCharForPrefix("c", (*) => 0), "without a port the live focus is read")
		AssertEqual("abc", _LLM_Bridge_Buffer)
	}
}
Test("LLM bridge prefix feed: a character is mirrored in memory and reported later", _LBP_MirrorsPredictions)

_LBP_MirrorsTheAgent() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding
		global _LLM_Bridge_PrefixObserver, _LLM_Engine
		_LLM_Bridge_Active := false
		AssertEqual(1, _LBP_Feed(State, "a", , () => true))
		AssertEqual("a", _LLM_Bridge_AgentBuffer), AssertEqual("", _LLM_Bridge_Buffer), AssertEqual(1, _LLM_Bridge_AgentFeeding)
		AssertEqual(0, _LLM_Bridge_PrefixObserver.Active)
		AssertEqual("", _LBF_Order(State), "no prediction is touched"), AssertEqual(10, _LLM_Engine["request_id"])
		AssertEqual(0, _LBP_Feed(State, "b", , () => false), "an agent that does not watch is fed nothing")
		AssertEqual("", _LLM_Bridge_AgentBuffer), AssertEqual(0, _LLM_Bridge_AgentFeeding), AssertEqual(0, _LLM_Bridge_PrefixObserver)
		AssertEqual(0, State.Scheduled.Length)
		AssertEqual(0, _LBP_Feed(State, "c"), "without a port the agent's own answer decides")
		State.Answers["LLM_Agent_WatchesTyping"] := true
		AssertEqual(1, _LBP_Feed(State, "d")), AssertEqual("d", _LLM_Bridge_AgentBuffer)
		AssertEqual(2, _LBF_Count(State, "LLM_Agent_WatchesTyping"))
	}
}
Test("LLM bridge prefix feed: while predictions are off only a watching agent is fed", _LBP_MirrorsTheAgent)

; Each change that can happen while the focus is being read, or before a check.
_LBP_Pause(*) {
	Suspend(true)
}
_LBP_Flip(*) {
	global _LLM_Bridge_Active := !_LLM_Bridge_Active
}
_LBP_Epoch(*) {
	global _PrefixDeferredGeneration += 1
}
_LBP_Text(*) {
	global _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_Active
	if _LLM_Bridge_Active
		_LLM_Bridge_ContentGeneration += 1
	else
		_LLM_Bridge_AgentContentGeneration += 1
}
_LBP_Field(*) {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["focus_generation"] += 1
}
_LBP_Element(*) {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["current_element_id"] := "fixture:next"
}

_LBP_Interruptions() {
	return Map("a pause", _LBP_Pause, "a switched bridge", _LBP_Flip, "a new input epoch", _LBP_Epoch,
		"newer text", _LBP_Text, "a focus change", _LBP_Field, "another element", _LBP_Element)
}

_LBP_FocusReadRetires() {
	for Active in [true, false]
		for Label, Change in _LBP_Interruptions()
			_LBF_Run(_Body.Bind(Active, Label, Change))
	_Body(Active, Label, Change, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer
		_LLM_Bridge_Active := Active
		Read() {
			Change.Call()
			return State.Focus.Clone()
		}
		AssertEqual(0, _LBP_Feed(State, "a", Read, () => true), Label . ", active " . Active . ": the character is dropped")
		AssertEqual("", _LLM_Bridge_Buffer . _LLM_Bridge_AgentBuffer, Label . ": from every context")
		AssertEqual(0, State.Scheduled.Length, Label . ": and nobody hears of it")
	}
}
Test("LLM bridge prefix feed: anything that changes during the focus read drops the character", _LBP_FocusReadRetires)

_LBP_PrivateCharacters() {
	Secure := Map("hwnd", 101, "control", 102, "NativeConclusive", 1, "NativeSecure", 1)
	for Row in [[true, true, false, 11], [true, "missing", false, 11], [true, false, true, 11], [false, true, false, 10], [false, false, false, 10]]
		_LBF_Run(_Body.Bind(Row*))
	_Body(Active, Filter, Kept, RequestId, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Engine, _LLM_Bridge_PrefixObserver
		global _LLM_Bridge_BufferAgentSafe, _LLM_Bridge_AgentFeeding, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration
		Label := "active " . Active . ", filter " . Filter
		_LLM_Bridge_Active := Active, _LLM_Bridge_AgentFeeding := !Active
		_LLM_Bridge_Buffer := Active ? "typed " : "", _LLM_Bridge_AgentBuffer := Active ? "" : "typed "
		if Filter == "missing"
			_LLM_Engine.Delete("disable_password_fields")
		else
			_LLM_Engine["disable_password_fields"] := Filter
		AssertEqual(1, _LBP_Feed(State, "s", () => Secure.Clone(), () => true), Label . ": the refusal is reported later")
		AssertEqual(Kept ? "typed s" : "", _LLM_Bridge_Buffer . _LLM_Bridge_AgentBuffer, Label . ": a private character ends its context")
		AssertEqual(1, _LLM_Bridge_PrefixObserver.CapturedSecure, Label . ": the observer knows it was private")
		AssertEqual(!Kept, _LLM_Bridge_BufferAgentSafe, Label . ": a private context kept for predictions is closed to the agent")
		AssertEqual(RequestId, _LLM_Engine["request_id"], Label)
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration, Label), AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration, Label)
		AssertEqual(0, _LBP_Feed(State, Chr(0xD83D), () => Secure.Clone(), () => true), Label . ": half a character is not reported")
		AssertEqual(0, State.Scheduled.Length, Label)
	}
}
Test("LLM bridge prefix feed: a private character never enters a protected context", _LBP_PrivateCharacters)

_LBP_FilterOffOrdinaryField() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine, _LLM_Bridge_Buffer, _LLM_Bridge_BufferAgentSafe, _LLM_Bridge_PrefixObserver
		_LLM_Engine["disable_password_fields"] := false
		AssertEqual(1, _LBP_Feed(State, "a")), AssertEqual("a", _LLM_Bridge_Buffer)
		AssertEqual(1, _LLM_Bridge_BufferAgentSafe, "the agent may still read it"), AssertEqual(0, _LLM_Bridge_PrefixObserver.CapturedSecure)
	}
}
Test("LLM bridge prefix feed: with the filter off an ordinary field stays open to the agent", _LBP_FilterOffOrdinaryField)

_LBP_FocusNowhere() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer
		_LLM_Bridge_Buffer := "typed"
		AssertEqual(0, _LBP_Feed(State, "a", () => Map("hwnd", 101, "control", 0)), "no control, no context")
		AssertEqual("", _LLM_Bridge_Buffer), AssertEqual(0, State.Scheduled.Length)
	}
}
Test("LLM bridge prefix feed: a character typed nowhere is dropped with the old text", _LBP_FocusNowhere)

_LBP_SurrogatePairs() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_PrefixObserver
		_LLM_Bridge_Active := Active
		High := Chr(0xD83D), Low := Chr(0xDE00)
		Text() => Active ? _LLM_Bridge_Buffer : _LLM_Bridge_AgentBuffer
		Feed(Char) => _LBP_Feed(State, Char, , () => true)
		AssertEqual(1, Feed("a")), AssertEqual(0, Feed(High), "half a character is not reported")
		AssertEqual("a" . High, Text(), "but waits in the context"), AssertEqual(0, _LLM_Bridge_PrefixObserver, "and the older report is void")
		AssertEqual(1, _LBF_Count(State, "LLM_Agent_InvalidateTyping"))
		AssertEqual(Active ? 2 : 0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "one withdrawal for each character")
		AssertEqual(1, Feed(Low)), AssertEqual("a" . High . Low, Text())
		AssertEqual(High . Low, _LLM_Bridge_PrefixObserver.Char, "the whole character is reported")
		AssertEqual(1, Feed("b")), AssertEqual("b", _LLM_Bridge_PrefixObserver.Char)
		AssertEqual(1, Feed("x" . High . Low)), AssertEqual("x" . High . Low, _LLM_Bridge_PrefixObserver.Char, "a chunk stays whole")
		AssertEqual(0, Feed(High)), AssertEqual(1, Feed("c"))
		AssertEqual("c", Text(), "an abandoned half ends its context")
		AssertEqual(1, Feed("")), AssertEqual("", _LLM_Bridge_PrefixObserver.Char, "an empty event is reported as such")
		_LLM_Bridge_Buffer := "", _LLM_Bridge_AgentBuffer := ""
		AssertEqual(1, Feed(""), "even on an empty context")
	}
}
Test("LLM bridge prefix feed: a split character is reported once, whole", _LBP_SurrogatePairs)





; ===============================
; ===============================
; ======= 2/ Editing keys =======
; ===============================
; ===============================

_LBP_CharacterRouting() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active
		_LBF_Stub(State, "LLM_Bridge_OnChar", "_LLM_Bridge_ObserveAgentTyping")
		LLM_Bridge_FeedCharIfActive("a")
		AssertEqual("LLM_Bridge_OnChar", _LBF_Order(State)), AssertEqual("a", _LBF_Args(State, "LLM_Bridge_OnChar")[1])
		_LLM_Bridge_Active := false
		LLM_Bridge_FeedCharIfActive("b")
		Args := _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")
		AssertEqual(0, Args[1]), AssertEqual("b", Args[2], "a stopped bridge feeds the agent")
		Suspend(true)
		AssertEqual(0, LLM_Bridge_FeedCharIfActive("c"))
		Suspend(false)
		AssertEqual(2, State.Calls.Length, "a paused driver feeds nobody")
	}
}
Test("LLM bridge keys: a character goes to the predictions or to the agent", _LBP_CharacterRouting)

_LBP_KeysWhileActive() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "LLM_Bridge_OnBackspace", "LLM_Bridge_OnFlush", "LLM_Bridge_ResetPredictions", "LLM_Tooltip_TryAcceptTab",
			"_LLM_Bridge_ObserveAgentTyping", "LLM_Bridge_MirrorAgentEdit")
		State.Answers["LLM_Tooltip_TryAcceptTab"] := false
		for Row in [[0x08, "LLM_Bridge_OnBackspace"], [0x09, "LLM_Tooltip_TryAcceptTab,LLM_Bridge_OnFlush"], [0x0D, "LLM_Bridge_OnFlush"],
			[0x1B, "LLM_Bridge_OnFlush"], [0x25, "LLM_Bridge_ResetPredictions"], [0x2E, "LLM_Bridge_ResetPredictions"], [0x20, ""], [0x41, ""]] {
			State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(Row[1])
			AssertEqual(Row[2], _LBF_Order(State), Format("key 0x{:02X}", Row[1]))
		}
		State.Calls := []
		LLM_Bridge_FeedKeyDownIfActive(0x09)
		AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1], "an unproved Tab is not the physical one")
		State.Calls := [], State.Answers["LLM_Tooltip_TryAcceptTab"] := true
		LLM_Bridge_FeedKeyDownIfActive(0x09, true)
		AssertEqual(1, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1]), AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[2].Length)
		AssertEqual("LLM_Tooltip_TryAcceptTab,LLM_Engine_CancelTimer", _LBF_Order(State), "an accepted Tab ends the pending request and keeps the text")
	}
}
Test("LLM bridge keys: each editing key has one effect on the context", _LBP_KeysWhileActive)

_LBP_KeysWhileInactive() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer
		_LBF_Stub(State, "LLM_Bridge_OnBackspace", "LLM_Bridge_OnFlush", "LLM_Bridge_ResetPredictions", "LLM_Tooltip_TryAcceptTab",
			"_LLM_Bridge_ObserveAgentTyping", "LLM_Bridge_MirrorAgentEdit")
		_LLM_Bridge_Active := false
		for Row in [["ab", 1], ["", 0], ["a" . Chr(0x1F600), 2]] {
			_LLM_Bridge_AgentBuffer := Row[1], State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(0x08)
			AssertEqual("_LLM_Bridge_ObserveAgentTyping", _LBF_Order(State))
			AssertEqual(Row[2], _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")[1], "Backspace takes one whole character")
			AssertEqual("", _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")[2])
		}
		for Vk in [0x09, 0x0D, 0x1B, 0x25] {
			State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(Vk, true)
			AssertEqual("LLM_Bridge_MirrorAgentEdit", _LBF_Order(State), Format("key 0x{:02X}", Vk))
			Args := _LBF_Args(State, "LLM_Bridge_MirrorAgentEdit")
			AssertEqual(0, Args[1]), AssertEqual("", Args[2]), AssertEqual(1, Args[3], "the agent's context starts again")
		}
		State.Calls := []
		LLM_Bridge_FeedKeyDownIfActive(0x20), LLM_Bridge_FeedKeyDownIfActive(0x41)
		AssertEqual("", _LBF_Order(State), "a key that types is a character, not an edit")
	}
}
Test("LLM bridge keys: while predictions are off the keys edit the agent's context", _LBP_KeysWhileInactive)
