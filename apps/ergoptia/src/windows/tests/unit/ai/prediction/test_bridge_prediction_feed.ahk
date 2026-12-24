; tests/unit/ai/prediction/test_bridge_prediction_feed.ahk

; ==============================================================================
; MODULE: LLM Bridge Prediction Feed
; DESCRIPTION:
; A typed character, a Backspace or a closing hotstring tooltip reaches the
; prediction engine only as the current text of the current field, after its
; privacy was read. These cases check what each of them edits, withdraws and
; schedules, and what stops it on the way.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Fn(Tick) so that the clock reads the same before and after it, which lets
; a case state an elapsed time to the millisecond.
_LBN_AtOneTick(Fn) {
	loop 5000 {
		Tick := A_TickCount
		Fn.Call(Tick)
		if A_TickCount == Tick
			return
	}
	throw Error("The clock never stood still for one call.")
}





; ==============================================
; ==============================================
; ======= 1/ After a hotstring's tooltip =======
; ==============================================
; ==============================================

; Runs Body(State) over a typed text a chain may be armed for.
_LBN_Chain(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer
		_LBF_Stub(State, "LLM_Engine_LiveIsActive", "LLM_Engine_WhileHotstringTooltip", "TooltipSurfaceTokenIsCurrent")
		State.Answers["LLM_Engine_LiveIsActive"] := false, State.Answers["LLM_Engine_WhileHotstringTooltip"] := "wait"
		State.Answers["TooltipSurfaceTokenIsCurrent"] := true
		_LLM_Bridge_Buffer := "typed "
		Body.Call(State)
	}
}

_LBN_ChainDelays() {
	_LBN_Chain(_Body)
	_Body(State) {
		for Row in [[[{DurationSec: 1.5}], 1.55], [[{DurationSec: 3}, {DurationSec: 2}, {DurationSec: 4}], 2.05],
			[[{DurationSec: 2}, {DurationSec: 3}], 2.05], [[{}, {DurationSec: 3}], 3.05], [[{DurationSec: 0}, {DurationSec: 3}], 3.05],
			[[{DurationSec: 0.01}], 0.1], [[{}], 86400.05], [[{DurationSec: 0}], 86400.05]] {
			State.Calls := []
			AssertEqual(1, LLM_Bridge_ScheduleAfterHotstring(Row[1]), "case " . A_Index)
			Delay := _LBF_Args(State, "LLM_Engine_StartTimer")[1]
			AssertTrue(Abs(Delay - Row[2]) < 0.000001, "the prediction follows the first row to close, case " . A_Index . ": " . Delay)
		}
	}
}
Test("LLM bridge chain: the prediction follows the tooltip by 50 ms", _LBN_ChainDelays)

_LBN_ChainArguments() {
	_LBN_Chain(_Body)
	_Body(State) {
		global _LLM_Bridge_ContentGeneration, _LLM_Engine
		Token := {}, Surface := {Current: true}
		State.Answers["TooltipSurfaceTokenIsCurrent"] := (Given) => Given == Token && Surface.Current
		_LLM_Engine["disabled_apps"] := ["other.exe"]
		AssertEqual(1, LLM_Bridge_ScheduleAfterHotstring([{DurationSec: 1}], Token))
		Args := _LBF_Args(State, "LLM_Engine_StartTimer")
		AssertEqual("typed ", Args[2], "for the text as it is"), AssertTrue(Args[4] == SetTimer)
		AssertEqual("fixture.exe", Args[5]["source_app"]), AssertEqual(0, Args[5]["source_secure"])
		AssertEqual(0, _LBF_Count(State, "LLM_Agent_Setting"), "a chain is no agent reading")
		AssertTrue(Args[3].Call(), "its guard holds while nothing changed")
		Surface.Current := false
		AssertFalse(Args[3].Call(), "and ends with the tooltip"), Surface.Current := true
		_LLM_Engine["disabled_apps"] := ["fixture"]
		AssertFalse(Args[3].Call(), "with the application's admission"), _LLM_Engine["disabled_apps"] := []
		_LLM_Bridge_ContentGeneration := 6
		AssertFalse(Args[3].Call(), "and with the text")
		_LLM_Bridge_ContentGeneration := 5, State.Calls := []
		AssertEqual(1, LLM_Bridge_ScheduleAfterHotstring([{DurationSec: 1}]), "a chain without a surface")
		Guard := _LBF_Args(State, "LLM_Engine_StartTimer")[3]
		AssertTrue(Guard.Call()), _LLM_Bridge_ContentGeneration := 6
		AssertFalse(Guard.Call(), "still belongs to its text")
	}
}
Test("LLM bridge chain: it is armed for one text, one surface and one source", _LBN_ChainArguments)

