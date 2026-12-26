; tests/unit/hotstrings/engine/magic_key/test_rules.ahk

; ==============================================================================
; MODULE: Magic Key Rules on Unusual Data
; DESCRIPTION:
; Which magic key a layout gets, how the key is shown, and which rule files are
; refused: a damaged file stops with its reason rather than give a wrong key.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../../_shared/hotstrings/data/magic_key.ahk
#Include %A_ScriptDir%/../hotstrings/engine/magic_key_rules.ahk





; ============================
; ============================
; ======= 1/ Rule file =======
; ============================
; ============================

; A complete rule file with two layout families.
_MRL_Data() {
	return Map("marker", "★", "display_format", "★ ({char})", "literal_marker_keys", ["help.star"],
		"layout_families", [_MRL_Family("azerty", "ù", "KeyQ", "a", "KeyW", "z"), _MRL_Family("qwerty", ";", "KeyQ", "q")])
}

_MRL_Family(Id, Char, Base*) {
	return Map("id", Id, "default_char", Char, "base", Map(Base*))
}

; What the rules answer with one field changed, « - » to remove it.
_MRL_Refusal(Field, Value) {
	Data := _MRL_Data()
	if Value is String && Value == "-"
		Data.Delete(Field)
	else
		Data[Field] := Value
	return _EXP_Answer(MagicKeyRules.Bind(Data))
}

_MRL_Files() {
	Data := _MRL_Data(), Rules := MagicKeyRules(Data)
	AssertEqual("★ / ★ ({char}) / 1 / 1", Rules["marker"] . " / " . Rules["display_format"] . " / " . Rules["literal"].Count
		. " / " . Rules["literal"].Has("help.star"))
	AssertTrue(Rules["layout_families"] == Data["layout_families"])
	AssertEqual(4, Rules.Count)
	AssertEqual("TypeError: Magic key rules: the marker is missing.", _EXP_Answer(MagicKeyRules.Bind(0)))
	Shapes := Map("marker", ["the marker is missing.", ["-", "", 5]],
		"display_format", ["the display format lacks its {char} placeholder.", ["-", 5, "★ ({CHAR})", "★"]],
		"layout_families", ["the layout families are missing.", ["-", Map()]],
		"literal_marker_keys", ["the literal marker keys are missing.", ["-", Map()]])
	for Field, Shape in Shapes
		for Value in Shape[2]
			AssertEqual("TypeError: Magic key rules: " . Shape[1], _MRL_Refusal(Field, Value), Field . " " . A_Index)
	Partial(Missing) {
		Family := _MRL_Family("a", "x", "KeyQ", "a")
		Family.Delete(Missing)
		return Family
	}
	for Family in [5, Partial("base"), Partial("default_char"), _MRL_Family("a", "x"), _MRL_Family("a", "", "KeyQ", "a"),
		_MRL_Family("a", 5, "KeyQ", "a"), Map("base", "KeyQ", "default_char", "x")]
		AssertEqual("TypeError: Magic key rules: a layout family lacks its base keys or magic key.",
			_MRL_Refusal("layout_families", [Family]), "family " . A_Index)
	for Key in ["", 5]
		AssertEqual("TypeError: Magic key rules: a literal marker key is not a key.", _MRL_Refusal("literal_marker_keys", ["a", Key]))
}
Test("magic key rules: a damaged rule file is refused with its reason (magic-key-rules)", _MRL_Files)





; ==================================
; ==================================
; ======= 2/ Key and display =======
; ==================================
; ==================================

_MRL_LayoutDefault() {
	Rules := MagicKeyRules(_MRL_Data())
	Choose(Typed, Fallback := "★") {
		Chosen := MagicKeyLayoutDefault(Rules, (Code) => Typed.Get(Code, ""), Fallback)
		return Chosen["char"] . "/" . Chosen["family"]
	}
	AssertEqual("ù/azerty", Choose(Map("KeyQ", "a", "KeyW", "z")))
	AssertEqual(";/qwerty", Choose(Map("KeyQ", "q", "KeyW", "z")))
	AssertEqual("★/", Choose(Map("KeyQ", "a", "KeyW", "w")), "every key of the family must match")
	AssertEqual("$/", Choose(Map("KeyQ", "Q", "KeyW", "z"), "$"), "a capital is another key")
	for Missing in ["", 5]
		AssertEqual("TypeError: Magic key rules: the manifest default is missing.", _EXP_Answer(Choose.Bind(Map(), Missing)))
}
Test("magic key rules: the layout that types gives the magic key (magic-key-rules)", _MRL_LayoutDefault)

