; tests/unit/core/ui/windows/test_notice_banner_window.ahk

; ==============================================================================
; MODULE: Notice Banner Window Tests
; DESCRIPTION:
; The held one-line notice at the top of the screen: where it goes, how it lets
; clicks and the keyboard through, its shared look, and that one owner shows one
; line at a time and gives its window back.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with one banner and a known style, then restores the shared one.
_NBW_WithStyle(Body) {
	global UI_BG_HEX, UI_TEXT_HEX, UI_FONT_NAME, UI_FONT_SIZE_MAIN, UI_PAD_X, UI_PAD_Y
	global UI_CORNER_RADIUS, UI_SCREEN_MARGIN
	Saved := [UI_BG_HEX, UI_TEXT_HEX, UI_FONT_NAME, UI_FONT_SIZE_MAIN, UI_PAD_X, UI_PAD_Y, UI_CORNER_RADIUS,
		UI_SCREEN_MARGIN]
	UI_BG_HEX := "123456", UI_TEXT_HEX := "FEDCBA", UI_FONT_NAME := "Segoe UI", UI_FONT_SIZE_MAIN := 11
	UI_PAD_X := 30, UI_PAD_Y := 24, UI_CORNER_RADIUS := 40, UI_SCREEN_MARGIN := 23
	Banner := NoticeBanner()
	try Body(Banner)
	finally {
		Banner.Close()
		UI_BG_HEX := Saved[1], UI_TEXT_HEX := Saved[2], UI_FONT_NAME := Saved[3], UI_FONT_SIZE_MAIN := Saved[4]
		UI_PAD_X := Saved[5], UI_PAD_Y := Saved[6], UI_CORNER_RADIUS := Saved[7], UI_SCREEN_MARGIN := Saved[8]
	}
}

_NBW_PlaceStaysInTheWorkArea() {
	At := NoticeBanner_Place(201, 40, 10, 100, 411, 1180, 8)
	AssertEqual(110, At.X, "centred between the edges of the work area")
	AssertEqual(108, At.Y, "the margin below its top")
	At := NoticeBanner_Place(500, 40, 10, 100, 411, 1180, 8)
	AssertEqual(10, At.X, "a line wider than the work area starts at its left edge")
	At := NoticeBanner_Place(200, 1076, 0, 100, 1920, 1180, 8)
	AssertEqual(104, At.Y, "a tall banner gives up its margin to end inside")
	At := NoticeBanner_Place(200, 2000, 0, 100, 1920, 1180, 8)
	AssertEqual(100, At.Y, "a banner taller than the work area starts at its top")
}
Test("notice banner: it stays inside the work area (notice-banner-window)", _NBW_PlaceStaysInTheWorkArea)

_NBW_WorkArea() {
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	Window := Gui()
	Window.Show("Hide x" . Left + 20 . " y" . Top + 20 . " w100 h50")
	Handle := Window.Hwnd
	try {
		for Hwnd in [0, Handle] {
			Area := _NoticeBanner_WorkArea(Hwnd)
			AssertEqual(Left . "," . Top . "," . Right . "," . Bottom,
				Area.L . "," . Area.T . "," . Area.R . "," . Area.B, "the work area of the primary monitor")
		}
	} finally Window.Destroy()
	AssertEqual(Bottom, _NoticeBanner_WorkArea(Handle).B, "a window that is gone falls back to the primary monitor")
}
Test("notice banner: its monitor is the window's, else the primary one (notice-banner-window)", _NBW_WorkArea)

