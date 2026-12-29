; tests/unit/settings/engine/test_send_input_parameter.ahk

; ==============================================================================
; MODULE: Send Input Parameter Tests
; DESCRIPTION:
; The boundaries of the send_text, send_key and send_shortcut grammar and of the
; hotstring output grammar, beyond the shared corpora: the exact code point
; limits, the refused groups, the Send string and a broken vocabulary file.
;
; FEATURES & RATIONALE:
; 1. A broken vocabulary is read from a private shared folder; the loaded one is
;    restored afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk





; ====================================
; ====================================
; ======= 1/ Vocabulary ==============
; ====================================
; ====================================

; Runs Callback with the vocabulary unloaded and read from a private folder;
; Json "" writes no file.
_SIP_WithVocabulary(Json, Callback) {
	global _SharedDir, _SEND_INPUT_VOCABULARY, _SEND_INPUT_VOCABULARY_JSON
	Saved := [_SharedDir, _SEND_INPUT_VOCABULARY, _SEND_INPUT_VOCABULARY_JSON]
	Root := TestLongTemp() . "\ergopti_sip_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 9999)
	try {
		DirCreate(Root . "\shortcuts\data\actions")
		if Json != ""
			FileAppend(Json, Root . "\shortcuts\data\actions\send_keys.json", "UTF-8-RAW")
		_SharedDir := Root
		_SEND_INPUT_VOCABULARY := ""
		_SEND_INPUT_VOCABULARY_JSON := ""
		Callback.Call()
	} finally {
		_SharedDir := Saved[1]
		_SEND_INPUT_VOCABULARY := Saved[2]
		_SEND_INPUT_VOCABULARY_JSON := Saved[3]
		try DirDelete(Root, true)
	}
}

_SIP_Refused() {
	global _SEND_INPUT_VOCABULARY
	AssertThrows(() => SendKeysVocabulary())
	AssertEqual("", _SEND_INPUT_VOCABULARY, "a refused file is never kept")
}
for _SIP_Name, _SIP_Json in Map("missing", "", "not an object", "[1]",
		"without modifiers", '{"keys":[],"text_max_code_points":5}',
		"with scalar modifiers", '{"modifiers":1,"keys":[],"text_max_code_points":5}',
		"without keys", '{"modifiers":[],"text_max_code_points":5}',
		"with scalar keys", '{"modifiers":[],"keys":1,"text_max_code_points":5}',
		"without a limit", '{"modifiers":[],"keys":[]}',
		"with a text limit", '{"modifiers":[],"keys":[],"text_max_code_points":"5"}')
	Test("send vocabulary: a file " . _SIP_Name . " is refused",
		_SIP_WithVocabulary.Bind(_SIP_Json, _SIP_Refused))

; A binding without a value is refused before the file is needed.
_SIP_EmptyKeyNeedsNoFile() {
	for Value in ["", "  "]
		AssertEqual("", SendKeysParseKey(Value), "refused: '" . Value . "'")
}
Test("send input: an empty key is refused even without its vocabulary",
	_SIP_WithVocabulary.Bind("", _SIP_EmptyKeyNeedsNoFile))

global _SIP_SMALL := '{"modifiers":[],"keys":[],"text_max_code_points":2}'

_SIP_Loads() {
	global _SIP_SMALL
	AssertEqual(2, SendKeysVocabulary()["text_max_code_points"])
	AssertEqual(_SIP_SMALL, SendKeysVocabularyJson(), "the page receives the file text")
	AssertEqual("", SendKeysDescribeKeys())
	AssertTrue(SendKeysParseText("ab") is Map, "the limit is the file's")
	AssertEqual("", SendKeysParseText("abc"))
	AssertThrows(() => SendKeysParseOutput("x"), "a vocabulary without a repeat limit is refused")
}
Test("send vocabulary: a well-formed file is loaded with its own limit",
	_SIP_WithVocabulary.Bind(_SIP_SMALL, _SIP_Loads))

_SIP_Describe() {
	AssertEqual("enter, tab, escape, backspace, delete, insert, space, up, down, left, right, "
		. "home, end, page_up, page_down, f1…f20", SendKeysDescribeKeys())
}
Test("send vocabulary: the prompt names every key once and the function keys as a run", _SIP_Describe)





