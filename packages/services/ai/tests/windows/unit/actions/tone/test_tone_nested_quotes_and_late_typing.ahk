; tests/unit/ai/actions/tone/test_tone_nested_quotes_and_late_typing.ahk

; ==============================================================================
; MODULE: Nested Quotes And Late Typing (Windows)
; DESCRIPTION:
; The rewrite read from an answer whose quoted text begins with a quote of its
; own, and the line that tells why a typed rewrite was not selected again.
; The fixture is the one of test_tone_step_outcomes.ahk.
;
; ROOT CAUSE ENCODED:
; A rewrite left with the model's own quotes around it is typed with them, and
; a rewrite typed but not selected, without a word, reads as a broken step.
; ==============================================================================

#Requires AutoHotkey v2.0

_LTNQ_NestedAtTheStart() {
	for Pair in [[Chr(0xAB), Chr(0xBB)], [Chr(0x201C), Chr(0x201D)]] {
		Open := Pair[1], Close := Pair[2]
		Text := Open . "Bonjour" . Close . " dit-il"
		AssertEqual(Text, LLM_Tone_Extract("REWRITE: " . Open . Text . Close),
			"the model's quotes go, those of the text stay, pair " . A_Index)
	}
}
Test("LLM tone quotes: a quoted answer may itself begin with a quote", _LTNQ_NestedAtTheStart)

; Each way a step stops being current between its typing and its completion.
_LTNQ_LateTyping() {
	for Name in ["another window", "a newer step"]
		_LTSO_Run(_Body.Bind(Name))
	_Body(Name, Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Tone_Memory, LTSO_REWRITE
		Generation := _LLM_Tone_Generation
		if (Name == "another window")
			Screen.Focus := "window-2"
		else
			_LLM_Tone_Generation += 1
		Selected := []
		_LLM_Tone_OnTyped(Generation, _LTSO_Plan(), "window-1", LTSO_REWRITE, true, "",
			(Count) => (Selected.Push(Count), true))
		AssertEqual(0, Selected.Length, Name . ": nothing is selected there")
		AssertEqual("", _LLM_Tone_Memory, Name . ": the rewrite is not remembered")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO",
			"Tone completion dropped: its step or focused control is no longer current"), Name . ": the log says why")
	}
}
Test("LLM tone outcome: a rewrite typed too late is not selected, and the log says why", _LTNQ_LateTyping)