_NBW_ShownAtTheTop() {
	_NBW_WithStyle(_NBW_ShownAtTheTopBody)
}
_NBW_ShownAtTheTopBody(Banner) {
	AssertFalse(Banner.IsVisible(), "nothing is up before the first line")
	Banner.Show("Chat mode")
	AssertTrue(Banner.IsVisible())
	Hwnd := Banner.Gui.Hwnd
	Scale := A_ScreenDPI / 96
	WinGetPos(&X, &Y, &W, &H, Hwnd)
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	AssertEqual(Left + (Right - Left - W) // 2, X, "centred on the work area")
	AssertEqual(Top + Round(23 * Scale), Y, "the shared screen margin below the top")
	AssertTrue(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int") != 0, "the line is on screen")
	AssertFalse(WinActive(Hwnd), "the banner never takes the keyboard")
	ExStyle := WinGetExStyle(Hwnd)
	AssertEqual(0xA8, ExStyle & 0xA8, "click-through, off the taskbar and above the others")
	AssertEqual(0, WinGetStyle(Hwnd) & 0xC00000, "no title bar")
	AssertEqual("123456", Banner.Gui.BackColor, "the shared background")
	for Control in Banner.Gui {
		AssertEqual("Chat mode", Control.Text)
		Control.GetPos(&TextX, &TextY, &TextW, &TextH)
		AssertEqual(30, TextX, "the shared padding on the left")
		AssertEqual(24, TextY, "the shared padding above")
		; Both paddings are rounded to the screen on their own, so the width is
		; compared in physical pixels, not in the scaled ones GetPos gives.
		ControlGetPos(, , &PhysicalW, , Control.Hwnd)
		AssertEqual(PhysicalW + 2 * Round(30 * Scale), W, "and on the right")
	}
}
Test("notice banner: one line at the top, through which clicks and keys pass (notice-banner-window)", _NBW_ShownAtTheTop)

_NBW_RoundedCorners() {
	_NBW_WithStyle(_NBW_RoundedCornersBody)
}
_NBW_RoundedCornersBody(Banner) {
	Banner.Show("Chat mode")
	Hwnd := Banner.Gui.Hwnd
	WinGetPos(, , &W, &H, Hwnd)
	Region := DllCall("Gdi32\CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
	try {
		AssertTrue(DllCall("GetWindowRgn", "Ptr", Hwnd, "Ptr", Region, "Int") > 0, "the banner is clipped")
		Inside := (X, Y) => DllCall("Gdi32\PtInRegion", "Ptr", Region, "Int", X, "Int", Y, "Int")
		Scale := A_ScreenDPI / 96
		Near := Round(3 * Scale), Far := Round(9 * Scale)
		AssertEqual(0, Inside(Near, Near), "the corner is cut by the shared radius")
		AssertEqual(1, Inside(Far, Far), "and by no more than it")
		AssertEqual(0, Inside(W - 1 - Near, H - 1 - Near), "the opposite corner too")
		AssertEqual(1, Inside(W // 2, 1), "the edges reach the window's own")
		AssertEqual(1, Inside(W - 3, H // 2))
	} finally DllCall("Gdi32\DeleteObject", "Ptr", Region)
}
Test("notice banner: the corners take the shared radius (notice-banner-window)", _NBW_RoundedCorners)

_NBW_OneLinePerOwner() {
	_NBW_WithStyle(_NBW_OneLinePerOwnerBody)
}
_NBW_OneLinePerOwnerBody(Banner) {
	Other := NoticeBanner()
	try {
		Banner.Show("First"), Other.Show("Other")
		First := Banner.Gui.Hwnd
		Banner.Show("First")
		AssertEqual(First, Banner.Gui.Hwnd, "the same line already up is left alone")
		Banner.Show("Second")
		AssertFalse(DllCall("IsWindow", "Ptr", First, "Int"), "a new line takes the old one down")
		Second := Banner.Gui.Hwnd
		Banner.Close()
		AssertFalse(Banner.IsVisible())
		AssertFalse(DllCall("IsWindow", "Ptr", Second, "Int"), "closing gives the window back")
		AssertTrue(Other.IsVisible(), "another owner keeps its line")
		Banner.Close()
		Banner.Show("Second")
		AssertTrue(Banner.IsVisible(), "a closed line can be shown again")
	} finally Other.Close()
}
Test("notice banner: one owner shows one line (notice-banner-window)", _NBW_OneLinePerOwner)

_NBW_Refusals() {
	_NBW_WithStyle(_NBW_RefusalsBody)
}
_NBW_RefusalsBody(Banner) {
	global UI_BG_HEX
	Refused := ""
	try Banner.Show("")
	catch ValueError as Err
		Refused := Err.Message
	AssertEqual("A notice banner needs a line to show.", Refused)
	Before := _Gui_ListOwn().Length
	UI_BG_HEX := "no such colour"
	AssertThrows(() => Banner.Show("Line"), "a window that cannot be built is reported")
	AssertFalse(Banner.IsVisible(), "and owns nothing")
	AssertEqual(Before, _Gui_ListOwn().Length, "its half-built window is destroyed")
}
Test("notice banner: an empty line and a failed window are refused (notice-banner-window)", _NBW_Refusals)
