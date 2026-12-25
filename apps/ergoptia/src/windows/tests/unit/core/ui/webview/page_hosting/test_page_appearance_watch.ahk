; tests/unit/core/ui/webview/page_hosting/test_page_appearance_watch.ahk

; ==============================================================================
; MODULE: Page Window Appearance Watch Tests
; DESCRIPTION:
; The native parts beside a page follow the system's appearance: which registry
; value decides, the ink of the labels, the canvas of the browsers to come, and
; the one settings broadcast that redresses the open windows.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\timers_due.ahk

; Runs Body with no window dressed, then restores the list and the canvas.
_PAW_Isolated(Body) {
	global _WebView_DressedWindows, WEBVIEW_CANVAS_VARIABLE
	Saved := _WebView_DressedWindows, SavedCanvas := EnvGet(WEBVIEW_CANVAS_VARIABLE)
	_WebView_DressedWindows := Map()
	Window := Gui()
	try Body(Window)
	finally {
		Window.Destroy()
		_WebView_DressedWindows := Saved
		EnvSet(WEBVIEW_CANVAS_VARIABLE, SavedCanvas)
	}
}

; Runs Body and returns the log lines it wrote.
_PAW_Lines(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	return Lines
}

_PAW_Logged(Lines, Text) {
	for Line in Lines
		if InStr(Line, Text)
			return Line
	return ""
}

_PAW_ReadsTheAppsValue() {
	Asked := []
	Read(Key, Name, Default) {
		Asked.Push(Key, Name, Default)
		return 0
	}
	WebView_AppsAreDark(Read)
	AssertEqual("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", Asked[1])
	AssertEqual("AppsUseLightTheme", Asked[2], "the apps' value, not the taskbar's")
	AssertEqual(1, Asked[3], "a Windows without the value is light")
}
Test("page appearance: the apps' own light setting decides (page-appearance-watch)", _PAW_ReadsTheAppsValue)

; The colour a label asks its parent for (WM_CTLCOLORSTATIC), as 0xBBGGRR.
_PAW_LabelInk(Window, Label) {
	DeviceContext := DllCall("GetDC", "Ptr", Label.Hwnd, "Ptr")
	try {
		SendMessage(0x138, DeviceContext, Label.Hwnd, , Window.Hwnd)
		return DllCall("Gdi32\GetTextColor", "Ptr", DeviceContext, "UInt")
	} finally DllCall("ReleaseDC", "Ptr", Label.Hwnd, "Ptr", DeviceContext)
}

_PAW_LabelsTakeThePagesInk() {
	_PAW_Isolated(_PAW_LabelsTakeThePagesInkBody)
}
_PAW_LabelsTakeThePagesInkBody(Window) {
	Label := Window.Add("Text", , "label")
	WebView_DressWindow(Window, true)
	AssertEqual(0xF6F2EF, _PAW_LabelInk(Window, Label), "light ink on the dark canvas")
	AssertEqual("1C1E21", StrUpper(Window.BackColor))
	WebView_DressWindow(Window, false)
	AssertEqual(0x25201B, _PAW_LabelInk(Window, Label), "dark ink on the light canvas")
	AssertEqual("FFFFFF", StrUpper(Window.BackColor))
}
Test("page appearance: a native label takes the page's ink (page-appearance-watch)", _PAW_LabelsTakeThePagesInk)

_PAW_RefreshPublishesTheLightCanvas() {
	_PAW_Isolated(_PAW_RefreshPublishesTheLightCanvasBody)
}
_PAW_RefreshPublishesTheLightCanvasBody(Window) {
	AssertEqual(0, WebView_RefreshAppearance(false), "no window was dressed")
	AssertEqual("0xFFffffff", EnvGet("WEBVIEW2_DEFAULT_BACKGROUND_COLOR"), "an opaque white canvas")
	WebView_RefreshAppearance(true)
	AssertEqual("0xFF1c1e21", EnvGet("WEBVIEW2_DEFAULT_BACKGROUND_COLOR"), "an opaque dark canvas")
}
Test("page appearance: the next browser waits on the page's canvas (page-appearance-watch)",
	_PAW_RefreshPublishesTheLightCanvas)

