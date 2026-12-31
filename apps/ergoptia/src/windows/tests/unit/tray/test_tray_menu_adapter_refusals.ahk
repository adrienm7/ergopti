; tests/unit/tray/test_tray_menu_adapter_refusals.ahk

; ==============================================================================
; MODULE: Tray Menu Adapter Refusal Tests
; DESCRIPTION:
; What tray/adapters/menu.ahk says and answers when it refuses: the logged lines,
; the failure of a row count, the native menu navigation port, and the frame
; receipt whose intrinsics stop holding between two of its own checks.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Shared probes =======
; ================================
; ================================

; Runs Body with every log line kept, and returns the lines.
_MWT_Logged(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := { Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	Lines := []
	try {
		_LOGGER_INFO_ENABLED := true
		; An earlier test may have logged the same line within the dedup window.
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
	}
	return Lines
}

; The number of kept lines that hold every needle.
_MWT_Count(Lines, Needles*) {
	Count := 0
	for Line in Lines {
		All := true
		for Needle in Needles
			All := All && InStr(Line, Needle) > 0
		Count += All
	}
	return Count
}

; Runs Body while every direct call of the function Fn runs Replacement instead.
; Replacement receives the function itself before the call's arguments.
_MWT_Override(Fn, Replacement, Body) {
	Fn.DefineProp("Call", { Call: Replacement })
	try return Body.Call()
	finally Fn.DeleteProp("Call")
}

; The error a call raises, 0 when it returns.
_MWT_Thrown(Fn) {
	try Fn()
	catch Any as Err
		return Err
	return 0
}





; ====================================
; ====================================
; ======= 2/ Refusals and logs =======
; ====================================
; ====================================

_MWT_SetIconNamesEachRefusal() {
	Saved := A_IconTip
	Missing := A_Temp . "\mwt_no_such_icon.ico"
	Broken := A_Temp . "\mwt_broken_" . A_ScriptHwnd . ".ico"
	FileAppend("not an icon", Broken)
	try {
		for Opts in [0, Map(), Map("image", 3), Map("image", "")] {
			Lines := _MWT_Logged(TrayMenuSetIcon.Bind(Opts))
			AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "setIcon refused: it takes an option map"),
				"an unusable option map is named")
		}
		Lines := _MWT_Logged(TrayMenuSetIcon.Bind(Map("image", Missing)))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "setIcon refused", Missing, "is missing"))
		Lines := _MWT_Logged(TrayMenuSetIcon.Bind(Map("image", Broken)))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", Broken, "could not be applied"))
	} finally {
		FileDelete(Broken)
		A_IconTip := Saved
	}
}
Test("tray menu adapter: every setIcon refusal is logged with its reason (menu-refusals)", _MWT_SetIconNamesEachRefusal)

_MWT_RefuseCheck(*) {
	throw Error("the menu refused the tick")
}

_MWT_RefusedRowIsLogged() {
	Saved := A_IconTip
	try {
		A_TrayMenu.DefineProp("Check", { Call: _MWT_RefuseCheck })
		try Lines := _MWT_Logged(() => TrayMenuSetMenu([Map("title", "a row", "fn", (*) => 0, "checked", true)]))
		finally A_TrayMenu.DeleteProp("Check")
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "'a row' could not be published", "the menu refused the tick"))
	} finally {
		A_TrayMenu.Delete()
		try MenuDispatcher_Reset()
		A_IconTip := Saved
	}
}
Test("tray menu adapter: a row the menu refuses to tick is logged (menu-refusals)",
	_MWT_RefusedRowIsLogged)

_MWT_CountFailureNamesItsOwner() {
	Err := _MWT_Thrown(() => TrayMenuItemCount({ Handle: 0 }))
	AssertTrue(Err is OSError, "a handle Windows refuses is an OS failure")
	AssertEqual("GetMenuItemCount failed", Err.Extra)
	AssertEqual("TrayMenuItemCount", Err.What, "raised in the name of the reader that failed")
}
Test("tray menu adapter: a failed row count raises the native error (menu-refusals)", _MWT_CountFailureNamesItsOwner)

