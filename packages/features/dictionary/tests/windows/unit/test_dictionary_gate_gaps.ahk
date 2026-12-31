; tests/unit/dictionary/test_dictionary_gate_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Layer Gates and Offer (dictionary-autocorrect)
; DESCRIPTION:
; When dictionary/engine/layer.ahk asks for a correction or a completion and when
; it stays out, what the offered row holds, and which Tab accepts an offer. The
; engine buffer is set directly; the words are those of the layer's tests.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Trial) with a French layer whose words are here in front of App, corrections and completions on.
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
		Trial := _DCL_Start(Dir)
		DictionaryLayer_Sync()
		DictionaryLayer_ConfigureProbes(() => false, () => App, (Token) => true, () => true, () => true)
		Body.Call(Trial)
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

; What the words are asked to correct once Char ended the buffer, "" when nothing is asked.
_DCG_Asked(Trial, Buffer, Char := " ", StartKnown := true) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	HSE_Buffer := Buffer
	HSE_StartIsWordBoundary := StartKnown
	Asked := Trial.Corrections.Length
	DictionaryLayer_WordFinished(Char)
	return Trial.Corrections.Length > Asked ? Trial.Corrections[Asked + 1].Before : ""
}

; The offered rows for Word as the watcher's render asks for them, the words answering Best at once.
_DCG_Offer(Trial, Word, Best, Buffer := unset, StartKnown := true) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	HSE_Buffer := IsSet(Buffer) ? Buffer : Word
	HSE_StartIsWordBoundary := StartKnown
	Asked := Trial.Suggestions.Length
	Rows := DictionaryLayer_CompletionItems(Word, 7, 3)
	if Trial.Suggestions.Length == Asked
		return Rows
	AssertTrue(Rows == DICTIONARY_ANSWER_AWAITED, "the answer comes later")
	Trial.Suggestions[Asked + 1].OnBest.Call(Best)
	return DictionaryLayer_CompletionItems(Word, 7, 3)
}

TestDictionaryGate_QuietTyping() {
	Check(Trial) {
		global HSE_QuietTyping
		HSE_QuietTyping := true
		try AssertEqual("", _DCG_Asked(Trial, "tres "), "the text is left alone")
		finally HSE_QuietTyping := false
		AssertEqual("tres", _DCG_Asked(Trial, "tres "), "then the word is asked about")
	}
	_DCG_With(Check)
}
Test("dictionary gate: no correction while the text is left alone (leave-text-alone)", TestDictionaryGate_QuietTyping)

TestDictionaryGate_WordFinished() {
	Check(Trial) {
		AssertEqual("Tres", _DCG_Asked(Trial, "Tres "), "a finished word")
		AssertEqual("normal", Trial.Corrections[1].Strength, "with the strength of the menu")
		AssertEqual("x tres", _DCG_Asked(Trial, "x tres ", , false), "a space inside the buffer opens the word")
		AssertEqual("(tres", _DCG_Asked(Trial, "(tres ", , false), "a symbol opens a word")
		AssertEqual("", _DCG_Asked(Trial, "tres ", , false), "an unseen start is left alone")
		AssertEqual("", _DCG_Asked(Trial, "tres.", " "), "the buffer must end with the character")
	}
	_DCG_With(Check)
}
Test("dictionary gate: a finished word is asked about (dictionary-autocorrect)", TestDictionaryGate_WordFinished)

TestDictionaryGate_CorrectionSpec() {
	Check(Trial) {
		Specs := [], Seams := _TXM_Seams()
		try {
			Seams.Stub(IsCategoryGated, (Category) => Category == "Hotstrings")
			Seams.Stub(_PrefixFireLater, (Spec, Ending) => Specs.Push([Spec, Ending]))
			_DCG_Asked(Trial, "Tres ")
			Trial.Corrections[1].OnMade.Call({ Text: "Très", Erase: 4, Kind: "accent" })
		} finally Seams.Restore()
		AssertEqual(1, Specs.Length)
		Spec := Specs[1][1]
		AssertEqual(" ", Specs[1][2], "what follows the word")
		AssertTrue(Spec.Trigger == "Tres" && Spec.Length == 4 && Spec.Replacement == "Très")
		AssertTrue(!Spec.Star && !Spec.InWord && Spec.CaseSensitive && Spec.OnlyText)
		AssertTrue(!Spec.FinalResult && !Spec.IsPrivate)
		AssertEqual("dictionary", Spec.TransientKind)
		AssertEqual("autocorrection", Spec.Category)
		AssertEqual("dictionary", Spec.Section)
	}
	_DCG_With(Check)
}
Test("dictionary gate: a correction is an autocorrection hotstring (dictionary-autocorrect)", TestDictionaryGate_CorrectionSpec)

