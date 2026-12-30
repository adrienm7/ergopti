; tests/unit/onboarding/test_answers_import.ahk

; ==============================================================================
; MODULE: Onboarding Tap-Hold Answer Tests
; DESCRIPTION:
; One tap-hold key followed from its catalogue row to the page and back: the row
; says which answer imports it, the page shows it imported, and only that answer
; reaches the tap-hold writer.
; ==============================================================================

#Requires AutoHotkey v2.0

_OAI_RowToWriter() {
	Index := _OAR_Index('{"groups":[{"items":[{"path":"a.hold","default":0,"value":1,'
		. '"tap_hold_key":"caps","customised_value":"mine"}]}]}')
	AssertEqual("", _OAI_Imported(Index, 0), "an unchecked key is imported into nothing")
	AssertEqual("caps", _OAI_Imported(Index, 1), "the row's own answer imports its key")
	AssertEqual("a.hold: an imported item takes its recommendation or its neutral value",
		OnboardingTapHoldKeys(Index, [_OAR_Op("a.hold", 2)]))
	AssertEqual('{"a.hold":true}', OnboardingValuesJson(OnboardingTapHoldValues(Index, Map("caps", "recommended"))),
		"a key set to its recommendation shows checked")
	AssertEqual('{"a.hold":"mine"}', OnboardingValuesJson(OnboardingTapHoldValues(Index, Map("caps", "customised"))))
}
Test("onboarding import: a tap-hold row names the answer that imports its key (onboarding-tap-hold-row)",
	_OAI_RowToWriter)

; The keys one answer imports, joined by commas.
_OAI_Imported(Index, Value) {
	Joined := ""
	for Key in OnboardingTapHoldKeys(Index, [_OAR_Op("a.hold", Value)])
		Joined .= (A_Index > 1 ? "," : "") . Key
	return Joined
}
