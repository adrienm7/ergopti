; tests/unit/core/ui/tooltip/edges/test_prediction_early_answers.ahk

; ==============================================================================
; MODULE: Tooltip Early Answers Tests
; DESCRIPTION:
; What the prediction panel answers when it is asked too early or beside a part
; that is missing: a key pressed before the panel is ready, a paused driver, a
; guard nobody can ask, a bubble without the owner of the navigation keys.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; The keyboard answers from the first line of the script on: Tab, the arrows and the
; preview may ask about the panel before anything prepared it.
_TPEA_AKeyMayComeFirst(Timers) {
	global _TooltipActiveSurface, LLM_HOTSTRING_TOOLTIP_SHOW_BOTH
	_TooltipActiveSurface := unset
	AssertEqual("", LLM_TooltipGetText(), "Tab stays the application's")
	AssertTrue(LLM_TooltipIsVisible() == false)
	AssertTrue(LLM_TooltipOwnsSurface() == false, "a preview may be shown")
	AssertTrue(LLM_TooltipNavCycleIsOwned() == false, "the arrows stay the application's")
	AssertEqual(0, LLM_TooltipGetAcceptSnapshot())
	AssertTrue(TooltipIsVisible() == false)
	_TooltipActiveSurface := _TLSC_Surface()
	_TooltipActiveSurface.DecisionItems := [{ Text: "one", FireDecision: 1 }]
	LLM_HOTSTRING_TOOLTIP_SHOW_BOTH := unset
	AssertEqual(0, _LLM_TooltipSharedHotstringItems().Length, "nothing is shared before that choice can be read")
}
Test("prediction early: a key pressed before the panel is ready finds no prediction",
	() => _TTK_WithScreen(_TPEA_AKeyMayComeFirst, Map("LLM_HOTSTRING_TOOLTIP_SHOW_BOTH", "both")))

; An object that answers yes to any call, but offers none.
_TPEA_AnswersAnything() {
	Guard := {}
	Guard.DefineProp("__Call", { Call: (*) => true })
	return Guard
}

_TPEA_AGuardMustBeAskable() {
	AssertTrue(!_LLM_TooltipRenderGuardIsCurrent(Map("render_guard", _TPEA_AnswersAnything())),
		"a yes to any question is not the yes of a guard")
}
Test("prediction early: only what can be called may let a render through", _TPEA_AGuardMustBeAskable)

_TPEA_APausedDriverAsksNobody(Timers) {
	Asked := []
	Meta := Map("render_guard", () => (Asked.Push(1), true))
	AssertTrue(_TTK_WhileSuspended(() => LLM_TooltipShowLoading(Meta)) == false)
	AssertEqual(0, Asked.Length, "the engine of a paused driver is left alone")
	AssertEqual(0, _TooltipPendingRequest, "and nothing is about to be shown")
}
Test("prediction early: a paused driver asks nobody whether it may wait", () => _TTK_WithScreen(_TPEA_APausedDriverAsksNobody))

_TPEA_ThePredictionsStandAlone() {
	AssertChildReport(["an offer", "1 two claimed |",
		"a panel put off", "0 | timer(Waited,0)! measure"],
		TestReportOfChild("fixtures\core\ui\prediction_alone_body.ahk"))
}
Test("prediction alone: it is offered and put off without the navigation keys (prediction-alone)",
	_TPEA_ThePredictionsStandAlone)
