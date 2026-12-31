; tests/unit/tray/test_tray_menu_frame_intrinsics.ahk

; ==============================================================================
; MODULE: Tray Menu Class Intrinsics
; DESCRIPTION:
; tray/adapters/menu.ahk only trusts the native Menu class it retained: a Handle
; or Delete that is gone, replaced or given another field is not current.
; ==============================================================================

#Requires AutoHotkey v2.0


; Runs Body while Menu.Prototype's Name property is Replacement (0 removes it),
; and returns what TrayMenuIntrinsicsCurrent() answered, or the error it raised.
_TMFI_CurrentWith(Name, Replacement) {
	Original := Menu.Prototype.GetOwnPropDesc(Name)
	Answer := { Value: "", Error: 0 }
	if IsObject(Replacement)
		Menu.Prototype.DefineProp(Name, Replacement)
	else
		Menu.Prototype.DeleteProp(Name)
	try {
		try Answer.Value := TrayMenuIntrinsicsCurrent()
		catch Any as Err
			Answer.Error := Err
	} finally {
		if Menu.Prototype.HasOwnProp(Name)
			Menu.Prototype.DeleteProp(Name)
		Menu.Prototype.DefineProp(Name, Original)
	}
	return Answer
}

_TMFI_ReshapedClassIsNotCurrent() {
	AssertTrue(TrayMenuIntrinsicsCurrent(), "control")
	Handle := Menu.Prototype.GetOwnPropDesc("Handle")
	Delete := Menu.Prototype.GetOwnPropDesc("Delete")
	Cases := [["Handle", 0, "Handle is gone"], ["Delete", 0, "Delete is gone"],
		["Handle", { Get: (*) => 0 }, "Handle reads through another getter"],
		["Delete", { Call: (*) => 0 }, "Delete calls another method"],
		["Handle", { Get: Handle.Get, Set: (*) => 0 }, "Handle gained a setter"],
		["Delete", { Call: Delete.Call, Get: (*) => 0 }, "Delete gained a getter"]]
	for Shape in Cases {
		Answer := _TMFI_CurrentWith(Shape[1], Shape[2])
		AssertEqual(0, Answer.Error, Shape[3] . ": answered, not raised")
		AssertTrue(Answer.Value is Integer && Answer.Value == 0, Shape[3] . ": not current")
	}
	AssertTrue(TrayMenuIntrinsicsCurrent(), "the restored class is current again")
}
Test("tray menu intrinsics: a reshaped Menu class is not current (menu-intrinsics)",
	_TMFI_ReshapedClassIsNotCurrent)