TestDictionaryGate_EndCharacters() {
	Check(Trial) {
		AssertEqual("tres", _DCG_Asked(Trial, "tres.", "."), "a period finishes a word")
		AssertEqual("", _DCG_Asked(Trial, "tres", ""), "no character")
		AssertEqual("", _DCG_Asked(Trial, "tresz", "z"), "a letter finishes nothing")
		for Value in ["'", Chr(0x2019), "`n", "`t", "`r"] {
			Char := Value
			AssertEqual("", _DCG_Asked(Trial, "tres" . Char, Char), "held end character " . Ord(Char))
		}
	}
	_DCG_With(Check)
}
Test("dictionary gate: only a real end character corrects (dictionary-autocorrect)", TestDictionaryGate_EndCharacters)

TestDictionaryGate_CorrectionStaysOut() {
	Check(Trial) {
		global _DictionaryLayer, HSE_PrivateAncestry, _PrefixVisibleFireDecisions
		Silent(Why) => AssertEqual("", _DCG_Asked(Trial, "tres "), Why)
		_DictionaryLayer.Choices.Correct := "off"
		Silent("mistakes are left alone")
		AssertEqual(1, Trial.Learned.Length, "the word is learned all the same")
		_DictionaryLayer.Choices.Correct := "offer"
		Silent("a correction only offered is not typed")
		AssertEqual(2, Trial.Learned.Length)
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
		AssertEqual("tres", _DCG_Asked(Trial, "tres "), "no preview at all")
		for App in ["", "CMD.EXE"] {
			Name := App
			DictionaryLayer_ConfigureProbes(() => false, () => Name, (Token) => true, () => true, () => true)
			Silent("front application « " . Name . " »")
		}
		DictionaryLayer_ConfigureProbes(() => false, () => "WinWord.EXE", (Token) => true, () => true, () => true)
		_DictionaryLayer.DisabledApps["winword.exe"] := true
		Silent("a disabled application, whatever the case")
		_DictionaryLayer.DisabledApps := Map()
		DictionaryLayer_ConfigureProbes(() => true, () => "winword.exe", (Token) => true, () => true, () => true)
		Silent("a secure field")
		DictionaryLayer_ConfigureProbes(() => false, () => "winword.exe", (Token) => true, () => true, () => true)
		Trial.Ready := false
		Silent("the words are not here yet")
		Trial.Ready := true
		Layer := _DictionaryLayer
		_DictionaryLayer := 0
		Silent("no layer")
		_DictionaryLayer := Layer
		AssertEqual(2, Trial.Learned.Length, "nothing is learned there either")
	}
	_DCG_With(Check)
}
Test("dictionary gate: no correction where the layer must stay out (dictionary-autocorrect)",
	TestDictionaryGate_CorrectionStaysOut)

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
	Check(Trial) {
		global _DictionaryLayer
		Items := _DCG_Offer(Trial, "Bonj", "Bonjour", "x Bonj", false)
		AssertTrue(Items is Array && Items.Length == 1)
		Row := Items[1]
		AssertTrue(Row.Text == "Bonjour" && Row.Trigger == "Bonj" && Row.Category == "autocorrection")
		AssertEqual(KeyNameComboLabel("tab"), Row.TriggerLabel, "the row names the accept key")
		AssertTrue(!Row.IsDimmed && !Row.IsPrivate && Row.DurationSec == 0)
		Offer := Row.LocalOffer
		AssertTrue(Offer == _DictionaryLayer.Offer && Offer.Surface == 0)
		AssertTrue(Offer.Word == "Bonj" && Offer.Output == "Bonjour" && Offer.Suffix == "our")
		AssertTrue(Offer.Buffer == "x Bonj" && Offer.ContentGeneration == 7 && Offer.InputGeneration == 3)
		AssertEqual("dictionary_completion", Offer.Section)
		AssertEqual("événement", _DCG_Offer(Trial, "evene", "événement")[1].Text)
		AssertEqual("", _DictionaryLayer.Offer.Suffix, "other accents rewrite the word")
		AssertEqual("", _DCG_Offer(Trial, "zzz", ""), "no word starts so")
		AssertEqual("", _DCG_Offer(Trial, "bon", "bon"), "the word typed is no completion of itself")
		AssertEqual("", _DCG_Offer(Trial, "", "x"))
		AssertEqual("", _DCG_Offer(Trial, "Bonj", "Bonjour", "bonj"), "the render's word differs from the engine's")
		AssertEqual("", _DCG_Offer(Trial, "bonj", "bonjour", , false), "an unseen start")
	}
	_DCG_With(Check)
}
Test("dictionary gate: the completion row of the word being typed (dictionary-autocorrect)",
	TestDictionaryGate_CompletionRow)

