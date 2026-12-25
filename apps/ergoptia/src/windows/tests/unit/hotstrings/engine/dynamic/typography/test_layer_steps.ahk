; tests/unit/hotstrings/engine/dynamic/typography/test_layer_steps.ahk

; ==============================================================================
; MODULE: The Typography Layer, Step By Step
; DESCRIPTION:
; What the layer reads, tells and keeps between two keys: its settings, the edit
; it hands to the sender, the text it forgets when the caret is elsewhere.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Settings =======
; ===========================
; ===========================

; Runs Body(Calls) without a layer; what is logged is noted.
_TLS_With(Body, Fakes := []) {
	global _TypographyLayer, Features
	Saved := [_TypographyLayer, Features], Calls := []
	Log(Level) => (Tag, Text, Values*) => Calls.Push(Level . ":" . Tag . ":" . Format(Text, Values*))
	for Row in [[LoggerDebug, Log("debug")], [LoggerInfo, Log("info")], [LoggerWarn, Log("warn")], [LoggerError, Log("error")]]
		Fakes.Push(Row)
	try {
		_TypographyLayer := 0
		return _HUI_With(Fakes, () => Body.Call(Calls))
	} finally _TypographyLayer := Saved[1], Features := Saved[2]
}

_TLS_Settings(Active := 1, Language := "fr") => { Active: Active, Apostrophe: 1, Quotes: 1, Spaces: 1, Ellipsis: 1, Dashes: 1, Language: Language }

_TLS_Starts() {
	Body(Calls) {
		global _TypographyLayer
		TypographyLayer_Sync(), TypographyLayer_Hold("a"), TypographyLayer_Erased(1), TypographyLayer_Undone("a")
		AssertTrue(_TypographyLayer == 0 && Calls.Length == 0, "nothing before the start")
		TypographyLayer_BootStart()
		AssertExact("debug:Typography:Typography layer initialised. debug:Typography:Typography is off.", _JoinParts(Calls), "off by default")
		TypographyLayer_Hold("a"), TypographyLayer_Erased(1), TypographyLayer_Undone("a")
		AssertTrue(_TypographyLayer.Engine == 0 && _TypographyLayer.Data == 0, "its rules are not even read")
		Calls.Length := 0
		TypographyLayer_BootStart()
		AssertExact("error:Typography:The typography layer could not start: The typography layer is already initialised..", _JoinParts(Calls))
		Calls.Length := 0
		TypographyLayer_Apply(_TLS_Settings())
		AssertExact("info:Typography:Typography is on (fr rules).", _JoinParts(Calls))
		Data := _TypographyLayer.Data, First := _TypographyLayer.Engine
		TypographyLayer_Apply(_TLS_Settings(1, "de"))
		AssertTrue(_TypographyLayer.Data == Data && _TypographyLayer.Engine != First && _TypographyLayer.Engine.Settings.Language == "de", "the rules are read once")
		TypographyLayer_Apply(_TLS_Settings(0))
		AssertTrue(_TypographyLayer.Engine == 0, "off, nothing is kept")
		AssertThrows(() => TypographyLayer_Apply(_TLS_Settings(1, "xx")))
		AssertTrue(_TypographyLayer.Engine == 0, "a language without rules leaves the layer off")
	}
	_TLS_With(Body, [[_TypographyLayer_Setting, (Path) => Path == ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE ? "fr" : 0]])
}
Test("typography layer: it starts once and reads its rules when they serve (typography-layer-steps)", _TLS_Starts)

_TLS_Reads() {
	Asked := []
	Body(Calls) {
		global Features
		TypographyLayer_Init()
		Seen := []
		_HUI_With([[TypographyLayer_Apply, (Given) => Seen.Push(Given)], [_TypographyLayer_Setting, (Path) => (Asked.Push(Path), Path)]], TypographyLayer_Sync)
		Given := Seen[1], Start := ConfigKey.HOTSTRINGS_TYPOGRAPHY . "."
		for Name in ["Active", "Apostrophe", "Quotes", "Spaces", "Ellipsis", "Dashes", "Language"]
			AssertExact(Start . StrLower(Name), Given.%Name%, "each setting is read from its own place")
		Calls.Length := 0
		Node(Value) => Map("hotstrings", Map("typography", Map("quotes", Value, "language", Value)))
		for Value in [2, -1, "1", 1.0] {
			Features := Node(Value)
			AssertExact(1, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES))
			AssertExact("warn:Typography:" . ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES . " has an unexpected value — read as its default.", Calls.Pop())
		}
		for Value in ["xx", "FR", 1] {
			Features := Node(Value)
			AssertExact("fr", _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE), "a language without rules")
		}
		Calls.Length := 0
		Features := Node(0), AssertExact(0, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES))
		Features := Node("de"), AssertExact("de", _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE))
		for Given in [Map(), Map("hotstrings", Map("typography", Map()))] {
			Features := Given
			AssertExact(1, _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES), "not set")
		}
		AssertExact("", _JoinParts(Calls))
	}
	_TLS_With(Body)
}
Test("typography layer: each setting is read, a wrong one is its default (typography-layer-steps)", _TLS_Reads)