_LBN_ChainSettings() {
	for Row in [[true, true, true, "wait", false, ""], [false, true, true, "wait", false, ""], [false, false, true, "wait", false, ""],
		[true, false, true, "wait", false, ""], [true, true, false, "wait", false, ""], [true, true, false, "wait", true, 1],
		[true, true, true, "both", false, 0], [true, true, true, "both", true, 1], [true, false, true, "wait", true, ""]]
		_LBN_Chain(_Body.Bind(Row, A_Index))
	_Body(Row, Index, State) {
		global _LLM_Bridge_Active, _LLM_Engine
		_LLM_Bridge_Active := Row[1], _LLM_Engine["enabled"] := Row[2], _LLM_Engine["after_hotstring"] := Row[3]
		State.Answers["LLM_Engine_WhileHotstringTooltip"] := Row[4], State.Answers["LLM_Engine_LiveIsActive"] := Row[5]
		Expected := Index == 1 ? 1 : Row[6]
		AssertEqual(Expected, LLM_Bridge_ScheduleAfterHotstring([{DurationSec: 1}]), "settings, case " . Index)
		AssertEqual(Expected == 1 ? 1 : 0, _LBF_Count(State, "LLM_Engine_StartTimer"), "one timer or none, case " . Index)
	}
}
Test("LLM bridge chain: the settings decide, and live mode always chains", _LBN_ChainSettings)

_LBN_ChainRefusals() {
	Cases := Map("no rows", (State) => State.Rows := [], "rows that are none", (State) => State.Rows := "rows",
		"a tooltip already replaced", (State) => State.Answers["TooltipSurfaceTokenIsCurrent"] := false,
		"nothing typed", (State) => _LBF_Write("_LLM_Bridge_Buffer", {Known: true, Value: ""}),
		"a text without a source", (State) => _LBF_Write("_LLM_Bridge_BufferSource", {Known: true, Value: 0}),
		"another focus", (State) => State.Focus["control"] := 103,
		"text typed while privacy was read", (State) => State.Answers["SFD_IsSecureField"] := (*) => (_LBP_Text(), false),
		"a password field", (State) => State.Answers["SFD_IsSecureField"] := true,
		"an engine that arms nothing", (State) => State.Answers["LLM_Engine_StartTimer"] := false)
	for Label, Spoil in Cases
		_LBN_Chain(_Body.Bind(Label, Spoil))
	_Body(Label, Spoil, State) {
		State.Rows := [{DurationSec: 1}]
		Spoil.Call(State)
		AssertEqual(0, LLM_Bridge_ScheduleAfterHotstring(State.Rows, {}), Label)
		AssertEqual(Label == "an engine that arms nothing" ? 1 : 0, _LBF_Count(State, "LLM_Engine_StartTimer"), Label . ": nothing is armed")
		AssertEqual(InStr(Label, "privacy") || InStr(Label, "password") || InStr(Label, "arms") ? 1 : 0,
			_LBF_Count(State, "SFD_IsSecureField"), Label . ": a field is read only for a chain that can still run")
	}
}
Test("LLM bridge chain: a stale, private or empty text arms nothing", _LBN_ChainRefusals)

