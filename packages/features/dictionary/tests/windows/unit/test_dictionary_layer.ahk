; tests/unit/dictionary/test_dictionary_layer.ahk

; ==============================================================================
; MODULE: Dictionary Layer in the Hotstring Engine (dictionary-autocorrect)
; DESCRIPTION:
; The dictionary layer (dictionary/engine/layer.ahk) through the watcher's real
; character callback and the hotstring dispatcher, with the recorded sends as
; the screen: a finished misspelled word is corrected on its end character with
; the hotstring burst; one Backspace restores it; a hotstring that fires, a
; secure field, an excluded or a disabled application, an unseen word start and
; an apostrophe keep the text; Tab types a completion's missing letters, or
; rewrites the word when its accents differ. The lifecycle refuses a second
; initialization and releases the dictionaries when both switches are off.
; ==============================================================================

#Requires AutoHotkey v2.0

_DLT_LastBurst() {
	global _Stub_RecordedSends
	return _Stub_RecordedSends.Length ? _Stub_RecordedSends[_Stub_RecordedSends.Length].args[1] : ""
}

; Types Text through the watcher's character callback, one character at a time.
_DLT_Type(Text) {
	for Char in StrSplit(Text) {
		_OnPrefixChar(0, Char, (*) => 0, (*) => true)
		_PrefixCancelRender()
	}
}

