; tests/unit/dictionary/test_dictionary_gate_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Layer Gates and Offer (dictionary-autocorrect)
; DESCRIPTION:
; When dictionary/engine/layer.ahk answers a correction or a completion and
; when it stays out, what the correction and the offered row hold, and which
; Tab accepts an offer. The engine buffer is set directly; the dictionaries are
; those of the settings tests.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a loaded French layer in front of App, corrections and completions on.
_DCG_With(Body, App := "winword.exe") {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PrivateAncestry, _PrefixVisibleFireDecisions
	global UI_LLM_HINT_ACCEPT_KEY, HSE_Undoable, _PrefixContentGeneration, _PrefixInputContextGeneration
	Saved := [HSE_PrivateAncestry, _PrefixVisibleFireDecisions, UI_LLM_HINT_ACCEPT_KEY,
		_PrefixContentGeneration, _PrefixInputContextGeneration]
	Run(Dir) {
		global _DictionaryLayer
		ResetHotstringRecorders()
		SimulateRegularApp()
		HSE_TestReset()
		HSE_PrivateAncestry := ""
		_PrefixVisibleFireDecisions := []
		UI_LLM_HINT_ACCEPT_KEY := "tab"
		_PrefixContentGeneration := 7
		_PrefixInputContextGeneration := 3
		DictionaryLayer_Init(Dir)
		DictionaryLayer_Sync()
		_DCL_Load()
		DictionaryLayer_ConfigureProbes(() => false, () => App, (Token) => true)
		Body.Call()
	}
	try
		_DCL_With(Run)
	finally {
		HSE_PrivateAncestry := Saved[1], _PrefixVisibleFireDecisions := Saved[2]
		UI_LLM_HINT_ACCEPT_KEY := Saved[3], _PrefixContentGeneration := Saved[4]
		_PrefixInputContextGeneration := Saved[5]
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

_DCG_Correct(Buffer, Char := " ", StartKnown := true) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	HSE_Buffer := Buffer
	HSE_StartIsWordBoundary := StartKnown
	return DictionaryLayer_CorrectionSpec(Char)
}

; The offered rows for Word as the watcher's render asks for them.
_DCG_Offer(Word, Buffer := unset, StartKnown := true) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	HSE_Buffer := IsSet(Buffer) ? Buffer : Word
	HSE_StartIsWordBoundary := StartKnown
	return DictionaryLayer_CompletionItems(Word, 7, 3)
}

TestDictionaryGate_QuietTyping() {
	Check() {
		global HSE_QuietTyping
		HSE_QuietTyping := true
		try AssertEqual("", _DCG_Correct("tres "), "the text is left alone")
		finally HSE_QuietTyping := false
		AssertTrue(IsObject(_DCG_Correct("tres ")), "then the word is corrected")
	}
	_DCG_With(Check)
}
Test("dictionary gate: no correction while the text is left alone (leave-text-alone)", TestDictionaryGate_QuietTyping)

TestDictionaryGate_CorrectionSpec() {
	Check() {
		Spec := _DCG_Correct("Tres ")
		AssertTrue(IsObject(Spec), "a finished misspelled word")
		AssertTrue(Spec.Trigger == "Tres" && Spec.Length == 4 && Spec.Replacement == "Trés")
		AssertTrue(!Spec.Star && !Spec.InWord && Spec.CaseSensitive && Spec.OnlyText)
		AssertTrue(!Spec.FinalResult && !Spec.IsPrivate)
		AssertEqual("dictionary", Spec.TransientKind)
		AssertEqual("autocorrection", Spec.Category)
		AssertEqual("dictionary", Spec.Section)
		AssertTrue(IsObject(_DCG_Correct("x tres ", , false)), "a space inside the buffer opens the word")
		AssertEqual("tres", _DCG_Correct("(tres ", , false).Trigger, "a symbol opens a word")
		AssertEqual("", _DCG_Correct("tres ", , false), "an unseen start is left alone")
		AssertEqual("", _DCG_Correct("zz "), "a word under the minimum length")
		AssertEqual("", _DCG_Correct("bonjour "), "a known word")
		AssertEqual("", _DCG_Correct("tres.", " "), "the buffer must end with the character")
	}
	_DCG_With(Check)
}
Test("dictionary gate: the correction of a finished word (dictionary-autocorrect)", TestDictionaryGate_CorrectionSpec)