_LBN_DeferredHide() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "LLM_Tooltip_GetPresentedToken", "LLM_Tooltip_WithdrawExact", "LLM_Tooltip_HideExact")
		Shown := {Name: "shown"}, Other := {Name: "other"}, Withdrawn := {Name: "withdrawn"}
		State.Answers["LLM_Tooltip_GetPresentedToken"] := 0
		AssertEqual(0, LLM_Bridge_DeferTooltipHide()), AssertEqual(0, _LBF_Count(State, "LLM_Tooltip_WithdrawExact"), "nothing shown")
		State.Answers["LLM_Tooltip_GetPresentedToken"] := Shown, State.Answers["LLM_Tooltip_WithdrawExact"] := 0
		AssertEqual(0, LLM_Bridge_DeferTooltipHide()), AssertEqual(0, _LBF_Count(State, "SetTimer"), "an offer already withdrawn")
		AssertTrue(_LBF_Args(State, "LLM_Tooltip_WithdrawExact")[1] == Shown), AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_WithdrawExact")[2])
		State.Answers["LLM_Tooltip_WithdrawExact"] := (*) => Withdrawn
		AssertEqual(1, LLM_Bridge_DeferTooltipHide(true, Other))
		AssertTrue(_LBF_Args(State, "LLM_Tooltip_WithdrawExact", 2)[1] == Other, "the offer named, not the one shown now")
		AssertEqual(1, _LBF_Args(State, "LLM_Tooltip_WithdrawExact", 2)[2])
		AssertEqual(0, _LBF_Count(State, "LLM_Tooltip_HideExact"), "the drawing waits for its own thread")
		Timer := _LBF_Args(State, "SetTimer")
		AssertEqual(-1, Timer[2]), Timer[1].Call()
		AssertTrue(_LBF_Args(State, "LLM_Tooltip_HideExact")[1] == Withdrawn), AssertEqual(1, _LBF_Args(State, "LLM_Tooltip_HideExact")[2])
	}
}
Test("LLM bridge hide: an offer is withdrawn at once and erased later", _LBN_DeferredHide)





; ============================================
; ============================================
; ======= 2/ A character, read at once =======
; ============================================
; ============================================

_LBN_CharacterFeeds() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Engine
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar")
		State.Answers["_LLM_Bridge_NotifyChar"] := "answer"
		_LLM_Bridge_Buffer := "a"
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := LLM_Bridge_OnChar("b"), "the hook's thread is given back")
		AssertEqual("answer", Answer.Value)
		AssertEqual("ab", _LLM_Bridge_Buffer), AssertEqual(6, _LLM_Bridge_ContentGeneration)
		AssertEqual(11, _LLM_Engine["request_id"]), AssertEqual("", _LLM_Engine["active_request_signature"])
		AssertEqual("LLM_Agent_WatchesTyping,SFD_EnsureFocusTracking,SFD_EnsureFocusTracking,SFD_IsSecureField,LLM_Engine_CancelTimer,_LLM_Bridge_NotifyChar",
			_LBF_Order(State), "the field is read before the text enters the context")
		Args := _LBF_Args(State, "_LLM_Bridge_NotifyChar")
		AssertEqual("b", Args[1]), AssertEqual("ab", Args[2]), AssertEqual(102, Args[4]["control"]), AssertEqual(0, Args[5]["source_secure"])
		AssertTrue(Args[3].Call(), "its guard is the text just typed")
		_LLM_Bridge_ContentGeneration := 7
		AssertFalse(Args[3].Call()), _LLM_Engine.Delete("request_id")
		LLM_Bridge_OnChar("c")
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that never asked starts at one")
	}
}
Test("LLM bridge character: it enters the context after its field was read", _LBN_CharacterFeeds)

_LBN_CharacterFilters() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar", "_LLM_Bridge_ReadTypingPrivacy")
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Receipt()
		for Row in [[true, false, 1], ["missing", false, 1], [false, false, 0], [false, true, 1]] {
			State.Calls := []
			if Row[1] == "missing"
				_LLM_Engine.Delete("disable_password_fields")
			else
				_LLM_Engine["disable_password_fields"] := Row[1]
			State.Answers["LLM_Agent_WatchesTyping"] := Row[2], State.Answers["LLM_Agent_Setting"] := (*) => ["app"]
			LLM_Bridge_OnChar("a")
			AssertEqual(Row[3], _LBF_Count(State, "SFD_EnsureFocusTracking"), "is the focus tracked, case " . A_Index)
			AssertEqual(Row[2] ? 1 : 0, _LBF_Count(State, "LLM_Agent_Setting"), "is the agent's list read, case " . A_Index)
			Args := _LBF_Args(State, "_LLM_Bridge_ReadTypingPrivacy")
			AssertEqual(Row[2] ? 1 : 0, Args[2]), AssertEqual(Row[2] ? 1 : 0, Args[3].Length, "the list goes with the reading, case " . A_Index)
		}
		AssertEqual("agent_disabled_apps", _LBF_Args(State, "LLM_Agent_Setting")[1])
	}
}
Test("LLM bridge character: each filter reads only what it needs", _LBN_CharacterFilters)