_TLS_Writes() {
	Answer := 1
	Fakes := [[NotifyPausedRefusal, (What) => Steps.Push("paused:" . What)], [WriteFeatureV2, (Where, Path, Value) => (Steps.Push("write:" . (Where == Features) . Path . "=" . Value), Answer)],
		[TypographyLayer_Sync, () => Steps.Push("sync")], [RebuildTrayMenu, (*) => Steps.Push("menu")]]
	Steps := []
	Body(Calls) {
		global Features
		Path := ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES
		Toggle(Start) {
			Features := Map("hotstrings", Map("typography", Map("quotes", Start))), Steps.Length := 0, Calls.Length := 0
			Result := TypographyLayer_ToggleFeature(Path)
			return Result.handled . Result.ok . (Result.HasOwnProp("paused") ? Result.paused : "") . " " . _JoinParts(Steps) . " " . _JoinParts(Calls)
		}
		AssertExact("11 write:1" . Path . "=0 sync menu info:Typography:" . Path . " updated.", Toggle(1))
		AssertExact("11 write:1" . Path . "=1 sync menu info:Typography:" . Path . " updated.", Toggle(0))
		for Refused in [0, 2, "1", ""]
			Answer := Refused, AssertExact("10 write:1" . Path . "=0 ", Toggle(1), "not written, not applied")
		Suspend(true)
		try AssertExact("101 paused:The typography switch ", Toggle(1))
		finally Suspend(false)
	}
	_TLS_With(Body, Fakes)
}
Test("typography layer: a switch is written, then applied (typography-layer-steps)", _TLS_Writes)





; ========================
; ========================
; ======= 2/ Edits =======
; ========================
; ========================

; The edit the layer hands over for a key typed after Before.
_TLS_Edit(Char, Before, App := "winword.exe") {
	global _TypographyLayer, HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly
	_TypographyLayer.AppFn := () => App, _TypographyLayer.SecureFieldFn := () => false
	HSE_Buffer := Before . Char, HSE_StartIsWordBoundary := true
	return TypographyLayer_Spec(Char)
}

_TLS_Edits() {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly
	Saved := [HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly]
	Text(Spec) {
		Out := ""
		for Name in ["Trigger", "Length", "Star", "InWord", "CaseSensitive", "TransientKind", "Replacement", "OnlyText", "FinalResult", "OpensWord", "KeepsUndo", "IsPrivate", "Category", "Section"]
			Out .= (A_Index > 1 ? "|" : "") . Spec.%Name%
		return Out
	}
	Body(Calls) {
		global HSE_Buffer, HSE_PersonalOnly, _TypographyLayer
		HSE_PersonalOnly := false
		AssertExact("", TypographyLayer_Spec("'"), "no layer")
		for Step in [TypographyLayer_Hold, TypographyLayer_Undone]
			Step.Call("x")
		TypographyLayer_Forget(), TypographyLayer_Init()
		for Step in [TypographyLayer_Hold, TypographyLayer_Undone]
			Step.Call("x")
		TypographyLayer_Forget()
		AssertExact("", _TLS_Edit("'", "l"), "off")
		TypographyLayer_Apply(_TLS_Settings()), Calls.Length := 0
		Tail := "|autocorrection|typography"
		AssertExact("'|1|1|1|1|typography|’|1|0|0|1|0" . Tail, Text(_TLS_Edit("'", "l")))
		AssertExact("debug:Typography:Edit (apostrophe).", _JoinParts(Calls))
		_TLS_Edit("'", "mot l")
		AssertExact("mot l'", HSE_Buffer, "the text before the edit stays known")
		Nbsp := Chr(0xA0)
		AssertExact(Chr(34) . "|1|1|1|1|typography|«" . Nbsp . "|1|1|1|1|0" . Tail, Text(_TLS_Edit(Chr(34), "un ")), "after a no-break space a word begins")
		AssertExact("", _TLS_Edit("a", "l"), "a letter changes nothing")
		TypographyLayer_Forget()
		_TLS_Edit("?", "Non ")
		AssertExact(Chr(0x202F) . "?b|3|1|1|1|typography| ?b|1|0|0|0|0" . Tail, Text(_TLS_Edit("b", "Non" . Chr(0x202F) . "?")), "a text put back has no undo")
		Suspend(true)
		try AssertExact("", _TLS_Edit("'", "l"), "paused")
		finally Suspend(false)
		TypographyLayer_Forget(), TypographyLayer_Hold("Tu viens "), HSE_Buffer := "?"
		Spec := TypographyLayer_Spec("?")
		AssertExact(" ?" . " ?", Spec.Trigger . HSE_Buffer, "after a pause the buffer holds what the edit takes away")
		TypographyLayer_Forget(), _TypographyLayer.Engine.Held := "kept"
		AssertExact("", _TLS_Edit("'", "l", "Code.exe"))
		AssertExact("", _TypographyLayer.Engine.Held, "a place without typography is another text")
		_TypographyLayer.Engine.Held := "x", TypographyLayer_Forget()
		AssertExact("", _TypographyLayer.Engine.Held)
		_TLS_Edit("'", "l"), Last := _TypographyLayer.Engine.Last
		TypographyLayer_Undone("'")
		AssertTrue(_TypographyLayer.Engine.Kept == Last, "the place given back is left alone")
	}
	try _TLS_With(Body)
	finally HSE_Buffer := Saved[1], HSE_StartIsWordBoundary := Saved[2], HSE_PersonalOnly := Saved[3]
}
Test("typography layer: the edit it hands over, and what it forgets (typography-layer-steps)", _TLS_Edits)

