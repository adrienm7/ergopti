; packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_long_text.ahk

; ==============================================================================
; MODULE: Long Quoted Text In A Layer File
; DESCRIPTION:
; A quoted name or value of thousands of characters is still one name or value.
; The regular expression engine once ran out of stack on it and raised its own
; error, which lost every layer of the file; the reader answers for the line
; and keeps the others.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk

; The message a text is refused with, "" when it is read.
_LLT_Refusal(Text) {
	try _KL_ParseToml(Text)
	catch Error as Err
		return Err.Message
	return ""
}

_LLT_LongTextIsRead() {
	for Length in [3000, 10000, 100000] {
		Long := StrReplace(Format("{:0" . Length . "}", 0), "0", "x")
		; An escape among the letters takes the other branch of the reader.
		Escaped := Long . "\t" . Long
		Table := _KL_ParseToml('a = "' . Long . '" # note`n"' . Long . '" = 1`nb = "' . Escaped . '"`nc = 2')
		AssertTrue(Table["a"] == Long, Length . " characters: the value")
		AssertEqual(1, Table[Long], Length . " characters: the name")
		AssertTrue(Table["b"] == Long . "`t" . Long, Length . " characters: the escape")
		AssertEqual(2, Table["c"], Length . " characters: the line after them")
		AssertEqual("line 1: unsupported value (a layer file holds strings, integers, floats and booleans)",
			_LLT_Refusal('a = "' . Long), Length . " characters: a quote never closed")
		AssertEqual("line 1: an integer has at most 15 digits", _LLT_Refusal("a = " . StrReplace(Long, "x", "1")),
			Length . " digits")
		AssertEqual("line 1: malformed table header", _LLT_Refusal("[a" . StrReplace(Long, "x", ".a") . ".]"),
			Length . " tables")
	}
}
Test("layer file: a quoted text of any length is read, and the lines after it too", _LLT_LongTextIsRead)

_LLT_LongActionKeepsTheOtherKeys() {
	Text := '[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = "@"`nKeyB = "maximize"'
	Expected := TestLayerAnswer(KeymapLayers_Load("windows", TestLayerContext(), StrReplace(Text, "@", "xxx")))
	AssertContains(Expected, "KeyB", "prerequisite: an action nobody knows leaves the other keys")
	Long := StrReplace(Format("{:010000}", 0), "0", "x")
	Answer := TestLayerAnswer(KeymapLayers_Load("windows", TestLayerContext(), StrReplace(Text, "@", Long)))
	AssertTrue(Answer == StrReplace(Expected, "xxx", Long), "a long action is answered as a short one: " . SubStr(Answer, 1, 300))
}
Test("layer file: a very long action nobody knows costs its own key only", _LLT_LongActionKeepsTheOtherKeys)
