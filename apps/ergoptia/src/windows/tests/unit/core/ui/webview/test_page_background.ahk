; tests/unit/core/ui/webview/test_page_background.ahk
;
; ==============================================================================
; MODULE: Page Window Appearance Tests
; DESCRIPTION:
; A window that holds a page has the page's appearance: its colour until the page
; is drawn, its native labels, the browser's blank canvas, and all of them again
; when the system changes.
; ==============================================================================

#Requires AutoHotkey v2.0

_PB_FollowsTheSystem() {
	for Role in [PageBackgroundOf, PageInkOf]
		for Dark in [true, false]
			AssertTrue(RegExMatch(Role(Dark), "^0x[0-9a-f]{6}$"), "a colour a Gui takes: " . Role(Dark))
	AssertTrue(Integer(PageBackgroundOf(true)) < 0x404040 && Integer(PageBackgroundOf(false)) > 0xE0E0E0,
		"one dark canvas, one light")
	AssertTrue(Integer(PageInkOf(true)) > 0xE0E0E0 && Integer(PageInkOf(false)) < 0x404040,
		"light text on the dark one, dark text on the light one")
	AssertTrue(WebView_AppsAreDark((Key, Name, Default) => 0))
	AssertFalse(WebView_AppsAreDark((Key, Name, Default) => 1))
	; A Windows older than its dark mode has no value: the page is light there.
	AssertFalse(WebView_AppsAreDark((Key, Name, Default) => Default))
}
Test("page background: a window waits in its page's own appearance (page-background-follows-system)", _PB_FollowsTheSystem)

; An open window kept the appearance it opened in when the system changed.
_PB_OpenWindowsChangeWithTheSystem() {
	global _WebView_DressedWindows, WEBVIEW_CANVAS_VARIABLE
	Saved := _WebView_DressedWindows, SavedCanvas := EnvGet(WEBVIEW_CANVAS_VARIABLE)
	_WebView_DressedWindows := Map()
	Open := Gui(), Closed := Gui()
	Open.Add("Text", , "label"), Open.Add("Button", , "button")
	try {
		WebView_DressWindow(Open, false), WebView_DressWindow(Closed, false)
		AssertEqual(Integer(PageBackgroundOf(false)), Integer("0x" . Open.BackColor))
		Closed.Destroy()
		AssertEqual(1, WebView_RefreshAppearance(true), "the closed window is left out")
		AssertEqual(Integer(PageBackgroundOf(true)), Integer("0x" . Open.BackColor), "the open window is dark")
		AssertEqual("0xFF" . SubStr(PageBackgroundOf(true), 3), EnvGet(WEBVIEW_CANVAS_VARIABLE),
			"the next browser waits on an opaque dark canvas")
		AssertEqual(1, _WebView_DressedWindows.Count, "the closed window is forgotten")
	} finally {
		Open.Destroy()
		_WebView_DressedWindows := Saved
		EnvSet(WEBVIEW_CANVAS_VARIABLE, SavedCanvas)
	}
}
Test("page background: the open windows change with the system (page-appearance-live)", _PB_OpenWindowsChangeWithTheSystem)
