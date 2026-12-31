; tests/unit/dictionary/test_dictionary_answer_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Layer Hosts and Ledger (dictionary-autocorrect)
; DESCRIPTION:
; What the layer does with a window without a title, and how an accepted
; completion is counted.
; ==============================================================================

#Requires AutoHotkey v2.0

; A window whose title cannot be read still has an executable.
_DictionaryAnswers_Untitled(RequireTitle := false) {
	return Map("Valid", !RequireTitle, "Exe", "untitled.exe")
}

TestDictionaryAnswers_UntitledWindow() {
	Seams := _TXM_Seams()
	try {
		Seams.Stub(OutputHostResolve, _DictionaryAnswers_Untitled)
		AssertEqual("untitled.exe", _DictionaryLayer_ForegroundApp())
	} finally Seams.Restore()
}
Test("dictionary answers: a window without a title is still an application (dictionary-autocorrect)",
	TestDictionaryAnswers_UntitledWindow)

TestDictionaryAnswers_Ledger() {
	Check(Trial) {
		Kinds := [], Seams := _TXM_Seams()
		try {
			Seams.Stub(_HSE_QueueFireLog, (Trigger, Output, Kind, *) => Kinds.Push(Kind))
			_DCG_Painted(Trial)
			AssertTrue(DictionaryLayer_CompletionTryAccept())
		} finally Seams.Restore()
		AssertEqual(1, Kinds.Length)
		AssertEqual("star", Kinds[1], "an accepted completion is counted as a validated suggestion")
	}
	_DCG_With(Check)
}
Test("dictionary answers: an accepted completion is recorded as validated (dictionary-autocorrect)",
	TestDictionaryAnswers_Ledger)
