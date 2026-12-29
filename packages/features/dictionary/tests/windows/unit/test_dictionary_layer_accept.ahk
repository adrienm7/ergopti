; tests/unit/dictionary/test_dictionary_layer_accept.ahk

; ==============================================================================
; MODULE: Dictionary Completion Acceptance Tests
; DESCRIPTION:
; What Tab hands to the hotstring dispatcher when it accepts a completion, what
; follows each of its answers, and the questions a hotkey asks before the driver
; has any of the state they compare.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Seams, Steps) on a painted offer for Word with the dispatcher
; replaced: Answer is what it returns, Steps every call the acceptance makes.
_DAC_With(Word, Answer, Body) {
	Check() {
		_DCG_Painted(Word)
		Steps := [], Seams := _TXM_Seams()
		; The dispatcher answers through a reference, which _TXM_Seams does not carry.
		Dispatch(Self, Spec, EndChar, &Effect, *) {
			Steps.Push({ name: "dispatch", args: [Spec, EndChar, Effect], critical: A_IsCritical })
			Effect := "the effect"
			return Answer
		}
		Seams.Stub(_PrefixCancelRender, _TXM_Spy(Steps, "cancel"))
		Seams.Stub(TooltipHide, _TXM_Spy(Steps, "hide"))
		Seams.Stub(_PrefixCommitPostFireEffect, _TXM_Spy(Steps, "commit"))
		Seams.Stub(_HSE_QueueFireLog, _TXM_Spy(Steps, "count"))
		HSE_DispatchMatch.DefineProp("Call", { Call: Dispatch })
		try Body.Call(Steps)
		finally {
			HSE_DispatchMatch.DeleteProp("Call")
			Seams.Restore()
		}
	}
	_DCG_With(Check)
}

_DAC_Spec(Spec, Expected) {
	Text := ""
	for Name in ["Trigger", "Length", "Star", "InWord", "CaseSensitive", "TransientKind", "Replacement", "OnlyText",
			"FinalResult", "IsPrivate", "Category", "Section"]
		Text .= Spec.%Name% . "|"
	AssertEqual(Expected, Text)
}

TestDictionaryAccept_Suffix(Steps) {
	Previous := Critical("Off")
	try {
		Log := _DCL_Log(() => AssertEqual(true, DictionaryLayer_CompletionTryAccept()))
		AssertEqual(0, A_IsCritical, "the keyboard is not held once the word is typed")
	} finally Critical(Previous)
	AssertEqual("cancel hide dispatch commit count", _TXM_Names(Steps), "the bubble goes before the word is typed")
	for Step in Steps
		AssertTrue(Step.critical, Step.name . " runs before the next key")
	AssertEqual("DictionaryAccept", Steps[2].args[1])
	AssertEqual(true, Steps[2].args[2])
	_DAC_Spec(Steps[3].args[1], "|0|1|1|1|dictionary_completion|our|1|0|0|autocorrection|dictionary_completion|")
	AssertEqual("", Steps[3].args[2], "no end character: Tab is consumed")
	AssertEqual(0, Steps[3].args[3])
	AssertEqual("the effect", Steps[4].args[1])
	Counted := ""
	for Value in Steps[5].args
		Counted .= Value . "|"
	AssertEqual("bonj|bonjour|star|autocorrection|dictionary_completion|", Counted, "the statistics know what was saved")
	AssertContains(Log, "[DEBUG] [Dictionary] Completion accepted (suffix).")
}
Test("dictionary accept: the missing letters are typed as one expansion (dictionary-autocorrect)",
	_DAC_With.Bind("bonj", 1, TestDictionaryAccept_Suffix))

TestDictionaryAccept_Rewrites(Steps) {
	global _DictionaryLayer
	Offer := _DictionaryLayer.Offer
	Offer.Suffix := "", Offer.Output := "Bônjour"
	Log := _DCL_Log(() => AssertEqual(true, DictionaryLayer_CompletionTryAccept()))
	_DAC_Spec(Steps[3].args[1], "bonj|4|1|1|1|dictionary_completion|Bônjour|1|0|0|autocorrection|dictionary_completion|")
	AssertContains(Log, "[DEBUG] [Dictionary] Completion accepted (rewritten).")
}
Test("dictionary accept: a word whose accents differ replaces the prefix (dictionary-autocorrect)",
	_DAC_With.Bind("bonj", 1, TestDictionaryAccept_Rewrites))

; The key-down was seen before the offer was taken: that sighting serves once.
TestDictionaryAccept_KeyDownSeen(Steps) {
	global _DictionaryLayer
	_DictionaryLayer.TabKeyDownSeen := true
	AssertEqual(true, DictionaryLayer_CompletionTryAccept())
	AssertTrue(_DictionaryLayer.TabKeyDownSeen == false, "the next Tab is its own press")
	AssertFalse(_DictionaryLayer.TabClaimed, "nothing is left to claim")
}
Test("dictionary accept: a key-down already seen is used once (dictionary-autocorrect)",
	_DAC_With.Bind("bonj", 1, TestDictionaryAccept_KeyDownSeen))

