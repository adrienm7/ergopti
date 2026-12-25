; tests/unit/ai/prediction/bridge/test_bridge_agent_feed.ahk

; ==============================================================================
; MODULE: LLM Bridge Agent Feed and User Activity
; DESCRIPTION:
; While predictions are off the bridge still feeds the AI agent's automatic
; mode, through a context of its own and under its own privacy rules. While they
; are on, anything the user does ends the pending prediction. These cases check
; both, and what neither of them may touch.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(State) on a stopped bridge whose agent watches the typing.
_LBG_Run(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_AgentFeeding
		_LLM_Bridge_Active := false, _LLM_Bridge_AgentFeeding := true
		State.Answers["LLM_Agent_WatchesTyping"] := true
		Body.Call(State)
	}
}





; ======================================
; ======================================
; ======= 1/ The agent's context =======
; ======================================
; ======================================

_LBG_EditTable() {
	_LBG_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding, _LLM_Bridge_AgentContentGeneration
		global _LLM_Bridge_AgentBufferSource, _LLM_Bridge_Buffer, LLM_BRIDGE_BUFFER_MAX_CHARS
		for Row in [[0, "", "abc"], [0, "d", "abcd"], [1, "", "ab"], [2, "XY", "aXY"], [3, "", ""], [5, "z", "z"], [-1, "d", "abcd"]] {
			_LLM_Bridge_AgentBuffer := "abc", _LLM_Bridge_AgentContentGeneration := 7
			AssertEqual(1, LLM_Bridge_MirrorAgentEdit(Row[1], Row[2])), AssertEqual(Row[3], _LLM_Bridge_AgentBuffer, "case " . A_Index)
			AssertEqual(8, _LLM_Bridge_AgentContentGeneration), AssertTrue(IsObject(_LLM_Bridge_AgentBufferSource), "an edit keeps the owner")
		}
		_LLM_Bridge_AgentBuffer := "abc", LLM_BRIDGE_BUFFER_MAX_CHARS := 4
		LLM_Bridge_MirrorAgentEdit(0, "de")
		AssertEqual("bcde", _LLM_Bridge_AgentBuffer, "the newest four characters stay")
		_LBF_AssertInterruptible(() => AssertEqual(1, LLM_Bridge_MirrorAgentEdit(0, "x", true)), "the editor gives the thread back")
		AssertEqual("", _LLM_Bridge_AgentBuffer, "a clear keeps nothing, not even what came with it"), AssertEqual(0, _LLM_Bridge_AgentBufferSource)
		_LLM_Bridge_AgentFeeding := false, Generation := _LLM_Bridge_AgentContentGeneration
		AssertEqual(0, LLM_Bridge_MirrorAgentEdit(0, "x")), AssertEqual("", _LLM_Bridge_AgentBuffer, "an agent that is not fed keeps no text")
		AssertEqual(Generation, _LLM_Bridge_AgentContentGeneration), AssertEqual("", _LLM_Bridge_Buffer)
	}
}
Test("LLM bridge agent context: its edits stay within bounds and out of the predictions", _LBG_EditTable)

_LBG_FeedTransitions() {
	_LBG_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentFeeding, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_PrefixObserver
		_LLM_Bridge_AgentFeeding := false
		AssertEqual(1, _LLM_Bridge_AgentFeedIsWanted()), AssertEqual(1, _LLM_Bridge_AgentFeeding)
		AssertEqual(1, _LLM_Bridge_AgentFeedIsWanted()), AssertEqual(1, _LBF_Count(State, "LoggerInfo"), "the start is told once")
		_LLM_Bridge_AgentBuffer := "text", _LLM_Bridge_PrefixObserver := {Timer: 0}
		State.Answers["LLM_Agent_WatchesTyping"] := false
		AssertEqual(0, _LLM_Bridge_AgentFeedIsWanted()), AssertEqual(0, _LLM_Bridge_AgentFeeding)
		AssertEqual("", _LLM_Bridge_AgentBuffer), AssertEqual(8, _LLM_Bridge_AgentContentGeneration), AssertEqual(0, _LLM_Bridge_AgentBufferSource)
		AssertEqual(0, _LLM_Bridge_PrefixObserver)
		AssertEqual("Bridge stopped feeding the AI agent's typing observer (the agent's automatic mode no longer watches the typing).", _LBF_Line(State, "LoggerInfo", 2))
		AssertEqual(0, _LLM_Bridge_AgentFeedIsWanted()), AssertEqual(2, _LBF_Count(State, "LoggerInfo"), "the stop too")
		AssertEqual(0, LLM_Bridge_ResetAgentFeed("again"), "nothing was running"), AssertEqual(2, _LBF_Count(State, "LoggerInfo"))
		AssertEqual(9, _LLM_Bridge_AgentContentGeneration, "its readers are retired all the same")
		_LLM_Bridge_AgentFeeding := true
		AssertEqual(1, LLM_Bridge_ResetAgentFeed("pause")), AssertEqual("Bridge stopped feeding the AI agent's typing observer (pause).", _LBF_Line(State, "LoggerInfo", 3))
	}
}
Test("LLM bridge agent feed: it follows the agent's own answer", _LBG_FeedTransitions)

