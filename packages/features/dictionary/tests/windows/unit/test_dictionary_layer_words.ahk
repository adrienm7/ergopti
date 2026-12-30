; tests/unit/dictionary/test_dictionary_layer_words.ahk

; ==============================================================================
; MODULE: Dictionary Layer with the Word Engine
; DESCRIPTION:
; The dictionary layer (dictionary/engine/layer.ahk) once the word engine the
; computers share with the phones answers: through the watcher's real character
; callback, with the recorded sends as the screen, and the engine's answers given
; by the test on a later turn. A correction is typed only while the text it was
; asked about is still what the screen reads; Backspace gives the word back and
; keeps it; a word left is learned, by the word engine and in the learned words; a completion shows the engine's word for the letters it was asked for.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Trial) in _DLT_With's layer, with words that answer when the test says so.
_DLW_With(Body, App := "winword.exe", Secure := false, SameField := true, Teaches := true) {
	Prepare() {
		DictionaryLayer_ConfigureProbes(() => Secure, () => App, (Token) => true, () => SameField, () => Teaches)
		Trial := { Ready: true, Corrections: [], Suggestions: [], Offers: [], Nexts: [], Kept: [], Learned: [], Erased: [],
			Held: [], Made: 0, Learns: true }
		DictionaryLayer_UseWords({
			IsReady: (*) => Trial.Ready,
			Release: (*) => 0,
			Correct: (Self, Before, Strength, EndedBy, OnMade, OnLeft) => Trial.Corrections.Push({ Before: Before,
				Strength: Strength, EndedBy: EndedBy, OnMade: OnMade, OnLeft: OnLeft }),
			CorrectNow: (Self, Before, Strength, EndedBy, WaitMs, OnLeft) => (Trial.Held.Push({ Before: Before,
				EndedBy: EndedBy, WaitMs: WaitMs, OnLeft: OnLeft }), Trial.Made),
			Learn: (Self, Before, EndedBy, OnLearned) => (Trial.Learned.Push(Before . "|" . EndedBy),
				Trial.Learns ? OnLearned.Call() : 0),
			Offer: (Self, Before, Strength, OnMade) => Trial.Offers.Push({ Before: Before, OnMade: OnMade }),
			Next: (Self, Before, OnBest) => Trial.Nexts.Push({ Before: Before, OnBest: OnBest }),
			Erased: (Self, Before) => Trial.Erased.Push(Before),
			Suggest: (Self, Before, Strength, OnBest) => Trial.Suggestions.Push({ Before: Before, OnBest: OnBest }),
			Keep: (Self, Word) => Trial.Kept.Push(Word)
		})
		Body.Call(Trial)
	}
	_DLT_With(Prepare, App, Secure)
}

; « Leave my text alone », without its notice.
_DLW_Quiet(On) {
	global HSE_QuietTyping := On
}

_DLW_Answer(Asked, Text, Erase) {
	Asked.OnMade.Call({ Text: Text, Erase: Erase, Kind: "accent" })
}

TestLayerWords_CorrectsOnALaterTurn() {
	Check(Trial) {
		global _Stub_RecordedSends, HSE_Undoable
		_DLT_Type("il est tres ")
		AssertEqual(0, _Stub_RecordedSends.Length, "the key itself types nothing, the old dictionaries included")
		AssertEqual("il est tres", Trial.Corrections[Trial.Corrections.Length].Before, "the engine reads the text before the space")
		AssertEqual(" ", Trial.Corrections[Trial.Corrections.Length].EndedBy, "and what ended the word")
		_DLW_Answer(Trial.Corrections[Trial.Corrections.Length], "très", 4)
		AssertEqual("{BackSpace 5}{Text}très ", _DLT_LastBurst(), "the word and its space are erased, the correction typed")
		AssertEqual("il est très ", HSE_Buffer, "the engine buffer reads the corrected text")
		Undo := HSE_Undoable
		Assert(IsObject(Undo), "the correction keeps the hotstring undo record")
		HSE_Undoable := ""
		AssertTrue(HSE_UndoExpansion(Undo, 1), "the immediate Backspace restores the typed word")
		AssertEqual("{BackSpace 4}{Text}tres ", _DLT_LastBurst(), "the word comes back as typed")
		AssertEqual("tres", _DT_Text(Trial.Kept), "and it is a word from now on")
	}
	_DLW_With(Check)
}
Test("dictionary layer words: a correction is typed on a later turn, and Backspace keeps the word typed (windows-words)",
	TestLayerWords_CorrectsOnALaterTurn)

