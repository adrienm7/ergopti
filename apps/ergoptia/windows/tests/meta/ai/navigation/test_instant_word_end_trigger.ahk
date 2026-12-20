; tests/meta/ai/navigation/test_instant_word_end_trigger.ahk

; ==============================================================================
; MODULE: LLM Word-Boundary Trigger Meta Test
; DESCRIPTION:
; Static source guard for finding llm-instant-word-end-trigger (F-M07) and the
; word-boundary-only trigger that replaced the mid-word pause.
;
; The instant_on_word_end option once changed nothing, because no keystroke
; path consumed it. The shared plan now owns both decisions: the engine feeds
; it whether the buffer ends at a word boundary (LLMRequestPlan.EndsAtWordBoundary,
; the shared word_boundary vectors), and the plan arms a completed word at once
; when instant_on_word_end is on and nothing inside a word.
;
; Meta-static because ai/engine is not in the headless runner's include graph;
; it scans the function bodies via the move-resilient _DriverFuncBody helper.
; ==============================================================================

#Requires AutoHotkey v2.0


_LIWE_AssertWordEndTrigger() {
	; OnChar must reach the shared observer, which hands the buffer to the engine.
	OnChar := _DriverFuncBody("LLM_Bridge_OnChar")
	Assert(OnChar != "", "LLM_Bridge_OnChar must exist")
	AssertContains(OnChar, "Generation := _LLM_Bridge_ContentGeneration",
		"the observer must retain the committed edit's generation")
	Captured := InStr(OnChar, "BridgeBuffer := _LLM_Bridge_Buffer")
	Released := InStr(OnChar, "Critical(PreviousCritical)")
	Assert(Captured > 0 && Released > Captured,
		"the ordinary observer must capture its buffer before releasing the edit claim")
	AssertContains(OnChar, "Current := _LLM_Bridge_TypingSourceCurrent.Bind(Source, true, Generation)",
		"the shared observer cannot borrow a later edit's generation")
	Notify := _DriverFuncBody("_LLM_Bridge_NotifyChar")
	Assert(Notify != "", "the shared character observer must exist")
	AssertContains(OnChar, "_LLM_Bridge_NotifyChar(ch, BridgeBuffer, Current, Source, Receipt)",
		"ordinary character admission must reach the shared observer")
	AssertContains(Notify, "LLM_Engine_OnKeystroke(Buffer, TimerSetCallback, PublishGuard, Receipt)",
		"every character reaches the engine with its publication guard")
	Assert(!InStr(Notify, "IsWordEndTrigger"),
		"the bridge no longer keeps its own word-end rule: the shared plan decides")

	; The engine classifies the buffer with the shared rule and asks the plan.
	OnKey := _DriverFuncBody("LLM_Engine_OnKeystroke")
	Assert(OnKey != "", "the prediction keystroke owner must exist")
	AssertContains(OnKey, "LLMRequestPlan.EndsAtWordBoundary(buffer)",
		"the keystroke feeds the plan the shared word boundary (word-boundary-only trigger)")
	Assert(!InStr(OnKey, "delay_override_ms"),
		"the word end no longer bypasses the plan with a delay override")

	; The plan consumes instant_on_word_end and skips a keystroke inside a word.
	Plan := _DriverFileSource("request_plan.ahk")
	AssertContains(Plan, "if this.InstantOnWordEnd", "the plan honours instant_on_word_end")
	AssertContains(Plan, "return this._SkipMidWord()", "the plan arms nothing inside a word")
}
Test("LLM: a completed word fires the prediction, instantly when asked (llm-instant-word-end-trigger)", _LIWE_AssertWordEndTrigger)