; Dresses the window against the system, delivers one broadcast through Send and
; tells whether the window came back to the system's appearance.
_PAW_FollowsAfter(Window, Send) {
	SystemDark := WebView_AppsAreDark()
	WebView_DressWindow(Window, !SystemDark)
	Against := Window.BackColor
	Send()
	TestTimersDue(60)
	return Window.BackColor != Against
}

_PAW_OnlyTheColourBroadcastCounts() {
	_PAW_Isolated(_PAW_OnlyTheColourBroadcastCountsBody)
}
_PAW_OnlyTheColourBroadcastCountsBody(Window) {
	AssertFalse(_PAW_FollowsAfter(Window, () => _WebView_OnSettingChange(0, StrPtr("Policy"), 0x1A, 0)),
		"another setting changes nothing")
	AssertFalse(_PAW_FollowsAfter(Window, () => _WebView_OnSettingChange(0, 0, 0x1A, 0)),
		"a broadcast without a name changes nothing")
	Lines := _PAW_Lines(() => AssertTrue(
		_PAW_FollowsAfter(Window, () => _WebView_OnSettingChange(0, StrPtr("ImmersiveColorSet"), 0x1A, 0)),
		"the colour broadcast redresses the open window"))
	AssertTrue(_PAW_Logged(Lines, "The appearance changed: 1 page window(s) follow it.") != "", "the change is logged once dressed")
}
Test("page appearance: only the colour broadcast redresses the windows (page-appearance-watch)",
	_PAW_OnlyTheColourBroadcastCounts)

_PAW_WatchThenStop() {
	_PAW_Isolated(_PAW_WatchThenStopBody)
}
_PAW_WatchThenStopBody(Window) {
	Broadcast := () => SendMessage(0x1A, 0, StrPtr("ImmersiveColorSet"), , Window.Hwnd)
	EnvSet("WEBVIEW2_DEFAULT_BACKGROUND_COLOR", "")
	WebView_WatchAppearance()
	try {
		AssertEqual(WebView_AppsAreDark() ? "0xFF1c1e21" : "0xFFffffff", EnvGet("WEBVIEW2_DEFAULT_BACKGROUND_COLOR"),
			"the canvas is ready before any browser is created")
		AssertTrue(_PAW_FollowsAfter(Window, Broadcast), "a watched broadcast redresses the window")
	} finally WebView_StopWatchingAppearance()
	AssertFalse(_PAW_FollowsAfter(Window, Broadcast), "nothing is followed after the stop")
}
Test("page appearance: the watch starts with the canvas and ends at the stop (page-appearance-watch)", _PAW_WatchThenStop)

; A failed redress is reported, not thrown out of its timer.
_PAW_FailedFollowIsLogged() {
	_PAW_Isolated(_PAW_FailedFollowIsLoggedBody)
}
_PAW_FailedFollowIsLoggedBody(Window) {
	global _WebView_DressedWindows
	_WebView_DressedWindows["not a handle"] := true
	Lines := _PAW_Lines(_WebView_FollowSystemChange)
	Line := _PAW_Logged(Lines, "The page windows could not follow the appearance: ")
	AssertTrue(InStr(Line, "ERROR") > 0, "the refused redress is an error: " . Line)
}
Test("page appearance: a refused redress is logged as an error (page-appearance-watch)", _PAW_FailedFollowIsLogged)

; Windows refuses to theme a control that does not exist; the window still opens.
_PAW_RefusedThemeIsLogged() {
	Lines := _PAW_Lines(() => _WebView_SetControlTheme(0, true))
	Line := _PAW_Logged(Lines, "Windows refused a button's appearance (0x8")
	AssertTrue(RegExMatch(Line, "\(0x8[0-9A-F]{7}\)\.") > 0, "the refusal names its 32-bit code: " . Line)
	Window := Gui()
	try {
		Button := Window.Add("Button", , "button")
		for Dark in [true, false]
			AssertEqual(0, _PAW_Lines(_WebView_SetControlTheme.Bind(Button.Hwnd, Dark)).Length,
				"a live button takes the appearance silently")
	} finally Window.Destroy()
}
Test("page appearance: a refused button theme is logged (page-appearance-watch)", _PAW_RefusedThemeIsLogged)
