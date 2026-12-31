; tests/unit/hotstrings/engine/dynamic/test_typography_layer.ahk

; ==============================================================================
; MODULE: Typography Layer in the Hotstring Engine
; DESCRIPTION:
; The typography layer (hotstrings/engine/dynamic/typography/layer.ahk) through the
; watcher's real character callback and the hotstring dispatcher. A small screen
; applies every key and every recorded burst, so each case checks what the
; application shows: the conversions, their Backspace undo, the pause and the
; final hotstring that empty the engine's buffer, and the windows where nothing
; changes. Then its settings and its menu rows.
; ==============================================================================

#Requires AutoHotkey v2.0

; The application's text: what the keys and the recorded bursts left on it.
class _TypographyScreen {
	static Text := ""
	static Seen := 0

	static Apply() {
		global _Stub_RecordedSends
		while this.Seen < _Stub_RecordedSends.Length {
			Burst := _Stub_RecordedSends[++this.Seen].args[1]
			if RegExMatch(Burst, "^\{BackSpace (\d+)\}", &Match) {
				this.Text := SubStr(this.Text, 1, StrLen(this.Text) - Match[1])
				Burst := SubStr(Burst, StrLen(Match[0]) + 1)
			}
			this.Text .= StrReplace(Burst, "{Text}", "")
		}
		return this.Text
	}

	; Types a text through the watcher's character callback.
	static Type(Text) {
		for Char in StrSplit(Text) {
			this.Text .= Char
			_OnPrefixChar(0, Char, (*) => 0, (*) => true)
			_PrefixCancelRender()
			this.Apply()
		}
		return this.Text
	}

	; Presses Backspace: the application deletes a character, then the undo of the
	; edit just made, if any, puts the typed text back.
	static Backspace() {
		global HSE_Undoable
		this.Text := SubStr(this.Text, 1, -1)
		Undo := HSE_Undoable
		HSE_Undoable := ""
		if !IsObject(Undo) || !HSE_UndoExpansion(Undo, 1)
			HSE_FeedBackspace(true, true)
		return this.Apply()
	}

	; Lets the typing pause expire: the next key finds an emptied buffer.
	static Pause() {
		global _PrefixLastKeyTick
		_PrefixLastKeyTick := A_TickCount - Round(HSE_IdleResetSecondsCurrent() * 1000) - 1000
	}
}

