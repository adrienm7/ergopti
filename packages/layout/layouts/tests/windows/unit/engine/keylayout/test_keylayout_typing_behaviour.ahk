; tests/unit/layouts/engine/keylayout/test_keylayout_typing_behaviour.ahk

; ==============================================================================
; MODULE: Layout Emulation Typing Behaviour Tests (Windows)
; DESCRIPTION:
; layouts/engine/keylayout/emulation.ahk on a small layout of its own, whose
; every modifier combination types a different letter: the level each press and
; each chord reads, and what a pending dead key makes of the OS layout's
; character. Its helpers serve the criteria and output tests beside it: every
; send is recorded, so nothing is typed for real.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The macOS key codes of the 1 to 0 keys, left to right.
_KTB_DigitCodes() => [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

; The modifier list of each keyMap of the test layout, from keyMap 0.
_KTB_Selects() => ["", "anyShift", "caps", "anyOption", "anyShift anyOption", "anyShift caps", "caps anyOption",
	"anyShift caps anyOption", "command", "anyControl", "anyOption command"]

/**
 * A .keylayout whose key A types a different letter on each keyMap. Its key E is
 * the dead key « acute »; its keys R, U and I compose after it.
 * @param {Map} Extra KeyMap index -> Map(key code -> output, or "@action").
 * @param {Boolean} SymbolsFirst Symbols unshifted and digits on Shift, or the reverse.
 * @param {Integer} Levels How many keyMaps the modifiers select.
 * @returns {String}
 */
_KTB_Xml(Extra := 0, SymbolsFirst := false, Levels := 11) {
	Keys := []
	for Letter in ["a", "A", "b", "c", "d", "f", "g", "h", "w", "x", "y"]
		Keys.Push(Map(0, Letter))
	Keys[1][12] := "q", Keys[2][12] := "Q"
	Keys[1][14] := "@dead"
	Keys[1][15] := "@letter_e", Keys[1][32] := "@letter_u", Keys[1][34] := "@letter_i"
	Keys[1][27] := "-", Keys[2][27] := "_"
	for Index, Code in _KTB_DigitCodes() {
		Digit := Mod(Index, 10) . "", Symbol := SubStr("!@#$%;~*()", Index, 1)
		Keys[1][Code] := SymbolsFirst ? Symbol : Digit
		Keys[2][Code] := SymbolsFirst ? Digit : Symbol
	}
	if Extra is Map
		for Index, Added in Extra
			for Code, Value in Added
				Keys[Index + 1][Code] := Value
	Selects := "", KeyMaps := ""
	for Index, Modifiers in _KTB_Selects()
		if Index <= Levels
			Selects .= '<keyMapSelect mapIndex="' . (Index - 1) . '"><modifier keys="' . Modifiers . '"/></keyMapSelect>'
	for Index, Codes in Keys {
		KeyMaps .= '<keyMap index="' . (Index - 1) . '">'
		for Code, Value in Codes
			KeyMaps .= '<key code="' . Code . '" ' . (SubStr(Value, 1, 1) == "@" && StrLen(Value) > 1
				? 'action="' . SubStr(Value, 2) : 'output="' . Value) . '"/>'
		KeyMaps .= '</keyMap>'
	}
	return '<?xml version="1.0" encoding="UTF-8"?><keyboard group="0" id="1" name="T">'
		. '<layouts><layout first="0" last="0" mapSet="S" modifiers="M"/></layouts>'
		. '<modifierMap id="M" defaultIndex="0">' . Selects . '</modifierMap><keyMapSet id="S">' . KeyMaps . '</keyMapSet>'
		. '<actions><action id="dead"><when state="none" next="acute"/></action>'
		. '<action id="letter_e"><when state="none" output="e"/><when state="acute" output="E1"/></action>'
		. '<action id="letter_u"><when state="none" output="u"/><when state="acute" next="double"/></action>'
		. '<action id="letter_i"><when state="none" output="i"/><when state="acute" output="&#x0010;"/></action></actions>'
		. '<terminators><when state="acute" output="' . "'" . '"/><when state="double" output="&#x0010;"/></terminators></keyboard>'
}

_KTB_Load(Id := "synthetic", Extra := 0, SymbolsFirst := false, Levels := 11) {
	return KeylayoutEmulation_Load(Id, _KTB_Xml(Extra, SymbolsFirst, Levels), "iso", LayoutRegistry_Keycodes())
}

_KTB_ComposerId() => LayoutRegistry_Composer()["id"]

; The [layout] section of a user who emulates a registry layout on every row.
_KTB_Layout(Changes*) {
	Layout := Map("emulated_layout", "synthetic",
		ConfigLeaf.ERGOPTI_BASE, true, ConfigLeaf.ERGOPTI_ALT_GR, true, ConfigLeaf.ERGOPTI_VARIANT, "none",
		"direct_access_digits", "native", "emulate_number_row", true, "emulate_top_row", true, "emulate_home_row", true,
		"emulate_bottom_row", true)
	Loop Changes.Length // 2
		Layout[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Layout
}

; Runs Body(Sent) with the given [layout] section in force and every text send
; recorded as "text:<text>"; every global a handler reads or writes is put back.
_KTB_With(Layout, Body) {
	global Features, CategoryEnabled, LayerEnabled, KLE_Ergopti, _SendHook, _GCM, _Stub_LastChars
	global _NumberRowAvailabilityCache, _NumberRowEffectiveLogged
	State := MasterGateState()
	Saved := [Features, CategoryEnabled, LayerEnabled, KLE_Ergopti, _SendHook, _GCM, _Stub_LastChars,
		_NumberRowAvailabilityCache, _NumberRowEffectiveLogged, State.Clone()]
	WasCritical := A_IsCritical, WasLevel := A_SendLevel
	Sent := []
	try {
		_NRP_UseLayout(Layout)
		CategoryEnabled["Shortcuts"] := true
		_GCM := 0, _Stub_LastChars := [], _NumberRowAvailabilityCache := Map()
		_SendHook := (Fn, Text, *) => (Sent.Push("text:" . Text . (A_IsCritical ? "" : " (interruptible)")), true)
		_KLT_WithEmulation(() => Body.Call(Sent))
	} finally {
		Features := Saved[1], CategoryEnabled := Saved[2], LayerEnabled := Saved[3], KLE_Ergopti := Saved[4]
		_SendHook := Saved[5], _GCM := Saved[6], _Stub_LastChars := Saved[7]
		_NumberRowAvailabilityCache := Saved[8], _NumberRowEffectiveLogged := Saved[9]
		State.Clear()
		for Key, Value in Saved[10]
			State[Key] := Value
		Critical(WasCritical)
		SendLevel(WasLevel)
	}
}

; Runs Body with each function of Doubles answered by its stand-in, which gets
; the arguments of the call. Doubles is [Function, StandIn, Function, StandIn...].
_KTB_Doubled(Doubles, Body) {
	Installed := []
	try {
		Loop Doubles.Length // 2 {
			Target := Doubles[A_Index * 2 - 1]
			Target.DefineProp("Call", {Call: _KTB_Answer.Bind(Doubles[A_Index * 2])})
			Installed.Push(Target)
		}
		Body.Call()
	} finally
		for Target in Installed
			Target.DeleteProp("Call")
}

_KTB_Answer(StandIn, Self, Args*) => StandIn.Call(Args*)

; The stand-ins every handler test needs: no key is sent, Caps Lock is off, no
; game holds a key, and the OS layout types « n » on every key.
_KTB_Host(Sent, More*) {
	Doubles := [
		SendEvent, (Keys) => Sent.Push("keys:" . Keys . (A_IsCritical ? "" : " (interruptible)")),
		KS_CapsLockToggleState, () => 0,
		GetForegroundKeyboardLayout, (*) => 0x04090409,
		GameKeys_TryHold, (*) => false,
		KS_ScancodeToVk, (Code, Hkl) => Code + 1000,
		KS_KeyTextNoStateChange, (*) => {Count: 1, Text: "n"}
	]
	Loop More.Length // 2 {
		Target := More[A_Index * 2 - 1], StandIn := More[A_Index * 2], Found := 0
		for Index, Item in Doubles
			if Mod(Index, 2) && Item == Target
				Found := Index
		if Found
			Doubles[Found + 1] := StandIn
		else
			Doubles.Push(Target, StandIn)
	}
	return Doubles
}