TestDictionaryGate_EndCharacters() {
	Check() {
		AssertTrue(IsObject(_DCG_Correct("tres.", ".")), "a period finishes a word")
		AssertEqual("", _DCG_Correct("tres", ""), "no character")
		AssertEqual("", _DCG_Correct("tresz", "z"), "a letter finishes nothing")
		for Value in ["'", Chr(0x2019), "`n", "`t", "`r"] {
			Char := Value
			AssertEqual("", _DCG_Correct("tres" . Char, Char), "held end character " . Ord(Char))
		}
	}
	_DCG_With(Check)
}
Test("dictionary gate: only a real end character corrects (dictionary-autocorrect)", TestDictionaryGate_EndCharacters)

TestDictionaryGate_CorrectionStaysOut() {
	Check() {
		global _DictionaryLayer, HSE_PrivateAncestry, _PrefixVisibleFireDecisions
		Silent(Why) => AssertEqual("", _DCG_Correct("tres "), Why)
		_DictionaryLayer.Choices.Correct := "off"
		Silent("mistakes are left alone")
		_DictionaryLayer.Choices.Correct := "offer"
		Silent("a correction only offered is not typed")
		_DictionaryLayer.Choices.Correct := "auto"
		Suspend(true)
		try
			Silent("the driver is paused")
		finally Suspend(false)
		HSE_PrivateAncestry := "secret"
		Silent("over a private expansion")
		HSE_PrivateAncestry := ""
		_PrefixVisibleFireDecisions := [1]
		Silent("a hotstring preview is on screen")
		_PrefixVisibleFireDecisions := 0
		AssertTrue(IsObject(_DCG_Correct("tres ")), "no preview at all")
		for App in ["", "CMD.EXE"] {
			Name := App
			DictionaryLayer_ConfigureProbes(() => false, () => Name, (Token) => true)
			Silent("front application « " . Name . " »")
		}
		DictionaryLayer_ConfigureProbes(() => false, () => "WinWord.EXE", (Token) => true)
		_DictionaryLayer.DisabledApps["winword.exe"] := true
		Silent("a disabled application, whatever the case")
		_DictionaryLayer.DisabledApps := Map()
		DictionaryLayer_ConfigureProbes(() => true, () => "winword.exe", (Token) => true)
		Silent("a secure field")
		DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => true)
		Engine := _DictionaryLayer.Engine
		_DictionaryLayer.Engine := 0
		Silent("nothing loaded")
		_DictionaryLayer.Engine := Engine
		Layer := _DictionaryLayer
		_DictionaryLayer := 0
		Silent("no layer")
		_DictionaryLayer := Layer
	}
	_DCG_With(Check)
}
Test("dictionary gate: no correction where the layer must stay out (dictionary-autocorrect)",
	TestDictionaryGate_CorrectionStaysOut)

TestDictionaryGate_MissingDictionaryIsLoaded() {
	Check() {
		global _DictionaryLayer, _LC_Settings
		_LC_Settings := _DCL_Typed(["en"])
		AssertEqual("", _DCG_Correct("tres "), "nothing is answered before the typed language is loaded")
		Previous := Critical("Off")
		try {
			Deadline := A_TickCount + 3000 ; host-bound: bounds the wait for the armed one-shot
			while !_DictionaryLayer.Engine.Dicts.Has("en") && A_TickCount < Deadline
				Sleep(10) ; host-bound: the armed one-shot needs a message turn
		} finally Critical(Previous)
		AssertTrue(_DictionaryLayer.Engine.Dicts.Has("en"), "the typed language is requested")
	}
	_DCG_With(Check)
}
Test("dictionary gate: a typed language just added is loaded (dictionary-autocorrect)",
	TestDictionaryGate_MissingDictionaryIsLoaded)

TestDictionaryGate_TrailingWordAndHost() {
	global HSE_StartIsWordBoundary
	Saved := HSE_StartIsWordBoundary
	try {
		HSE_StartIsWordBoundary := false
		AssertEqual("abc", _DictionaryLayer_TrailingWord("abc", &Known))
		AssertFalse(Known)
		AssertEqual("abc", _DictionaryLayer_TrailingWord("de abc", &Known))
		AssertTrue(Known)
		AssertEqual("", _DictionaryLayer_TrailingWord("de ", &Known))
		HSE_StartIsWordBoundary := true
		AssertEqual("abc", _DictionaryLayer_TrailingWord("abc", &Known))
		AssertTrue(Known)
		SimulateRegularApp()
		AssertEqual("test.exe", _DictionaryLayer_ForegroundApp())
		_Stub_SetOutputHost("", "")
		AssertEqual("", _DictionaryLayer_ForegroundApp(), "an unknown host")
	} finally {
		HSE_StartIsWordBoundary := Saved
		SimulateRegularApp()
	}
}
Test("dictionary gate: the trailing word and the front application (dictionary-autocorrect)",
	TestDictionaryGate_TrailingWordAndHost)

