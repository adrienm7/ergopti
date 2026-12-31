; tests/unit/dictionary/test_dictionary_layer_refusals.ahk

; ==============================================================================
; MODULE: What the Dictionary Layer Leaves Alone, and the Words It Cannot Keep
; DESCRIPTION:
; dictionary/engine/layer.ahk and learned_words.ahk on the paths where something
; else has the text: another one being typed, an AI prediction on screen, a
; bubble that is not the layer's, a key that went as typed; then a private
; window, and a file of learned words that Windows refuses.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The layer ===========
; ================================
; ================================

TestLayerRefusals_AnotherTextIsTyped() {
	Check(Trial) {
		Specs := [], Pending := true, Seams := _TXM_Seams()
		try {
			Seams.Stub(IsCategoryGated, (Category) => Category == "Hotstrings")
			Seams.Stub(_PrefixFireLater, (Spec, Ending) => Specs.Push(Spec))
			Seams.Stub(HSE_TerminalTransactionPending, () => Pending)
			Pending := false
			_DCG_Asked(Trial, "Tres ")
			Pending := true
			Answer() => Trial.Corrections[1].OnMade.Call({ Text: "Très", Erase: 4, Kind: "accent" })
			AssertContains(_DCL_Log(Answer), "not typed: another text is being typed")
			AssertEqual(0, Specs.Length, "two texts are never typed at once")
			Pending := false
			Answer()
			AssertEqual(1, Specs.Length, "only that text stood in the way")
		} finally Seams.Restore()
	}
	_DCG_With(Check)
}
Test("dictionary layer: a correction never crosses a text being typed (dictionary-autocorrect)",
	TestLayerRefusals_AnotherTextIsTyped)

TestLayerRefusals_PredictionOnScreen() {
	Check(Trial) {
		global HSE_Buffer, _PrefixInputContextGeneration, _PrefixContentGeneration
		OnScreen := true, Seams := _TXM_Seams()
		_DLT_Type("tre")
		Ask() => DictionaryLayer_CompletionItems("tre", _PrefixContentGeneration, _PrefixInputContextGeneration)
		try {
			Seams.Stub(LLM_TooltipOwnsSurface, () => OnScreen)
			AssertEqual("", Ask(), "the prediction keeps the screen")
			AssertEqual(0, Trial.Suggestions.Length, "and the word engine is not asked")
			OnScreen := false
			AssertTrue(Ask() == DICTIONARY_ANSWER_AWAITED, "nothing else stood in the way")
		} finally Seams.Restore()
	}
	_DLT_With(Check)
}
Test("dictionary layer: an AI prediction on screen wins over a completion (dictionary-autocorrect)",
	TestLayerRefusals_PredictionOnScreen)

TestLayerRefusals_KeysThatPassed() {
	Check(Trial) {
		_DLT_Type("il est zorblax")
		DictionaryLayer_EndKeyPassed("`n")
		AssertEqual("il est zorblax|`n", _DT_Text(Trial.Learned), "the word Enter ended is learned")
		_DictionaryLayer.Choices.Learn := false
		DictionaryLayer_EndKeyPassed("`n")
		_DictionaryLayer.Choices.Learn := true
		_DLT_Type(" ")
		Learned := Trial.Learned.Length
		DictionaryLayer_EndKeyPassed("`n")
		AssertEqual(Learned, Trial.Learned.Length, "no word: nothing is learned")
		AssertEqual("", DictionaryLayer_EndKeySpec("`n"), "nor corrected")
		AssertEqual(0, Trial.Held.Length, "nor asked about")
	}
	_LWT_With((*) => _DLT_With(Check))
	_LWT_With((*) => _DLT_With((Trial) => (_DLT_Type("zorblax"), DictionaryLayer_EndKeyPassed("`n"),
		AssertEqual(0, Trial.Learned.Length, "nor in a code editor")), "Code.exe"))
	global _DictionaryLayer
	Saved := _DictionaryLayer
	_DictionaryLayer := 0
	try DictionaryLayer_EndKeyPassed("`n")
	finally _DictionaryLayer := Saved
}
Test("dictionary layer: a word that Enter ends as typed is learned (learned-words)", TestLayerRefusals_KeysThatPassed)

TestLayerRefusals_CoarseWords() {
	Check(Trial) {
		global _DictionaryLayer
		Layer := _DictionaryLayer
		Layer.Choices.WordsMild := false
		AssertEqual(0, _DictionaryLayer_CoarseWords(Layer).Count, "none is hidden unless asked")
		Layer.Choices.WordsMild := true
		Hidden := _DictionaryLayer_CoarseWords(Layer)
		Document := JsonParse(FileRead(_DT_DataDir() . "\coarse_words.json", "UTF-8"))
		Listed := 0
		for Code, Words in Document["languages"]
			for Word in Words {
				Listed += 1
				AssertTrue(Hidden.Has(Word), Code . ": « " . Word . " » is hidden")
			}
		Assert(Listed > 0, "the shipped list is read")
		AssertTrue(Hidden == _DictionaryLayer_CoarseWords(Layer), "the file is read once")
	}
	_DLT_With(Check)
}
Test("dictionary layer: the coarse words are hidden when asked (words-computers-menus)", TestLayerRefusals_CoarseWords)