_MWT_NavigationAnswersAsWindows() {
	Expected := DllCall("EndMenu", "int") != 0
	AssertEqual(Expected, TrayMenuCancelNavigation(), "with no menu open the port answers what Windows answers")
}
Test("tray menu adapter: canceling navigation answers what Windows answers (menu-refusals)",
	_MWT_NavigationAnswersAsWindows)





; ======================================
; ======================================
; ======= 3/ Frame receipt races =======
; ======================================
; ======================================

class _MWT_DerivedMenu extends Menu {
}

_MWT_DerivedMenuIsNotCaptured() {
	Derived := _MWT_DerivedMenu()
	Derived.Add("row", (*) => 0)
	AssertFalse(TrayMenuFrameNative("capture", Derived), "only a plain native menu is captured")
	Handle := Derived.Handle
	for Operation in ["ids", "release"] {
		Err := _MWT_Thrown(TrayMenuFrameNative.Bind(Operation, Derived, Handle))
		AssertTrue(Err is Error, Operation . " refuses a derived menu")
	}
	AssertEqual(1, TrayMenuItemCount(Derived), "the refused release deleted nothing")
}
Test("tray menu adapter: a derived menu is no native menu to the frame receipt (menu-frame)",
	_MWT_DerivedMenuIsNotCaptured)

; Runs Body while OnCheck(N) is asked at the start of the Nth intrinsic check the
; frame receipt makes; answering false makes that check fail.
_MWT_WithIntrinsicChecks(OnCheck, Body) {
	Original := Object.Prototype.GetOwnPropDesc("HasOwnProp")
	Seen := { N: 0 }
	Native := Original.Call
	Probe(Target, Name) {
		if ObjPtr(Target) == ObjPtr(Func.Prototype) && Name == "Name" {
			Seen.N += 1
			if !OnCheck(Seen.N)
				return false
		}
		return Native.Call(Target, Name)
	}
	Object.Prototype.DefineProp("HasOwnProp", { Call: Probe })
	try Body()
	finally Object.Prototype.DefineProp("HasOwnProp", Original)
	return Seen.N
}

_MWT_Probe() {
	M := Menu()
	M.Add("first", (*) => 0)
	M.Add("second", (*) => 0)
	return M
}

; Runs one operation with the Kth check failing and returns what it answered.
_MWT_FailingAt(K, Operation, Target, Handle := 0) {
	Result := { Value: "", Error: 0 }
	Call() {
		try Result.Value := TrayMenuFrameNative(Operation, Target, Handle)
		catch Error as Err
			Result.Error := Err
	}
	_MWT_WithIntrinsicChecks((N) => N != K, Call)
	return Result
}

; Fails each of the Checks intrinsic checks of one operation in turn.
_MWT_EveryCheckRefuses(Operation, M, Checks) {
	Answer := { Value: 0 }
	Total := _MWT_WithIntrinsicChecks((N) => true, () => Answer.Value := TrayMenuFrameNative(Operation, M))
	AssertTrue(Answer.Value, "control: " . Operation . " succeeds")
	AssertEqual(Checks, Total, Operation . " checks before each step that relies on the intrinsics")
	loop Total {
		Result := _MWT_FailingAt(A_Index, Operation, M)
		AssertEqual(0, Result.Error, Operation . " answers, it does not raise")
		AssertTrue(Result.Value is Integer && Result.Value == 0,
			Format("{1} is refused when check {2} of {3} fails", Operation, A_Index, Total))
	}
}

_MWT_AnyLostCheckRefuses() {
	M := _MWT_Probe()
	; Current: at entry, after the class, after the name. Capture: at entry, after the
	; handle, before each of the two rows, after the rows and with the last count.
	for Operation, Checks in Map("current", 3, "capture", 6)
		_MWT_EveryCheckRefuses(Operation, M, Checks)
}
Test("tray menu adapter: capture and current refuse whenever an intrinsic check fails (menu-frame)",
	_MWT_AnyLostCheckRefuses)

