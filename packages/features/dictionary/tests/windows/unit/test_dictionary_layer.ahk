; tests/unit/dictionary/test_dictionary_layer.ahk

; ==============================================================================
; MODULE: Dictionary Layer in the Hotstring Engine (dictionary-autocorrect)
; DESCRIPTION:
; The dictionary layer (dictionary/engine/layer.ahk) in the watcher's real
; character callback, over words that answer when the test says so: where a word
; is never asked about, an offer that goes stale, and one owner. The helpers of
; the other tests of the layer are here.
; ==============================================================================

#Requires AutoHotkey v2.0

_DT_DataDir() {
	return A_ScriptDir . "\..\..\common\dictionary\data"
}

; A list as the text an assertion compares.
_DT_Text(List) {
	Out := ""
	for Index, Item in List
		Out .= (Index > 1 ? "," : "") . Item
	return Out
}

; What a test sees of the word engine, and the words that record it there.
_DLT_Trial() {
	return { Ready: true, Corrections: [], Suggestions: [], Offers: [], Nexts: [], Kept: [], Learned: [], Erased: [],
		Held: [], Made: 0, Learns: true, Followed: [], Released: 0 }
}
_DLT_Words(Trial) {
	return {
		IsReady: (*) => Trial.Ready,
		Configure: (*) => 0,
		Follow: (Self, Languages, Lists) => Trial.Followed.Push({ Languages: Languages, Lists: Lists }),
		Release: (*) => (Trial.Released += 1),
		Waiting: (*) => { Coming: [], Failed: [], Missing: [] },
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
	}
}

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

; Runs Body(Trial) with a fresh layer (French selected, mistakes corrected, words completed) in front
; of App, and restores every global it touches.
_DLT_With(Body, App := "winword.exe", Secure := false, SameField := true, Teaches := true) {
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
		Features := ManifestBuildFeaturesMap()
		DictionaryLayer_Init(_DT_DataDir())
		Trial := _DLT_Trial()
		DictionaryLayer_UseWords(_DLT_Words(Trial))
		_DictionaryLayer.Choices.Correct := "auto"
		_DictionaryLayer.Choices.Completion := true
		_DictionaryLayer.Selected := ["fr"]
		DictionaryLayer_ConfigureProbes(() => Secure, () => App, (Token) => true, () => SameField, () => Teaches)
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map()
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		HSE_Undoable := ""
		Body.Call(Trial)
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

TestDictionaryLayer_HotstringWins() {
	Check(Trial) {
		CreateHotstring("C", "tres", "TRES")
		_DLT_Type("tres ")
		AssertEqual("{BackSpace 5}{Text}TRES ", _DLT_LastBurst(), "the hotstring fires")
		AssertEqual(0, Trial.Corrections.Length + Trial.Learned.Length, "and the words are not asked")
	}
	_DLT_With(Check)
}
Test("dictionary layer: a hotstring on the same word wins (dictionary-autocorrect)",
	TestDictionaryLayer_HotstringWins)

TestDictionaryLayer_Refusals() {
	Silent(Text, Why, App := "winword.exe", Secure := false, Prepare := (Trial) => 0) {
		Check(Trial) {
			Prepare.Call(Trial)
			_DLT_Type(Text)
			AssertEqual(0, Trial.Corrections.Length + Trial.Learned.Length, Why)
		}
		_DLT_With(Check, App, Secure)
	}
	Silent("tres ", "a code editor asks nothing", "Code.exe")
	Silent("tres ", "a secure field asks nothing", "winword.exe", true)
	Silent("tres ", "a disabled application asks nothing", "winword.exe", false,
		(Trial) => (_DictionaryLayer.DisabledApps["winword.exe"] := true))
	Silent("tres ", "a word whose start was not seen stays", "winword.exe", false, (Trial) => HSE_FeedReset(false))
	Silent("jusqu'", "an apostrophe does not finish a word")
	Silent("  ", "two spaces finish no word")
	Silent("tres ", "nothing is asked until the words of every language are here", "winword.exe", false,
		(Trial) => (Trial.Ready := false))
	Silent("tres ", "everything off asks nothing", "winword.exe", false,
		(Trial) => (_DictionaryLayer.Choices.Correct := "off", _DictionaryLayer.Choices.Learn := false))
}
Test("dictionary layer: nothing is asked in the places left alone, nor before the words are here (dictionary-autocorrect)",
	TestDictionaryLayer_Refusals)

TestDictionaryLayer_CompletionGoesStale() {
	Rows() => DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
	Check(Trial) {
		_DLT_Type("bonj")
		Rows()
		Trial.Suggestions[1].OnBest.Call("bonjour")
		Items := Rows()
		AssertFalse(DictionaryLayer_CompletionVisible(), "an offer not yet painted cannot be accepted")
		DictionaryLayer_CompletionPresented(Items, {})
		AssertTrue(DictionaryLayer_CompletionVisible(), "the painted offer is acceptable")
		_DLT_Type("o")
		AssertFalse(DictionaryLayer_CompletionVisible(), "another letter retires the offer")
		AssertFalse(DictionaryLayer_CompletionTryAccept(), "and Tab stays a Tab")
	}
	_DLT_With(Check)
	Editor(Trial) {
		_DLT_Type("bonj")
		AssertEqual("", Rows(), "no completion in a code editor")
		AssertEqual(0, Trial.Suggestions.Length)
	}
	_DLT_With(Editor, "Code.exe")
}
Test("dictionary layer: a completion is stale after any other key, and absent where the layer is off (dictionary-autocorrect)",
	TestDictionaryLayer_CompletionGoesStale)

TestDictionaryLayer_Lifecycle() {
	global _DictionaryLayer, Features
	Saved := _DictionaryLayer, SavedFeatures := Features
	_DictionaryLayer := 0
	Features := ManifestBuildFeaturesMap()
	try {
		DictionaryLayer_Init(_DT_DataDir())
		AssertThrows(() => DictionaryLayer_Init(_DT_DataDir()), "a second initialization is refused")
		Trial := _DLT_Trial()
		DictionaryLayer_UseWords(_DLT_Words(Trial))
		AssertThrows(() => DictionaryLayer_UseWords(_DLT_Words(Trial)), "a second word engine is refused")
		DictionaryLayer_Shutdown()
		AssertEqual(1, Trial.Released, "its words are let go")
		AssertEqual(0, _DictionaryLayer, "shutdown forgets the layer")
		AssertThrows(() => DictionaryLayer_Sync(), "a layer that is not initialized cannot sync")
	} finally _DictionaryLayer := Saved, Features := SavedFeatures
}
Test("dictionary layer: one owner, a second initialization is refused (dictionary-autocorrect)",
	TestDictionaryLayer_Lifecycle)

TestDictionaryLayer_CompletionGivesWay() {
	Offered() {
		global _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		return DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
	}
	Check(Trial) {
		global HSE_Buffer
		_DLT_Type("bonj")
		Offered()
		Trial.Suggestions[1].OnBest.Call("bonjour")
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
	Check(Trial) {
		_DLT_Type("bonj")
		DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
		Trial.Suggestions[1].OnBest.Call("bonjour")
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