; Runs Body with a fresh layer over the shipped dictionaries (French selected,
; both switches on) in front of App, and restores every global it touches.
_DLT_With(Body, App := "winword.exe", Secure := false) {
	global _DictionaryLayer, CategoryEnabled, Features, _PrefixBuffer, _PrefixFocusedControlToken
	global _LC_Settings, HSE_Undoable, UI_LLM_HINT_ACCEPT_KEY, _SharedDir
	Saved := { Layer: _DictionaryLayer, Categories: CategoryEnabled, Features: Features, Prefix: _PrefixBuffer,
		Focus: _PrefixFocusedControlToken, Languages: _LC_Settings, AcceptKey: UI_LLM_HINT_ACCEPT_KEY }
	; The bubble names the accept key the boot reads from the shared tooltip constants.
	UI_LLM_HINT_ACCEPT_KEY := ParseTomlFile(_SharedDir . "\core\ui\data\tooltip\constants.toml")["llm_ui"]["hint_accept_key"]
	ResetHotstringRecorders()
	SimulateRegularApp()
	HSE_TestReset()
	_DictionaryLayer := 0
	try {
		DictionaryLayer_Init(_DT_DataDir())
		DictionaryLayer_UseEngine(DictionaryTestEngine())
		_DictionaryLayer.Autocorrect := true
		_DictionaryLayer.Completion := true
		_DictionaryLayer.Selected := ["fr"]
		DictionaryLayer_ConfigureProbes(() => Secure, () => App, (Token) => true)
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map()
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		HSE_Undoable := ""
		Body.Call()
	} finally {
		_PrefixInvalidateDeferredEffects()
		_DictionaryLayer := Saved.Layer
		CategoryEnabled := Saved.Categories
		Features := Saved.Features
		_PrefixBuffer := Saved.Prefix
		_PrefixFocusedControlToken := Saved.Focus
		_LC_Settings := Saved.Languages
		UI_LLM_HINT_ACCEPT_KEY := Saved.AcceptKey
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

TestDictionaryLayer_CorrectsOnTheEndCharacter() {
	_DLT_With(() => (
		_DLT_Type("tres "),
		AssertEqual("{BackSpace 5}{Text}très ", _DLT_LastBurst(), "the word and its space are erased, the correction typed"),
		AssertEqual("très ", HSE_Buffer, "the engine buffer reads the corrected text")
	))
}
Test("dictionary layer: a misspelled word is corrected on its end character (dictionary-autocorrect)",
	TestDictionaryLayer_CorrectsOnTheEndCharacter)

TestDictionaryLayer_BackspaceRestoresTheTypedWord() {
	Check() {
		global HSE_Undoable
		_DLT_Type("bonjuor ")
		AssertEqual("{BackSpace 8}{Text}bonjour ", _DLT_LastBurst(), "the edit correction goes out as one burst")
		Undo := HSE_Undoable
		Assert(IsObject(Undo), "the correction keeps the hotstring undo record")
		HSE_Undoable := ""
		AssertTrue(HSE_UndoExpansion(Undo, 1), "the immediate Backspace restores the typed word")
		AssertEqual("{BackSpace 7}{Text}bonjuor ", _DLT_LastBurst(), "the typed word and its space come back")
	}
	_DLT_With(Check)
}
Test("dictionary layer: one Backspace restores the word as typed (dictionary-autocorrect)",
	TestDictionaryLayer_BackspaceRestoresTheTypedWord)

TestDictionaryLayer_HotstringWins() {
	Check() {
		CreateHotstring("C", "tres", "TRES")
		_DLT_Type("tres ")
		AssertEqual("{BackSpace 5}{Text}TRES ", _DLT_LastBurst(), "the hotstring fires, not the dictionary")
	}
	_DLT_With(Check)
}
Test("dictionary layer: a hotstring on the same word wins (dictionary-autocorrect)",
	TestDictionaryLayer_HotstringWins)

TestDictionaryLayer_Refusals() {
	Silent(Text, Why, App := "winword.exe", Secure := false, Prepare := 0) {
		Check() {
			global _Stub_RecordedSends
			if Prepare
				Prepare.Call()
			_DLT_Type(Text)
			AssertEqual(0, _Stub_RecordedSends.Length, Why)
		}
		_DLT_With(Check, App, Secure)
	}
	Silent("tres ", "an excluded application (a code editor) keeps the word", "Code.exe")
	Silent("tres ", "a secure field keeps the word", "winword.exe", true)
	Silent("tres ", "a disabled application keeps the word", "winword.exe", false,
		() => (_DictionaryLayer.DisabledApps["winword.exe"] := true))
	Silent("tres ", "a word whose start was not seen stays", "winword.exe", false, () => HSE_FeedReset(false))
	Silent("jusqu'", "an apostrophe does not finish a word")
	Silent("maison ", "a real word stays")
	Silent("tres ", "the switch off keeps the word", "winword.exe", false,
		() => (_DictionaryLayer.Autocorrect := false))
}
Test("dictionary layer: secure fields, excluded and disabled applications and unseen starts are left alone (dictionary-autocorrect)",
	TestDictionaryLayer_Refusals)

; Types Text, shows its completion as the watcher's render would, then presses Tab.
_DLT_AcceptCompletion(Text) {
	global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	_DLT_Type(Text)
	Items := DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
	Assert(Items is Array, "a completion is offered for " . Text)
	AssertFalse(DictionaryLayer_CompletionVisible(), "an offer not yet painted cannot be accepted")
	AssertTrue(DictionaryLayer_CompletionPresented(Items, {}), "the painted bubble is the offer")
	AssertTrue(DictionaryLayer_CompletionVisible(), "the painted offer is acceptable")
	AssertTrue(DictionaryLayer_CompletionTryAccept(), "Tab accepts it")
	return Items[1].Text
}

TestDictionaryLayer_CompletionTypesTheSuffix() {
	Check() {
		AssertEqual("bonjour", _DLT_AcceptCompletion("bonj"), "the bubble shows the whole word")
		AssertEqual("{BackSpace 0}{Text}our", _DLT_LastBurst(), "only the missing letters are typed")
		AssertEqual("bonjour", HSE_Buffer, "the engine buffer reads the completed word")
		AssertFalse(DictionaryLayer_CompletionVisible(), "the accepted offer is gone")
		AssertTrue(DictionaryLayer_ClaimTabKeyDown(), "the Tab's own key-down leaves the buffers alone")
		AssertFalse(DictionaryLayer_ClaimTabKeyDown(), "once")
	}
	_DLT_With(Check)
}
Test("dictionary layer: Tab types the missing letters of a completion (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionTypesTheSuffix)

TestDictionaryLayer_CompletionRewritesOtherAccents() {
	Check() {
		AssertEqual("Événements", _DLT_AcceptCompletion("Evene"), "the accented word is offered")
		AssertEqual("{BackSpace 5}{Text}Événements", _DLT_LastBurst(), "the prefix is erased and the word typed")
	}
	_DLT_With(Check)
}
Test("dictionary layer: a completion whose accents differ rewrites the prefix (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionRewritesOtherAccents)

TestDictionaryLayer_CompletionGoesStale() {
	Check() {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		_DLT_Type("bonj")
		Items := DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
		DictionaryLayer_CompletionPresented(Items, {})
		_DLT_Type("o")
		AssertFalse(DictionaryLayer_CompletionVisible(), "another letter retires the offer")
		AssertFalse(DictionaryLayer_CompletionTryAccept(), "and Tab stays a Tab")
	}
	_DLT_With(Check)
	_DLT_With(() => (_DLT_Type("bonj"), AssertEqual("", DictionaryLayer_CompletionItems(_PrefixBuffer,
		_PrefixContentGeneration, _PrefixInputContextGeneration), "no completion in a code editor")), "Code.exe")
}
Test("dictionary layer: a completion is stale after any other key, and absent where the layer is off (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionGoesStale)

TestDictionaryLayer_Lifecycle() {
	global _DictionaryLayer
	Saved := _DictionaryLayer
	_DictionaryLayer := 0
	try {
		DictionaryLayer_Init(_DT_DataDir())
		AssertThrows(() => DictionaryLayer_Init(_DT_DataDir()), "a second initialization is refused")
		AssertEqual("en,fr", _DT_Text(_DictionaryLayer.Available), "the shipped languages are known")
		DictionaryLayer_UseEngine(DictionaryTestEngine())
		DictionaryLayer_Shutdown()
		AssertEqual(0, _DictionaryLayer, "shutdown forgets the layer")
		AssertThrows(() => DictionaryLayer_Sync(), "a layer that is not initialized cannot sync")
	} finally _DictionaryLayer := Saved
}
Test("dictionary layer: one owner, a second initialization is refused (dictionary-autocorrect)",
	TestDictionaryLayer_Lifecycle)

TestDictionaryLayer_CompletionGivesWay() {
	Offered() {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		return DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
	}
	Check() {
		global HSE_Buffer
		_DLT_Type("bonj")
		_LMDB_Watching(Map("LLM_TooltipOwnsSurface", (*) => true),
			(Log) => AssertEqual("", Offered(), "a prediction on the screen is not covered"))
		Items := Offered()
		AssertTrue(Items is Array, "control")
		DictionaryLayer_CompletionPresented(Items, {})
		Typed := HSE_Buffer
		HSE_Buffer := unset
		try AssertFalse(DictionaryLayer_CompletionVisible(), "before the hotstrings start, Tab stays a Tab")
		finally HSE_Buffer := Typed
		AssertTrue(DictionaryLayer_CompletionVisible(), "control")
	}
	_DLT_With(Check)
}
Test("dictionary layer: a completion gives way to a prediction and to the start (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionGivesWay)

TestDictionaryLayer_CompletionWaits() {
	Check() {
		_DLT_Type("bonj")
		Told := ""
		_LMDB_Watching(Map("HSE_DispatchMatch", (*) => Map("Pending", true), "_HSE_QueueFireLog", (*) => 0), Accept)
		Accept(Log) {
			global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
			DictionaryLayer_CompletionPresented(DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration,
				_PrefixInputContextGeneration), {})
			_LMDB_Take(Log)
			AssertTrue(DictionaryLayer_CompletionTryAccept(), "a word that waits its turn has taken the Tab")
			Told := _LMDB_Take(Log)
		}
		AssertContains(Told, "HSE_DispatchMatch:")
		AssertFalse(InStr(Told, "_HSE_QueueFireLog"), "and is not counted before it is typed")
	}
	_DLT_With(Check)
}
Test("dictionary layer: a completion that waits its turn is not counted yet (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionWaits)
