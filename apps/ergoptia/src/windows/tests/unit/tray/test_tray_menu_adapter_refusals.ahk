; tests/unit/tray/test_tray_menu_adapter_refusals.ahk

; ==============================================================================
; MODULE: Tray Menu Adapter Refusal Tests
; DESCRIPTION:
; What tray/adapters/menu.ahk says and answers when it refuses: the logged lines,
; the failure of a row count, and the native menu navigation port.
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
