; tests/unit/platform/input/test_key_names.ahk

; ==============================================================================
; MODULE: Key Names Tests
; DESCRIPTION:
; What platform/input/key_names.ahk answers for a key, a combination, a chord, a
; physical position and a template, and what it refuses rather than showing an
; id. The translation is injected, so each answer names the locale key read.
; ==============================================================================

#Requires AutoHotkey v2.0

; A translation that shows which key was read.
_KNM_Show(Key) => "[" . Key . "]"

; A translation whose numpad template is the given text.
_KNM_Numpad(Template) => (Key) => Key == "key_name.numpad" ? Template : "[" . Key . "]"

_KNM_Throws(Fn, Kind, Message) {
	try Fn.Call()
	catch Error as Err {
		AssertEqual(Kind, Type(Err), Message)
		return
	}
	throw Error("accepted: " . Message)
}

_KNM_EverySpellingNamesOneKey() {
	AssertEqual("left_ctrl", KeyNameCanonical("left_ctrl"), "the id itself")
	AssertEqual("left_ctrl", KeyNameCanonical("LCtrl"), "an alias in any case")
	AssertEqual("escape", KeyNameCanonical("ESCAPE"), "an id in any case")
	AssertEqual("escape", KeyNameCanonical("esc"))
	AssertEqual("", KeyNameCanonical("no_such_key"))
	AssertEqual("", KeyNameCanonical(""))
	AssertEqual("", KeyNameCanonical(9), "only a string names a key")
	AssertEqual("key_name.escape", KeyNameI18n("Esc"))
	AssertEqual("key_name.win", KeyNameI18n("cmd"))
	_KNM_Throws(() => KeyNameI18n("no_such_key"), "ValueError", "an unknown key")
}
Test("key names: every spelling names one key, an unknown one is refused", _KNM_EverySpellingNamesOneKey)

_KNM_LabelsAreTranslated() {
	AssertEqual("[key_name.tab]", KeyNameLabel("Tab", _KNM_Show))
	AssertEqual(t("key_name.tab"), KeyNameLabel("tab"), "the catalogue by default")
	_KNM_Throws(() => KeyNameLabel("tab", (Key) => ""), "ValueError", "a key with no text")
}
Test("key names: a label is the translated name, never an empty one", _KNM_LabelsAreTranslated)

_KNM_CombinationsJoinInOrder() {
	AssertEqual("[key_name.ctrl]", KeyNameComboLabel("ctrl", _KNM_Show))
	AssertEqual("[key_name.shift] + [key_name.ctrl] + [key_name.tab]",
		KeyNameComboLabel(" shift + ctrl ++tab ", _KNM_Show))
	AssertEqual(t("key_name.ctrl") . " + " . t("key_name.tab"), KeyNameComboLabel("ctrl+tab"))
	_KNM_Throws(() => KeyNameComboLabel("", _KNM_Show), "ValueError", "an empty combination")
	_KNM_Throws(() => KeyNameComboLabel(" + ", _KNM_Show), "ValueError", "a combination of separators")
	AssertEqual("[key_name.alt] + [key_name.shift]", KeyNameModifiersLabel(["alt", "shift"], _KNM_Show))
	AssertEqual(t("key_name.alt"), KeyNameModifiersLabel(["alt"]))
	_KNM_Throws(() => KeyNameModifiersLabel([], _KNM_Show), "ValueError", "no modifier")
	_KNM_Throws(() => KeyNameModifiersLabel("alt", _KNM_Show), "ValueError", "a text is no set")
}
Test("key names: combinations and modifier sets are joined with + in the order given", _KNM_CombinationsJoinInOrder)

_KNM_ChordsReadTheirKey() {
	Mods := ["ctrl", "shift"], Prefix := "[key_name.ctrl] + [key_name.shift] + "
	AssertEqual(Prefix . "[key_name.enter]", KeyNameChordLabel(Mods, Map("key_name", "enter"), _KNM_Show))
	AssertEqual(Prefix . "A", KeyNameChordLabel(Mods, Map("label", "A"), _KNM_Show), "a legend is printed as is")
	AssertEqual(Prefix . "[key_name.tab]",
		KeyNameChordLabel(Mods, Map("key_name", "tab", "label", "X"), _KNM_Show), "the named key wins")
	AssertEqual(t("key_name.ctrl") . " + 1", KeyNameChordLabel(["ctrl"], Map("label", "1")))
	for Refused in [Map(), Map("label", ""), Map("label", 1), Map("id", "enter_chord")]
		_KNM_Throws(KeyNameChordLabel.Bind(Mods, Refused, _KNM_Show), "ValueError", "a key with nothing to print")
	_KNM_Throws(() => KeyNameChordLabel([], Map("label", "A"), _KNM_Show), "ValueError", "no modifier")
	_KNM_Throws(() => KeyNameChordLabel("ctrl", Map("label", "A"), _KNM_Show), "ValueError", "a text is no set")
	_KNM_Throws(() => KeyNameChordLabel(Mods, "A", _KNM_Show), "ValueError", "a text is no key")
}
Test("key names: a chord reads its modifiers then its key", _KNM_ChordsReadTheirKey)

