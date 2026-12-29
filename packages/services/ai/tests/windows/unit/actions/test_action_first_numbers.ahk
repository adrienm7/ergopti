; tests/unit/ai/actions/test_action_first_numbers.ahk

; ==============================================================================
; MODULE: First Numbers Of The Selection And Screen Actions (Windows)
; DESCRIPTION:
; The number the first translation and the first screen reading of a driver bear
; in its log, and the languages a user names in their own words.
;
; FEATURES & RATIONALE:
; 1. Both counters are read when this file loads, before any test ran: a test
;    that runs an action cannot answer for them.
;
; ROOT CAUSE ENCODED:
; A log whose first action is number 2 tells its reader that one is missing, and
; a language refused because it is no shipped locale translates nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

global _LAFN_AtLoad := Map("translations", _LLM_Translate_Generation, "readings", _LLM_Vision_Generation)

_LAFN_FirstTranslation() {
	_LTRO_Run(_Body)
	_Body(World) {
		global _LAFN_AtLoad, _LLM_Translate_Generation
		_LLM_Translate_Generation := _LAFN_AtLoad["translations"]
		AssertEqual(true, LLM_Translate_Trigger("ui"), "the translation starts")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "START", "Translation #1: "), "as number 1")
	}
}
Test("LLM translate: the first translation of a driver is number 1 in its log", _LAFN_FirstTranslation)

_LAFN_FirstReading() {
	_LVCP_Run(_Body)
	_Body(Calls, Lines, Fx) {
		global _LAFN_AtLoad, _LLM_Vision_Generation
		_LLM_Vision_Generation := _LAFN_AtLoad["readings"]
		AssertEqual(true, LLM_Vision_Trigger("region", "openai"), "the reading starts")
		AssertEqual(1, _LPP_LinesWith(Lines, "START", "Screen reading #1: region capture"), "as number 1")
	}
}
Test("screen reading: the first reading of a driver is number 1 in its log", _LAFN_FirstReading)

; A name outside the shipped locales goes to the prompt as the user wrote it.
_LAFN_FreeLanguages() {
	for Name in ["Klingon", "mutated", "legal French", "x"]
		AssertEqual(Name, LLM_Translate_ResolveLanguage(Name, LLM_Translate_Config(), LLM_Translate_LocaleNames(), "fr"),
			"<" . Name . ">")
}
Test("LLM translate: any words name a language", _LAFN_FreeLanguages)