TestDictionaryGate_CompletionRow() {
	Check() {
		global _DictionaryLayer
		Items := _DCG_Offer("Bonj", "x Bonj", false)
		AssertTrue(Items is Array && Items.Length == 1)
		Row := Items[1]
		AssertTrue(Row.Text == "Bonjour" && Row.Trigger == "Bonj" && Row.Category == "autocorrection")
		AssertEqual(KeyNameComboLabel("tab"), Row.TriggerLabel, "the row names the accept key")
		AssertTrue(!Row.IsDimmed && !Row.IsPrivate && Row.DurationSec == 0)
		Offer := Row.DictionaryOffer
		AssertTrue(Offer == _DictionaryLayer.Offer && Offer.Surface == 0)
		AssertTrue(Offer.Word == "Bonj" && Offer.Output == "Bonjour" && Offer.Suffix == "our")
		AssertTrue(Offer.Buffer == "x Bonj" && Offer.ContentGeneration == 7 && Offer.InputGeneration == 3)
		AssertEqual("dictionary_completion", Offer.Section)
		AssertTrue(_DCG_Offer("bon") is Array, "three letters are enough")
		AssertEqual("", _DCG_Offer("bo"), "two are not")
		AssertEqual("", _DCG_Offer("zzz"), "no word starts so")
		AssertEqual("", _DCG_Offer(""))
		AssertEqual("", _DCG_Offer("Bonj", "bonj"), "the render's word differs from the engine's")
		AssertEqual("", _DCG_Offer("bonj", , false), "an unseen start")
	}
	_DCG_With(Check)
}
Test("dictionary gate: the completion row of the word being typed (dictionary-autocorrect)",
	TestDictionaryGate_CompletionRow)

TestDictionaryGate_CompletionStaysOut() {
	Check() {
		global _DictionaryLayer, HSE_PrivateAncestry
		Silent(Why) => AssertEqual("", _DCG_Offer("bonj"), Why)
		_DictionaryLayer.Choices.Completion := false
		Silent("the switch is off")
		_DictionaryLayer.Choices.Completion := true
		Suspend(true)
		try
			Silent("the driver is paused")
		finally Suspend(false)
		HSE_PrivateAncestry := "secret"
		Silent("over a private expansion")
		HSE_PrivateAncestry := ""
		DictionaryLayer_ConfigureProbes(() => true, () => "winword.exe", (Token) => true)
		Silent("a secure field")
		DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => true)
		Engine := _DictionaryLayer.Engine
		_DictionaryLayer.Engine := 0
		Silent("nothing loaded")
		_DictionaryLayer.Engine := Engine
		AssertTrue(_DCG_Offer("bonj") is Array, "offered again once every gate is open")
	}
	_DCG_With(Check)
}
Test("dictionary gate: no completion where the layer must stay out (dictionary-autocorrect)",
	TestDictionaryGate_CompletionStaysOut)

TestDictionaryGate_Presented() {
	Check() {
		global _DictionaryLayer
		Old := _DCG_Offer("bonj")
		Items := _DCG_Offer("bonj")
		Surface := {}
		for Rows in ["x", [], ["x"], [{}], Old]
			AssertFalse(DictionaryLayer_CompletionPresented(Rows, Surface), "not the current offer")
		AssertEqual(0, _DictionaryLayer.Offer.Surface)
		AssertTrue(DictionaryLayer_CompletionPresented(Items, Surface))
		AssertTrue(_DictionaryLayer.Offer.Surface == Surface)
		Layer := _DictionaryLayer
		_DictionaryLayer := 0
		AssertFalse(DictionaryLayer_CompletionPresented(Items, Surface), "no layer")
		AssertFalse(DictionaryLayer_CompletionVisible())
		AssertFalse(DictionaryLayer_TakeOffer())
		AssertFalse(DictionaryLayer_ClaimTabKeyDown())
		AssertFalse(DictionaryLayer_CompletionTryAccept())
		_DictionaryLayer := Layer
		AssertTrue(DictionaryLayer_TakeOffer(), "there was an offer to hide")
		AssertEqual(0, _DictionaryLayer.Offer)
		AssertFalse(DictionaryLayer_TakeOffer())
		AssertFalse(DictionaryLayer_CompletionVisible())
	}
	_DCG_With(Check)
}
Test("dictionary gate: only the painted, current offer counts (dictionary-autocorrect)", TestDictionaryGate_Presented)

