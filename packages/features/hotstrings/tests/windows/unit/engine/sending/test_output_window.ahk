; tests/unit/hotstrings/engine/sending/test_output_window.ahk

; ==============================================================================
; MODULE: Trust in the Window That Receives the Text
; DESCRIPTION:
; When the driver forgets what it knew of a window, what it answers before it is
; ready, how often a refusal is logged, and what a registration hands on.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ What is forgotten =======
; ====================================
; ====================================

; A window that could not be read is read again when it comes back.
_HOW_ReadAgain() {
	Desk := _HOR_Desk()
	_HOR_With(Desk, Body)
	Body() {
		global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_RESOLVE_SERIAL
		First := Desk.identity, Meta := Desk.metadata
		for Lose in [() => (Desk.identity := () => 0), () => (Desk.identity := () => Map("Hwnd", 11, "Pid", 20), Desk.metadata := _HOR_Throw)] {
			OutputHostResolve()
			AssertTrue(IsObject(_OUTPUT_HOST_CACHE))
			Lose.Call()
			AssertFalse(OutputHostResolve()["Valid"])
			AssertTrue(_OUTPUT_HOST_CACHE == 0, "nothing is known any more")
			Desk.identity := First, Desk.metadata := Meta, Desk.Calls.Length := 0
			OutputHostResolve()
			AssertExact("identity;metadata 10|20;identity", _HUI_Join(Desk.Calls, ";"), "the window is read again")
		}
		Before := _OUTPUT_HOST_RESOLVE_SERIAL
		OutputHostResolve()
		AssertEqual(Before + 1, _OUTPUT_HOST_RESOLVE_SERIAL, "each reading has the next number")
		OutputHostResolverConfigure(Desk.identity, Desk.metadata, Desk.title)
		AssertEqual(Before + 2, _OUTPUT_HOST_RESOLVE_SERIAL, "and other readings end the one under way")
		AssertTrue(_OUTPUT_HOST_CACHE == 0)
		Turn := 0, Desk.identity := () => (Turn += 1) == 1 ? Map("Hwnd", 10, "Pid", 20) : Map("Hwnd", 11, "Pid", 20)
		OutputHostResolve()
		AssertTrue(_OUTPUT_HOST_CACHE == 0, "nor of a window left meanwhile")
	}
}
Test("output window: a window that could not be read is read again (output-window)", _HOW_ReadAgain)

_HOW_SmallNumbers() {
	Desk := _HOR_Desk()
	Desk.identity := () => Map("Hwnd", 1, "Pid", 1)
	_HOR_With(Desk, () => AssertExact("1||0|1|1|app.exe|Main|", _HOR_Shown(OutputHostResolve()), "any number is a window"))
	AssertExact("0|why|0|0|0|||", _HOR_Shown(_OutputHostInvalidReceipt("why")), "a refusal names no window")
	_HTRR_Refuses("Error", "identity changed", () => _OutputHostReadMetadata(0, 1), "no window belongs to no program")
	Desk := _HOR_Desk()
	_HOR_With(Desk, Prime)
	Prime() {
		OutputHostResolverPrimeForTest("other.exe")
		AssertExact("1||0|10|20|other.exe|fixture|", _HOR_Shown(OutputHostResolve()))
	}
}
Test("output window: any window number is accepted, and none is made up (output-window)", _HOW_SmallNumbers)

; A key criterion asks for the window while the driver still loads.
_HOW_NotLoaded() {
	global _OUTPUT_HOST_RESOLVE_SERIAL
	Saved := _OUTPUT_HOST_RESOLVE_SERIAL
	try {
		_OUTPUT_HOST_RESOLVE_SERIAL := unset
		Seen := _HOR_Shown(OutputHostResolve()), Office := MicrosoftApps()
	} finally _OUTPUT_HOST_RESOLVE_SERIAL := Saved
	AssertExact("0|not_initialized|0|0|0|||", Seen)
	AssertTrue(Office == false)
	AssertTrue(_HUI_With([[OutputHostResolve, _HOR_Throw]], MicrosoftApps) == false, "a reading that fails is no office program")
}
Test("output window: a question asked while the driver loads is answered no (output-window)", _HOW_NotLoaded)





; ==========================
; ==========================
; ======= 2/ The log =======
; ==========================
; ==========================

_HOW_LoggedOften() {
	Logged := [], Elapsed := 59999
	_HUI_With([[LoggerWarn, (Source, Words, Kind) => Logged.Push(Kind)], [TickElapsed, (Since) => Elapsed]], Body)
	Body() {
		_OutputHostLogFailure("window_a")
		_OutputHostLogFailure("window_a")
		AssertExact("window_a", _HUI_Join(Logged), "not twice in a minute")
		Elapsed := 60000
		_OutputHostLogFailure("window_a")
		AssertExact("window_a|window_a", _HUI_Join(Logged), "a refusal that lasts is told every minute")
		Elapsed := 0
		Desk := _HOR_Desk()
		Desk.metadata := _HOR_Throw
		_HOR_With(Desk, OutputHostResolve)
		Desk := _HOR_Desk()
		Desk.title := () => Map("Ok", false, "TimedOut", true)
		_HOR_With(Desk, () => OutputHostResolve(true))
		AssertExact("window_a|window_a|metadata_error|title_timeout", _HUI_Join(Logged), "each with its reason")
	}
}
Test("output window: the log tells a refusal every minute (output-window)", _HOW_LoggedOften)





; =================================
; =================================
; ======= 3/ A registration =======
; =================================
; =================================

_HOW_Registers() {
	AssertExact("", _HseFlagSubset("Z"), "an option that does not change the match is left out")
	AssertExact("*?C", _HseFlagSubset("CB0?*"))
	Seen := []
	Register(Args*) => _HUI_With([[HSE_Register, (Given*) => Seen.Push(_HUI_Join(Given))]], () => _RegisterHotstringFast(Args*))
	Register(0, "*", "abc", "", 0)
	Register(0, "*", "abc", "", 0, "meta")
	AssertExact("*|abc|0|unset;*|abc|0|meta", _HUI_Join(Seen, ";"))
}
Test("output window: a registration hands on what the match needs (output-window)", _HOW_Registers)