TestLayerRefusals_WaitsAndForgets() {
	Check(Trial) {
		global _DictionaryLayer
		Forgotten := []
		_DictionaryLayer.Words.Waiting := (*) => { Coming: ["fr"], Failed: [], Missing: ["sv"] }
		AssertEqual("fr", _DT_Text(DictionaryLayer_WordsWaiting().Coming), "the menu is told what the words wait for")
		_DictionaryLayer.Words.Forget := (Self, Word) => Forgotten.Push(Word)
		_DictionaryLayer_FollowForgotten(_DictionaryLayer)
		LearnedWords_Keep("wibbly")
		LearnedWords_ForgetAll()
		AssertEqual(1, Forgotten.Length, "the word engine forgets with the user")
	}
	_LWT_With((*) => _DLT_With(Check))
}
Test("dictionary layer: the menu hears of the words that wait, the engine of those forgotten (learned-words)",
	TestLayerRefusals_WaitsAndForgets)





; =======================================
; =======================================
; ======= 2/ The learned words ==========
; =======================================
; =======================================

TestLearnedWords_PrivateWindowTeachesNothing() {
	Saved := MetricsFocusCache.state, SavedEvents := MetricsFocusCache.event_mode
	Front(Valid, Title) {
		MetricsFocusCache.state := { valid: Valid, hwnd: 7, process_name: "browser.exe", title: Title }
		return LearnedWords_WindowTeaches()
	}
	MetricsFocusCache.event_mode := false
	try {
		AssertTrue(Front(true, "Lettre"), "an ordinary window teaches")
		AssertFalse(Front(true, "Accueil — InPrivate"), "a private window teaches nothing")
		AssertFalse(Front(false, "Lettre"), "nor one that could not be read")
	} finally MetricsFocusCache.state := Saved, MetricsFocusCache.event_mode := SavedEvents
}
Test("learned words: a private window teaches nothing (learned-words)", TestLearnedWords_PrivateWindowTeachesNothing)

TestLearnedWords_FileRefused() {
	Check(Dir) {
		Computer := _LWT_Computer().Ports()
		Ports := LearnedWords_Ports(Computer.Limits, Computer.Letters, Dir)
		AssertEqual(DateDiff(A_Now, "19700101", "Days"), Ports.Day.Call(), "the days of every system: since 1970")
		AssertTrue(Ports.Write.Call("zorblax"))
		Path := Dir . "\" . Computer.Limits["file"], Log := "", Done := true
		_WRT_Held(Path, () => Log := _DCL_Log(() => Done := Ports.Remove.Call()))
		AssertFalse(Done, "a file still there is not said to be deleted")
		AssertContains(Log, "The file of the learned words could not be deleted")
		Absent := LearnedWords_Ports(Computer.Limits, Computer.Letters, Path)
		Log := _DCL_Log(() => Done := Absent.Write.Call("wibbly"))
		AssertFalse(Done, "a file cannot be a folder")
		AssertContains(Log, "The file of the learned words could not be written")
		AssertEqual("zorblax", Ports.Read.Call(&Status), "the words written before are intact")
	}
	_WDT_InFolder(Check)
}
Test("learned words: a file that Windows refuses is told, and never said to be done (learned-words)",
	TestLearnedWords_FileRefused)

TestLearnedWords_StartedOnce() {
	_LWT_With((Computer) => AssertThrows(() => LearnedWords_Init(Computer.Ports()), "one owner"))
	global _LearnedWords
	Saved := _LearnedWords
	_LearnedWords := 0
	try AssertFalse(LearnedWords_ForgetAll(), "nothing is said to be forgotten before the words are read")
	finally _LearnedWords := Saved
}
Test("learned words: they start once, and are forgotten once started (learned-words)", TestLearnedWords_StartedOnce)

TestLearnedWordsPage_RefusesWhatIsNotItsOwn() {
	Ports(Import) => Map("Limits", LearnedWords_Limits(), "Learning", () => true, "Export", (Text) => true, "Import", Import)
	AssertThrows(() => LearnedWordsSession(Ports("no function")), "a page without its ports does not open")
	Session := LearnedWordsSession(Ports(() => { Result: "", Text: "" }))
	Said(Message) => Session.Handle(Message)["reply"]
	AssertEqual("", Said(3), "a message of another shape is ignored")
	AssertTrue(Said("ready") != "")
	AssertTrue(Session.Handle(Map("action", "cancel", "session", ""))["close"])
	AssertEqual("", Said("ready"), "a closed page is told nothing more")
}
Test("learned words page: what is not a message of the page is ignored (learned-words)",
	(*) => _LWT_With((*) => TestLearnedWordsPage_RefusesWhatIsNotItsOwn()))
