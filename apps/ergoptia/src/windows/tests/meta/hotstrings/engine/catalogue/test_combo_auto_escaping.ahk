; tests/meta/hotstrings/engine/catalogue/test_combo_auto_escaping.ahk

; ==============================================================================
; MODULE: Personal-Info Combo Escaping
; DESCRIPTION:
; Every path that turns a personal_info field into typed text must route the
; value through SendEscapeLiteral.
;
; ROOT CAUSE ENCODED:
; The combo expansion is registered with OnlyText:False (Send-key mode), so the
; value is interpreted, not typed. A "+" in an email address — a Gmail plus-tag
; such as user+tag@example.com — reads as Shift; a "^" reads as Ctrl; a "{"
; opens a key name. The value is the user's own data, so the failure is silent
; and personal: the wrong text lands in someone's form.
;
; WHY IT STILL EXISTS AFTER THE REWRITE:
; It used to guard CreateHotstringComboAuto, a hand-written list of thirty-one
; registrations that no longer exists. Two producers type a field now: the
; registered one-letter tags (PersonalInfoRegisterLetterTag) and the fire-time
; resolver for longer combos (HSE_TryPersonalInfoCombo). Both are driven here
; with a value holding every Send metacharacter.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every character Send reads as a modifier or a key-name delimiter.
global _HSCA_VALUE := "a+b^c!d#e{f}g"
global _HSCA_ESCAPED := "a{+}b{Asc 94}c{!}d{#}e{{}f{}}g"





; ============================================================
; ============================================================
; ======= 1/ Every producer routes through the escaper =======
; ============================================================
; ============================================================

; The registered one-letter tag, fed through the real engine.
_HSCARegisteredTagBody() {
	global ScriptInformation, _HSCA_VALUE, _HSCA_ESCAPED
	PersonalInfoRegisterLetterTag("m", "email_address", _HSCA_VALUE)
	Match := ""
	for Char in StrSplit("@m" . ScriptInformation["MagicKey"])
		Match := HSE_FeedChar(Char, true)
	AssertTrue(IsObject(Match), "the one-letter tag must be registered")
	AssertEqual(_HSCA_ESCAPED, Match.Replacement,
		"the registered tag must type the field verbatim: it is registered with OnlyText:False, so a raw '+' is Shift")
}

; The fire-time resolver for every combo longer than one letter.
_HSCAResolverBody() {
	global HSE_Buffer, PersonalInformation, PersonalInformationLetters, _HSCA_VALUE, _HSCA_ESCAPED
	global HSE_PersonalInfoCombosEnabled, HSE_Suppressed, HSE_RebuildInProgress
	InfoWasSet := IsSet(PersonalInformation), LettersWereSet := IsSet(PersonalInformationLetters)
	PrevInfo := InfoWasSet ? PersonalInformation : 0
	PrevLetters := LettersWereSet ? PersonalInformationLetters : 0
	Prev := [HSE_PersonalInfoCombosEnabled, HSE_Suppressed, HSE_RebuildInProgress]
	PersonalInformation := Map("last_name", "Dupont", "email_address", _HSCA_VALUE)
	PersonalInformationLetters := Map("n", "last_name", "m", "email_address")
	HSE_PersonalInfoCombosEnabled := true, HSE_Suppressed := false, HSE_RebuildInProgress := false
	try {
		MagicKey := Chr(0x2605)
		HSE_Buffer := "@nm" . MagicKey
		Spec := HSE_TryPersonalInfoCombo(MagicKey)
		AssertTrue(IsObject(Spec), "the two-letter combo must resolve")
		AssertEqual("Dupont{Tab}" . _HSCA_ESCAPED, Spec.Replacement,
			"each field must be escaped on its own while the separator stays an interpreted {Tab}")
	} finally {
		HSE_PersonalInfoCombosEnabled := Prev[1], HSE_Suppressed := Prev[2], HSE_RebuildInProgress := Prev[3]
		if InfoWasSet
			PersonalInformation := PrevInfo
		else
			PersonalInformation := unset
		if LettersWereSet
			PersonalInformationLetters := PrevLetters
		else
			PersonalInformationLetters := unset
	}
}

_HSCAEscapingApplied() {
	_HOF_Run(_HSCARegisteredTagBody)
	_HOF_Run(_HSCAResolverBody)
}
Test("hotstrings: every personal-info combo producer escapes its field values (F17 regression)",
	_HSCAEscapingApplied)


; The delegation itself. Generate() and EscapeSpecialChars are functions nested
; in the registration routine, so no test can call them, and the escaped string
; Generate builds is never typed: CreateHotstringCombo registers the raw value
; through PersonalInfoRegisterLetterTag, which the test above drives. A second
; copy of the transform here would still be one someone edits, so the source
; stays read for this one claim.
_HSCAEscapeIsSingleSourced() {
	FnBody := _DriverFuncBody("EscapeSpecialChars")
	Assert(FnBody != "",
		"hotstrings/engine/catalogue/text_expansion.ahk must still define EscapeSpecialChars(text)")
	Assert(InStr(FnBody, "SendEscapeLiteral(") > 0,
		"EscapeSpecialChars must delegate to SendEscapeLiteral rather than reimplement the escaping — two copies is how the registration path and the fire-time path come to disagree about what a '{' means")
	Assert(!InStr(FnBody, "{Asc 94}"),
		"and it must not keep the old inline transform alongside the delegation: a second copy that is never called is a second copy someone will edit")
}
Test("hotstrings: the combo escaper is single-sourced in core/text/engine/utils.ahk",
	_HSCAEscapeIsSingleSourced)