_KNM_TemplatesAreFilled() {
	AssertEqual("Hold Ctrl now", KeyNameFill("a.key", "Ctrl", (Key) => "Hold {1} now"))
	AssertEqual("a.key", KeyNameFill("a.key", "Ctrl", (Key) => Key), "a catalogue miss shows its key")
	AssertEqual("x x", KeyNameFill("a.key", "x", (Key) => "{1} {1}"), "every slot is filled")
	_KNM_Throws(() => KeyNameFill("a.key", "Ctrl", (Key) => "no slot"), "ValueError", "a template without {1}")
	_KNM_Throws(() => KeyNameFill("a.key", "", (Key) => "{1}"), "ValueError", "an empty value")
	_KNM_Throws(() => KeyNameFill("a.key", 3, (Key) => "{1}"), "ValueError", "a value that is no text")
	AssertEqual("accessibility.no_such_template", KeyNameFill("accessibility.no_such_template", "x"))
}
Test("key names: a template takes one value and must hold its slot", _KNM_TemplatesAreFilled)

_KNM_PhysicalPositions() {
	for Vector in [["KeyA", "A"], ["KeyZ", "Z"], ["Digit0", "0"], ["Digit9", "9"], ["F1", "F1"], ["F12", "F12"],
			["Backquote", Chr(96)], ["Minus", "-"], ["Enter", "[key_name.enter]"], ["Tab", "[key_name.tab]"]]
		AssertEqual(Vector[2], KeyNamePhysicalLabel(Vector[1], _KNM_Show), Vector[1])
	AssertEqual(t("key_name.enter"), KeyNamePhysicalLabel("Enter"))
	for Refused in ["NoSuchCode", "F123", "Key1", "DigitA", "KeyAB", "xKeyA", "Digit12", "xF1"]
		_KNM_Throws(KeyNamePhysicalLabel.Bind(Refused, _KNM_Show), "ValueError", Refused)
	_KNM_Throws(() => KeyNamePhysicalLabel(65, _KNM_Show), "TypeError", "a code that is no text")
}
Test("key names: a physical position reads as its letter, digit, legend or key", _KNM_PhysicalPositions)

_KNM_NumpadPositions() {
	Translate := _KNM_Numpad("Pad {1}.")
	AssertEqual("Pad 7.", KeyNamePhysicalLabel("Numpad7", Translate), "a digit")
	Legends := KeyNamesData()["legends"]
	AssertTrue(Legends.Has("NumpadAdd"), "the sign used below has a legend")
	AssertEqual("Pad " . Legends["NumpadAdd"] . ".", KeyNamePhysicalLabel("NumpadAdd", Translate), "a legend")
	AssertEqual("Pad [key_name.enter].", KeyNamePhysicalLabel("NumpadEnter", Translate), "a named key")
	AssertEqual("key_name.numpad 7", KeyNamePhysicalLabel("Numpad7", (Key) => Key), "a catalogue miss")
	AssertEqual(StrReplace(t("key_name.numpad"), "{1}", "4"), KeyNamePhysicalLabel("Numpad4"))
	_KNM_Throws(() => KeyNamePhysicalLabel("Numpad7", _KNM_Numpad("no slot")), "ValueError", "no slot")
	_KNM_Throws(() => KeyNamePhysicalLabel("NumpadNothing", Translate), "ValueError", "no name")
	_KNM_Throws(() => KeyNamePhysicalLabel("Numpad", Translate), "ValueError", "no key at all")
}
Test("key names: a numpad position reads through the numpad template", _KNM_NumpadPositions)

; The refusal a user's log carries: which function refused, what and why.
_KNM_Refusal(Fn) {
	try Fn.Call()
	catch Error as Err
		return Err
	throw Error("accepted")
}

_KNM_RefusalsSayWhere() {
	Err := _KNM_Refusal(() => KeyNameLabel("tab", (Key) => ""))
	AssertEqual("KeyNameLabel", Err.What, "a textless key is refused by the label lookup")
	Err := _KNM_Refusal(() => KeyNameModifiersLabel([], _KNM_Show))
	AssertEqual("KeyNameModifiersLabel", Err.What)
	Err := _KNM_Refusal(() => KeyNameChordLabel([], Map("label", "A"), _KNM_Show))
	AssertEqual("KeyNameChordLabel", Err.What)
	Err := _KNM_Refusal(() => KeyNamePhysicalLabel(65, _KNM_Show))
	AssertContains(Err.Message, "physical code must be a string")
	Err := _KNM_Refusal(() => KeyNamePhysicalLabel("NumpadNothing", _KNM_Show))
	AssertEqual("NumpadNothing", Err.Extra, "the refusal names the physical code, not its suffix")
}
Test("key names: a refusal says which lookup refused which key", _KNM_RefusalsSayWhere)
