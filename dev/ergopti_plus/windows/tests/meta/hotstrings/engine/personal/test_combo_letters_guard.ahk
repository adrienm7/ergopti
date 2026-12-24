; tests/meta/hotstrings/engine/personal/test_combo_letters_guard.ahk

; ==============================================================================
; MODULE: Personal-info combos guard the user-editable letters Map
; DESCRIPTION:
; The [letters] section of personal_info.toml is user-editable, and so is the
; field list it points into. Indexing either one raw throws UnsetItemError, and
; the combo path runs on the keystroke thread, inside the InputHook callback.
;
; WHY IT NO LONGER NAMES CreateHotstringComboAuto:
; that function was a hand-written list of thirty-one combos and is gone; every
; multi-letter combo is now resolved at fire time. The failure mode did not go
; with it — it MOVED, from the boot thread to the keystroke thread. So the guard
; follows the code rather than being deleted with the function it used to name.
;
; Both cases are driven through the real letters resolver and the real fire-time
; resolver, with letter and field Maps that are deliberately incomplete: the
; fixtures in tests/unit/hotstrings/engine/personal/test_info_combo_resolver.ahk
; leave no letter pointing at an absent field.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Callback with the personal-info globals swapped for Info and Letters and
; the resolver's gates open, restoring every one afterwards.
_PCLG_With(Info, Letters, Callback) {
	global PersonalInformation, PersonalInformationLetters, HSE_Buffer
	global HSE_PersonalInfoCombosEnabled, HSE_Suppressed, HSE_RebuildInProgress
	InfoWasSet := IsSet(PersonalInformation)
	LettersWereSet := IsSet(PersonalInformationLetters)
	PrevInfo := InfoWasSet ? PersonalInformation : 0
	PrevLetters := LettersWereSet ? PersonalInformationLetters : 0
	Prev := [HSE_Buffer, HSE_PersonalInfoCombosEnabled, HSE_Suppressed, HSE_RebuildInProgress]
	PersonalInformation := Info
	PersonalInformationLetters := Letters
	HSE_PersonalInfoCombosEnabled := true, HSE_Suppressed := false, HSE_RebuildInProgress := false
	try
		Callback.Call()
	finally {
		HSE_Buffer := Prev[1], HSE_PersonalInfoCombosEnabled := Prev[2]
		HSE_Suppressed := Prev[3], HSE_RebuildInProgress := Prev[4]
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

; The letters→fields resolver, shared by the bubble and the expansion.
_PCLG_TagResolverGuardsMissingLetter() {
	_PCLG_With(Map("last_name", "Dupont", "first_name", "Marie"), Map("n", "last_name", "p", "first_name"),
		_PCLG_MissingLetterBody)
}

_PCLG_MissingLetterBody() {
	Fields := _PIPreviewFieldsForTag("np")
	AssertEqual(2, Fields.Length, "the known letters resolve, so the refusal below is not vacuous")
	AssertEqual("first_name", Fields[2], "each letter names its field in order")
	AssertEqual(0, _PIPreviewFieldsForTag("npz").Length,
		"a letter the user removed from [letters] must yield no field list, never an UnsetItemError")
	AssertEqual(0, _PIPreviewFieldsForTag("z").Length, "a lone unknown letter is not a combo")
}
Test("personal-info combos: the letters Map is guarded before it is indexed", _PCLG_TagResolverGuardsMissingLetter)


; The fields Map, on the path that now runs per keystroke rather than at boot.
_PCLG_ResolverGuardsMissingField() {
	; "t" aliases a field the user's personal_info has no entry for at all.
	_PCLG_With(Map("last_name", "Dupont"), Map("n", "last_name", "t", "phone_number"),
		_PCLG_MissingFieldBody)
}

_PCLG_MissingFieldBody() {
	global HSE_Buffer
	MagicKey := Chr(0x2605)
	HSE_Buffer := "@n" . MagicKey
	Spec := HSE_TryPersonalInfoCombo(MagicKey)
	AssertTrue(IsObject(Spec), "the filled-in field resolves, so the refusal below is not vacuous")
	AssertEqual("Dupont", Spec.Replacement, "the filled-in field types its value")
	HSE_Buffer := "@nt" . MagicKey
	AssertEqual("", HSE_TryPersonalInfoCombo(MagicKey),
		"a letter aliasing an absent field must decline the whole combo inside the InputHook callback, never throw")
	HSE_Buffer := "@t" . MagicKey
	AssertEqual("", HSE_TryPersonalInfoCombo(MagicKey), "and so must the absent field alone")
}
Test("personal-info combos: the fields Map is guarded on the keystroke path", _PCLG_ResolverGuardsMissingField)
