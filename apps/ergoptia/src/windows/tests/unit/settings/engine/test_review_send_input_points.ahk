; tests/unit/settings/engine/test_review_send_input_points.ahk

; ==============================================================================
; MODULE: Send Input Lone Surrogates
; DESCRIPTION:
; A high surrogate without its low half is one character of its own: it never
; hides the control character, the letter or the length that follows it, as the
; macOS, Linux and picker validators read the same value.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Lone surrogates =======
; ==================================
; ==================================

_RSP_Refused() {
	for High in [Chr(0xD800), Chr(0xD83D), Chr(0xDBFF)] {
		for Control in ["`n", "`t", Chr(0x7F), Chr(0x85)]
			AssertEqual("", SendKeysParseText("a" . High . Control), "a control character is refused after any other")
		AssertEqual("", SendKeysParseKey(High . "a"), "two characters are no key")
		AssertEqual("", SendKeysParseShortcut("ctrl+" . High . "a"), "nor the key of a shortcut")
	}
}
Test("send input: a lone high surrogate hides nothing behind it", _RSP_Refused)

_RSP_Counted() {
	High := Chr(0xD83D), Emoji := Chr(0x1F600)
	for Row in [[High . "ab", false], [High . "a", true], [High . High . High, false], [High . Emoji . "a", false],
			[High . Emoji, true], [Emoji . Emoji, true], [Emoji . Emoji . "a", false],
			[Chr(0xFFFF) . "ab", false], [Chr(0xD83D) . Chr(0xE000) . "a", false]]
		AssertEqual(Row[2], SendKeysParseText(Row[1]) is Map, "length of case " . A_Index)
}
Test("send input: the text limit counts a lone surrogate and its neighbor apart",
	_SIP_WithVocabulary.Bind(_SIP_SMALL, _RSP_Counted))

_RSP_Accepted() {
	for Point in [0x10000, 0x1F600, 0x10FFFF] {
		AssertEqual(Chr(Point), SendKeysParseKey(Chr(Point))["char"], "a pair is one key")
		AssertEqual("ctrl+" . Chr(Point), SendKeysParseShortcut("ctrl+" . Chr(Point))["canonical"])
	}
}
Test("send input: a surrogate pair stays one character", _RSP_Accepted)

; The settings file cannot bring half a pair: its escape is no TOML character.
_RSP_FromTheFile() {
	Read(Text) => ConfigTomlDecodeSnapshot('[action_parameters]`n"tap__send_text" = "' . Text . '"`n').Cache["action_parameters"]["tap__send_text"]
	for Half in ["\uD83D", "\uDE00", "\uD83D\n", "\uD83D\uDE00", "\U0000D83D"] {
		Given := Half
		AssertContains(_SIP_Words(() => Read(Given)), "unsupported Unicode scalar", Given)
	}
	AssertEqual(Chr(0x1F600), SendKeysParseText(Read("\U0001F600"))["text"], "the whole character is read and typed")
}
Test("send input: the settings file refuses the escape of half a pair", _RSP_FromTheFile)
