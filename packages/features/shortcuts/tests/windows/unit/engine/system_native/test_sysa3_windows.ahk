; tests/unit/shortcuts/engine/system_native/test_sysa3_windows.ahk

; ==============================================================================
; MODULE: Window Placement, refusals and reports (Windows)
; DESCRIPTION:
; What the window actions answer and log when a window cannot be measured, placed
; or raised, when the active window changes under them, and when they run from
; their registration with no adapter passed in. No real window is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

class _SysA3Desk {
	Active := { Hwnd: 42, Pid: 7, Class: "Notepad" }
	; Set to give a different answer from the second foreground read on.
	Next := unset
	Reads := 0
	Measured := { Area: { X: 0, Y: 0, W: 1000, H: 800 }, Frame: { X: 10, Y: 10, W: 200, H: 100 },
		Border: { Left: 0, Top: 0, Right: 0, Bottom: 0 } }
	Accepts := true
	Calls := []
	Deferred := []
	Stubs() => Map(
		"Defer", (Fn, DelayMs := 1) => this.Deferred.Push(Fn),
		"ActiveWindow", () => this.Read(),
		"OwnPid", () => 99,
		"WindowPlacement", (Hwnd) => this.Measured,
		"PlaceWindow", (Hwnd, Rect, Border) => this.Do(Format("place {},{},{},{}", Rect.X, Rect.Y, Rect.W, Rect.H)),
		"MinimizeWindow", (Hwnd) => this.Do("minimize " . Hwnd),
		"WindowIsTopmost", (Hwnd) => false,
		"SetWindowTopmost", (Hwnd, Topmost) => this.Do("topmost " . Topmost))
	Read() {
		this.Reads += 1
		return (this.Reads > 1 && this.HasOwnProp("Next")) ? this.Next : this.Active
	}
	Do(What) {
		this.Calls.Push(What)
		return this.Accepts
	}
}

; Runs one window action with no adapter passed in. Returns { Answer, Lines }.
_SysA3_Window(Desk, Action) {
	Result := { Answer: "" }
	Body() {
		Result.Lines := _SysA3_Logged(() => Result.Answer := Action.Call())
	}
	_SysA3_WithNative(Desk.Stubs(), Body)
	return Result
}

; Each row: the action, the id its log lines carry, the native call it makes.
_SysA3_WindowRows() => [
	{ Run: () => GestureSysSnapWindow("snap_top"), Id: "snap_top", Call: "place 0,0,1000,400",
		Done: "snap_top: the active window was placed.", Refused: "snap_top was refused by Windows" },
	{ Run: () => GestureSysCenterWindow(), Id: "center_window", Call: "place 400,350,200,100",
		Done: "center_window: the active window was placed.", Refused: "center_window was refused by Windows" },
	{ Run: () => GestureSysMinimizeWindow(), Id: "minimize_window", Call: "minimize 42",
		Done: "The active window was minimized.", Refused: "minimize_window was refused by Windows" },
	{ Run: () => GestureSysAlwaysOnTopToggle(), Id: "always_on_top_toggle", Call: "topmost 1",
		Done: "The active window stays on top.", Refused: "always_on_top_toggle was refused by Windows" }]

_SysA3_WindowOutcomes() {
	for Row in _SysA3_WindowRows() {
		Desk := _SysA3Desk()
		Result := _SysA3_Window(Desk, Row.Run)
		AssertEqual(true, Result.Answer, Row.Id)
		AssertEqual(Row.Call, Desk.Calls[1], Row.Id)
		AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", Row.Done), Row.Id)
		AssertEqual(0, _SysA3_Count(Result.Lines, "ERROR", "refused"), Row.Id . " reports no refusal")

		Desk := _SysA3Desk()
		Desk.Accepts := false
		Result := _SysA3_Window(Desk, Row.Run)
		AssertEqual(false, Result.Answer, Row.Id . " refused by Windows")
		AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", Row.Refused), Row.Id)
		AssertEqual(0, _SysA3_Count(Result.Lines, "INFO", Row.Done), Row.Id . " does not claim success")
	}
}
Test("window placement: success and a refusal by Windows are told apart (sysa3-window)", _SysA3_WindowOutcomes)

_SysA3_WindowShellRefusals() {
	for Row in _SysA3_WindowRows() {
		for Refusal in [{ Active: "", Why: "there is no active window" },
			{ Active: { Hwnd: 5, Pid: 2, Class: "Progman" }, Why: "it is the Windows shell" }] {
			Desk := _SysA3Desk()
			Desk.Active := Refusal.Active
			Result := _SysA3_Window(Desk, Row.Run)
			AssertEqual(false, Result.Answer, Row.Id)
			AssertEqual(0, Desk.Calls.Length, Row.Id)
			AssertEqual(1, Result.Lines.Length, Row.Id . " says why once")
			AssertEqual(1, _SysA3_Count(Result.Lines, "WARNING", Row.Id . " refused: " . Refusal.Why . "."))
		}
	}
	Hwnd := _GestureActiveUserWindow("sysa3", _SysA3NoWindow())
	AssertTrue(Hwnd is Integer && Hwnd == 0, "no window is the null handle")
}
class _SysA3NoWindow {
	ActiveWindow() => ""
}
Test("window placement: the shell and an empty desktop are refused with the reason (sysa3-window)",
	_SysA3_WindowShellRefusals)

_SysA3_WindowUnmeasured() {
	Desk := _SysA3Desk()
	Desk.Measured := ""
	Result := _SysA3_Window(Desk, () => GestureSysSnapWindow("snap_top"))
	AssertEqual(false, Result.Answer)
	AssertEqual(0, Desk.Calls.Length)
	AssertEqual(1, _SysA3_Count(Result.Lines, "ERROR", "snap_top: the active window could not be measured."))
}
Test("window placement: a window that cannot be measured is reported (sysa3-window)", _SysA3_WindowUnmeasured)

; The foreground is read again before the window is raised: it may have gone, been
; replaced, or be one of the driver's own.
_SysA3_TopmostOwnership() {
	for Row in [
		{ Next: "", Why: "no window is left" },
		{ Next: { Hwnd: 43, Pid: 7, Class: "Notepad" }, Why: "another window took the foreground" },
		{ Next: { Hwnd: 42, Pid: 99, Class: "AutoHotkeyGUI" }, Why: "the window is the driver's own" }] {
		Desk := _SysA3Desk()
		Desk.Next := Row.Next
		Result := _SysA3_Window(Desk, () => GestureSysAlwaysOnTopToggle())
		AssertEqual(false, Result.Answer, Row.Why)
		AssertEqual(0, Desk.Calls.Length, Row.Why)
		AssertEqual(1, _SysA3_Count(Result.Lines, "WARNING",
			"always_on_top_toggle refused: the window is the driver's own, or no longer active."), Row.Why)
	}
}
Test("window placement: only the window still in front and not the driver's stays on top (sysa3-window)",
	_SysA3_TopmostOwnership)

_SysA3_RegisteredWindows() {
	for Action, Expected in Map("minimize_window", "minimize 42", "center_window", "place 400,350,200,100",
		"always_on_top_toggle", "topmost 1", "snap_bottom_left", "place 0,400,500,400") {
		Desk := _SysA3Desk()
		_SysA3_RunRegistered(Action, Desk)
		AssertEqual(1, Desk.Calls.Length, Action)
		AssertEqual(Expected, Desk.Calls[1], Action)
		_SysA3_PausedRegistered(Action, _SysA3Desk())
	}
}
Test("window placement: each registered action moves the active window (sysa3-window)", _SysA3_RegisteredWindows)
