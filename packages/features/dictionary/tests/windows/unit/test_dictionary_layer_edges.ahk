; tests/unit/dictionary/test_dictionary_layer_edges.ahk

; ==============================================================================
; MODULE: Dictionary Layer Edges (dictionary-autocorrect)
; DESCRIPTION:
; What dictionary/engine/layer.ahk does beside the usual path: an apostrophe the
; user chose as an end character, settings applied again unchanged, a long load,
; an application that is not served, a word too short to ask about, and the menu
; rows built from nothing but the settings.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Questions =======
; ============================
; ============================

; Both apostrophes join two parts of a word even when the user made them end
; characters; their neighbors in the character tables finish a word.
_DLE_Joiners() {
	Check() {
		global HSE_WORD_TERMINATORS
		Saved := HSE_WORD_TERMINATORS
		HSE_WORD_TERMINATORS := " '’(‚"
		try {
			for Char in ["'", "’"]
				AssertEqual("", _DCG_Correct("tres" . Char, Char), "after " . Char)
			for Char in [" ", "(", "‚"]
				AssertTrue(IsObject(_DCG_Correct("tres" . Char, Char)), "after " . Char)
		} finally HSE_WORD_TERMINATORS := Saved
	}
	_DCG_With(Check)
}
Test("dictionary edges: an apostrophe never finishes a word (dictionary-autocorrect)", _DLE_Joiners)

_DLE_Admission() {
	Check() {
		global _DictionaryLayer, _LC_Settings
		Layer := _DictionaryLayer
		Use(App, Secure := false) => DictionaryLayer_ConfigureProbes(() => Secure, () => App, (Token) => true)
		AssertTrue(IsObject(_DictionaryLayer_Admit(Layer, &App)))
		AssertEqual("winword.exe", App)
		Use("")
		AssertEqual("", _DictionaryLayer_Admit(Layer, &App), "no application in front")
		Use("CMD.exe")
		AssertEqual("", _DictionaryLayer_Admit(Layer, &App), "an excluded application")
		AssertEqual("cmd.exe", App)
		Use("winword.exe", true)
		AssertEqual("", _DictionaryLayer_Admit(Layer, &App), "a secure field")
		Use("winword.exe")
		Seams := _TXM_Seams(), Armed := []
		try {
			Seams.Stub(TimerArmOneShotMs, (Fn, Ms) => Armed.Push(Fn))
			_LC_Settings := _DCL_Typed(["en"])
			AssertEqual("", _DictionaryLayer_Admit(Layer, &App), "a language that is not loaded yet")
			AssertEqual(1, Armed.Length, "which is asked for")
			; The languages of an application are found whatever its case.
			_LC_Settings := _DCL_Typed(["en"], Map("WinWord.exe", ["fr"]))
			AssertTrue(IsObject(_DictionaryLayer_Admit(Layer, &App)))
		} finally Seams.Restore()
	}
	_DCG_With(Check)
}
Test("dictionary edges: an application that is not served has no languages (dictionary-autocorrect)", _DLE_Admission)

_DLE_Offers() {
	Check() {
		global _DictionaryLayer
		Probes := []
		DictionaryLayer_ConfigureProbes(() => (Probes.Push(1), false), () => "winword.exe", (Token) => true)
		AssertTrue(_DictionaryLayer.TabKeyDownSeen == false, "no Tab was pressed yet")
		AssertEqual("", _DCG_Offer("bo"))
		AssertEqual(0, Probes.Length, "a word too short to complete asks the focused field nothing")
		_DCG_Painted()
		AssertEqual(1, Probes.Length)
		AssertTrue(DictionaryLayer_ClaimTabKeyDown())
		AssertTrue(_DictionaryLayer.TabKeyDownSeen == true, "the key-down of a Tab that has not accepted yet")
		_DCG_Painted()
		AssertTrue(_DictionaryLayer.TabKeyDownSeen == false, "a new offer waits for its own Tab")
	}
	_DCG_With(Check)
}
Test("dictionary edges: an offer starts afresh (dictionary-autocorrect)", _DLE_Offers)





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_DLE_Unchanged() {
	Check() {
		global _DictionaryLayer
		Generation := _DictionaryLayer.Generation, Engine := _DictionaryLayer.Engine
		DictionaryLayer_Sync()
		AssertEqual(Generation, _DictionaryLayer.Generation, "unchanged settings start nothing")
		AssertTrue(_DictionaryLayer.Engine == Engine)
	}
	_DCG_With(Check)
}
Test("dictionary edges: the same settings applied twice change nothing (dictionary-autocorrect)", _DLE_Unchanged)

_DLE_LongLoad(World) {
	Clock := 5000
	World.seams.Stub(PerfClockTicks, () => Clock)
	World.seams.Stub(PerfClockFrequency, () => 2000)
	DictionaryLayer_Init(World.dir)
	DictionaryLayer_Sync()
	Clock := 25000
	World.probe.Lines := []
	_DLL_Turns(World)
	_DLL_Logged(World, ["[SUCCESS] [Dictionary] Dictionaries loaded (fr) in 10000 ms."], "ten seconds")
}
Test("dictionary edges: a long load is timed in milliseconds (dictionary-autocorrect)", _DLL_With.Bind(_DLE_LongLoad))

; The tray menu hands no list over: each comes from the driver itself.
_DLE_MenuRows() {
	Check(Dir) {
		global Features
		Features := _DCL_Features(true, true, ["fr"], ["winword.exe"])
		Seams := _TXM_Seams()
		try {
			Seams.Stub(LanguageConflicts_LastApp, () => "winword.exe")
			Rows := DictionaryMenuRows()
		} finally Seams.Restore()
		AssertEqual(2, Rows.Length)
		Text := ""
		for Row in Rows[1]["items"]
			Text .= Row["label"] . "=" . Row["checked"] . " "
		AssertEqual(HotstringsLanguageName("en") . "=0 " . HotstringsLanguageName("fr") . "=1 ", Text,
			"the shipped dictionaries, the chosen one checked")
		AssertEqual(Format(t("menu.hotstrings.dictionary.app_disable"), "winword"), Rows[2]["label"],
			"the application a hotstring last fired in")
		AssertTrue(Rows[2]["checked"])
	}
	_DCL_With(Check)
}
Test("dictionary edges: the menu rows come from the driver's own state (dictionary-autocorrect)", _DLE_MenuRows)
