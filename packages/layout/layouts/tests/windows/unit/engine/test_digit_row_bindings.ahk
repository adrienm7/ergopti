; tests/unit/layouts/engine/test_digit_row_bindings.ahk

; ==============================================================================
; MODULE: Direct Digit Binding Behavior
; DESCRIPTION:
; Registration is allowed once per process, so each case runs the real owner in
; its own child, over static number-row slots that child declares.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ CHILD AND CASES ==========
; =====================================
; =====================================

_DRB_Source(SlotCount) {
	global _DriverDir
	Owner := _DriverProductionFileForSymbol("DigitRow_RegisterBindings")
	AssertTrue(Owner != "", "one production owner is expected for the digit registration")
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n"
	Code .= "#Include " . Owner . "`n"
	Code .= "#Include " . _DriverProductionFileForClass("CreatedHotkeys") . "`n"
	Code .= "Keys := CreatedHotkeys(NumberRowTypesDigits)`n"
	Loop SlotCount {
		Name := Format("SC{:03X}", A_Index + 1)
		for Edge in [Name, Name . " Up"]
			Code .= 'Keys.Create("' . Edge . '", (*) => 0)`n'
	}
	return Code . "#Include " . _DriverDir . "\tests\fixtures\layouts\digit_row_bindings_body.ahk`n"
}

for _DRB_Row in [
	["register", 10, "registration issues one source whose bindings send and record each digit"],
	["authority", 10, "refused operations say why and do not spend the registration"],
	["withdrawn", 10, "a withdrawn primitive is refused by name"],
	["missing_slot", 9, "a missing slot fails closed and releases the criterion"],
	["reentered", 10, "a registration started inside another refuses both"],
	["replaced", 10, "a callback replaced in mid-registration issues no source"],
	["slot_replaced", 10, "a callback replaced afterwards withdraws the source for good"]
]
	Test("direct digit binding: " . _DRB_Row[3], _LRPS_LevelCustody.Bind(0, false,
		_DRB_Source.Bind(_DRB_Row[2]), [_DRB_Row[1]], "PASS digit-row"))