_LBG_ObserveFeeds() {
	_LBG_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Menu
		_LLM_Bridge_AgentBuffer := "ab"
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := _LLM_Bridge_ObserveAgentTyping(1, "c"), "the hook's thread is given back")
		AssertEqual(1, Answer.Value), AssertEqual("ac", _LLM_Bridge_AgentBuffer)
		AssertEqual("LLM_Agent_WatchesTyping,LLM_Agent_Setting,SFD_EnsureFocusTracking,SFD_EnsureFocusTracking,SFD_IsSecureField,LLM_Agent_OnTyping",
			_LBF_Order(State), "its list and its field are read before the text is told")
		AssertEqual("agent_disabled_apps", _LBF_Args(State, "LLM_Agent_Setting")[1])
		Args := _LBF_Args(State, "LLM_Agent_OnTyping")
		AssertEqual("ac", Args[1]), AssertTrue(Args[2].Call() && Args[3].Call(), "its guards are the text just typed")
		_LLM_Menu := Map("agent_disabled_apps", ["fixture"])
		AssertFalse(Args[2].Call(), "with the application's admission"), _LLM_Menu := Map()
		State.Focus["control"] := 103
		AssertFalse(Args[3].Call(), "the probe reads the focus"), AssertTrue(Args[2].Call(), "the guard does not"), State.Focus["control"] := 102
		_LLM_Bridge_AgentContentGeneration += 1
		AssertFalse(Args[2].Call() || Args[3].Call())
		AssertEqual("", _LLM_Bridge_Buffer), AssertEqual(5, _LLM_Bridge_ContentGeneration, "no prediction state moved")
	}
}
Test("LLM bridge agent feed: an admitted character reaches the agent alone", _LBG_ObserveFeeds)

_LBG_ObserveRefusals() {
	for Label, Change in _LBP_Interruptions() {
		_LBG_Run(_Body.Bind(Label, Change, "LLM_Agent_Setting"))
		if Label != "another element"
			_LBG_Run(_Body.Bind(Label, Change, "SFD_IsSecureField"))
	}
	_LBG_Run(_Refused)
	_Body(Label, Change, During, State) {
		global _LLM_Bridge_AgentBuffer
		_LLM_Bridge_AgentBuffer := "ab"
		State.Answers[During] := (*) => (Change.Call(), During == "SFD_IsSecureField" ? false : [])
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "c"), Label . " during " . During)
		AssertEqual("ab", _LLM_Bridge_AgentBuffer, Label . ": the character is dropped"), AssertEqual(0, _LBF_Count(State, "LLM_Agent_OnTyping"))
	}
	_Refused(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		_LLM_Bridge_Active := true
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "a"), "predictions run"), _LLM_Bridge_Active := false
		Suspend(true)
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "a"), "a paused driver"), Suspend(false)
		AssertEqual("", _LBF_Order(State), "neither asks the agent")
		State.Answers["LLM_Agent_WatchesTyping"] := false
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "a"), "an agent that does not watch"), AssertEqual(0, _LBF_Count(State, "SFD_EnsureFocusTracking"))
		State.Answers["LLM_Agent_WatchesTyping"] := true, State.Focus["control"] := 0
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "a"), "a character typed nowhere"), AssertEqual(0, _LBF_Count(State, "SFD_IsSecureField"))
		State.Focus["control"] := 102, _LLM_Bridge_ObserveAgentTyping(0, "a")
		AssertEqual("a", _LLM_Bridge_AgentBuffer)
		_LBF_Read("_LLM_Engine").Value["disable_password_fields"] := false, _LLM_Bridge_ObserveAgentTyping(1, "a")
		AssertEqual("a", _LLM_Bridge_AgentBuffer, "the predictions' filter, on or off, is not the agent's"), State.Calls := [{Name: "LLM_Agent_OnTyping", Args: []}]
		State.Answers["LLM_Agent_Setting"] := (*) => ["fixture"]
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "b"), "an excluded application")
		AssertEqual("", _LLM_Bridge_AgentBuffer, "ends the context"), AssertEqual(0, _LLM_Bridge_AgentBufferSource)
		AssertEqual(1, _LBF_Count(State, "LLM_Agent_OnTyping"))
	}
}
Test("LLM bridge agent feed: a change or a private source stops it", _LBG_ObserveRefusals)

