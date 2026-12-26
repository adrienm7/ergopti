; apps/ergoptia/src/windows/tests/unit/ai/actions/test_translate_language_boundaries.ahk

; ==============================================================================
; MODULE: Translation Language Boundaries (Windows)
; DESCRIPTION:
; The edges of ai/engine/prediction/translate.ahk: the language text a binding
; may hold, byte for byte and code unit for code unit, the names read from the
; locale files, the answer's tag, and each field translate.json must hold.
;
; ROOT CAUSE ENCODED:
; The language goes into a prompt: a template brace, a control character or half
; a surrogate pair there breaks the request, and a locale record read without a
; check would name the language "" and translate into nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The Language Text =======
; ====================================
; ====================================

; A lone half of a surrogate pair is Chr(0xD800..0xDFFF).
_LTLB_Surrogates() {
	High := Chr(0xD83D)
	Low := Chr(0xDE00)
	for Row in [
		[High . Low, true, "a whole pair"],
		[Chr(0xD800) . Chr(0xDC00), true, "the first pair"],
		[Chr(0xDBFF) . Chr(0xDFFF), true, "the last pair"],
		["a" . High . Low . "b", true, "a pair between letters"],
		[High . Low . High . Low, true, "two pairs"],
		[Chr(0xD7FF), true, "the unit before the surrogates"],
		[Chr(0xE000), true, "the unit after them"],
		[High, false, "a high half alone"],
		["a" . High, false, "a high half at the end"],
		[Chr(0xD800), false, "the first high half"],
		[Chr(0xDBFF), false, "the last high half"],
		[High . "a", false, "a high half before a letter"],
		[High . High, false, "two high halves"],
		[High . Chr(0xDBFF), false, "a high half before the last high half"],
		[High . Chr(0xE000), false, "a high half before the unit after the surrogates"],
		[Low, false, "a low half alone"],
		[Chr(0xDC00), false, "the first low half"],
		[Chr(0xDFFF), false, "the last low half"],
		["a" . Low, false, "a low half after a letter"],
		[High . Low . Low, false, "a low half after a pair"],
		[High . Low . "a" . High, false, "a high half after a pair and a letter"],
	]
		AssertEqual(Row[2], LLM_Translate_IsLanguageText(Row[1]), Row[3])
}
Test("LLM translate: half a surrogate pair is no language text", _LTLB_Surrogates)

_LTLB_Characters() {
	for Text in ["ui", "a", "Old English", "a" . Chr(0x00A0) . "b", "a~", "zh-Hant (Taiwan)"]
		AssertEqual(true, LLM_Translate_IsLanguageText(Text), "<" . Text . "> is admitted")
	for Text in ["", " ", " a", "a ", "`ta", "a`t", "a`r", "a`n", "a`v", "a`f", "a|b", "a{b", "a}b"]
		AssertEqual(false, LLM_Translate_IsLanguageText(Text), "case " . A_Index . " is refused")
	for Code in [0x01, 0x1F, 0x7F, 0x80, 0x9F]
		AssertEqual(false, LLM_Translate_IsLanguageText("a" . Chr(Code) . "b"),
			"the control character " . Code . " is refused")
	AssertEqual(false, LLM_Translate_IsLanguageText(12), "a number is refused")
	AssertEqual(false, LLM_Translate_IsLanguageText(Map()), "an object is refused")
}
Test("LLM translate: a language is trimmed text without separators or controls", _LTLB_Characters)

; The bound counts the UTF-8 bytes the request carries, not the characters.
_LTLB_ByteBound() {
	Config := Map("max_language_bytes", 3)
	Accent := Chr(0x00E9)
	for Row in [["abc", "abc"], ["abcd", ""], [Accent . "a", Accent . "a"], [Accent . Accent, ""],
			[Chr(0x65E5), Chr(0x65E5)], ["a|", ""], [5, ""]]
		AssertEqual(Row[2], LLM_Translate_Parse(Row[1], Config, Map()), "case " . A_Index)
	AssertEqual(true, LLM_Translate_IsValid("ja"), "a value within the shipped bound")
	AssertEqual(false, LLM_Translate_IsValid("a|b"), "a value outside the syntax")
}
Test("LLM translate: the language is bounded in bytes", _LTLB_ByteBound)