TestLayerWords_CorrectsSeveralWordsAndPairs() {
	Check(Trial) {
		_DLT_Type("🙂parceque ")
		_DLW_Answer(Trial.Corrections[1], "parce que", 8)
		AssertEqual("🙂parce que ", HSE_Buffer, "the pair before the word is untouched")
	}
	_DLW_With(Check)
	Typography(Trial) {
		global HSE_Buffer
		_DLT_Type("tres!")
		; Typography while typing put its space before the mark while the engine answered.
		HSE_Buffer := "tres" . Chr(0x202F) . "!"
		_DLW_Answer(Trial.Corrections[1], "très", 4)
		AssertEqual("très" . Chr(0x202F) . "!", HSE_Buffer, "the space typography typed stays")
	}
	_DLW_With(Typography)
}
Test("dictionary layer words: a correction counts characters, and keeps typography's space (windows-words)",
	TestLayerWords_CorrectsSeveralWordsAndPairs)

TestLayerWords_DropsAnAnswerThatCameLate() {
	Late(Change, Why, SameField := true) {
		Check(Trial) {
			global _Stub_RecordedSends
			_DLT_Type("tres ")
			Change.Call()
			Sent := _Stub_RecordedSends.Length
			_DLW_Answer(Trial.Corrections[1], "très", 4)
			AssertEqual(Sent, _Stub_RecordedSends.Length, Why)
		}
		_DLW_With(Check, , , SameField)
	}
	Late(() => _DLT_Type("b"), "a letter typed since keeps the word")
	Late(() => 0, "a focus that moved keeps the word", false)
	Late(() => _PrefixInvalidateInputContext(1, true, , "gone"), "another field keeps the word")
	Late(() => (_DictionaryLayer.Choices.Correct := "off"), "the switch turned off keeps the word")
	AnotherEnd() {
		global HSE_Buffer := "tres."
	}
	Late(AnotherEnd, "another end keeps the word")
}
Test("dictionary layer words: an answer about a text that changed types nothing (windows-words)",
	TestLayerWords_DropsAnAnswerThatCameLate)

TestLayerWords_Refusals() {
	Silent(Text, Why, App := "winword.exe", Secure := false) {
		_DLW_With((Trial) => (_DLT_Type(Text), AssertEqual(0, Trial.Corrections.Length, Why)), App, Secure)
	}
	Silent("tres ", "a code editor asks nothing", "Code.exe")
	Silent("tres ", "a secure field asks nothing", "winword.exe", true)
	Silent("jusqu'", "an apostrophe does not finish a word")
	Silent("  ", "two spaces finish no word")
	Old(Trial) {
		Trial.Ready := false
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length)
		AssertEqual("{BackSpace 5}{Text}très ", _DLT_LastBurst(), "until the words are here, the dictionaries answer")
	}
	_DLW_With(Old)
}
Test("dictionary layer words: the same places are left alone, and the dictionaries answer until the words do (windows-words)",
	TestLayerWords_Refusals)

