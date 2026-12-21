; tests/meta/menu/test_personal_row_family_check.ahk

; ==============================================================================
; MODULE: The « Personnels » Hotstrings Row Follows The Family Rule
; DESCRIPTION:
; Regression personal-family-check: the personal hotstrings row of the
; Hotstrings submenu was ticked only while every personal section was on, so a
; file with one section of two on read « Personnels (12) » unticked beside a
; partly ticked « Autocorrection » that read checked. It is now counted and
; ticked like every other category: its gate open and one hotstring active
; (HS_FamilyChecked), as the macOS and Linux menus draw it.
; ==============================================================================

#Requires AutoHotkey v2.0

_PRFC_PersonalRowUsesFamilyRule() {
	Body := _StripFullLineComments(_DriverFuncBody("_HS_PersonalRows"))
	Assert(InStr(Body, 'GetCategoryTitle("Personal")') > 0,
		"the scan must reach the builder of the « Personnels » row")
	Assert(InStr(Body, 'HS_FamilyChecked(IsCategoryGated("Personal"), PersonalTotal)') > 0,
		"the « Personnels » row must be ticked by the family rule")
	Assert(InStr(Body, '_HS_GatedCount(IsGated and IsCategoryGated("Personal"), PersonalActiveCount)') > 0,
		"the « Personnels » count must be gated like every other category count")
	AssertEqual(0, InStr(Body, "PersonalAllEnabled"),
		"the « every section on » tick of the « Personnels » row must not return")
}
Test("hotstring menu: « Personnels » is ticked by the family rule (personal-family-check)",
	_PRFC_PersonalRowUsesFamilyRule)