; A press the dispatcher finishes later is consumed, and settles its own effects.
TestDictionaryAccept_Pending(Steps) {
	global _DictionaryLayer
	Log := _DCL_Log(() => AssertEqual(true, DictionaryLayer_CompletionTryAccept()))
	AssertEqual("cancel hide dispatch", _TXM_Names(Steps))
	AssertEqual("", Log)
	AssertTrue(_DictionaryLayer.TabClaimed, "its key-down still belongs to the completion")
}
Test("dictionary accept: a word typed later is not counted twice (dictionary-autocorrect)",
	_DAC_With.Bind("bonj", Map("Pending", true), TestDictionaryAccept_Pending))

TestDictionaryAccept_OtherMap(Steps) {
	DictionaryLayer_CompletionTryAccept()
	AssertEqual("cancel hide dispatch commit count", _TXM_Names(Steps))
}
Test("dictionary accept: a finished answer is settled at once (dictionary-autocorrect)",
	_DAC_With.Bind("bonj", Map("Done", true), TestDictionaryAccept_OtherMap))

TestDictionaryAccept_Row() {
	Check() {
		Row := _DCG_Offer("bonj")[1]
		for Name in ["Glyph", "GlyphNameKey", "ColorHex"]
			AssertEqual("", Row.%Name%, "the row carries no " . Name)
	}
	_DCG_With(Check)
}
Test("dictionary accept: the row of a completion is a plain one (dictionary-autocorrect)", TestDictionaryAccept_Row)

; The Tab hotkey asks from the first message pump, before any of these exist.
TestDictionaryAccept_FirstMoments() {
	Check() {
		global _DictionaryLayer, HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		_DCG_Painted()
		AssertTrue(DictionaryLayer_CompletionVisible())
		Saved := HSE_Buffer
		HSE_Buffer := unset
		try AssertEqual(false, DictionaryLayer_CompletionVisible(), "no engine buffer yet")
		finally HSE_Buffer := Saved
		_PrefixContentGeneration := unset
		try AssertEqual(false, DictionaryLayer_CompletionVisible(), "no watched word yet")
		finally _PrefixContentGeneration := 7
		_PrefixInputContextGeneration := unset
		try AssertEqual(false, DictionaryLayer_CompletionVisible(), "no watched field yet")
		finally _PrefixInputContextGeneration := 3
		AssertTrue(DictionaryLayer_CompletionVisible())
		Layer := _DictionaryLayer
		_DictionaryLayer := unset
		try {
			AssertEqual(false, DictionaryLayer_CompletionVisible(), "no layer yet")
			AssertEqual(false, DictionaryLayer_TakeOffer())
			AssertEqual(false, DictionaryLayer_ClaimTabKeyDown())
		} finally _DictionaryLayer := Layer
	}
	_DCG_With(Check)
}
Test("dictionary accept: a hotkey may ask before the driver is ready (dictionary-autocorrect)",
	TestDictionaryAccept_FirstMoments)

TestDictionaryAccept_WordAndHost() {
	global HSE_StartIsWordBoundary, HSE_WORD_TERMINATORS
	Saved := HSE_StartIsWordBoundary, SavedEnds := HSE_WORD_TERMINATORS
	Face := Chr(0x1F600)
	try {
		HSE_StartIsWordBoundary := false
		for Row in [["a " . Face . "bc", Face . "bc", true], ["(" . Face, Face, true], [Face, Face, false], ["", "", false], ["x", "x", false], [" x", "x", true]] {
			AssertEqual(Row[2], _DictionaryLayer_TrailingWord(Row[1], &Known), "in « " . Row[1] . " »")
			AssertEqual(Row[3], Known, "the start of « " . Row[1] . " »")
		}
		HSE_WORD_TERMINATORS := " J"
		AssertEqual("bc", _DictionaryLayer_TrailingWord("aJbc", &Known), "a letter chosen as an end character")
		AssertEqual(true, Known)
		HSE_StartIsWordBoundary := true
		AssertEqual("", _DictionaryLayer_TrailingWord("", &Known))
		AssertEqual(true, Known)
		_Stub_SetOutputHost("untitled.exe", "")
		AssertEqual("untitled.exe", _DictionaryLayer_ForegroundApp(), "a window without a title has a program")
	} finally {
		HSE_StartIsWordBoundary := Saved, HSE_WORD_TERMINATORS := SavedEnds
		SimulateRegularApp()
	}
}
Test("dictionary accept: the word being typed starts after any symbol (dictionary-autocorrect)",
	TestDictionaryAccept_WordAndHost)

; Between two words there is nothing to complete: the field is not even probed.
TestDictionaryAccept_NoWord() {
	Check() {
		global _DictionaryLayer
		Probes := []
		DictionaryLayer_ConfigureProbes(() => (Probes.Push(1), false), () => "winword.exe", (Token) => true)
		_DictionaryLayer.Constants["completion"]["min_prefix_length"] := 0
		AssertEqual("", _DCG_Offer(""))
		AssertEqual(0, Probes.Length)
		AssertTrue(_DCG_Offer("bonj") is Array)
		AssertEqual(1, Probes.Length)
	}
	_DCG_With(Check)
}
Test("dictionary accept: nothing is asked while no word is typed (dictionary-autocorrect)", TestDictionaryAccept_NoWord)