_LBN_CharacterRetired() {
	for Label, Change in _LBP_Interruptions() {
		_LBF_Run(_Body.Bind(Label, Change, "LLM_Agent_WatchesTyping"))
		if Label != "another element"
			_LBF_Run(_Body.Bind(Label, Change, "SFD_IsSecureField"))
	}
	_LBF_Run(_Refused)
	_Body(Label, Change, During, State) {
		global _LLM_Bridge_Buffer
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar")
		_LLM_Bridge_Buffer := "a"
		State.Answers[During] := (*) => (Change.Call(), false)
		AssertEqual(0, LLM_Bridge_OnChar("b"), Label . " during " . During)
		AssertEqual("a", _LLM_Bridge_Buffer, Label . ": the character is dropped, the context stays")
		AssertEqual("", _LBF_Order(State, "_LLM_Bridge_NotifyChar", "LLM_Engine_CancelTimer"), Label . ": and nothing is withdrawn")
	}
	_Refused(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Engine, _LLM_Bridge_ContentGeneration
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar")
		_LLM_Bridge_Active := false
		AssertEqual(0, LLM_Bridge_OnChar("a"), "a stopped bridge"), _LLM_Bridge_Active := true
		Suspend(true)
		AssertEqual(0, LLM_Bridge_OnChar("a"), "a paused driver"), Suspend(false)
		AssertEqual("", _LBF_Order(State), "neither reads anything")
		State.Focus["control"] := 0
		AssertEqual(0, LLM_Bridge_OnChar("a"), "a character typed nowhere"), State.Focus["control"] := 102
		_LLM_Bridge_Buffer := "typed", State.Answers["SFD_IsSecureField"] := true
		AssertEqual(0, LLM_Bridge_OnChar("s"), "a password"), AssertEqual("", _LLM_Bridge_Buffer, "ends the context")
		AssertEqual(11, _LLM_Engine["request_id"]), AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_NotifyChar"))
	}
}
Test("LLM bridge character: a change while it is read drops the character", _LBN_CharacterRetired)

_LBN_CharacterHalves() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar")
		State.Answers["_LLM_Bridge_NotifyChar"] := true
		AssertEqual(0, LLM_Bridge_OnChar(Chr(0xD83D)), "half a character is not reported")
		AssertEqual(1, _LBF_Count(State, "LLM_Agent_InvalidateTyping")), AssertEqual(12, _LLM_Engine["request_id"], "and withdraws what the text before it asked")
		AssertEqual(1, LLM_Bridge_OnChar(Chr(0xDE00))), AssertEqual(Chr(0x1F600), _LLM_Bridge_Buffer)
		LLM_Bridge_OnChar(Chr(0xD83D))
		AssertEqual(1, LLM_Bridge_OnChar("b")), AssertEqual("b", _LLM_Bridge_Buffer, "an abandoned half ends its context")
		_LLM_Bridge_Buffer := ""
		AssertEqual(1, LLM_Bridge_OnChar(""), "an empty event on an empty context is reported")
	}
}
Test("LLM bridge character: half a character waits for its other half", _LBN_CharacterHalves)





; ==========================================
; ==========================================
; ======= 3/ What the engine is told =======
; ==========================================
; ==========================================

; Runs Body(State, Notify) where Notify tells of "ab" typed in the fixture field.
_LBN_Notified(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_LastLogTick
		_LBF_Stub(State, "_LLM_Engine_HotstringTooltipHolds", "LLM_Engine_LiveOverride", "LLM_Tooltip_InGracePeriod", "LLM_Bridge_DeferTooltipHide")
		State.Answers["_LLM_Engine_HotstringTooltipHolds"] := false, State.Answers["LLM_Tooltip_InGracePeriod"] := false
		State.Answers["LLM_Engine_LiveOverride"] := "override"
		_LLM_Bridge_Buffer := "ab", _LLM_Bridge_LastLogTick := A_TickCount
		Notify(Receipt := unset, Guard := unset, Text := "ab") => _LLM_Bridge_NotifyChar("b", Text,
			IsSet(Guard) ? Guard : (*) => true, _LBF_Source(), IsSet(Receipt) ? Receipt : _LBF_Receipt())
		Body.Call(State, Notify)
	}
}

