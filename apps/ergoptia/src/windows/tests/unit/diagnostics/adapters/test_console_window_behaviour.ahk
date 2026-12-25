; tests/unit/diagnostics/adapters/test_console_window_behaviour.ahk

; ==============================================================================
; MODULE: Console Window Boundary Tests
; DESCRIPTION:
; The geometry manifest's validation, the remaining refusals of the debug view
; opener, and the native adapter on a private hidden window.
; ==============================================================================





; =========================================
; =========================================
; ======= 1/ Shared geometry ratios =======
; =========================================
; =========================================

; Runs Body with _SharedDir pointed at a temporary manifest holding Ratios.
_CWB_WithRatios(Width, Height, Body) {
	global _SharedDir
	Saved := _SharedDir
	Root := A_Temp . "\console_ratios_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Root . "\ui")
	try {
		FileAppend('{"native_windows":{"console":{"width_ratio":' . Width . ',"height_ratio":' . Height . '}}}',
			Root . "\ui\apps.manifest.json", "UTF-8-RAW")
		_SharedDir := Root
		Body.Call()
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}

_CWB_Accepts(Width, Height) {
	Ratios := ConsoleWindow_ReadRatios()
	AssertEqual(Width, Ratios["width_ratio"], "width ratio read")
	AssertEqual(Height, Ratios["height_ratio"], "height ratio read")
}

_CWB_Refuses(Label) => AssertThrows(ConsoleWindow_ReadRatios, Label . " is refused")

_CWB_Ratios() {
	_CWB_WithRatios("1", "0.001", () => _CWB_Accepts(1, 0.001))
	for Bad in ["0", "-0.5", "1.001", '"0.5"'] {
		_CWB_WithRatios(Bad, "0.5", _CWB_Refuses.Bind("width " . Bad))
		_CWB_WithRatios("0.5", Bad, _CWB_Refuses.Bind("height " . Bad))
	}
}
Test("Console: ratios must be numbers in (0, 1] (console-ratios)", _CWB_Ratios)





; ==================================
; ==================================
; ======= 2/ Opener refusals =======
; ==================================
; ==================================

class _CWB_Native {
	static Calls := []
	static Current := 0
	static Moved := 0
	static TitleAccepted := true
	static Open(Kind) {
		this.Calls.Push("open")
		return true
	}
	static Title(Hwnd, Text) {
		this.Calls.Push("title")
		return this.TitleAccepted
	}
	static Frame(Hwnd) => this.Current
	static Screen() => {x: -7, y: 3, w: 1001, h: 801}
	static Move(Hwnd, Rect) {
		this.Calls.Push("move")
		this.Moved := Rect
		return true
	}
	static Activate(Hwnd) {
		this.Calls.Push("activate")
		return true
	}
	static Reset(W, H) {
		this.Calls := []
		this.Current := {x: 0, y: 0, w: W, h: H}
		this.Moved := 0
		this.TitleAccepted := true
	}
}

_CWB_TitleRefused() {
	_CWB_Native.Reset(1, 1)
	_CWB_Native.TitleAccepted := false
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		AssertFalse(ConsoleWindow_Open("list_vars", _CWB_Native), "a refused title is not success")
	finally
		LoggerClearTestSink()
	AssertEqual(2, _CWB_Native.Calls.Length, "nothing is moved or activated afterwards")
	Logged := ""
	for Line in Lines
		Logged .= Line
	AssertContains(Logged, "list_vars", "the failure names the view")
	AssertContains(Logged, "titling was refused", "and the reason")
}
Test("Console: a refused title stops the opening (console-refusals)", _CWB_TitleRefused)

_CWB_Rounding() {
	; 1001 x 801 at the shipped ratios, on a screen whose origin is not zero.
	Ratios := ConsoleWindow_ReadRatios()
	Width := Round(1001 * Ratios["width_ratio"]), Height := Round(801 * Ratios["height_ratio"])
	_CWB_Native.Reset(Width - 1, Height + 50)
	AssertTrue(ConsoleWindow_Open("list_vars", _CWB_Native))
	AssertEqual(Width, _CWB_Native.Moved.w, "one pixel short in width grows it")
	AssertEqual(Height + 50, _CWB_Native.Moved.h, "the taller height is kept")
	AssertEqual(Round(-7 + (1001 - Width) / 2), _CWB_Native.Moved.x, "centred horizontally")
	AssertEqual(Round(3 + (801 - (Height + 50)) / 2), _CWB_Native.Moved.y, "centred vertically")
	_CWB_Native.Reset(Width, Height)
	AssertTrue(ConsoleWindow_Open("list_vars", _CWB_Native))
	AssertEqual(0, _CWB_Native.Moved, "exactly the minimum is not moved")
}
Test("Console: only a window under the minimum is moved (console-geometry)", _CWB_Rounding)





; =================================
; =================================
; ======= 3/ Native adapter =======
; =================================
; =================================

_CWB_Adapter() {
	Saved := A_DetectHiddenWindows
	DetectHiddenWindows(true)
	Window := Gui("-DPIScale", "console adapter probe")
	try {
		Window.Show("Hide x10 y10 w200 h100")
		AssertTrue(ConsoleWindowNative.Title(Window.Hwnd, "renamed by the adapter"), "title acknowledged")
		AssertEqual("renamed by the adapter", WinGetTitle("ahk_id " . Window.Hwnd), "that window is renamed")
		AssertTrue(ConsoleWindowNative.Move(Window.Hwnd, {x: 40, y: 60, w: 420, h: 310}), "move acknowledged")
		Frame := ConsoleWindowNative.Frame(Window.Hwnd)
		AssertEqual("40,60,420,310", Frame.x . "," . Frame.y . "," . Frame.w . "," . Frame.h, "the frame read back")
		MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
		Screen := ConsoleWindowNative.Screen()
		AssertEqual(Left . "," . Top . "," . (Right - Left) . "," . (Bottom - Top),
			Screen.x . "," . Screen.y . "," . Screen.w . "," . Screen.h, "the primary work area")
	} finally {
		Window.Destroy()
		DetectHiddenWindows(Saved)
	}
}

_CWB_Gone() {
	Window := Gui()
	Hwnd := Window.Hwnd
	Window.Destroy()
	AssertThrows(() => ConsoleWindowNative.Title(Hwnd, "x"), "titling a gone window fails")
	AssertThrows(() => ConsoleWindowNative.Frame(Hwnd), "framing a gone window fails")
	AssertThrows(() => ConsoleWindowNative.Move(Hwnd, {x: 0, y: 0, w: 10, h: 10}), "moving a gone window fails")
	AssertThrows(() => ConsoleWindowNative.Activate(Hwnd), "activating a gone window fails")
}
Test("Console: the adapter acts on the exact handle (console-adapter)", _CWB_Adapter)
Test("Console: the adapter reports a vanished window (console-adapter)", _CWB_Gone)