; =================================
; =================================
; ======= 2/ Locale Records =======
; =================================
; =================================

_LTLB_Names() {
	return Map("locales", Map(
		"aa", Map("name", "Afar", "flag", "A"),
		"bb", Map("name", "Bashkir", "flag", "B"),
		"cc", Map("flag", "C"),
		"dd", Map("name", 12, "flag", "D"),
		"ee", "Eesti"))
}

_LTLB_LanguageNames() {
	Names := _LTLB_Names()
	AssertEqual("Afar", LLM_Translate_LanguageName("aa", Names), "a shipped locale")
	for Row in [
		["zz", Names, "an unknown code"],
		[12, Names, "a code that is no text"],
		["cc", Names, "a record without a name"],
		["dd", Names, "a name that is no text"],
		["ee", Names, "a record that is no record"],
		["aa", "names", "names that were not decoded"],
		["aa", Map(), "names without locales"],
		["aa", Map("locales", ["aa"]), "locales that are a list"],
	]
		AssertEqual("", LLM_Translate_LanguageName(Row[1], Row[2]), Row[3])
}
Test("LLM translate: a locale without a usable name has none", _LTLB_LanguageNames)

_LTLB_Resolution() {
	Config := Map("ui_value", "ui", "max_language_bytes", 20)
	Names := _LTLB_Names()
	for Row in [
		["ui", "bb", "bb", "Bashkir", "the interface language"],
		["aa", "bb", "aa", "Afar", "a fixed locale"],
		["Klingon", "bb", "Klingon", "Klingon", "a free name"],
		["ui", "zz", "zz", "", "an interface language without a name"],
	] {
		AssertEqual(Row[3], LLM_Translate_TargetLocale(Row[1], Config, Row[2]), Row[5] . ": locale")
		AssertEqual(Row[4], LLM_Translate_ResolveLanguage(Row[1], Config, Names, Row[2]), Row[5] . ": language")
	}
	AssertEqual("", LLM_Translate_ResolveLanguage("a|b", Config, Names, "bb"), "a value outside the syntax")
}
Test("LLM translate: the target is the interface language, a locale or a free name", _LTLB_Resolution)

_LTLB_Choices() {
	Choices := LLM_Translate_Choices(_LTLB_Names(), Map("order", ["bb", "aa"]), Map("ui_value", "auto"), "Interface")
	AssertEqual(3, Choices.Length, "the interface language and the ordered locales")
	for Index, Row in [["auto", "Interface"], ["bb", "B Bashkir"], ["aa", "A Afar"]] {
		AssertEqual(Row[1], Choices[Index]["value"], "choice " . Index . ": value")
		AssertEqual(Row[2], Choices[Index]["label"], "choice " . Index . ": label")
	}
	Rows := StrSplit(LLM_Translate_ChoicesText(), "`n")
	AssertEqual(22, Rows.Length, "one line for the interface language and each of the 21 locales")
	AssertEqual("ui — " . LLM_Translate_ShippedChoices()[1]["label"], Rows[1], "a line is a value and its label")
	for Row in Rows
		AssertTrue(RegExMatch(Row, "^\S+ — \S"), "line " . A_Index . " is whole")
}
Test("LLM translate: the choices are listed in the given order, one per line", _LTLB_Choices)