_LBG_ObserveHalves() {
	_LBG_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentBuffer
		AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, Chr(0xD83D)), "half a character is not told")
		AssertEqual("LLM_Agent_InvalidateTyping", _LBF_Order(State, "LLM_Agent_InvalidateTyping", "LLM_Agent_OnTyping", "LLM_Engine_CancelTimer"), "what the text before it armed goes")
		AssertEqual(1, _LLM_Bridge_ObserveAgentTyping(0, Chr(0xDE00))), AssertEqual(Chr(0x1F600), _LLM_Bridge_AgentBuffer)
		_LLM_Bridge_ObserveAgentTyping(0, Chr(0xD83D))
		AssertEqual(1, _LLM_Bridge_ObserveAgentTyping(0, "a")), AssertEqual("a", _LLM_Bridge_AgentBuffer, "an abandoned half ends its context")
		AssertEqual(1, _LLM_Bridge_ObserveAgentTyping(1, "")), AssertEqual("", _LLM_Bridge_AgentBuffer, "an emptied context is told")
	}
}
Test("LLM bridge agent feed: half a character waits for its other half", _LBG_ObserveHalves)

_LBG_ObserveErrors() {
	_LBG_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentFeedErrorTick, _LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS
		State.Answers["LLM_Agent_OnTyping"] := (*) => _LBF_Throw("agent down")
		Throttle := _LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS
		try {
			_LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS := 0x200000000
			AssertEqual(0, _LLM_Bridge_ObserveAgentTyping(0, "a"), "the failure does not reach the hook")
			AssertEqual("AI agent typing observer raised: agent down.", _LBF_Line(State, "LoggerError"), "the first one is told")
			AssertTrue(_LLM_Bridge_AgentFeedErrorTick > 0), _LLM_Bridge_ObserveAgentTyping(0, "a")
			AssertEqual(1, _LBF_Count(State, "LoggerError"), "the next one is not")
		} finally _LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS := Throttle
		for Row in [[1, 0], [59999, 0], [60000, 0], [60001, 1], [3600000, 1]] {
			Seen := {Elapsed: Row[1]}
			Attempt(Tick) {
				State.Calls := [], _LLM_Bridge_AgentFeedErrorTick := Tick - Seen.Elapsed
				_LLM_Bridge_ObserveAgentTyping(0, "a")
				Seen.Lines := _LBF_Count(State, "LoggerError"), Seen.Moved := _LLM_Bridge_AgentFeedErrorTick != Tick - Seen.Elapsed
			}
			_LBN_AtOneTick(Attempt)
			AssertEqual(Row[2], Seen.Lines, Row[1] . " ms after the last one"), AssertEqual(Row[2], Seen.Moved ? 1 : 0)
		}
	}
}
Test("LLM bridge agent feed: a failing agent is told of once a minute", _LBG_ObserveErrors)





; =================================
; =================================
; ======= 2/ Work to cancel =======
; =================================
; =================================