; ====================================
; ====================================
; ======= 2/ Characters ==============
; ====================================
; ====================================

_SIP_Characters() {
	AssertEqual("@az[É` az", _SendKeysAsciiLower("@AZ[É` az"), "only A to Z are lowered")
	for Code in [0, 0x1F, 0x7F, 0x9F]
		AssertTrue(_SendKeysIsControl(Chr(Code ? Code : 1)), "control " . Code)
	for Code in [0x20, 0x7E, 0xA0]
		AssertFalse(_SendKeysIsControl(Chr(Code)), "printable " . Code)
	High := Chr(0xD800), Low := Chr(0xDC00)
	AssertEqual(2, _SendKeysCodePoints(Chr(0x10000) . "a").Length)
	AssertEqual(Chr(0x10000), _SendKeysCodePoints(Chr(0x10000) . "a")[1])
	AssertEqual(1, _SendKeysCodePoints(Chr(0x10FFFF)).Length, "the last high surrogate joins")
	AssertEqual(2, _SendKeysCodePoints(Chr(0xD7FF) . "a").Length, "the unit before the range does not")
	AssertEqual(2, _SendKeysCodePoints(Low . "a").Length, "a low surrogate does not")
	AssertEqual(2, _SendKeysCodePoints("a" . High).Length, "a trailing high surrogate stays alone")
}
Test("send input: ASCII lowering, controls and surrogate pairs keep their exact bounds", _SIP_Characters)

_SIP_TextLimits() {
	Full := ""
	loop 500
		Full .= "é"
	AssertEqual(Full, SendKeysParseText(Full)["canonical"])
	AssertEqual(Full, SendKeysParseText(Full)["text"])
	AssertEqual("", SendKeysParseText(Full . "é"), "one over the limit")
	AssertEqual("", SendKeysParseText(""))
	AssertEqual("", SendKeysParseText("a`tb"))
	AssertEqual("", SendKeysParseText(5))
	AssertEqual("", SendKeysParseKey(5))
	AssertEqual("", SendKeysParseShortcut(5))
}
Test("send input: text is limited to 500 code points without controls", _SIP_TextLimits)

_SIP_Keys() {
	AssertEqual("A", SendKeysParseKey(" `t`r`n`v`fA`f`v")["char"], "a lone capital keeps its case")
	AssertEqual("a", SendKeysParseKey("A", true)["canonical"])
	AssertEqual("page_up", SendKeysParseKey("PgUp")["named"])
	AssertEqual("", SendKeysParseKey("ab"))
	AssertEqual("", SendKeysParseKey(" `t "))
	AssertEqual("", SendKeysParseKey(Chr(1)))
}
Test("send input: a key is one character or a named key", _SIP_Keys)

_SIP_Shortcuts() {
	Parsed := SendKeysParseShortcut("  Shift + CONTROL + A ")
	AssertEqual("ctrl+shift+a", Parsed["canonical"], "modifiers take the vocabulary order")
	AssertEqual(2, Parsed["mods"].Length)
	AssertEqual("ctrl", Parsed["mods"][1])
	AssertEqual("shift", Parsed["mods"][2])
	AssertEqual("a", Parsed["char"])
	Plus := SendKeysParseShortcut("ctrl++")
	AssertEqual("+", Plus["char"])
	AssertEqual("ctrl++", Plus["canonical"])
	AssertEqual("super+enter", SendKeysParseShortcut("win+return")["canonical"])
	for Value in ["", "  ", "a", "+", "++", "ctrl+", "ctrl+ab", "foo+a", "ctrl+control+a", "a+ctrl"]
		AssertEqual("", SendKeysParseShortcut(Value), "refused: '" . Value . "'")
}
Test("send input: a shortcut needs distinct known modifiers and one key", _SIP_Shortcuts)

_SIP_Kinds() {
	AssertEqual("Ab", SendKeysParse("text", "Ab")["text"])
	AssertEqual("A", SendKeysParse("key", "A")["char"])
	AssertEqual("ctrl+a", SendKeysParse("shortcut", "ctrl+A")["canonical"])
	AssertThrows(() => SendKeysParse("macro", "a"))
	AssertThrows(() => SendKeysEmit("text", ""))
	AssertThrows(() => SendKeysEmit("macro", Map("char", "a", "mods", [])))
}
Test("send input: an unknown kind or an unparsed value is refused", _SIP_Kinds)

