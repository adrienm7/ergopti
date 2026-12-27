; tests/unit/settings/engine/test_send_input_emission.ahk

; ==============================================================================
; MODULE: Send Input Emission and Refusals
; DESCRIPTION:
; What each kind of parameter hands to the text and key senders, how large a
; repeat count may be, and the sentence of every refusal.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Emission =======
; ===========================
; ===========================

; The calls the two senders receive for one parsed value, with their answer.
_SIE_Emitted(Kind, Value, Answer) {
	Calls := "", Seams := _TXM_Seams()
	Text(Args*) {
		Calls .= "text " . Args[1] . " " . Args[2] . Args[3]
		return Answer
	}
	Press(Key, Modifiers) {
		Calls .= "key " . Key
		for Name in Modifiers
			Calls .= " +" . Name
		return Answer
	}
	Seams.Stub(SendFinalResult, Text)
	Seams.Stub(TextPressKey, Press)
	try Accepted := SendKeysEmit(Kind, SendKeysParse(Kind, Value))
	finally Seams.Restore()
	AssertEqual(Answer, Accepted, "the sender's own answer is returned for " . Value)
	return Calls
}

_SIE_Emission() {
	for Row in [["text", "A{b}", "text A{b} 11"], ["key", "enter", "key Enter"], ["key", "É", "key É"],
			["shortcut", "ctrl+primary+a", "key a +Ctrl"], ["shortcut", "ctrl++", "key + +Ctrl"],
			["shortcut", "shift+alt+ctrl+PgUp", "key PgUp +Ctrl +Alt +Shift"]]
		for Answer in [true, false]
			AssertEqual(Row[3], _SIE_Emitted(Row[1], Row[2], Answer), Row[2])
}
Test("send input: each kind reaches its own sender with its modifiers once", _SIE_Emission)





; =========================
; =========================
; ======= 2/ Bounds =======
; =========================
; =========================

_SIE_Vocabulary(Repeat := "") => '{"modifiers":[],"keys":[{"id":"tab","aliases":[],"ahk":"Tab"}],'
	. '"text_max_code_points":9' . (Repeat == "" ? "" : ',"output_key_max_repeat":' . Repeat) . '}'

; A count of nine digits is a number; a longer one stays text, never wrapped.
_SIE_LongCounts() {
	AssertEqual("<tab*999999999>", _SIP_Shape("{tab 999999999}"))
	for Group in ["{tab 1000000000}", "{tab 18446744073709551617}"]
		AssertEqual("[" . Group . "]", _SIP_Shape(Group))
}
Test("hotstring output: a count longer than nine digits stays text",
	_SIP_WithVocabulary.Bind(_SIE_Vocabulary("99999999999"), _SIE_LongCounts))

_SIE_LoadedOnce() {
	Seams := _TXM_Seams()
	First := SendKeysVocabulary()
	Seams.Stub(FSRead, (*) => false)
	try AssertTrue(SendKeysVocabulary() == First, "the loaded vocabulary is kept")
	finally Seams.Restore()
}
Test("send vocabulary: the file is read once",
	_SIP_WithVocabulary.Bind(_SIE_Vocabulary(5), _SIE_LoadedOnce))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_SIE_Unreadable() {
	Seams := _TXM_Seams()
	Seams.Stub(FSRead, (*) => false)
	try Words := _SIP_Words(() => SendKeysVocabulary())
	finally Seams.Restore()
	AssertContains(Words, "could not be read: ")
	AssertContains(Words, "\send_keys.json")
}
Test("send vocabulary: an unreadable file is named as such",
	_SIP_WithVocabulary.Bind(_SIE_Vocabulary(5), _SIE_Unreadable))

_SIE_Malformed() {
	Words := _SIP_Words(() => SendKeysVocabulary())
	AssertContains(Words, "is malformed: ")
	AssertContains(Words, "\send_keys.json")
}
Test("send vocabulary: a malformed file is named as such", _SIP_WithVocabulary.Bind("{}", _SIE_Malformed))

_SIE_NoRepeat() {
	AssertContains(_SIP_Words(() => SendKeysParseOutput("x")), "no output_key_max_repeat")
}
Test("send vocabulary: a file without a repeat bound says so",
	_SIP_WithVocabulary.Bind(_SIE_Vocabulary(), _SIE_NoRepeat))

_SIE_UnknownKind() {
	AssertContains(_SIP_Words(() => SendKeysEmit("macro", Map("char", "a", "mods", []))),
		"No send-input parameter kind 'macro'.")
	AssertContains(_SIP_Words(() => SendKeysParse("macro", "a")), "No send-input parameter kind 'macro'.")
}
Test("send input: an unknown kind is named", _SIE_UnknownKind)
