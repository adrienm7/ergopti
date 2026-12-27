; tests/unit/hotstrings/engine/personal/test_info_mask_damaged_rules.ahk

; ==============================================================================
; MODULE: Personal-Info Masking Without a List of Fields
; DESCRIPTION:
; Rules that lost their list of fields can say nothing of a value. There is
; nothing to hide in an empty value, nor in one that is no text: both come back
; as they are instead of an error in the middle of a preview.
; ==============================================================================

#Requires AutoHotkey v2.0

_IMDR_NothingToHide() {
	for Rules in [{}, Map(), { Policy: 0 }] {
		Told := "rules " . A_Index
		AssertExact("", PersonalInfoMaskFieldWith("", "iban", Rules), Told . ", an empty value")
		AssertEqual(5, PersonalInfoMaskFieldWith(5, "iban", Rules), Told . ", a number")
	}
}
Test("personal-info mask: rules without fields leave an empty value alone (info-mask-damaged-rules)", _IMDR_NothingToHide)