; What was sent since the last call, then forgets it.
_KTB_Take(Sent) {
	Text := _KLT_Join(Sent, "|")
	Sent.Length := 0
	return Text
}

; The message Fn is refused with, "" when it is accepted.
_KTB_Refusal(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return ""
}





; ====================================
; ====================================
; ======= 2/ Levels and checks =======
; ====================================
; ====================================

_KTB_EveryLevel() {
	AssertEqual(49, _KTB_Load(), "every key of the shared table is taken")
	for Press in [["a", 0, 0, 0], ["A", 1, 0, 0], ["b", 0, 1, 0], ["c", 0, 0, 1], ["d", 1, 0, 1], ["f", 1, 1, 0], ["g", 0, 1, 1],
			["h", 1, 1, 1]] {
		AssertEqual(Press[1], KeylayoutEmulation_Press("SC01E", Press[2], Press[3], Press[4]),
			"Shift " . Press[2] . ", Caps Lock " . Press[3] . ", AltGr " . Press[4])
		AssertEqual(Press[1], _KTB_Route(KeylayoutEmulation_CaptureReplayRoute("SC01E", Press[2], Press[3], Press[4])))
	}
	AssertEqual("", KeylayoutEmulation_Press("SC777", false, false, false), "a key the table does not hold types nothing")
	KeylayoutEmulation_Unload()
	AssertEqual("", KeylayoutEmulation_Press("SC01E", false, false, false), "nor does any key without a layout")
}
_KTB_Route(Recipe) => KeylayoutEmulation_StepReplayRoute(Recipe, "none")["Output"]
Test("keylayout typing behaviour: each modifier combination reads its own level", () => _KLT_WithEmulation(_KTB_EveryLevel))

