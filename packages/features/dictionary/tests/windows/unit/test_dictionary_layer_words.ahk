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
		global _DictionaryLayer
		DictionaryLayer_ConfigureProbes(() => Secure, () => App, (Token) => true, () => SameField, () => Teaches)
		Trial := { Ready: true, Corrections: [], Suggestions: [], Learned: [], Kept: [] }
		_DictionaryLayer.Learn := true
		DictionaryLayer_UseWords({
			IsReady: (*) => Trial.Ready,
			Release: (*) => 0,
			Correct: (Self, Before, Strength, OnMade, OnLeft) =>
				Trial.Corrections.Push({ Before: Before, OnMade: OnMade, OnLeft: OnLeft }),
			Learn: (Self, Before) => Trial.Learned.Push(Before),
			Suggest: (Self, Before, Strength, OnBest) => Trial.Suggestions.Push({ Before: Before, OnBest: OnBest }),
			Keep: (Self, Word) => Trial.Kept.Push(Word)
		})
		Body.Call(Trial)
	}
	_DLT_With(Prepare, App, Secure)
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
	Late(() => (_DictionaryLayer.Autocorrect := false), "the switch turned off keeps the word")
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
		AssertEqual("mon zorblax", _DT_Text(Trial.Learned), "the engine learns the word it left")
		AssertEqual("", _LWT_Words(), "typed once, it is not one of the user's own words yet")
		_DLT_Type("mon zorblax ")
		Trial.Corrections[Trial.Corrections.Length].OnLeft.Call()
		AssertEqual("zorblax:2", _LWT_Words(), "typed twice, it is kept on this computer")
		Asked := Trial.Corrections.Length
		_DLT_Type("zorblax ")
		AssertEqual(Asked, Trial.Corrections.Length, "the user's own word is not sent for a correction")
		AssertEqual("zorblax:3", _LWT_Words(), "and counts once more")
	}
	_LWT_With((*) => _DLW_With(Left))
	Off(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Learn := false
		loop 2 {
			_DLT_Type("zorblax ")
			Trial.Corrections[A_Index].OnLeft.Call()
		}
		AssertEqual(0, Trial.Learned.Length, "nothing new once the switch is off")
		AssertEqual("", _LWT_Words())
		_DictionaryLayer.Autocorrect := false
		_DLT_Type("zorblax ")
		AssertEqual(2, Trial.Corrections.Length, "with neither correction nor learning, nothing is asked")
	}
	_LWT_With((*) => _DLW_With(Off))
	CompletionAlone(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Autocorrect := false
		_DLT_Type("tres ")
		AssertEqual(0, Trial.Corrections.Length, "nothing is corrected")
		AssertEqual("tres", _DT_Text(Trial.Learned), "the word is learned, as on the phone")
	}
	_DLW_With(CompletionAlone)
	Protected(Trial) {
		global _DictionaryLayer
		_DictionaryLayer.Autocorrect := false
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