_LBG_WorkTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _Stub_LlmTooltipVisible, _Stub_LlmTooltipLoading, _LLM_Engine
		for Row in [[true, false, false, false, 0, 0], [true, true, false, false, 1, 1], [true, false, true, false, 1, 1],
			[true, false, false, true, 1, 0], [false, true, true, true, 0, 1]] {
			_LLM_Bridge_Active := Row[1], _Stub_LlmTooltipVisible := Row[2], _Stub_LlmTooltipLoading := Row[3]
			State.Answers["LLM_Engine_IsBusy"] := Row[4], _LLM_Engine["timer_active"] := true
			AssertEqual(Row[5], LLM_Bridge_HasActivePredictionWork(), "is there work, case " . A_Index)
			AssertEqual(Row[6], _LLM_Bridge_PredictionBeyondDebounce(), "beyond the debounce, case " . A_Index)
		}
		_Stub_LlmTooltipVisible := false, _Stub_LlmTooltipLoading := false
		_LLM_Engine["timer_active"] := false
		AssertEqual(1, _LLM_Bridge_PredictionBeyondDebounce(), "a request in flight")
		_LLM_Engine.Delete("timer_active")
		AssertEqual(1, _LLM_Bridge_PredictionBeyondDebounce(), "with no debounce ever armed")
		_LLM_Engine := 0
		AssertEqual(1, _LLM_Bridge_PredictionBeyondDebounce(), "or no engine state")
		State.Answers["LLM_Engine_IsBusy"] := false
		AssertEqual(0, _LLM_Bridge_PredictionBeyondDebounce())
	}
}
Test("LLM bridge activity: a tooltip, a spinner or a request is work", _LBG_WorkTable)

; Runs Body(State) with the teardown of a prediction replaced.
_LBG_Cancelling(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "LLM_Tooltip_MarkChainTimingOnly", "LLM_Bridge_DeferTooltipHide")
		Body.Call(State)
	}
}

_LBG_CancelTable() {
	for Reset in [true, false]
		for Row in [[false, false, false, ""], [true, false, false, "shown"], [false, true, false, "shown"], [false, false, true, "busy"]]
			_LBG_Cancelling(_Body.Bind(Reset, Row))
	_Body(Reset, Row, State) {
		global _Stub_LlmTooltipVisible, _Stub_LlmTooltipLoading, _LLM_Bridge_Buffer
		_Stub_LlmTooltipVisible := Row[1], _Stub_LlmTooltipLoading := Row[2], State.Answers["LLM_Engine_IsBusy"] := Row[3]
		_LLM_Bridge_Buffer := "text", Before := A_TickCount
		if Reset
			LLM_Bridge_ResetPredictions()
		else
			AssertEqual(Row[4] == "" ? 0 : 1, LLM_Bridge_OnUserActivity("test"), "whether something was cancelled")
		Expected := Row[4] == "" ? "" : "LLM_Tooltip_MarkChainTimingOnly,LLM_Engine_StopGeneration" . (Row[4] == "shown" ? ",LLM_Bridge_DeferTooltipHide" : "")
		AssertEqual(Expected, _LBF_Order(State, "LLM_Tooltip_MarkChainTimingOnly", "LLM_Engine_StopGeneration", "LLM_Bridge_DeferTooltipHide"),
			"the request ends, then what is shown goes")
		if Expected != "" {
			Tick := _LBF_Args(State, "LLM_Tooltip_MarkChainTimingOnly")[1]
			AssertTrue(Tick >= Before && Tick <= A_TickCount)
		}
		AssertEqual("text", _LLM_Bridge_Buffer, "activity is not navigation: the context stays")
	}
}
Test("LLM bridge activity: it cancels what runs and hides what is shown", _LBG_CancelTable)

_LBG_ResetContext() {
	_LBG_Cancelling(_Body)
	_Body(State) {
		global _LLM_Engine, _LLM_Bridge_Buffer, _LLM_Bridge_Active, _Stub_LlmTooltipVisible
		State.Answers["LLM_Engine_StopGeneration"] := "", _LLM_Engine["reset_on_nav"] := true
		_LLM_Bridge_Active := false, _LLM_Bridge_Buffer := "text", _Stub_LlmTooltipVisible := true
		LLM_Bridge_ResetPredictions()
		AssertEqual("text", _LLM_Bridge_Buffer, "a stopped bridge resets nothing"), AssertEqual("", _LBF_Order(State))
		_LLM_Bridge_Active := true, _Stub_LlmTooltipVisible := false
		LLM_Bridge_ResetPredictions()
		AssertEqual("", _LLM_Bridge_Buffer, "navigation starts a new context, with or without a prediction")
		_LLM_Bridge_Buffer := "text", _LLM_Engine.Delete("reset_on_nav")
		LLM_Bridge_ResetPredictions()
		AssertEqual("text", _LLM_Bridge_Buffer, "only when the setting says so")
		State.Answers["LLM_Tooltip_MarkChainTimingOnly"] := (*) => _LBF_Throw("timing down"), _Stub_LlmTooltipVisible := true
		LLM_Bridge_ResetPredictions(), LLM_Bridge_OnUserActivity()
		AssertEqual(2, _LBF_Count(State, "LLM_Engine_StopGeneration"), "a failed timing mark cancels all the same")
	}
}
Test("LLM bridge activity: navigation clears the context only when set to", _LBG_ResetContext)





