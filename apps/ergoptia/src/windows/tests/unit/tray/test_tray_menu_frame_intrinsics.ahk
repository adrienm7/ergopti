; tests/unit/tray/test_tray_menu_frame_intrinsics.ahk

; ==============================================================================
; MODULE: Tray Menu Frame Intrinsics
; DESCRIPTION:
; The frame receipt of tray/adapters/menu.ahk only trusts the native Menu class
; it retained: a Handle or Delete that is gone, replaced or given another field
; is not current, and a menu that shadows its own Handle, at the start of a
; capture or while its rows are read, is never captured.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The class =======
; ============================
; ============================

; Runs Body while Menu.Prototype's Name property is Replacement (0 removes it),
; and returns what TrayMenuFrameNative("current") answered, or the error it raised.
_TMFI_CurrentWith(Name, Replacement) {
	Original := Menu.Prototype.GetOwnPropDesc(Name)
	Answer := { Value: "", Error: 0 }
	if IsObject(Replacement)
		Menu.Prototype.DefineProp(Name, Replacement)
	else
		Menu.Prototype.DeleteProp(Name)
	try {
		try Answer.Value := TrayMenuFrameNative("current")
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
	AssertTrue(TrayMenuFrameNative("current"), "control")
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
	AssertTrue(TrayMenuFrameNative("current"), "the restored class is current again")
}
Test("tray menu frame intrinsics: a reshaped Menu class is not current (menu-frame)",
	_TMFI_ReshapedClassIsNotCurrent)





; ==================================
; ==================================
; ======= 2/ A shadowed menu =======
; ==================================
; ==================================

_TMFI_ShadowedHandleIsNotCaptured() {
	M := _MWT_Probe()
	M.DefineProp("Handle", { Value: M.Handle })
	Result := TrayMenuFrameNative("capture", M)
	AssertTrue(Result is Integer && Result == 0, "a menu answering its own Handle is no native menu")
}
Test("tray menu frame intrinsics: a menu that shadows its Handle is not captured (menu-frame)",
	_TMFI_ShadowedHandleIsNotCaptured)

_TMFI_HandleShadowedDuringCaptureVoidsIt() {
	M := _MWT_Probe()
	Total := _MWT_WithIntrinsicChecks((N) => true, () => TrayMenuFrameNative("capture", M))
	Result := { Value: "" }
	Shadow(N) {
		if N == Total - 1
			M.DefineProp("Handle", { Value: M.Handle })
		return true
	}
	_MWT_WithIntrinsicChecks(Shadow, () => Result.Value := TrayMenuFrameNative("capture", M))
	AssertTrue(M.HasOwnProp("Handle"), "setup: the menu was shadowed while its rows were read")
	AssertTrue(Result.Value is Integer && Result.Value == 0, "rows read from a shadowed menu are not handed out")
}
Test("tray menu frame intrinsics: a Handle shadowed during the capture voids it (menu-frame)",
	_TMFI_HandleShadowedDuringCaptureVoidsIt)

_TMFI_AShadowIsRefusedAtOnce() {
	M := _MWT_Probe()
	M.DefineProp("Handle", { Value: M.Handle })
	Result := { Value: "" }
	Unshadow(N) {
		if N > 1 && M.HasOwnProp("Handle")
			M.DeleteProp("Handle")
		return true
	}
	Checks := _MWT_WithIntrinsicChecks(Unshadow, () => Result.Value := TrayMenuFrameNative("capture", M))
	AssertTrue(Result.Value is Integer && Result.Value == 0, "a menu shadowed when asked is refused, whatever it becomes")
	AssertEqual(1, Checks, "before anything is read from it")
}
Test("tray menu frame intrinsics: a shadowed menu is refused before it is read (menu-frame)",
	_TMFI_AShadowIsRefusedAtOnce)





; ===========================================
; ===========================================
; ======= 3/ A menu changed meanwhile =======
; ===========================================
; ===========================================

; Runs Body while Answer(Name, Times) may answer { Value } to the Times-th Windows call
; of that name: the frame makes its calls through the held DllCall, never by name.
_TMFI_WithWindows(Answer, Body) {
	Original := Func.Prototype.GetOwnPropDesc("Call")
	Genuine := Original.Call, Times := Map()
	Held(Self, Args*) {
		if Args.Length && Args[1] is String && Self == DllCall {
			Times[Args[1]] := Times.Get(Args[1], 0) + 1
			Told := Answer(Args[1], Times[Args[1]])
			if IsObject(Told)
				return Told.Value
		}
		return Genuine(Self, Args*)
	}
	Func.Prototype.DefineProp("Call", { Call: Held })
	try Body()
	finally Func.Prototype.DefineProp("Call", Original)
	return Times
}

_TMFI_MenuGoneDuringCapture() {
	M := _MWT_Probe()
	Capture(Name, At, Value) {
		Result := { Value: "" }
		Times := _TMFI_WithWindows((Called, N) => Called == Name && N == At ? { Value: Value } : 0,
			() => Result.Value := TrayMenuFrameNative("capture", M))
		AssertTrue(Times.Get(Name, 0) >= At, "setup: the capture asks " . Name)
		return Result.Value
	}
	AssertEqual(2, Capture("GetMenuItemCount", 1, 2)[2].Length, "control: two rows")
	for Row in [["GetMenuItemCount", 1, -1, "a destroyed menu"], ["GetMenuState", 2, 0xFFFFFFFF, "a row removed meanwhile"],
			["GetMenuStringW", 2, 1, "a caption that changed between its size and its text"]] {
		Result := Capture(Row[1], Row[2], Row[3])
		AssertTrue(Result is Integer && Result == 0, Row[4] . " voids the capture")
	}
}
Test("tray menu frame intrinsics: a menu that changes while it is read is not captured (menu-frame)",
	_TMFI_MenuGoneDuringCapture)

_TMFI_ReplacedGetterRefuses() {
	Original := Func.Prototype.GetOwnPropDesc("Name")
	Answer := ""
	Func.Prototype.DefineProp("Name", { Get: (*) => "DllCall" })
	try Answer := TrayMenuFrameNative("current")
	finally Func.Prototype.DefineProp("Name", Original)
	AssertTrue(Answer is Integer && Answer == 0, "a function that lies about its name is not trusted")
	AssertTrue(TrayMenuFrameNative("current"), "control: with the real one it is")
}
Test("tray menu frame intrinsics: a replaced name getter is not trusted (menu-frame)", _TMFI_ReplacedGetterRefuses)