_DCG_Painted(Word := "bonj") {
	global _PrefixContentGeneration, _PrefixInputContextGeneration
	; An acceptance moves the watcher's generations on.
	_PrefixContentGeneration := 7
	_PrefixInputContextGeneration := 3
	Surface := {}
	AssertTrue(DictionaryLayer_CompletionPresented(_DCG_Offer(Word), Surface))
	return Surface
}

TestDictionaryGate_Visibility() {
	Check() {
		global _DictionaryLayer, HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		Surface := _DCG_Painted()
		AssertTrue(DictionaryLayer_CompletionVisible())
		Seen := []
		DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => (Seen.Push(Token), false))
		AssertFalse(DictionaryLayer_CompletionVisible(), "the bubble left the screen")
		AssertTrue(Seen.Length == 1 && Seen[1] == Surface)
		DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => true)
		_PrefixContentGeneration := 8
		AssertFalse(DictionaryLayer_CompletionVisible(), "the watched word changed")
		_PrefixContentGeneration := 7
		_PrefixInputContextGeneration := 4
		AssertFalse(DictionaryLayer_CompletionVisible(), "the focus changed")
		_PrefixInputContextGeneration := 3
		HSE_Buffer := "BONJ"
		AssertFalse(DictionaryLayer_CompletionVisible(), "the text changed, in case only")
		HSE_Buffer := "bonj"
		AssertTrue(DictionaryLayer_CompletionVisible() ? true : false)
		Suspend(true)
		try
			AssertFalse(DictionaryLayer_CompletionVisible(), "paused")
		finally Suspend(false)
	}
	_DCG_With(Check)
}
Test("dictionary gate: a stale offer cannot be accepted (dictionary-autocorrect)", TestDictionaryGate_Visibility)

TestDictionaryGate_TabOrder() {
	Check() {
		global _DictionaryLayer, HSE_Buffer
		AssertFalse(DictionaryLayer_ClaimTabKeyDown(), "a plain Tab is the application's")
		_DCG_Painted()
		AssertTrue(DictionaryLayer_ClaimTabKeyDown(), "the key-down of an accepting Tab")
		AssertTrue(DictionaryLayer_CompletionTryAccept())
		AssertEqual("bonjour", HSE_Buffer)
		AssertFalse(DictionaryLayer_ClaimTabKeyDown(), "that key-down was already claimed")
		_DCG_Painted()
		AssertTrue(DictionaryLayer_CompletionTryAccept(), "the hotkey before the key-down")
		AssertTrue(DictionaryLayer_ClaimTabKeyDown())
		AssertFalse(DictionaryLayer_ClaimTabKeyDown())
		_DCG_Painted()
		AssertFalse(_DictionaryLayer.TabKeyDownSeen, "a new offer forgets the previous key-down")
	}
	_DCG_With(Check)
}
Test("dictionary gate: each accepting Tab is claimed once (dictionary-autocorrect)", TestDictionaryGate_TabOrder)

TestDictionaryGate_AcceptRefused() {
	Check() {
		global _DictionaryLayer, HSE_Buffer
		_DCG_Painted()
		_Stub_SetOutputHost("", "")
		Log := _DCL_Log(() => AssertFalse(DictionaryLayer_CompletionTryAccept(), "Tab keeps its own action"))
		AssertContains(Log, "The completion could not be typed; Tab keeps its own action.")
		AssertTrue(!_DictionaryLayer.TabClaimed && _DictionaryLayer.Offer == 0)
		AssertEqual("bonj", HSE_Buffer, "the text is untouched")
		SimulateRegularApp()
	}
	_DCG_With(Check)
}
Test("dictionary gate: a completion that cannot be typed leaves Tab alone (dictionary-autocorrect)",
	TestDictionaryGate_AcceptRefused)
