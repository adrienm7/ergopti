; tests/unit/settings/engine/test_send_input_nothing.ahk

; ==============================================================================
; MODULE: Send Input Empty Answers
; DESCRIPTION:
; What is no text, no known name or no output at all gives an empty answer to
; the menus and the engine, never an error.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Empty answers =======
; ================================
; ================================

_SIN_NoText() {
	for Value in [{}, [], Map(), 5, 0.5]
		for Kind in ["text", "key", "shortcut"]
			AssertEqual("", SendKeysParse(Kind, Value), Kind . " of a " . Type(Value))
}
Test("send input: a value that is no text is no parameter", _SIN_NoText)

_SIN_UnknownName() {
	for List in ["keys", "modifiers"]
		AssertEqual("", _SendKeysFindEntry(SendKeysVocabulary()[List], "nothing"), List)
	AssertEqual("", _SendKeysFindEntry([], "enter"), "no name without a list")
}
Test("send vocabulary: an unknown name has no entry", _SIN_UnknownName)

; A hotstring may only erase its trigger.
_SIN_EmptyOutput() {
	Parsed := SendKeysParseOutput("")
	AssertEqual(0, Parsed["tokens"].Length)
	AssertEqual("", Parsed["text"])
	AssertFalse(Parsed["has_keys"])
	AssertEqual("", SendKeysOutputPayload(Parsed))
}
Test("hotstring output: an empty output sends nothing", _SIN_EmptyOutput)

; The list of modifiers emptied while the key is read leaves the key alone.
_SIN_ModifiersLost() {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Modifiers := SendKeysVocabulary()["modifiers"]
	Empty(Self, Args*) {
		Modifiers.Length := 0
		return Native(Self, Args*)
	}
	SendKeysParseKey.DefineProp("Call", { Call: Empty })
	try Parsed := SendKeysParseShortcut("ctrl+a")
	finally SendKeysParseKey.DeleteProp("Call")
	AssertEqual("a", Parsed["canonical"])
	AssertEqual("a", Parsed["char"])
	AssertEqual(0, Parsed["mods"].Length)
}
; The damaged vocabulary is a private one, dropped with the test.
Test("send input: a shortcut whose modifiers are gone names its key", _SIP_WithVocabulary.Bind(
	'{"modifiers":[{"id":"ctrl","aliases":[],"ahk":"Ctrl"}],"keys":[],"text_max_code_points":9}',
	_SIN_ModifiersLost))