_LBN_NotifyEngine() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Engine
		Notify()
		AssertEqual("LLM_Agent_WatchesTyping,LLM_Agent_InvalidateTyping,LLM_Engine_LiveOverride,_LLM_Engine_HotstringTooltipHolds,LLM_Engine_OnKeystroke",
			_LBF_Order(State), "an agent that does not watch is told to forget, then the engine plans")
		Args := _LBF_Args(State, "LLM_Engine_OnKeystroke")
		AssertEqual("ab", Args[1]), AssertTrue(Args[2] == TimerSetCallback), AssertEqual("fixture.exe", Args[4]["source_app"])
		AssertTrue(Args[3].Call()), _LLM_Engine["disabled_apps"] := ["fixture"]
		AssertFalse(Args[3].Call(), "an exclusion added meanwhile applies"), _LLM_Engine["disabled_apps"] := []
		AssertEqual("override", _LBF_Args(State, "_LLM_Engine_HotstringTooltipHolds")[1])
		State.Calls := [], State.Answers["_LLM_Engine_HotstringTooltipHolds"] := true
		AssertEqual("", Notify(), "a shown hotstring keeps the surface")
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_OnKeystroke"))
	}
}
Test("LLM bridge notice: the engine plans on the text unless a hotstring is shown", _LBN_NotifyEngine)

_LBN_NotifyRefusals() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Bridge_Buffer
		AssertEqual(0, Notify(, (*) => false)), AssertEqual("", _LBF_Order(State), "a retired text tells nobody")
		AssertEqual(0, Notify(, , "a" . Chr(0xD83D))), AssertEqual("", _LBF_Order(State), "nor half a character")
		for Late in [2, 3] {
			State.Calls := [], Asked := {Count: 0, Last: Late}
			AssertEqual(0, Notify(, (*) => (Asked.Count += 1) < Asked.Last), "a guard that ends at its check " . Late)
			AssertEqual(0, _LBF_Count(State, "LLM_Engine_OnKeystroke"))
			AssertEqual(Late - 2, _LBF_Count(State, "LLM_Agent_InvalidateTyping"), "before or after the agent was told")
		}
		State.Calls := []
		AssertEqual(0, Notify(_LBF_Receipt("source_secure", true)))
		AssertEqual("", _LLM_Bridge_Buffer, "a private text is dropped"), AssertEqual(0, _LBF_Count(State, "LLM_Engine_OnKeystroke"))
		State.Calls := []
		Notify(, , "")
		AssertEqual("", _LBF_Args(State, "LLM_Engine_OnKeystroke")[1], "an emptied context is told as such")
	}
}
Test("LLM bridge notice: a retired, incomplete or private text tells nobody", _LBN_NotifyRefusals)

_LBN_NotifyWithoutSource() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration
		_LLM_Bridge_NotifyChar("b", "older")
		Args := _LBF_Args(State, "LLM_Engine_OnKeystroke")
		AssertEqual("ab", Args[1], "without a source the live context is told")
		AssertEqual(0, Args[4]["source_secure"], "after its field was read"), AssertTrue(Args[3].Call())
		AssertEqual(0, _LBF_Count(State, "LLM_Agent_Setting"), "for the predictions alone")
		_LLM_Bridge_ContentGeneration := 6
		AssertFalse(Args[3].Call(), "for that text alone"), _LLM_Bridge_ContentGeneration := 5
		State.Calls := [], State.Answers["LLM_Agent_WatchesTyping"] := true
		_LLM_Bridge_NotifyChar("b", "older")
		AssertEqual(1, _LBF_Count(State, "LLM_Agent_Setting"), "and for an agent that watches")
		State.Calls := [], _LLM_Bridge_Buffer := ""
		AssertEqual(0, _LLM_Bridge_NotifyChar("b", "older"), "an empty context has nothing to tell")
		_LLM_Bridge_Buffer := "ab", State.Focus["control"] := 0
		AssertEqual(0, _LLM_Bridge_NotifyChar("b", "older"), "nor does one without a field")
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_OnKeystroke"))
	}
}
Test("LLM bridge notice: without a source it reads the live one", _LBN_NotifyWithoutSource)