_LTLB_PredictionProfile() {
	Profile := LLM_Translate_PredictionProfile("Klingon")
	AssertEqual("translate", Profile["id"], "id")
	AssertEqual("Klingon", Profile["label"], "label")
	AssertEqual(false, Profile["batch"], "one answer per request")
	AssertContains(Profile["system_single"], "Translate TAIL into Klingon.", "the prompt names the language")
	AssertFalse(InStr(Profile["system_single"], "{language}"), "no placeholder is left")
	AssertEqual(0, LLM_Translate_PredictionProfile("a|b"), "a value outside the syntax gives no profile")
}
Test("LLM translate: the contextual profile names its language", _LTLB_PredictionProfile)





; =============================
; =============================
; ======= 3/ The Answer =======
; =============================
; =============================

_LTLB_Extract() {
	Config := Map("tag", "OUT:")
	for Row in [
		["OUT: a", "a", "the tag in first position"],
		["xOUT: a", "a", "in second position"],
		["note out: a", "a", "in another case"],
		["OUT: a OUT: b", "a OUT: b", "the first tag opens the answer"],
		["**OUT:** a", "a", "a bold tag"],
		["x **OUT:** a", "a", "a bold tag further on"],
		["*OUT:** a", "** a", "one mark before the tag is no bold tag"],
		["x*OUT:** a", "** a", "nor is one after a letter"],
		["OUT:** a", "** a", "nor is a mark after it alone"],
		["**OUT: a**", "a**", "a tag bold with its text keeps the text"],
		["OUT:`v`f`r`n`t a b `t`n", "a b", "whitespace around the text"],
		["OUT:`na`n`nb", "a`n`nb", "the line breaks inside it stay"],
		["OUT:", "", "nothing after the tag"],
		["OUT a", "", "no tag"],
	]
		AssertEqual(Row[2], LLM_Translate_Extract(Config, Row[1]), Row[3])
	AssertEqual("", LLM_Translate_Extract(Config, Map()), "an answer that is no text")
	AssertEqual("a", LLM_Translate_SystemPrompt(Map("prompt", "{language}"), "a"), "the prompt takes the name")
	AssertEqual("P:b", LLM_Translate_UserText(Map("user_prefix", "P:"), "b"), "the user turn takes the text")
}
Test("LLM translate: the text after the tag is the translation, whole", _LTLB_Extract)





; ====================================
; ====================================
; ======= 4/ The Configuration =======
; ====================================
; ====================================

_LTLB_Config() {
	return Map("ui_value", "ui", "tag", "OUT:", "user_prefix", "P:", "prompt", "p", "prediction_prompt", "q",
		"max_language_bytes", 1, "max_tokens", 1)
}

; @returns {String} The message a candidate is refused with, "" when accepted.
_LTLB_ConfigRefusal(Candidate) {
	Refusal := ""
	try
		_LLM_Translate_ValidateConfig(Candidate, "file.json")
	catch ValueError as Err
		Refusal := Err.Message
	return Refusal
}

_LTLB_ConfigFields() {
	AssertEqual("", _LTLB_ConfigRefusal(_LTLB_Config()), "the smallest whole configuration is accepted")
	AssertEqual("file.json: the root must be an object.", _LTLB_ConfigRefusal([]), "a list is refused")
	for Key in ["ui_value", "tag", "user_prefix", "prompt", "prediction_prompt"] {
		for Value in ["", 5] {
			Candidate := _LTLB_Config()
			Candidate[Key] := Value
			AssertEqual("file.json: " . Key . " must be a non-empty string.", _LTLB_ConfigRefusal(Candidate),
				Key . " <" . Value . ">")
		}
	}
	for Key in ["max_language_bytes", "max_tokens"] {
		for Value in [0, -1, 1.5, "1", "absent"] {
			Candidate := _LTLB_Config()
			if (Value == "absent")
				Candidate.Delete(Key)
			else
				Candidate[Key] := Value
			AssertEqual("file.json: " . Key . " must be a positive integer.", _LTLB_ConfigRefusal(Candidate),
				Key . " <" . Value . ">")
		}
	}
}
Test("LLM translate: each field of the configuration is checked and named", _LTLB_ConfigFields)