_MRL_Display() {
	Data := _MRL_Data()
	Data["display_format"] := "★ {CHAR} ({char}) {char}"
	Rules := MagicKeyRules(Data)
	AssertExact("★ {CHAR} (ù) {char}", MagicKeyDisplay(Rules, "ù"), "one placeholder, in its exact spelling")
	AssertEqual("★", MagicKeyDisplay(Rules, "★"))
	for Missing in ["", 5]
		AssertEqual("TypeError: Magic key rules: the configured character is missing.", _EXP_Answer(MagicKeyDisplay.Bind(Rules, Missing)))
	Rules := MagicKeyRules(_MRL_Data())
	AssertEqual("a ★ (j) b ★ (j)", MagicKeyDisplayText(Rules, "a ★ b ★", "j"))
	AssertEqual("a ★ (j)", MagicKeyDisplayText(Rules, "a ★", "j", "help.other"))
	AssertEqual("a ★", MagicKeyDisplayText(Rules, "a ★", "j", "help.star"), "a text about the marker itself keeps it")
	AssertEqual("a ★", MagicKeyDisplayText(Rules, "a ★", "★"))
	Rules["marker"] := "m"
	AssertExact("M ★ (j)", MagicKeyDisplayText(Rules, "M m", "j"), "a capital is not the marker")
}
Test("magic key rules: every text shows the marker with the configured key (magic-key-rules)", _MRL_Display)





; ==============================
; ==============================
; ======= 3/ Layout keys =======
; ==============================
; ==============================

; What one physical key types alone on a layout; a dead or silent key types nothing.
_MRL_BaseText() {
	Asked := ""
	Type(_This, Vk, Scan, Hkl, Shift, AltGr) {
		Asked .= Vk . " " . Scan . " " . Hkl . " " . Shift . AltGr . ";"
		return Scan == 0x10 ? { Count: 1, Text: "a" } : { Count: Scan == 0x11 ? 0 : -1, Text: "^" }
	}
	_EXP_WithPorts(Map(KS_ScancodeToVk, (_This, Scan, Hkl) => Scan * 10 + Hkl, KS_KeyTextNoStateChange, Type), Body)
	Body() {
		AssertEqual("a", _MagicKeyBaseText(0x10, 7))
		AssertEqual("", _MagicKeyBaseText(0x11, 7), "a silent key")
		AssertEqual("", _MagicKeyBaseText(0x12, 7), "a dead key")
	}
	AssertEqual("167 16 7 00;177 17 7 00;187 18 7 00;", Asked, "asked without Shift nor AltGr")
}
Test("magic key rules: a layout's key is read alone (magic-key-rules)", _MRL_BaseText)

_MRL_UnknownKey() {
	Rules := MagicKeyRules(_MRL_Data())
	Rules["layout_families"][1]["base"] := Map("KeyNone", "a")
	Logged := []
	_EXP_WithPorts(Map(MagicKeyRulesShared, (*) => Rules, LoggerInfo, (_This, Tag, Text, Values*) => Logged.Push(Format(Text, Values*))), Body)
	Body() {
		AssertEqual("ValueError: The magic key's layout family names a key outside the physical registry: KeyNone",
			_EXP_Answer(() => MagicKeyLayoutDefaultFor(false, 7, (*) => "a")))
		Rules["layout_families"].RemoveAt(1)
		AssertEqual(";", MagicKeyLayoutDefaultFor(false, 7, (Scan, Hkl) => Scan == 0x10 && Hkl == 7 ? "q" : ""))
		AssertEqual(1, Logged.Length)
		AssertContains(Logged[1], "';' (family 'qwerty', HKL=0x7)", "the choice is logged with its layout")
	}
}
Test("magic key rules: a rule naming an unknown key is refused (magic-key-rules)", _MRL_UnknownKey)
