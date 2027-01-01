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

TestLayerRefusals_TabTakesWhatIsShown() {
	Check(Trial) {
		_DLT_Type("tres")
		Shown := "", Completed := false
		Holds(Char) => _HUI_With([[LLM_Tooltip_GetText, () => Shown], [DictionaryLayer_CompletionVisible, () => Completed]],
			() => DictionaryLayer_HoldsEndKey(Char))
		AssertTrue(Holds("`t"), "with nothing on screen, Tab waits for the correction")
		Shown := "très bien"
		AssertFalse(Holds("`t"), "Tab accepts the prediction shown")
		AssertTrue(Holds("`n"), "Enter accepts nothing")
		Shown := "", Completed := true
		AssertFalse(Holds("`t"), "Tab accepts the completion shown")
	}
	_DLT_With(Check)
}
Test("dictionary layer: Tab takes what is shown before it corrects (words-computers-menus)", TestLayerRefusals_TabTakesWhatIsShown)

TestLayerRefusals_OfferForAnEarlierText() {
	Check(Trial) {
		global HSE_Buffer, _DictionaryLayer, _PrefixInputContextGeneration, _PrefixContentGeneration
		_DictionaryLayer.Choices.Correct := "offer"
		Ask() => DictionaryLayer_CompletionItems(HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
		_DLT_Type("tres")
		Ask()
		_DLT_Type("s")
		Ask()
		AssertEqual(2, Trial.Offers.Length, "each text is asked about")
		Newer := _DictionaryLayer.Suggested, Best := Newer.Best
		Trial.Offers[1].OnMade.Call({ Text: "très", Erase: 4, Kind: "accent" })
		AssertTrue(_DictionaryLayer.Suggested == Newer && Newer.Best == Best, "an answer about an earlier text changes nothing")
		AssertEqual(0, Trial.Suggestions.Length, "nor asks anything")
	}
	_LWT_With((*) => _DLT_With(Check))
}
Test("dictionary layer: a correction found for an earlier text is not offered (dictionary-autocorrect)",
	TestLayerRefusals_OfferForAnEarlierText)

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
TestLayerRefusals_BootGivesItsWords() {
	Check(Trial) {
		global _DictionaryLayer, Features
		Features := ManifestBuildFeaturesMap()
		_DictionaryLayer := 0
		Words := _DLT_Words(Trial), Forgotten := [], Log := ""
		Words.Forget := (Self, Word) => Forgotten.Push(Word)
		_HUI_With([[_DictionaryLayer_StartLearned, (*) => 0], [WordsOwner_ForDriver, (*) => Words], [TimerArmOneShotMs, (*) => 0]],
			() => Log := _DCL_Log(DictionaryLayer_BootStart))
		AssertFalse(InStr(Log, "could not start"), Log)
		AssertTrue(_DictionaryLayer.Words == Words)
		AssertTrue(_DictionaryLayer.Statistics is StatisticsWords, "the statistics feed them")
		AssertEqual(1, Trial.Followed.Length + Trial.Released, "they follow the settings at once")
		LearnedWords_Keep("wibbly")
		LearnedWords_ForgetAll()
		AssertEqual(1, Forgotten.Length, "and forget with the user")
	}
	_LWT_With((*) => _DLT_With(Check))
}
Test("dictionary layer: the boot gives it its words and follows the settings (words-computers-menus)",
	TestLayerRefusals_BootGivesItsWords)

TestLayerRefusals_WhatNoFileMayHold() {
	Odd() => _HUI_With([[ManifestFindEntryByPath, (Path) => Map("type", "color")]], () => DictionaryChoices_Admits("a.b", 1))
	AssertThrows(Odd, "a setting of a type the layer does not read is an error, not a value")
	AssertThrows(() => Dictionary_ExcludedAppMatcher(_DT_DataDir(), "beos"), "a system without a list of applications")
}
Test("dictionary: a setting or a system it does not know is an error (dictionary-autocorrect)", TestLayerRefusals_WhatNoFileMayHold)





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

TestLearnedWords_NotSealed() {
	Check(Dir) {
		Computer := _LWT_Computer().Ports()
		Ports := LearnedWords_Ports(Computer.Limits, Computer.Letters, Dir)
		_HUI_With([[CryptoDpapiProtect, (*) => ""]], () => AssertFalse(Ports.Write.Call("zorblax")))
		AssertFalse(FileExist(Dir . "\" . Computer.Limits["file"]), "words that cannot be sealed are never written in clear")
	}
	_WDT_InFolder(Check)
}
Test("learned words: what Windows cannot seal is not written (learned-words)", TestLearnedWords_NotSealed)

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
	AssertEqual("", Said(Map("action", "forget_all", "session", "another page")), "a page of another opening is ignored")
	global _LearnedWords
	Saved := _LearnedWords
	_LearnedWords := 0
	try AssertEqual("", Said(Map("action", "add", "session", Session.Token, "word", "zorblax")), "nothing is added before the words are read")
	finally _LearnedWords := Saved
	AssertTrue(Session.Handle(Map("action", "cancel", "session", ""))["close"])
	AssertEqual("", Said("ready"), "a closed page is told nothing more")
}
Test("learned words page: what is not a message of the page is ignored (learned-words)",
	(*) => _LWT_With((*) => TestLearnedWordsPage_RefusesWhatIsNotItsOwn()))

TestLearnedWordsPage_OpensItsWindow() {
	Seen := { Name: "", Options: 0, Host: _LWP_Host() }, Calls := []
	Open(Name, Options) {
		Seen.Name := Name, Seen.Options := Options
		return Seen.Host
	}
	Work() {
		AssertTrue(LearnedWords_OpenWindow())
		AssertEqual("learned_words", Seen.Name)
		Seen.Options["OnReady"].Call(Seen.Host)
		RegExMatch(Seen.Host.Scripts[1], '"session":"([^"]+)"', &Token)
		for Action in ["export", "import"]
			Seen.Options["OnMessage"].Call(Seen.Host, Map("action", Action, "session", Token[1]))
	}
	_HUI_With([[WebViewHost, "TryOpen", Open], [LearnedWords_ExportTo, (Text) => (Calls.Push("export " . Text), "")],
		[LearnedWords_ImportFrom, () => (Calls.Push("import"), { Result: "", Text: "" })]], Work)
	AssertEqual("export " . LearnedWords_Text() . ",import", _DT_Text(Calls), "its buttons ask Windows for a file")
	AssertEqual(1, Seen.Host.Scripts.Length, "a choice given up says nothing")
}
Test("learned words page: its window asks Windows for the files (learned-words)",
	(*) => _LWT_With((*) => TestLearnedWordsPage_OpensItsWindow()))