_MWT_RowAddedDuringCaptureRefuses() {
	M := _MWT_Probe()
	Total := _MWT_WithIntrinsicChecks((N) => true, () => TrayMenuFrameNative("capture", M))
	Result := { Value: "" }
	Grow(N) {
		if N == Total
			M.Add("late", (*) => 0)
		return true
	}
	_MWT_WithIntrinsicChecks(Grow, () => Result.Value := TrayMenuFrameNative("capture", M))
	AssertEqual(3, TrayMenuItemCount(M), "setup: the row arrived during the capture")
	AssertTrue(Result.Value is Integer && Result.Value == 0, "rows that no longer match the menu are not handed out")
}
Test("tray menu adapter: a row added while the rows are read voids the capture (menu-frame)",
	_MWT_RowAddedDuringCaptureRefuses)

_MWT_LostEnumerationNamesTheStage() {
	M := _MWT_Probe()
	Handle := M.Handle
	Total := _MWT_WithIntrinsicChecks((N) => true, () => TrayMenuFrameNative("ids", M, Handle))
	AssertEqual(5, Total, "control: entry, admission, one check per row and a last one")
	Messages := ["Owned native menu operation lost its retained intrinsics",
		"Owned native menu retirement lost its captured handle",
		"Owned native menu enumeration lost its retained intrinsics",
		"Owned native menu enumeration lost its retained intrinsics",
		"Owned native menu enumeration lost its retained intrinsics"]
	loop Total {
		Result := _MWT_FailingAt(A_Index, "ids", M, Handle)
		AssertTrue(Result.Error is Error, "check " . A_Index . " stops the listing")
		AssertEqual(Messages[A_Index], Result.Error.Message)
	}
}
Test("tray menu adapter: a lost check stops the id listing and names the stage (menu-frame)",
	_MWT_LostEnumerationNamesTheStage)

; An intrinsic that is still a function, but no longer a plain one, or a Func
; property that gained an accessor, is not the retained intrinsic.
_MWT_ReshapedIntrinsicsAreNotCurrent() {
	M := _MWT_Probe()
	AssertTrue(TrayMenuFrameNative("current"), "control")
	Base := ObjGetBase(DllCall)
	ObjSetBase(DllCall, Closure.Prototype)
	try {
		AssertFalse(TrayMenuFrameNative("current"), "a function with another base")
		AssertFalse(TrayMenuFrameNative("capture", M))
	} finally ObjSetBase(DllCall, Base)
	for Name in ["Name", "IsBuiltIn"] {
		Original := Func.Prototype.GetOwnPropDesc(Name)
		Func.Prototype.DefineProp(Name, { Get: Original.Get, Set: (*) => 0 })
		try AssertFalse(TrayMenuFrameNative("current"), Name . " gained a setter")
		finally {
			Func.Prototype.DeleteProp(Name)
			Func.Prototype.DefineProp(Name, Original)
		}
	}
	Answers := Map("Name", "DllCall", "IsBuiltIn", true)
	for Name, Same in Answers {
		Original := Func.Prototype.GetOwnPropDesc(Name)
		Func.Prototype.DeleteProp(Name)
		Func.Prototype.DefineProp(Name, { Get: ((Value, *) => Value).Bind(Same) })
		try AssertFalse(TrayMenuFrameNative("current"), Name . " answers the same through another getter")
		finally {
			Func.Prototype.DeleteProp(Name)
			Func.Prototype.DefineProp(Name, Original)
		}
	}
	AssertTrue(TrayMenuFrameNative("current"), "the repaired intrinsics are current again")
}
Test("tray menu adapter: a reshaped intrinsic is not current (menu-frame)", _MWT_ReshapedIntrinsicsAreNotCurrent)