_LBN_NotifyAgent() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Bridge_BufferAgentSafe, _LLM_Engine, _LLM_Bridge_ContentGeneration
		State.Answers["LLM_Agent_WatchesTyping"] := true
		Notify()
		Args := _LBF_Args(State, "LLM_Agent_OnTyping")
		AssertEqual("ab", Args[1]), AssertTrue(Args[2].Call() && Args[3].Call(), "a watching agent reads the text")
		AssertEqual(0, _LBF_Count(State, "LLM_Agent_InvalidateTyping")), AssertEqual(1, _LLM_Bridge_BufferAgentSafe)
		State.Focus["control"] := 103
		AssertTrue(Args[2].Call(), "its guard reads no focus"), AssertFalse(Args[3].Call(), "its probe does"), State.Focus["control"] := 102
		_LLM_Bridge_ContentGeneration := 6
		AssertFalse(Args[2].Call() || Args[3].Call(), "newer text ends both"), _LLM_Bridge_ContentGeneration := 5
		_LBF_Write("_LLM_Menu", {Known: true, Value: Map("agent_disabled_apps", ["fixture"])})
		AssertFalse(Args[2].Call(), "so does the agent's own exclusion"), _LBF_Write("_LLM_Menu", {Known: true, Value: Map()})
		_LLM_Engine["disable_password_fields"] := false
		for Receipt in [_LBF_Receipt("source_secure", true), _LBF_Receipt("agent_apps", ["fixture"])] {
			_LLM_Bridge_BufferAgentSafe := true, State.Calls := []
			Notify(Receipt)
			AssertEqual(0, _LLM_Bridge_BufferAgentSafe, "a text the agent may not read closes the context, case " . A_Index)
			AssertEqual("LLM_Agent_InvalidateTyping", _LBF_Order(State, "LLM_Agent_InvalidateTyping", "LLM_Agent_OnTyping"))
			AssertEqual(1, _LBF_Count(State, "LLM_Engine_OnKeystroke"), "for the agent alone")
			Notify()
			AssertEqual(0, _LBF_Count(State, "LLM_Agent_OnTyping"), "until the context starts again")
		}
		_LLM_Bridge_BufferAgentSafe := true, State.Answers["LLM_Agent_WatchesTyping"] := false
		Notify(_LBF_Receipt("agent_apps", ["fixture"]))
		AssertEqual(1, _LLM_Bridge_BufferAgentSafe, "an agent that does not watch excludes nothing")
		Notify(_LBF_Receipt("source_secure", true))
		AssertEqual(0, _LLM_Bridge_BufferAgentSafe, "a password is closed to it all the same")
	}
}
Test("LLM bridge notice: the agent reads only a context it may read whole", _LBN_NotifyAgent)

_LBN_NotifyShownPrediction() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _Stub_LlmTooltipVisible
		for Row in [[false, false, 0], [false, true, 0], [true, true, 0], [true, false, 1]] {
			_Stub_LlmTooltipVisible := Row[1], State.Answers["LLM_Tooltip_InGracePeriod"] := Row[2], State.Calls := []
			Notify()
			AssertEqual(Row[3], _LBF_Count(State, "LLM_Bridge_DeferTooltipHide"), "typing hides a prediction seen long enough, case " . A_Index)
			AssertEqual(1, _LBF_Count(State, "LLM_Engine_OnKeystroke"), "and is always told")
		}
		State.Answers["LoggerDebug"] := (*) => _LBF_Throw("log down"), State.Calls := []
		Notify()
		AssertEqual(1, _LBF_Count(State, "LLM_Bridge_DeferTooltipHide"), "a failing log keeps nothing on screen")
	}
}
Test("LLM bridge notice: typing dismisses a prediction once it could be seen", _LBN_NotifyShownPrediction)

_LBN_NotifyLogThrottle() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _LLM_Bridge_LastLogTick
		for Row in [[0, 0], [1999, 0], [2000, 0], [2001, 1], [60000, 1]] {
			Seen := {Elapsed: Row[1]}
			Attempt(Tick) {
				State.Calls := [], _LLM_Bridge_LastLogTick := Tick - Seen.Elapsed
				Notify()
				Seen.Lines := _LBF_Count(State, "LoggerInfo"), Seen.Kept := _LLM_Bridge_LastLogTick == Tick - Seen.Elapsed
			}
			_LBN_AtOneTick(Attempt)
			AssertEqual(Row[2], Seen.Lines, Row[1] . " ms after the last line")
			AssertEqual(Row[1] == 0 || !Row[2], Seen.Kept, Row[1] . " ms: the next line counts from the last one")
		}
	}
}
Test("LLM bridge notice: one log line every two seconds at most", _LBN_NotifyLogThrottle)





; =======================================
; =======================================
; ======= 4/ Edits after the fact =======
; =======================================
; =======================================

