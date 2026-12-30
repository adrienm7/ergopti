; tests/unit/dictionary/test_dictionary_answer_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Answers (dictionary-autocorrect)
; DESCRIPTION:
; What the dictionary engine answers for what is no word, what a loaded file
; keeps, and what the layer does with a setting removed, a dropped load, a
; window without a title and an accepted completion.
;
; FEATURES & RATIONALE:
; 1. The fixtures of the sibling dictionary tests build every world.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Engine ===========
; =============================
; =============================

TestDictionaryAnswers_NotAWord() {
	Engine := _DCD_Engine(Map())
	AssertEqual("", Dictionary_CaseShape(Engine.Charset, ["1"]), "a digit has no case shape")
	Answer := Dictionary_Correct(Engine, "12345", _DCD_Active([]), &Reason)
	AssertEqual("", Answer, "nothing to correct")
	AssertEqual("not_a_word", Reason)
}
Test("dictionary answers: a string that is no word is left alone (dictionary-autocorrect)",
	TestDictionaryAnswers_NotAWord)

TestDictionaryAnswers_MalformedLine() {
	Message := ""
	try _Dictionary_CheckLines("broken", "C:\fr.txt", "frequent")
	catch as Err
		Message := Err.Message
	AssertEqual("Dictionary C:\fr.txt: malformed frequent line.", Message)
}
Test("dictionary answers: a malformed line names the file and section (dictionary-autocorrect)",
	TestDictionaryAnswers_MalformedLine)

TestDictionaryAnswers_FirstAccent() {
	Check() {
		global _DictionaryLayer
		AssertEqual("trés", Dictionary_Accent(_DictionaryLayer.Engine.Dicts["fr"], "tres"),
			"the first accented word of the file is restored")
	}
	_DCG_With(Check)
}
Test("dictionary answers: the first accented word of a file is found (dictionary-autocorrect)",
	TestDictionaryAnswers_FirstAccent)





; ============================
; ============================
; ======= 2/ Layer ===========
; ============================
; ============================

TestDictionaryAnswers_AppRemoved() {
	Check(Dir) {
		global _DictionaryLayer, Features
		Features := _DCL_Features("auto", true, ["fr"], ["Notepad.exe"])
		DictionaryLayer_Init(Dir)
		DictionaryLayer_Sync()
		AssertTrue(_DictionaryLayer.DisabledApps.Has("notepad.exe"))
		Features := _DCL_Features("auto", true, ["fr"], [])
		DictionaryLayer_Sync()
		AssertEqual(0, _DictionaryLayer.DisabledApps.Count, "an application removed from the list is served again")
	}
	_DCL_With(Check)
}
Test("dictionary answers: an excluded application can be allowed again (dictionary-autocorrect)",
	TestDictionaryAnswers_AppRemoved)

TestDictionaryAnswers_DroppedLoad() {
	Check(Dir) {
		global _DictionaryLayer, _LC_Settings
		Turns := [], Seams := _TXM_Seams()
		try {
			Seams.Stub(TimerArmOneShotMs, (Callback, *) => Turns.Push(Callback))
			DictionaryLayer_Init(Dir)
			DictionaryLayer_Sync()
			_DCL_Load()
			_LC_Settings := _DCL_Typed(["en"])
			DictionaryLayer_Sync()
			Dropped := Turns[Turns.Length]
			_LC_Settings := _DCL_Typed()
			DictionaryLayer_Sync()
			_LC_Settings := _DCL_Typed(["en"])
			DictionaryLayer_Sync()
			Dropped.Call()
			AssertEqual(0, _DictionaryLayer.Job.Engine, "the turn of a dropped load does nothing for the new one")
		} finally Seams.Restore()
	}
	_DCL_With(Check)
}
Test("dictionary answers: a dropped load never advances its successor (dictionary-autocorrect)",
	TestDictionaryAnswers_DroppedLoad)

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

TestDictionaryAnswers_Measured() {
	Check() {
		Labels := [], Seams := _TXM_Seams()
		try {
			Seams.Stub(HotPath_LogIfSlow, (Label, *) => Labels.Push(Label))
			_DCG_Correct("tres ")
		} finally Seams.Restore()
		AssertEqual(1, Labels.Length)
		AssertEqual("Dictionary.Correct", Labels[1], "a slow correction is named in the performance log")
	}
	_DCG_With(Check)
}
Test("dictionary answers: a correction is timed under its own name (dictionary-autocorrect)",
	TestDictionaryAnswers_Measured)

TestDictionaryAnswers_Ledger() {
	Check() {
		Kinds := [], Seams := _TXM_Seams()
		try {
			Seams.Stub(_HSE_QueueFireLog, (Trigger, Output, Kind, *) => Kinds.Push(Kind))
			_DCG_Painted()
			AssertTrue(DictionaryLayer_CompletionTryAccept())
		} finally Seams.Restore()
		AssertEqual(1, Kinds.Length)
		AssertEqual("star", Kinds[1], "an accepted completion is counted as a validated suggestion")
	}
	_DCG_With(Check)
}
Test("dictionary answers: an accepted completion is recorded as validated (dictionary-autocorrect)",
	TestDictionaryAnswers_Ledger)
