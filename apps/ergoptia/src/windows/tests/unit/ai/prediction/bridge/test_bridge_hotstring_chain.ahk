; tests/unit/ai/prediction/bridge/test_bridge_hotstring_chain.ahk

; ==============================================================================
; MODULE: LLM Bridge Hotstring Chain
; DESCRIPTION:
; A prediction follows a hotstring's tooltip once it closes, for the text it was
; typed after and nothing newer. These cases check its delay, its guards, the
; settings that arm it, and how a shown offer is taken down.
; ==============================================================================

#Requires AutoHotkey v2.0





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