_LBN_LiveAfterExpansion() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _Stub_LlmTooltipVisible, _LLM_Bridge_PrefixObserver, _LLM_Bridge_BufferSource, SFD_FIELD_CACHE
		_LBF_Stub(State, "LLM_Engine_LiveIsActive", "LLM_Bridge_DeferTooltipHide")
		_Stub_LlmTooltipVisible := true
		State.Answers["LLM_Engine_LiveIsActive"] := false
		AssertEqual(0, LLM_Bridge_ReissueLiveAfterExpansion(), "outside live mode")
		State.Answers["LLM_Engine_LiveIsActive"] := true, _LLM_Bridge_Active := false
		AssertEqual(0, LLM_Bridge_ReissueLiveAfterExpansion(), "a stopped bridge"), _LLM_Bridge_Active := true
		AssertEqual(0, _LBF_Count(State, "LLM_Bridge_DeferTooltipHide")), AssertEqual(0, _LLM_Bridge_PrefixObserver)
		for Secure in [false, true] {
			SFD_FIELD_CACHE["secure"] := Secure, State.Calls := []
			AssertEqual(1, LLM_Bridge_ReissueLiveAfterExpansion())
			AssertEqual(1, _LBF_Count(State, "LLM_Bridge_DeferTooltipHide"), "the prediction for the replaced text goes")
			AssertEqual("", _LLM_Bridge_PrefixObserver.Char), AssertEqual(Secure, _LLM_Bridge_PrefixObserver.CapturedSecure ? true : false)
			AssertEqual(102, _LLM_Bridge_PrefixObserver.Source["control"]), AssertTrue(_LLM_Bridge_PrefixObserver.FocusFn == _LBF_Read("_LLM_Bridge_ReadLiveFocus").Value)
			AssertEqual(-1, _LBF_Args(State, "TimerSetCallback", Secure ? 2 : 1)[2], "and the new text is reported later")
		}
		_Stub_LlmTooltipVisible := false, State.Calls := []
		AssertEqual(1, LLM_Bridge_ReissueLiveAfterExpansion()), AssertEqual(0, _LBF_Count(State, "LLM_Bridge_DeferTooltipHide"))
		SFD_FIELD_CACHE["focus_generation"] := 48
		AssertEqual(0, LLM_Bridge_ReissueLiveAfterExpansion(), "a field left behind")
		SFD_FIELD_CACHE["focus_generation"] := 47, _LLM_Bridge_BufferSource := 0
		AssertEqual(0, LLM_Bridge_ReissueLiveAfterExpansion(), "a text without a field")
	}
}
Test("LLM bridge expansion: live mode asks again on the expanded text", _LBN_LiveAfterExpansion)

_LBN_Backspace() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Engine, _LLM_Bridge_PrefixObserver, _LLM_Bridge_BufferAgentSafe
		for Row in [["abc", "ab"], ["a" . Chr(0x1F600), "a"], ["", ""]] {
			_LLM_Bridge_Buffer := Row[1], _LLM_Bridge_ContentGeneration := 5, _LLM_Engine["request_id"] := 10, State.Calls := []
			_LLM_Engine["active_request_signature"] := "signature"
			_LBF_AssertInterruptible(() => AssertEqual(1, LLM_Bridge_OnBackspace()), "the key's thread is given back")
			AssertEqual(Row[2], _LLM_Bridge_Buffer, "one whole character goes")
			AssertEqual(6, _LLM_Bridge_ContentGeneration), AssertEqual(11, _LLM_Engine["request_id"]), AssertEqual("", _LLM_Engine["active_request_signature"])
			AssertEqual(1, _LBF_Count(State, "LLM_Engine_CancelTimer")), AssertEqual(1, _LLM_Bridge_BufferAgentSafe)
			AssertEqual("", _LLM_Bridge_PrefixObserver.Char), AssertEqual(0, _LLM_Bridge_PrefixObserver.CapturedSecure)
			AssertEqual(-1, _LBF_Args(State, "TimerSetCallback", _LBF_Count(State, "TimerSetCallback"))[2], "the shorter text is reported later")
		}
		_LLM_Engine.Delete("request_id"), LLM_Bridge_OnBackspace()
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that never asked starts at one")
		State.Focus := Map("hwnd", 101, "control", 102, "NativeConclusive", 1, "NativeSecure", 1)
		for Filter in [true, "missing", false] {
			_LLM_Bridge_Buffer := "abc", _LLM_Bridge_BufferAgentSafe := true, _LLM_Engine["request_id"] := 10
			if Filter == "missing"
				_LLM_Engine.Delete("disable_password_fields")
			else
				_LLM_Engine["disable_password_fields"] := Filter
			AssertEqual(1, LLM_Bridge_OnBackspace(), "a private Backspace is reported too")
			AssertEqual(Filter ? "" : "ab", _LLM_Bridge_Buffer, "it ends a protected context")
			AssertEqual(Filter ? 1 : 0, _LLM_Bridge_BufferAgentSafe, "and closes an unprotected one to the agent")
			AssertEqual(11, _LLM_Engine["request_id"]), AssertEqual(1, _LLM_Bridge_PrefixObserver.CapturedSecure)
		}
	}
}
Test("LLM bridge Backspace: it takes one character and withdraws the older request", _LBN_Backspace)

