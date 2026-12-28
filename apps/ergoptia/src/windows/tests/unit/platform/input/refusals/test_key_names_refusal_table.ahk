; tests/unit/platform/input/refusals/test_key_names_refusal_table.ahk

; ==============================================================================
; MODULE: Key Names Refusal Table
; DESCRIPTION:
; Every refusal of platform/input/key_names.ahk, as a log line shows it: the
; error type, the sentence that says what was wrong, the function that refused
; and the value it refused. A row that fell back to an id would hide which
; spelling or template was broken, so each refusal is pinned whole.
; ==============================================================================

#Requires AutoHotkey v2.0

; A translation that shows which key was read.
_KNR_Show(Key) => "[" . Key . "]"

; A translation whose numpad template is the given text.
_KNR_Numpad(Template) => (Key) => Key == "key_name.numpad" ? Template : "[" . Key . "]"

; Runs one lookup that must refuse and compares its error with the expected one.
_KNR_Expect(Row) {
	Fn := Row[1], Kind := Row[2], Message := Row[3], What := Row[4], Extra := Row[5]
	try Fn.Call()
	catch Error as Err {
		AssertEqual(Kind, Type(Err), What . " type: " . Message)
		AssertEqual(Message, Err.Message, What . " message")
		AssertEqual(What, Err.What, "the refusal names " . What . ": " . Message)
		AssertEqual(Extra, Err.Extra, What . " names what it refused: " . Message)
		return
	}
	throw Error("accepted: " . Message)
}

_KNR_EveryRefusalIsNamed() {
	Mods := ["ctrl"]
	for Row in [
		[() => KeyNameI18n("no_such_key"), "ValueError", "The key name table has no such key.", "KeyNameI18n",
			"no_such_key"],
		[() => KeyNameLabel("tab", (Key) => ""), "ValueError", "A key name has no text.", "KeyNameLabel",
			"key_name.tab"],
		[() => KeyNameComboLabel(" + ", _KNR_Show), "ValueError", "An empty key combination has no name.",
			"KeyNameComboLabel", " + "],
		[() => KeyNameChordLabel([], Map("label", "A"), _KNR_Show), "ValueError",
			"A modifier set must not be empty.", "KeyNameChordLabel", ""],
		[() => KeyNameChordLabel(Mods, "A", _KNR_Show), "ValueError", "A chord needs its key.",
			"KeyNameChordLabel", ""],
		[() => KeyNameChordLabel(Mods, Map("id", "enter_chord"), _KNR_Show), "ValueError",
			"A chord key has neither key_name nor label.", "KeyNameChordLabel", "enter_chord"],
		[() => KeyNameChordLabel(Mods, Map("label", ""), _KNR_Show), "ValueError",
			"A chord key has neither key_name nor label.", "KeyNameChordLabel", ""],
		[() => KeyNameModifiersLabel([], _KNR_Show), "ValueError", "A modifier set must not be empty.",
			"KeyNameModifiersLabel", ""],
		[() => KeyNameFill("a.key", "", (Key) => "{1}"), "ValueError", "A key name template needs a value.",
			"KeyNameFill", "a.key"],
		[() => KeyNameFill("a.key", "Ctrl", (Key) => "no slot"), "ValueError",
			"A key name template does not hold {1}.", "KeyNameFill", "a.key"],
		[() => KeyNamePhysicalLabel(65, _KNR_Show), "TypeError", "A physical code must be a string.",
			"KeyNamePhysicalLabel", ""],
		[() => KeyNamePhysicalLabel("NumpadNothing", _KNR_Numpad("Pad {1}")), "ValueError",
			"The key name table has no name for this physical key.", "KeyNamePhysicalLabel", "NumpadNothing"],
		[() => KeyNamePhysicalLabel("Numpad7", _KNR_Numpad("no slot")), "ValueError",
			"A key name template does not hold {1}.", "KeyNamePhysicalLabel", "key_name.numpad"],
		[() => KeyNamePhysicalLabel("NoSuchCode", _KNR_Show), "ValueError",
			"The key name table has no name for this physical key.", "KeyNamePhysicalLabel", "NoSuchCode"]
	]
		_KNR_Expect(Row)
}
Test("key names: each refusal names its type, its reason, its function and what it refused (key-names-refusals)",
	_KNR_EveryRefusalIsNamed)

; A spelling that is no text names no key: the lowercasing of an object would
; throw instead of answering that no key has that name.
_KNR_OnlyTextNamesAKey() {
	for Spelling in [Map("tab", 1), ["tab"], {tab: 1}]
		AssertEqual("", KeyNameCanonical(Spelling), "a " . Type(Spelling) . " names no key")
}
Test("key names: a spelling that is no text names no key (key-names-refusals)", _KNR_OnlyTextNamesAKey)