_KTB_ChordLevels() {
	Chords := Map("^", "x", "^+", "x", "^#", "x", "<^<!", "x", "<^<!#+", "x", "!", "y", "!+", "y", "!#+", "y", "#", "w", "#+", "w")
	_KTB_Load(_KTB_ComposerId())
	for Mods, Letter in Chords
		AssertEqual(Letter, KeylayoutEmulation_ShortcutChar("SC01E", Mods), "composed layout, " . Mods)
	AssertEqual("w", KeylayoutEmulation_ShortcutChar("SC01E"), "Win when no chord is named")
	_KTB_Load(_KTB_ComposerId(), 0, false, 9)
	for Mods in Chords
		AssertEqual("w", KeylayoutEmulation_ShortcutChar("SC01E", Mods), "without a level of its own, the Command level: " . Mods)
	_KTB_Load("synthetic")
	for Mods in Chords
		AssertEqual("w", KeylayoutEmulation_ShortcutChar("SC01E", Mods), "registry layout, " . Mods)
}
Test("keylayout typing behaviour: only the composed layout has a level per chord", () => _KLT_WithEmulation(_KTB_ChordLevels))

_KTB_ChordCharacters() {
	_KTB_Load("synthetic", Map(8, Map(1, "zz", 2, "@dead", 3, "@letter_e", 4, "&#x0010;")))
	AssertEqual("", KeylayoutEmulation_ShortcutChar("SC01F"), "two characters are no chord")
	AssertEqual("", KeylayoutEmulation_ShortcutChar("SC020"), "nor is a dead key")
	AssertEqual("e", KeylayoutEmulation_ShortcutChar("SC021"), "an action typing one is")
	AssertEqual("", KeylayoutEmulation_ShortcutChar("SC023"), "a control character is not")
	AssertEqual("", KeylayoutEmulation_ShortcutChar("SC777"), "nor an unknown key")
	KeylayoutEmulation_Unload()
	AssertEqual("", KeylayoutEmulation_ShortcutChar("SC01E"), "nor any key without a layout")
}
Test("keylayout typing behaviour: a chord sends exactly one character", () => _KLT_WithEmulation(_KTB_ChordCharacters))