_SIP_AhkNames() {
	AssertEqual("U+1F44B", _SendKeysAhkKey(Map("char", Chr(0x1F44B))))
	AssertEqual("é", _SendKeysAhkKey(Map("char", "é")))
	AssertEqual("ab", _SendKeysAhkKey(Map("char", "ab")), "two plain units are not a pair")
	AssertEqual("PgDn", _SendKeysAhkKey(Map("named", "page_down")))
}
Test("send input: a parsed key is named as AutoHotkey reads it", _SIP_AhkNames)





; ====================================
; ====================================
; ======= 3/ Hotstring output ========
; ====================================
; ====================================

; Renders tokens as [text] and <key*count>.
_SIP_Shape(Value) {
	Out := ""
	for Token in SendKeysParseOutput(Value)["tokens"]
		Out .= Token["kind"] == "key" ? "<" . Token["id"] . "*" . Token["count"] . ">"
			: "[" . Token["value"] . "]"
	return Out
}

_SIP_CodePointGroups() {
	for Hex in ["20", "7E", "A0", "D7FF", "E000", "10FFFF", "000041"]
		AssertEqual("[a" . Chr(Integer("0x" . Hex)) . "b]", _SIP_Shape("a{u+" . Hex . "}b"), Hex)
	for Hex in ["1F", "7F", "9F", "D800", "DFFF", "110000", "0000041"]
		AssertEqual("[a{U+" . Hex . "}b]", _SIP_Shape("a{U+" . Hex . "}b"), "kept as text: " . Hex)
}
Test("hotstring output: a code point group is typed only within its exact ranges", _SIP_CodePointGroups)

_SIP_KeyGroups() {
	AssertEqual("<tab*100>", _SIP_Shape("{tab 100}"))
	AssertEqual("<tab*1>", _SIP_Shape("{TAB}"))
	for Group in ["{tab 101}", "{tab 0}", "{tab 4294967297}", "{tab 0000000001}", "{nothing}", "{tab",
			"{}", "{tab  2}"]
		AssertEqual("[" . Group . "]", _SIP_Shape(Group), Group)
	AssertEqual("[{x]<tab*1>", _SIP_Shape("{x{tab}"), "a stray brace does not hide the next token")
	AssertEqual("[a{b}c]", _SIP_Shape("a{{}b{}}c"))
	AssertEqual("[a]<enter*1>[b]<enter*1><tab*1>", _SIP_Shape("a`r`nb`r`n`t"))
	AssertEqual("<enter*1><enter*1>", _SIP_Shape("`n`r"))
	Parsed := SendKeysParseOutput("a{left 2}b")
	AssertEqual("ab", Parsed["text"])
	AssertEqual(true, Parsed["has_keys"])
	AssertEqual(false, SendKeysParseOutput("ab")["has_keys"])
	AssertThrows(() => SendKeysParseOutput(1))
}
Test("hotstring output: key groups, line ends and literal braces become the right tokens", _SIP_KeyGroups)

_SIP_Payload() {
	AssertEqual("a{+}{Tab 2}{Enter}{{}{Left}",
		SendKeysOutputPayload(SendKeysParseOutput("a+{tab 2}{enter}{{}{left}")))
}
Test("hotstring output: the Send string escapes text and names keys with their count", _SIP_Payload)

_SIP_Words(Callback) {
	try Callback.Call()
	catch Error as Err
		return Err.Message
	return ""
}

_SIP_MissingWords() {
	AssertContains(_SIP_Words(() => SendKeysVocabulary()), "vocabulary is missing")
}
Test("send vocabulary: a missing file is named as missing", _SIP_WithVocabulary.Bind("", _SIP_MissingWords))

_SIP_RefusalWords() {
	AssertContains(_SIP_Words(() => SendKeysParseOutput(5)), "must be a string")
	AssertContains(_SIP_Words(() => SendKeysParse("macro", "a")), "kind 'macro'")
	AssertContains(_SIP_Words(() => SendKeysEmit("text", "")), "parsed value")
}
Test("send input: each refusal says what it wanted", _SIP_RefusalWords)