TestLayerWords_LearnsWhenAsked() {
	Left(Trial) {
		global _DictionaryLayer
		_DLT_Type("mon zorblax ")
		AssertEqual(0, Trial.Learned.Length, "nothing is learned before the engine judged the word")
		Trial.Corrections[Trial.Corrections.Length].OnLeft.Call()
		AssertEqual("mon zorblax| ", _DT_Text(Trial.Learned), "the engine learns the word it left")
		AssertEqual("", _LWT_Words(), "typed once, it is not one of the user's own words yet")
		_DLT_Type("mon zorblax ")
		Trial.Corrections[Trial.Corrections.Length].OnLeft.Call()
		AssertEqual("zorblax:2", _LWT_Words(), "typed twice, it is kept on this computer")
		Asked := Trial.Corrections.Length
		_DLT_Type("zorblax ")
		AssertEqual(Asked, Trial.Corrections.Length, "the user's own word is not sent for a correction")
		AssertEqual("zorblax:3", _LWT_Words(), "and counts once more")
		Trial.Learns := false
		_DLT_Type("zorblax ")
		AssertEqual("zorblax:3", _LWT_Words(), "what the engine refuses to learn is not counted")
	}
	_LWT_With((*) => _DLW_With(Left))
	Off(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Choices.Learn := false
		loop 2 {
			_DLT_Type("zorblax ")
			Trial.Corrections[A_Index].OnLeft.Call()
		}
		AssertEqual(0, Trial.Learned.Length, "nothing new once the switch is off")
		AssertEqual("", _LWT_Words())
		_DictionaryLayer.Choices.Correct := "off"
		_DLT_Type("zorblax ")
		AssertEqual(2, Trial.Corrections.Length, "with neither correction nor learning, nothing is asked")
	}
	_LWT_With((*) => _DLW_With(Off))
	CompletionAlone(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Choices.Correct := "off"
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length, "nothing is corrected")
		AssertEqual("tres| ", _DT_Text(Trial.Learned), "the word is learned, as on the phone")
	}
	_DLW_With(CompletionAlone)
	Protected(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Choices.Correct := "off"
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Learned.Length, "a password is never learned")
	}
	_DLW_With(Protected, "winword.exe", true)
	PrivateWindow(Trial) {
		_DLT_Type("tres ")
		Trial.Corrections[1].OnLeft.Call()
		AssertEqual(0, Trial.Learned.Length, "a private window teaches nothing")
		_DLT_Type("sius ")
		_DLW_Answer(Trial.Corrections[2], "suis", 4)
		HSE_UndoExpansion(HSE_Undoable, 1)
		AssertEqual("sius", _DT_Text(Trial.Kept), "a correction taken back there holds until the driver stops")
		AssertEqual("", _LWT_Words(), "and is not kept on this computer")
	}
	_LWT_With((*) => _DLW_With(PrivateWindow, , , , false))
}
Test("dictionary layer words: words are learned while the switch is on, never in a secure field or a private window (computers-learn)",
	TestLayerWords_LearnsWhenAsked)

TestLayerWords_TheUsersOwnWords() {
	Check(Trial) {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		_DLT_Type("tres ")
		_DLW_Answer(Trial.Corrections[1], "très", 4)
		HSE_UndoExpansion(HSE_Undoable, 1)
		AssertEqual("tres", _DT_Text(Trial.Kept), "the word engine keeps the word typed")
		AssertEqual("tres:2", _LWT_Words(), "and it is one of the user's own words from now on")
		LearnedWords_Keep("zorblax")
		_DLT_Type("zorb")
		Items := DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
		AssertEqual("zorblax", Items[1].Text, "the user's own word is offered before those of the word engine")
		AssertEqual(0, Trial.Suggestions.Length)
	}
	_LWT_With((*) => _DLW_With(Check))
}
Test("dictionary layer words: a correction taken back and a word added are the user's own (computers-learn)",
	TestLayerWords_TheUsersOwnWords)

TestLayerWords_CompletesOnALaterTurn() {
	Check(Trial) {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		Rows(OnAnswer := (*) => 0) => DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration,
			_PrefixInputContextGeneration, OnAnswer)
		Told := []
		_DLT_Type("bonj")
		AssertTrue(Rows((*) => Told.Push("again")) == DICTIONARY_ANSWER_AWAITED, "the engine is asked")
		AssertTrue(Rows() == DICTIONARY_ANSWER_AWAITED, "and once only for the same text")
		AssertEqual(1, Trial.Suggestions.Length)
		AssertEqual("bonj", Trial.Suggestions[1].Before)
		Trial.Suggestions[1].OnBest.Call("bonjour")
		AssertEqual(1, Told.Length, "its answer asks for the rows again")
		Items := Rows()
		AssertEqual("bonjour", Items[1].Text, "the bubble shows the engine's word")
		DictionaryLayer_CompletionPresented(Items, {})
		AssertTrue(DictionaryLayer_CompletionTryAccept(), "Tab accepts it")
		AssertEqual("{BackSpace 0}{Text}our", _DLT_LastBurst(), "only the missing letters are typed")
	}
	_DLW_With(Check)
	Late(Trial) {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		Rows(OnAnswer := (*) => 0) => DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration,
			_PrefixInputContextGeneration, OnAnswer)
		Told := []
		_DLT_Type("evene")
		Rows((*) => Told.Push("first"))
		_DLT_Type("m")
		Rows((*) => Told.Push("second"))
		Trial.Suggestions[1].OnBest.Call("événement")
		AssertEqual(0, Told.Length, "an answer for fewer letters asks for nothing")
		AssertTrue(Rows() == DICTIONARY_ANSWER_AWAITED)
		Trial.Suggestions[2].OnBest.Call("événement")
		Items := Rows()
		DictionaryLayer_CompletionPresented(Items, {})
		AssertTrue(DictionaryLayer_CompletionTryAccept())
		AssertEqual("{BackSpace 6}{Text}événement", _DLT_LastBurst(), "other accents rewrite the word")
		_DLT_Type("s")
		Rows()
		Trial.Suggestions[3].OnBest.Call("événements")
		AssertEqual("", Rows(), "the word already typed is no completion")
	}
	_DLW_With(Late)
}
Test("dictionary layer words: a completion is the engine's word for the letters typed (windows-words)",
	TestLayerWords_CompletesOnALaterTurn)