; A key using an action the file does not define, on one level at a time: the
; load and the check read that level, so both refuse the file.
_KTB_BrokenLevels() {
	Composer := _KTB_ComposerId()
	_KTB_Load()
	KeylayoutEmulation_Press("SC012", false, false, false)
	Before := [KLE_Model, KLE_Id, KLE_State, KLE_KeyCodes, KLE_LevelIndex, KLE_Compositions]
	Read := (Reader, Id, Text) => () => Reader.Call(Id, Text, "iso", LayoutRegistry_Keycodes())
	Loop 11 {
		KeyMap := A_Index - 1
		Text := _KTB_Xml(Map(KeyMap, Map(1, "@missing")))
		for Reader in [KeylayoutEmulation_Check, KeylayoutEmulation_Load] {
			AssertContains(_KTB_Refusal(Read(Reader, Composer, Text)), "undefined action", Reader.Name . ", keyMap " . KeyMap)
			if Reader == KeylayoutEmulation_Check
				AssertEqual(KeyMap <= 8 ? "A .keylayout key uses an undefined action." : "",
					_KTB_Refusal(Read(Reader, "synthetic", Text)), "a registry layout has no Ctrl nor Alt level of its own")
		}
	}
	AssertEqual(49, KeylayoutEmulation_Check(Composer, _KTB_Xml(), "iso", LayoutRegistry_Keycodes()))
	AssertContains(_KTB_Refusal(() => KeylayoutEmulation_Check("synthetic", _KTB_Xml(), "jis", LayoutRegistry_Keycodes())),
		"Unknown keycode convention")
	for Index, Now in [KLE_Model, KLE_Id, KLE_State, KLE_KeyCodes, KLE_LevelIndex, KLE_Compositions]
		AssertTrue(Now == Before[Index], "neither a check nor a refused load touches the layout in use, part " . Index)
	AssertEqual("acute", KLE_State)
}
Test("keylayout typing behaviour: a load and a check read every level", () => _KLT_WithEmulation(_KTB_BrokenLevels))

_KTB_KeyCodes() {
	Table := LayoutRegistry_Keycodes()
	for Expected in [["iso", 10, 50], ["ansi", 50, 10]] {
		Codes := KeylayoutEmulation_KeyCodes(Table, Expected[1])
		AssertEqual(49, Codes.Count)
		AssertEqual(Expected[2], Codes["SC029"], "the key left of 1, " . Expected[1])
		AssertEqual(Expected[3], Codes["SC056"], "the ISO key left of Z, " . Expected[1])
		AssertEqual(0, Codes["SC01E"], "a key both conventions agree on")
	}
	for Unknown in ["ISO", "", "is"]
		AssertContains(_KTB_Refusal(KeylayoutEmulation_KeyCodes.Bind(Table, Unknown)), "Unknown keycode convention")
}
Test("keylayout typing behaviour: the convention names the two swapped keys", _KTB_KeyCodes)





; ===============================
; ===============================
; ======= 3/ Compositions =======
; ===============================
; ===============================

_KTB_When(Output := "", Next := "") => Map("Output", Output, "Next", Next)