_TLS_Admits() {
	global HSE_PersonalOnly
	Saved := HSE_PersonalOnly
	Ask(App, Own := false, Editor := false, Secure := false) {
		Asked := []
		Answer := _TypographyLayer_Admits({ AppFn: { Call: (*) => App }, IsOwnExcluded: { Call: (This, Given) => (Asked.Push("own:" . Given), Own) },
			IsEditor: { Call: (This, Given) => (Asked.Push("editor:" . Given), Editor) }, SecureFieldFn: { Call: (*) => (Asked.Push("field"), Secure) } })
		return Answer . " " . _JoinParts(Asked)
	}
	try {
		HSE_PersonalOnly := false
		AssertExact("1 own:word.exe editor:word.exe field", Ask("Word.EXE"))
		AssertExact("0 own:word.exe editor:word.exe field", Ask("Word.exe", , , true), "a password")
		AssertExact("0 own:word.exe", Ask("Word.exe", true)), AssertExact("0 own:word.exe editor:word.exe", Ask("Word.exe", , true)), AssertExact("0 ", Ask(""))
		HSE_PersonalOnly := true
		AssertExact("0 ", Ask("Word.exe"))
	} finally HSE_PersonalOnly := Saved
}
Test("typography layer: where it types nothing (typography-layer-steps)", _TLS_Admits)





; ============================
; ============================
; ======= 3/ Backspace =======
; ============================
; ============================

; Types Before, pauses when asked, presses Backspace Count times, types After.
_TLS_Erased(Before, Pauses, Count, After) {
	Answer := ""
	Body(Screen) {
		global HSE_Undoable
		Screen.Type(Before)
		if Pauses
			Screen.Pause()
		loop Count {
			_PrefixApplyIdleReset(A_TickCount)
			Screen.Text := SubStr(Screen.Text, 1, -1), HSE_Undoable := ""
			_PrefixCommitBackspace()
		}
		Answer := Screen.Type(After)
	}
	_TypographyWith(Body)
	return Answer
}

_TLS_AfterBackspace() {
	Quote := Chr(34), Nbsp := Chr(0xA0)
	Open := "«" . Nbsp, Close := Nbsp . "»"
	Typed := Quote . "a " . Quote . "b"
	for Pauses in [false, true] {
		AssertExact(Open . "a “c” d" . Close, _TLS_Erased(Typed, Pauses, 1, "c" . Quote . " d" . Quote), "an inner quotation is counted once, pause " . Pauses)
		AssertExact("'", _TLS_Erased("l", Pauses, 1, "'"), "nothing is left before the apostrophe, pause " . Pauses)
		AssertExact("mot" . Chr(0x202F) . "?", _TLS_Erased("mot ", Pauses, 1, "?"), "nor the space before the sign, pause " . Pauses)
	}
	AssertExact("un mot", _TLS_Erased("un " . Quote, false, 2, "mot"), "an opening quotation taken back")
	AssertExact("un mot" . Quote, _TLS_Erased("un " . Quote, false, 2, "mot" . Quote), "leaves no quotation to close")
}
Test("typography layer: what Backspace erased is no longer read (typography-after-backspace)", _TLS_AfterBackspace)