TestDictionaryGate_CompletionStaysOut() {
	Check(Trial) {
		global _DictionaryLayer, HSE_PrivateAncestry
		Silent(Why) => AssertEqual("", _DCG_Offer(Trial, "bonj", "bonjour"), Why)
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
		Trial.Ready := false
		Silent("the words are not here yet")
		Trial.Ready := true
		AssertTrue(_DCG_Offer(Trial, "bonj", "bonjour") is Array, "offered again once every gate is open")
	}
	_DCG_With(Check)
}
Test("dictionary gate: no completion where the layer must stay out (dictionary-autocorrect)",
	TestDictionaryGate_CompletionStaysOut)

TestDictionaryGate_Presented() {
	Check(Trial) {
		global _DictionaryLayer
		Old := _DCG_Offer(Trial, "bonj", "bonjour")
		Items := _DCG_Offer(Trial, "bonj", "bonjour")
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

_DCG_Painted(Trial) {
	global _PrefixContentGeneration, _PrefixInputContextGeneration
	; An acceptance moves the watcher's generations on.
	_PrefixContentGeneration := 7
	_PrefixInputContextGeneration := 3
	Surface := {}
	AssertTrue(DictionaryLayer_CompletionPresented(_DCG_Offer(Trial, "bonj", "bonjour"), Surface))
	return Surface
}

TestDictionaryGate_Visibility() {
	Check(Trial) {
		global _DictionaryLayer, HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration
		Surface := _DCG_Painted(Trial)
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
	Check(Trial) {
		global _DictionaryLayer, HSE_Buffer
		AssertFalse(DictionaryLayer_ClaimTabKeyDown(), "a plain Tab is the application's")
		_DCG_Painted(Trial)
		AssertTrue(DictionaryLayer_ClaimTabKeyDown(), "the key-down of an accepting Tab")
		AssertTrue(DictionaryLayer_CompletionTryAccept())
		AssertEqual("bonjour", HSE_Buffer)
		AssertFalse(DictionaryLayer_ClaimTabKeyDown(), "that key-down was already claimed")
		_DCG_Painted(Trial)
		AssertTrue(DictionaryLayer_CompletionTryAccept(), "the hotkey before the key-down")
		AssertTrue(DictionaryLayer_ClaimTabKeyDown())
		AssertFalse(DictionaryLayer_ClaimTabKeyDown())
		_DCG_Painted(Trial)
		AssertFalse(_DictionaryLayer.TabKeyDownSeen, "a new offer forgets the previous key-down")
	}
	_DCG_With(Check)
}
Test("dictionary gate: each accepting Tab is claimed once (dictionary-autocorrect)", TestDictionaryGate_TabOrder)

TestDictionaryGate_AcceptRefused() {
	Check(Trial) {
		global _DictionaryLayer, HSE_Buffer
		_DCG_Painted(Trial)
		_Stub_SetOutputHost("", "")
		Log := _DCL_Log(() => AssertFalse(DictionaryLayer_CompletionTryAccept(), "Tab keeps its own action"))
		AssertContains(Log, "The text on offer could not be typed (DictionaryAccept); Tab keeps its own action.")
		AssertTrue(!_DictionaryLayer.TabClaimed && _DictionaryLayer.Offer == 0)
		AssertEqual("bonj", HSE_Buffer, "the text is untouched")
		SimulateRegularApp()
	}
	_DCG_With(Check)
}
Test("dictionary gate: a completion that cannot be typed leaves Tab alone (dictionary-autocorrect)",
	TestDictionaryGate_AcceptRefused)