_KTB_CompositionRules() {
	Build := (Actions, Reached*) => _KLE_BuildCompositions(Map("Actions", Actions), _SEB_Held(Reached*))
	One := Map("none", _KTB_When("1"), "acute", _KTB_When("x"))
	Result := Build(Map("one", One, "upper", Map("none", _KTB_When("A"), "acute", _KTB_When("U")),
		"lower", Map("none", _KTB_When("a"), "acute", _KTB_When("l"), "grave", _KTB_When("", "double"))), "one", "upper", "lower")
	AssertEqual(2, Result.Count, "one table per dead key, none for the neutral state")
	AssertEqual("x U l", Result["acute"]["1"]["Output"] . " " . Result["acute"]["A"]["Output"] . " " . Result["acute"]["a"]["Output"],
		"a letter and its capital are two characters")
	AssertEqual(3, Result["acute"].Count)
	AssertEqual("double", Result["grave"]["a"]["Next"], "a rule may lead to another dead key")
	; What types no character of its own composes nothing.
	Mute := Build(Map("dead", Map("none", _KTB_When("", "acute"), "acute", _KTB_When("d")),
		"both", Map("none", _KTB_When("b", "acute"), "acute", _KTB_When("d")),
		"control", Map("none", _KTB_When(Chr(16)), "acute", _KTB_When("d")), "late", Map("acute", _KTB_When("d"))),
		"dead", "both", "control", "late")
	AssertEqual(0, Mute.Count)
	; Two keys typing the same character must agree on every dead key.
	AssertEqual("x", Build(Map("one", One, "two", One.Clone()), "one", "two")["acute"]["1"]["Output"])
	for Other in [_KTB_When("y"), _KTB_When("x", "double")]
		AssertContains(_KTB_Refusal(Build.Bind(Map("one", One, "two", Map("none", _KTB_When("1"), "acute", Other)), "one", "two")),
			"ambiguous native character composition")
	; A key no level reaches (the keypad's) counts only for a character no other key types.
	AssertEqual("x", Build(Map("a_keypad", Map("none", _KTB_When("1"), "acute", _KTB_When("k")), "one", One), "one")["acute"]["1"]["Output"])
	AssertEqual("x", Build(Map("one", One))["acute"]["1"]["Output"])
}
Test("keylayout typing behaviour: a character composes by the action that types it", _KTB_CompositionRules)

; Completes the dead key State with what the OS types; returns "output/native/state".
_KTB_Complete(State, Text, Count := 1) {
	global KLE_State
	KLE_State := State
	Step := KeylayoutEmulation_ComposeNative({Count: Count, Text: Text})
	return Step["Output"] . "/" . (Step["Native"] ? "native" : "taken") . "/" . KLE_State
}

_KTB_NativeCompletion() {
	_KTB_Load()
	AssertEqual("k/taken/none", _KTB_Complete("none", "k"), "no dead key: the OS character")
	AssertEqual("E1/taken/none", _KTB_Complete("acute", "e"), "the character composes")
	AssertEqual("'E/taken/none", _KTB_Complete("acute", "E"), "its capital has no rule: the accent, then the character")
	AssertEqual("/taken/double", _KTB_Complete("acute", "u"), "a rule may leave another dead key pending")
	AssertEqual("/taken/none", _KTB_Complete("acute", "i"), "a control character is never typed")
	AssertEqual("e/taken/none", _KTB_Complete("double", "e"), "nor as an accent")
	AssertEqual("k/taken/none", _KTB_Complete("bare", "k"), "an accent the file does not name types nothing")
	AssertEqual("'/native/none", _KTB_Complete("acute", "", 0), "a key typing nothing goes to Windows after the accent")
	AssertEqual("'/native/none", _KTB_Complete("acute", "e", -1), "so does a dead key of the OS layout")
	AssertEqual("'/native/none", _KTB_Complete("acute", "e", 0), "whatever text comes with it")
}
Test("keylayout typing behaviour: the OS character completes a pending dead key", () => _KLT_WithEmulation(_KTB_NativeCompletion))

_KTB_StepRefusals() {
	_KTB_Load()
	Route := KeylayoutEmulation_CaptureReplayRoute("SC01E", false, false, false)
	AssertEqual("a", _KTB_Route(Route), "key code 0 is a key")
	AssertEqual("synthetic SC01E 0 0", Route["layout_id"] . " " . Route["scan"] . " " . Route["index"] . " " . Route["keycode"])
	for Name in ["model", "layout_id", "scan", "index", "keycode"] {
		Partial := Route.Clone()
		Partial.Delete(Name)
		AssertContains(_KTB_Refusal(() => _KTB_Route(Partial)), "route is incomplete", "without " . Name)
	}
	for Wrong in [["model", 0], ["layout_id", 5], ["scan", 5], ["index", "0"], ["keycode", "0"], ["keycode", -1]] {
		Changed := Route.Clone()
		Changed[Wrong[1]] := Wrong[2]
		AssertContains(_KTB_Refusal(() => _KTB_Route(Changed)), "invalid layout ownership", Wrong[1] . " " . Type(Wrong[2]))
	}
	AssertContains(_KTB_Refusal(() => _KTB_Route("SC01E")), "route and composition state are required")
	AssertContains(_KTB_Refusal(() => KeylayoutEmulation_StepReplayRoute(Route, 0)), "route and composition state are required")
	AssertContains(_KTB_Refusal(() => KeylayoutEmulation_CaptureReplayRoute(30, false, false, false)), "does not own the replay key")
}
Test("keylayout typing behaviour: a replay route is refused by its missing or wrong part", () => _KLT_WithEmulation(_KTB_StepRefusals))