_LBN_BackspaceRetired() {
	for Label, Change in _LBP_Interruptions()
		_LBF_Run(_Body.Bind(Label, Change))
	_LBF_Run(_Refused)
	_Body(Label, Change, State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ReadLiveFocus, _LLM_Bridge_PrefixObserver
		_LLM_Bridge_Buffer := "abc"
		_LLM_Bridge_ReadLiveFocus := () => (Change.Call(), State.Focus.Clone())
		AssertEqual(0, LLM_Bridge_OnBackspace(), Label), AssertEqual("abc", _LLM_Bridge_Buffer, Label . ": the older key edits nothing")
		AssertEqual(0, _LLM_Bridge_PrefixObserver, Label)
	}
	_Refused(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_Active, _LLM_Bridge_ReadLiveFocus, _LLM_Bridge_PrefixObserver
		_LLM_Bridge_Buffer := "abc", Reads := {Count: 0}
		_LLM_Bridge_ReadLiveFocus := () => (Reads.Count += 1, State.Focus.Clone())
		_LLM_Bridge_Active := false
		AssertEqual(0, LLM_Bridge_OnBackspace(), "a stopped bridge"), _LLM_Bridge_Active := true
		Suspend(true)
		AssertEqual(0, LLM_Bridge_OnBackspace(), "a paused driver"), Suspend(false)
		AssertEqual(0, Reads.Count, "neither reads the focus"), AssertEqual("abc", _LLM_Bridge_Buffer)
		State.Focus["control"] := 0
		AssertEqual(0, LLM_Bridge_OnBackspace(), "a key pressed nowhere"), AssertEqual(0, _LLM_Bridge_PrefixObserver)
	}
}
Test("LLM bridge Backspace: a change while the focus is read keeps the text", _LBN_BackspaceRetired)

_LBN_UnknownEditAndFlush() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_Active, _LLM_Bridge_AgentFeeding
		_LBF_Stub(State, "LLM_Bridge_ResetPredictions", "LoggerIsDebugEnabled")
		State.Answers["LoggerIsDebugEnabled"] := true
		_LLM_Bridge_Buffer := "text", _LLM_Bridge_AgentBuffer := "text", _LLM_Bridge_AgentFeeding := true
		LLM_Bridge_OnUnknownEdit("Undo")
		AssertEqual("", _LLM_Bridge_Buffer . _LLM_Bridge_AgentBuffer, "an edit nobody can follow ends both contexts")
		AssertEqual(1, _LBF_Count(State, "LLM_Bridge_ResetPredictions"))
		AssertEqual("Undo: AI typing context dropped (unknown edit).", _LBF_Line(State, "LoggerDebug"))
		_LLM_Bridge_Active := false, State.Answers["LoggerIsDebugEnabled"] := false, State.Calls := []
		_LLM_Bridge_Buffer := "text", _LLM_Bridge_AgentBuffer := "text"
		LLM_Bridge_OnUnknownEdit("Paste")
		AssertEqual("text", _LLM_Bridge_Buffer, "a stopped bridge holds no live context"), AssertEqual("", _LLM_Bridge_AgentBuffer)
		AssertEqual(0, _LBF_Count(State, "LLM_Bridge_ResetPredictions") + _LBF_Count(State, "LoggerDebug"))
		LLM_Bridge_OnFlush()
		AssertEqual("text", _LLM_Bridge_Buffer), AssertEqual(0, _LBF_Count(State, "LLM_Bridge_ResetPredictions"))
		_LLM_Bridge_Active := true, LLM_Bridge_OnFlush()
		AssertEqual("", _LLM_Bridge_Buffer, "Enter starts a new context"), AssertEqual(1, _LBF_Count(State, "LLM_Bridge_ResetPredictions"))
	}
}
Test("LLM bridge edits: an unknown edit or a flush starts a new context", _LBN_UnknownEditAndFlush)
