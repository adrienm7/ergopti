; tests/unit/core/ui/webview/test_page_background.ahk
;
; ==============================================================================
; MODULE: Page Background Tests
; DESCRIPTION:
; A window shows the canvas of its page's appearance until the page is drawn:
; dark on a dark system, light on a light one, never one colour for both.
; ==============================================================================

#Requires AutoHotkey v2.0

_PB_FollowsTheSystem() {
	Dark := PageBackgroundOf(true), Light := PageBackgroundOf(false)
	for Colour in [Dark, Light]
		AssertTrue(RegExMatch(Colour, "^0x[0-9a-f]{6}$"), "a colour Gui.BackColor takes: " . Colour)
	AssertTrue(Integer(Dark) < 0x404040 && Integer(Light) > 0xE0E0E0, "one dark canvas, one light")
	AssertEqual(Dark, WebView_PageBackground((Key, Name, Default) => 0))
	AssertEqual(Light, WebView_PageBackground((Key, Name, Default) => 1))
	; A Windows older than its dark mode has no value: the page is light there.
	AssertEqual(Light, WebView_PageBackground((Key, Name, Default) => Default))
}
Test("page background: a window waits in its page's own appearance (page-background-follows-system)", _PB_FollowsTheSystem)