TestLayerWords_OneEngine() {
	_DLW_With((Trial) => AssertThrows(() => DictionaryLayer_UseWords({}), "a second word engine is refused"))
}
Test("dictionary layer words: one word engine per layer (windows-words)", TestLayerWords_OneEngine)

TestLayerWords_LeavesMistakesAlone() {
	Check(Trial) {
		_DictionaryLayer.Choices.Correct := "off"
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length, "no correction is asked for")
		AssertEqual("tres| ", _DT_Text(Trial.Learned), "the word written is learned all the same")
		_DLT_Type("jusqu'")
		AssertEqual(1, Trial.Learned.Length, "half a word is not learned")
	}
	_DLW_With(Check)
}
Test("dictionary layer words: mistakes left alone, the words written are still learned (words-computers-menus)",
	TestLayerWords_LeavesMistakesAlone)

; The rows the watcher's render would ask for now.
_DLW_Rows(OnAnswer := (*) => 0) {
	global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	return DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration, OnAnswer)
}

TestLayerWords_OffersACorrection() {
	Check(Trial) {
		global _Stub_RecordedSends, HSE_Undoable
		_DictionaryLayer.Choices.Correct := "offer"
		_DLT_Type("il est tres")
		AssertTrue(_DLW_Rows() == DICTIONARY_ANSWER_AWAITED, "what the word could be is asked while it is typed")
		AssertEqual("il est tres", Trial.Offers[1].Before)
		AssertEqual(0, Trial.Suggestions.Length, "the correction comes before the end of the word")
		Trial.Offers[1].OnMade.Call({ Text: "très", Erase: 4, Kind: "accent" })
		Items := _DLW_Rows()
		AssertEqual("très", Items[1].Text, "the bubble shows the correction")
		AssertEqual(0, _Stub_RecordedSends.Length, "nothing is typed by itself")
		DictionaryLayer_CompletionPresented(Items, {})
		AssertTrue(DictionaryLayer_CompletionTryAccept(), "Tab takes it")
		AssertEqual("{BackSpace 4}{Text}très", _DLT_LastBurst())
		Undo := HSE_Undoable
		Assert(IsObject(Undo), "it can be taken back")
		HSE_Undoable := ""
		AssertTrue(HSE_UndoExpansion(Undo, 1))
		AssertEqual("tres", _DT_Text(Trial.Kept), "the word typed is then a word")
	}
	_DLW_With(Check)
	Ended(Trial) {
		_DictionaryLayer.Choices.Correct := "offer"
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length, "a space corrects nothing")
	}
	_DLW_With(Ended)
	Completed(Trial) {
		_DictionaryLayer.Choices.Correct := "offer"
		_DLT_Type("bonj")
		_DLW_Rows()
		Trial.Offers[1].OnMade.Call(0)
		AssertEqual("bonj", Trial.Suggestions[1].Before, "a word without a correction is completed")
		Trial.Suggestions[1].OnBest.Call("bonjour")
		AssertEqual("bonjour", _DLW_Rows()[1].Text)
	}
	_DLW_With(Completed)
	Alone(Trial) {
		_DictionaryLayer.Choices.Correct := "offer", _DictionaryLayer.Choices.Completion := false
		_DLT_Type("bonj")
		_DLW_Rows()
		Trial.Offers[1].OnMade.Call(0)
		AssertEqual(0, Trial.Suggestions.Length, "without completions only corrections are offered")
		AssertEqual("", _DLW_Rows())
	}
	_DLW_With(Alone)
}
Test("dictionary layer words: a correction can be offered in the bubble instead of typed (words-computers-menus)",
	TestLayerWords_OffersACorrection)