; ===================================
; ===================================
; ======= 3/ Keys and pointer =======
; ===================================
; ===================================

_LBG_KeyTable() {
	for Row in [[0x09, 1], [0x08, 0], [0x0A, 0], [0x2F, 0], [0x30, 1], [0x39, 1], [0x3A, 0], [0x5F, 0], [0x60, 1], [0x69, 1], [0x6A, 0],
		[0x10, 1], [0xA5, 1], [0x5B, 1], [0x41, 0]]
		AssertEqual(Row[2], _LLM_Bridge_KeyOperatesTooltip(Row[1]) ? 1 : 0, Format("key 0x{:02X}", Row[1]))
}
Test("LLM bridge keys: Tab, the digits and the modifiers act on a shown prediction", _LBG_KeyTable)

_LBG_TypingKeys() {
	_LBF_Run(_Body)
	_Body(State) {
		; The runtime resolves a literal function name to its address at load.
		Address := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandleW", "Str", "user32", "Ptr"), "AStr", "MapVirtualKeyW", "Ptr")
		_LBF_Stub(State, "_PrefixShortcutModifierHeld", "DllCall")
		State.Answers["_PrefixShortcutModifierHeld"] := false
		for Row in [[0x1F, 0], [0x20, 1], [0x21, 1], [0x41, 1], [0x80000041, 1], [0x10000, 0], [0xFFFF, 1], [0, 0]] {
			State.Answers["DllCall"] := Row[1]
			AssertEqual(Row[2], _LLM_Bridge_KeyTypesText(0x41), Format("a key whose character is 0x{:X}", Row[1]))
		}
		Args := _LBF_Args(State, "DllCall")
		for Index, Value in [Address, "UInt", 0x41, "UInt", 2, "UInt"]
			AssertEqual(Value, Args[Index], "the layout is asked for the key's character")
		State.Calls := [], State.Answers["DllCall"] := 0x41, State.Answers["_PrefixShortcutModifierHeld"] := true
		AssertEqual(0, _LLM_Bridge_KeyTypesText(0x41), "a shortcut types nothing")
		AssertEqual(1, _LLM_Bridge_KeyTypesText(0xE7), "a key that carries its own character always does")
		AssertEqual(0, _LBF_Count(State, "DllCall"))
	}
}
Test("LLM bridge keys: a key types when its layout gives it a character", _LBG_TypingKeys)

_LBG_KeyActivity() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active
		_LBF_Stub(State, "_LLM_Bridge_KeyTypesText", "_LLM_Bridge_PredictionBeyondDebounce", "LLM_Bridge_OnUserActivity")
		State.Answers["LLM_Bridge_OnUserActivity"] := true
		for Row in [[true, 0x41, true, false, 0], [true, 0x41, true, true, 1], [true, 0x41, false, false, 1], [true, 0x70, false, true, 1],
			[true, 0x09, false, true, 0], [false, 0x41, false, true, 0]] {
			State.Calls := [], _LLM_Bridge_Active := Row[1]
			State.Answers["_LLM_Bridge_KeyTypesText"] := Row[3], State.Answers["_LLM_Bridge_PredictionBeyondDebounce"] := Row[4]
			AssertEqual(Row[5], LLM_Bridge_OnKeyActivity(Row[2]), "case " . A_Index)
			AssertEqual(Row[5], _LBF_Count(State, "LLM_Bridge_OnUserActivity"), "case " . A_Index)
		}
		_LLM_Bridge_Active := true
		LLM_Bridge_OnKeyActivity(0x0D)
		AssertEqual("key vk=0x0D", _LBF_Args(State, "LLM_Bridge_OnUserActivity")[1])
		LLM_Bridge_OnPointerActivity("~LButton")
		AssertEqual("pointer ~LButton", _LBF_Args(State, "LLM_Bridge_OnUserActivity", 2)[1])
	}
}
Test("LLM bridge keys: a typing key ends only what goes beyond its own debounce", _LBG_KeyActivity)