; Runs Body with typography on in front of App, and restores every global it touches.
_TypographyWith(Body, App := "winword.exe", Secure := false, Active := true) {
	global _TypographyLayer, _DictionaryLayer, CategoryEnabled, Features, _PrefixBuffer, _PrefixFocusedControlToken
	global _LC_Settings, HSE_Undoable, _PrefixLastKeyTick
	Saved := { Layer: _TypographyLayer, Dictionary: _DictionaryLayer, Categories: CategoryEnabled, Features: Features,
		Prefix: _PrefixBuffer, Focus: _PrefixFocusedControlToken, Languages: _LC_Settings, Tick: _PrefixLastKeyTick }
	ResetHotstringRecorders()
	SimulateRegularApp()
	HSE_TestReset()
	_TypographyLayer := 0
	_DictionaryLayer := 0
	try {
		TypographyLayer_Init()
		TypographyLayer_Apply({ Active: Active, Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true,
			Dashes: true, Language: "fr" })
		_TypographyLayer.SecureFieldFn := () => Secure
		_TypographyLayer.AppFn := () => App
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map()
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		_PrefixLastKeyTick := ""
		HSE_Undoable := ""
		_TypographyScreen.Text := ""
		_TypographyScreen.Seen := 0
		Body.Call(_TypographyScreen)
	} finally {
		_PrefixInvalidateDeferredEffects()
		_TypographyLayer := Saved.Layer
		_DictionaryLayer := Saved.Dictionary
		CategoryEnabled := Saved.Categories
		Features := Saved.Features
		_PrefixBuffer := Saved.Prefix
		_PrefixFocusedControlToken := Saved.Focus
		_LC_Settings := Saved.Languages
		_PrefixLastKeyTick := Saved.Tick
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

global _TYPO_NBSP := Chr(0x00A0)
global _TYPO_NNBSP := Chr(0x202F)

TestTypographyLayer_MaintainerExample() {
	Check(Screen) {
		AssertEqual("L’important, c’est le «" . _TYPO_NBSP . "détail" . _TYPO_NBSP . "»… Non" . _TYPO_NNBSP . "?",
			Screen.Type("L'important, c'est le " . '"détail"... Non ?'))
	}
	_TypographyWith(Check)
}
Test("(typography) the layer types the maintainer's example", TestTypographyLayer_MaintainerExample)

TestTypographyLayer_Undo() {
	Apostrophe(Screen) {
		Screen.Type("l'")
		AssertEqual("l'", Screen.Backspace(), "an immediate Backspace gives the typed apostrophe back")
		AssertEqual("l'eau et l’air", Screen.Type("eau et l'air"), "that place is left alone, the next one is not")
	}
	OpeningQuote(Screen) {
		Screen.Type('le "')
		AssertEqual('le "', Screen.Backspace(), "a straight quote comes back although « starts a word")
		AssertEqual('le "mot" ', Screen.Type('mot" '), "and keeps its closing one straight")
	}
	TakenBack(Screen) {
		AssertEqual("foo ?b", Screen.Type("foo ?b"), "a letter takes the space back")
		AssertEqual("foo ?", Screen.Backspace(), "a conversion taken back has no undo")
	}
	for Scenario in [Apostrophe, OpeningQuote, TakenBack]
		_TypographyWith(Scenario)
}
Test("(typography) Backspace gives back what was typed", TestTypographyLayer_Undo)

TestTypographyLayer_KeepsTheTextAPauseForgets() {
	Check(Screen) {
		Screen.Type('le "dét')
		Screen.Pause()
		Quoted := "le «" . _TYPO_NBSP . "détail" . _TYPO_NBSP . "» "
		AssertEqual(Quoted, Screen.Type('ail" '), "the quotation opened before the pause closes")
		Screen.Pause()
		AssertEqual(RTrim(Quoted) . _TYPO_NNBSP . "?", Screen.Type("?"), "the space typed before the pause is converted")
		AssertEqual(Quoted . "?", Screen.Backspace(), "and given back")
	}
	_TypographyWith(Check)
}
Test("(typography) a pause keeps the quotation open", TestTypographyLayer_KeepsTheTextAPauseForgets)

TestTypographyLayer_WithHotstrings() {
	Inside(Screen) {
		CreateHotstring("*", "adn", "ADN", Map("FinalResult", true))
		AssertEqual("un «" . _TYPO_NBSP . "ADN" . _TYPO_NBSP . "» ici", Screen.Type('un "adn" ici'),
			"a word hotstring fires after « and the quotation closes around it")
	}
	First(Screen) {
		CreateHotstring("*", "l'", "la ")
		AssertEqual("la ", Screen.Type("l'"), "a hotstring that takes the character wins")
	}
	for Scenario in [Inside, First]
		_TypographyWith(Scenario)
}
Test("(typography) hotstrings win and fire inside the quotes", TestTypographyLayer_WithHotstrings)

TestTypographyLayer_Refusals() {
	Text := "l'eau " . '"vive" ? Oui...'
	Unchanged(Screen) => AssertEqual(Text, Screen.Type(Text))
	for App in ["WindowsTerminal.exe", "Code.exe", "mstsc.exe", ""]
		_TypographyWith(Unchanged, App)
	_TypographyWith(Unchanged, "winword.exe", true)
	_TypographyWith(Unchanged, "winword.exe", false, false)
}

TestTypographyLayer_PersonalOnly() {
	Text := "l'eau " . '"vive" ? Oui...'
	HotstringScopePublish(true)
	try _TypographyWith((Screen) => AssertEqual(Text, Screen.Type(Text)))
	finally HotstringScopePublish(false)
}
TestTypographyLayer_QuietTyping() {
	global HSE_QuietTyping
	Text := "l'eau " . '"vive" ? Oui...'
	HSE_QuietTyping := true
	try _TypographyWith((Screen) => AssertEqual(Text, Screen.Type(Text)))
	finally HSE_QuietTyping := false
}
Test("(leave-text-alone) the typography changes nothing", TestTypographyLayer_QuietTyping)
Test("(typography) an application that runs the personal hotstrings only changes nothing",
	TestTypographyLayer_PersonalOnly)
Test("(typography) terminals, editors, remote desktops, passwords and the switch off change nothing",
	TestTypographyLayer_Refusals)

TestTypographyLayer_SettingsAndMenu() {
	global Features
	Check(Screen) {
		global Features
		AssertEqual(0, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE), "off by default")
		AssertEqual(1, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES), "every kind is ready")
		Features := Map("hotstrings", Map("typography", Map("active", 1, "quotes", 0, "language", "en", "dashes", "no")))
		AssertEqual(1, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE))
		AssertEqual(0, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES), "each kind reads its own leaf")
		AssertEqual(1, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_DASHES), "a malformed leaf is its default")
		AssertFalse(MenuFeatureRowChecked(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES), "the row's tick reads its own leaf")
		AssertTrue(MenuFeatureRowChecked(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE))
		Written := []
		Row := TypographyMenuRows((Path, Value) => Written.Push(Path . "=" . Value))[1]
		AssertEqual(22, Row["items"].Length, "every interface language and the French of Canada, in the order of the menus")
		AssertFalse(Row["items"][5]["checked"], "French is not the language in force")
		AssertTrue(Row["items"][3]["checked"], "English is")
		Row["items"][5]["action"].Call()
		AssertEqual("hotstrings.typography.language=fr", Written[1])
		AssertThrows(TypographyLayer_Init, "a second initialization is refused")
	}
	_TypographyWith(Check)
}
Test("(typography) the settings and the language rows", TestTypographyLayer_SettingsAndMenu)
