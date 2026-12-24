; tests/unit/gestures/engine/actions/test_window_placement.ahk

; ==============================================================================
; MODULE: Window Placement (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/window_zones/vectors.json, which the macOS and
; Linux suites replay too, through gestures/engine/window_placement.ahk; runs
; each action on a recording SystemControl double; then places a real window of
; this process through the native adapter.
;
; ROOT CAUSES ENCODED:
; 1. Win+Up and Win+Down change meaning with the window's current place, so no
;    keystroke puts a window in a half or a quarter from anywhere.
; 2. A window's rectangle counts an invisible resize border: placed by it alone,
;    two snapped windows leave a gap between them.
; ==============================================================================

#Requires AutoHotkey v2.0

; A recording double of the window part of SystemControl.
class _WindowPlacementFake {
	Active := { Hwnd: 42, Pid: 7, Class: "Notepad" }
	Measured := {
		Area: { X: 0, Y: 30, W: 1920, H: 1050 },
		Frame: { X: 100, Y: 100, W: 800, H: 650 },
		Border: { Left: 7, Top: 0, Right: 7, Bottom: 7 }
	}
	Topmost := false
	Accepts := true
	Calls := []
	ActiveWindow() => this.Active
	OwnPid() => 99
	WindowPlacement(Hwnd) => this.Measured
	PlaceWindow(Hwnd, Rect, Border) {
		this.Calls.Push(Format("{}:{},{},{},{} border {}", Hwnd, Rect.X, Rect.Y, Rect.W, Rect.H, Border.Left))
		return this.Accepts
	}
	MinimizeWindow(Hwnd) {
		this.Calls.Push("minimize " . Hwnd)
		return this.Accepts
	}
	WindowIsTopmost(Hwnd) => this.Topmost
	SetWindowTopmost(Hwnd, Topmost) {
		this.Calls.Push("topmost " . Hwnd . " " . Topmost)
		this.Topmost := Topmost
		return this.Accepts
	}
}

_WPL_Corpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\window_zones\vectors.json", "UTF-8"))
}

_WPL_Area(Vector) => { X: Vector["area"]["x"], Y: Vector["area"]["y"], W: Vector["area"]["w"], H: Vector["area"]["h"] }

_WPL_ZoneVectors() {
	Zones := GestureWindowZones()
	for Vector in _WPL_Corpus()["zones"] {
		AssertEqual(Vector["expected"].Count, Zones.Count, "the port holds exactly the shared zones")
		for Action, Expected in Vector["expected"] {
			Rect := GestureWindowZoneRect(_WPL_Area(Vector), Zones[Action])
			AssertEqual(Format("{},{},{},{}", Expected[1], Expected[2], Expected[3], Expected[4]),
				Format("{},{},{},{}", Rect.X, Rect.Y, Rect.W, Rect.H), Vector["id"] . " " . Action)
		}
	}
	for Vector in _WPL_Corpus()["center"] {
		Rect := GestureWindowCentered(_WPL_Area(Vector), Vector["size"][1], Vector["size"][2])
		AssertEqual(Vector["expected"][1] . "," . Vector["expected"][2], Rect.X . "," . Rect.Y, Vector["id"])
	}
}
Test("window placement: every zone and centre matches the shared vectors (window-zone-vectors)", _WPL_ZoneVectors)

_WPL_ActionsAreRegistered() {
	global GESTURE_ACTIONS
	for Id in ["minimize_window", "center_window", "always_on_top_toggle", "snap_top", "snap_bottom",
		"snap_top_left", "snap_top_right", "snap_bottom_left", "snap_bottom_right"]
		AssertTrue(GESTURE_ACTIONS.Has(Id), Id . " must be a registered action")
}
Test("window placement: every action is registered (window-placement)", _WPL_ActionsAreRegistered)

_WPL_ActionsReachTheirWindow() {
	Fake := _WindowPlacementFake()
	GestureSysSnapWindow("snap_bottom_right", Fake)
	AssertEqual("42:960,555,960,525 border 7", Fake.Calls[1])
	GestureSysCenterWindow(Fake)
	AssertEqual("42:560,230,800,650 border 7", Fake.Calls[2], "the size is kept")
	GestureSysMinimizeWindow(Fake)
	AssertEqual("minimize 42", Fake.Calls[3])
	GestureSysAlwaysOnTopToggle(Fake)
	GestureSysAlwaysOnTopToggle(Fake)
	AssertEqual("topmost 42 1", Fake.Calls[4])
	AssertEqual("topmost 42 0", Fake.Calls[5], "a second press gives the window its place back")
}
Test("window placement: each action changes the active window (window-placement)", _WPL_ActionsReachTheirWindow)

_WPL_ShellIsLeftAlone() {
	Fake := _WindowPlacementFake()
	for Active in ["", { Hwnd: 1, Pid: 2, Class: "Shell_TrayWnd" }, { Hwnd: 3, Pid: 2, Class: "Progman" }] {
		Fake.Active := Active
		for Refused in [GestureSysSnapWindow("snap_top", Fake), GestureSysCenterWindow(Fake),
			GestureSysMinimizeWindow(Fake), GestureSysAlwaysOnTopToggle(Fake)]
			AssertFalse(Refused, "the shell and an absent window are refused")
	}
	Fake.Active := { Hwnd: 42, Pid: 99, Class: "AutoHotkeyGUI" }
	AssertFalse(GestureSysAlwaysOnTopToggle(Fake), "a window of the driver never stays on top (ui-focus-not-topmost)")
	Fake.Active := { Hwnd: 42, Pid: 7, Class: "Notepad" }
	Fake.Measured := ""
	AssertFalse(GestureSysSnapWindow("snap_top", Fake), "a hung window is not moved blindly")
	AssertEqual(0, Fake.Calls.Length)
}
Test("window placement: the desktop, the taskbar and a hung window are refused (window-placement)", _WPL_ShellIsLeftAlone)

; The adapter on a real window: what the user sees of it fills the rectangle.
_WPL_NativeRoundTrip() {
	Host := Gui("+Resize", "window placement")
	try {
		Host.Show("NA w300 h200")
		Sys := SystemControl()
		Before := Sys.WindowPlacement(Host.Hwnd)
		AssertTrue(IsObject(Before), "the window is measured")
		AssertTrue(Before.Area.W > 0 && Before.Area.H > 0, "its screen has a free area")
		Wanted := GestureWindowZoneRect(Before.Area, GestureWindowZones()["snap_top_left"])
		AssertTrue(Sys.PlaceWindow(Host.Hwnd, Wanted, Before.Border), "Windows accepts the placement")
		After := Sys.WindowPlacement(Host.Hwnd)
		AssertEqual(Format("{},{},{},{}", Wanted.X, Wanted.Y, Wanted.W, Wanted.H),
			Format("{},{},{},{}", After.Frame.X, After.Frame.Y, After.Frame.W, After.Frame.H))
		AssertFalse(Sys.WindowIsTopmost(Host.Hwnd))
		AssertTrue(Sys.SetWindowTopmost(Host.Hwnd, true))
		AssertTrue(Sys.WindowIsTopmost(Host.Hwnd), "the window stays above the others")
	} finally Host.Destroy()
}
Test("window placement: the native adapter fills the rectangle exactly (window-placement)", _WPL_NativeRoundTrip)