TestLayerWords_OffersTheNextWord() {
	Check(Trial) {
		_DLT_Type("bonne ")
		AssertTrue(_DLW_Rows() == DICTIONARY_ANSWER_AWAITED, "after a space, the next word is asked")
		AssertEqual("bonne ", Trial.Nexts[1].Before)
		Trial.Nexts[1].OnBest.Call("journée")
		Items := _DLW_Rows()
		AssertEqual("journée", Items[1].Text)
		DictionaryLayer_CompletionPresented(Items, {})
		AssertTrue(DictionaryLayer_CompletionTryAccept())
		AssertEqual("{BackSpace 0}{Text}journée", _DLT_LastBurst(), "nothing is erased")
	}
	_DLW_With(Check)
	Off := ""
	Silent(Trial) {
		_DictionaryLayer.Choices.%Off% := false
		_DLT_Type("bonne ")
		AssertEqual("", _DLW_Rows(), Off . " off offers no next word")
		AssertEqual(0, Trial.Nexts.Length)
	}
	for Setting in ["LearnNext", "Completion"]
		Off := Setting, _DLW_With(Silent)
}
Test("dictionary layer words: the word that usually follows is offered after a space (words-computers-menus)",
	TestLayerWords_OffersTheNextWord)

TestLayerWords_HearsAnErasedLetter() {
	Told(Trial) {
		DictionaryLayer_Erased("tre")
		AssertEqual("tre", _DT_Text(Trial.Erased), "the letter erased is still in the text told")
		Trial.Ready := false
		DictionaryLayer_Erased("tr")
		AssertEqual(1, Trial.Erased.Length, "an engine that does not answer is told nothing")
	}
	_DLW_With(Told)
	_DLW_With((Trial) => (DictionaryLayer_Erased("tre"), AssertEqual(0, Trial.Erased.Length, "nor of a code editor")),
		"Code.exe")
	_DLW_With((Trial) => (DictionaryLayer_Erased("tre"), AssertEqual(0, Trial.Erased.Length, "nor of a secure field")), ,
		true)
}
Test("dictionary layer words: a letter erased is told to the word engine (words-computers-menus)",
	TestLayerWords_HearsAnErasedLetter)

; Presses a held key on the field the watcher reads; true when a correction took the key.
_DLW_EndKey(Char) {
	global _PrefixFocusedControlToken
	_PrefixFocusedControlToken := TEST_FOCUSED_FIELD
	return TestWithFixedFocus(() => HotstringCompleteEndKey(Char))
}

TestLayerWords_EnterCorrectsFirst() {
	Check(Trial) {
		global HSE_Undoable, HSE_Buffer
		_DLT_Type("il est tres")
		AssertTrue(DictionaryLayer_HoldsEndKey("`n"), "Enter waits for the correction")
		Trial.Made := { Text: "très", Erase: 4, Kind: "accent" }
		AssertTrue(_DLW_EndKey("`n"), "the correction types the key")
		AssertEqual("il est tres", Trial.Held[1].Before)
		AssertEqual("`n", Trial.Held[1].EndedBy)
		AssertEqual(TimingsGet("adapters", "word_host_send_wait_ms"), Trial.Held[1].WaitMs, "the wait has one owner")
		AssertEqual("{BackSpace 4}{Text}très`n", _DLT_LastBurst(), "the word is corrected before the key arrives")
		Undo := HSE_Undoable
		Assert(IsObject(Undo), "Backspace can take it back")
		AssertEqual("tres", Undo.Restored, "without typing Enter again")
		HSE_Undoable := ""
		AssertTrue(HSE_UndoExpansion(Undo, TEST_FOCUSED_FIELD))
		AssertEqual("{BackSpace 4}{Text}tres", _DLT_LastBurst(), "the word comes back as typed")
		AssertEqual("tres", _DT_Text(Trial.Kept))
	}
	_DLW_With(Check)
	Tab(Trial) {
		global HSE_Undoable
		_DLT_Type("tres")
		Trial.Made := { Text: "très", Erase: 4, Kind: "accent" }
		AssertTrue(_DLW_EndKey("`t"))
		AssertEqual("{BackSpace 4}{Text}très`t", _DLT_LastBurst())
		AssertEqual("", HSE_Undoable, "Tab moved to another field: Backspace is its own there")
	}
	_DLW_With(Tab)
	None(Trial) {
		global _Stub_RecordedSends
		_DLT_Type("tres")
		AssertFalse(_DLW_EndKey("`n"), "no correction: the caller sends the key")
		AssertEqual(1, Trial.Held.Length, "it was asked once")
		AssertEqual(0, _Stub_RecordedSends.Length, "and nothing was typed")
	}
	_DLW_With(None)
}
Test("dictionary layer words: Enter and Tab correct the last word before they arrive (words-computers-menus)",
	TestLayerWords_EnterCorrectsFirst)

TestLayerWords_EndKeysLeftAlone() {
	Free(Why, Prepare, Text := "tres", Char := "`n", App := "winword.exe", Secure := false) {
		Check(Trial) {
			_DLT_Type(Text)
			AssertTrue(DictionaryLayer_HoldsEndKey(Char) == (App == "winword.exe" && !Secure && Text == "tres"),
				Why . ": only this case decides")
			Prepare.Call()
			AssertFalse(DictionaryLayer_HoldsEndKey(Char), Why)
		}
		_DLW_With(Check, App, Secure)
	}
	Free("the row « before sending » is off", () => (_DictionaryLayer.Choices.CorrectSend := false))
	Free("a correction is only offered", () => (_DictionaryLayer.Choices.Correct := "offer"))
	Free("mistakes are left alone", () => (_DictionaryLayer.Choices.Correct := "off"))
	Free("nothing was typed", () => 0, "")
	Free("the last word is over", () => 0, "tres ")
	Free("a code editor", () => 0, , , "Code.exe")
	Free("a secure field", () => 0, , , , true)
	Known() {
		global _TriggerSet
		_TriggerSet := Map("tres", true)
	}
	global _TriggerSet
	Saved := _TriggerSet
	try {
		_TriggerSet := Map()
		Free("a known trigger is typed as meant", Known)
	} finally _TriggerSet := Saved
	_LWT_With((*) => Free("one of the user's own words", () => LearnedWords_Keep("tres")))
	try
		Free("a text the user asked to leave alone", () => _DLW_Quiet(true))
	finally _DLW_Quiet(false)
}
Test("dictionary layer words: Enter keeps its speed where nothing may be corrected (words-computers-menus)",
	TestLayerWords_EndKeysLeftAlone)

TestLayerWords_QuietTyping() {
	Check(Trial) {
		_DLW_Quiet(true)
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length, "nothing is corrected")
		AssertEqual(0, Trial.Learned.Length, "nor learned")
		_DLW_Quiet(false)
		_DLT_Type("tres ")
		AssertEqual(1, Trial.Corrections.Length, "and the correction is back")
	}
	try
		_DLW_With(Check)
	finally _DLW_Quiet(false)
}
Test("dictionary layer words: a text left alone is neither corrected nor learned (words-computers-menus)",
	TestLayerWords_QuietTyping)

TestLayerWords_OwnWordsFollowTheChoices() {
	Check(Trial) {
		LearnedWords_Learn("la ", "zorblax"), LearnedWords_Learn("la ", "zorblax")
		_DLT_Type("la ")
		AssertEqual("zorblax", _DLW_Rows()[1].Text, "the user's own next word comes first")
		AssertEqual(0, Trial.Nexts.Length)
		_DLT_Type("zorb")
		AssertEqual("zorblax", _DLW_Rows()[1].Text)
		LearnedWords_Choose(3, Map())
		_DLT_Type("l")
		AssertTrue(_DLW_Rows() == DICTIONARY_ANSWER_AWAITED, "typed twice is not enough for three times")
		LearnedWords_Choose(2, Map("zorblax", true))
		_DLT_Type("a")
		AssertTrue(_DLW_Rows() == DICTIONARY_ANSWER_AWAITED, "a coarse word is not offered, though it is the user's own")
		_DictionaryLayer.Choices.Correct := "offer"
		_DLT_Type("x")
		_DLW_Rows()
		AssertEqual(0, Trial.Offers.Length, "and it is still never corrected")
	}
	_LWT_With((*) => _DLW_With(Check))
}
Test("dictionary layer words: the user's own words follow the choices of the menu (words-computers-menus)",
	TestLayerWords_OwnWordsFollowTheChoices)
