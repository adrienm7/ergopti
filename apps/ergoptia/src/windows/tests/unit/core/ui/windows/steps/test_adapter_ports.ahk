; tests/unit/core/ui/windows/steps/test_adapter_ports.ahk

; ==============================================================================
; MODULE: Window Adapter Ports
; DESCRIPTION:
; Each door the shared contract names opens on the adapter's own function, and the
; first Windows that takes a dark title bar is the May 2020 one.
; ==============================================================================

#Requires AutoHotkey v2.0

_WAPT_Doors() {
	global ADAPTER_GRAPHICS_RENDERER, ADAPTER_TOOLTIP_RENDERER
	for Row in [
		[ADAPTER_GRAPHICS_RENDERER, Map("createWindow", GR_CreateWindow, "destroyWindow", GR_DestroyWindow,
			"drawBitmap", GR_DrawBitmap, "hide", GR_Hide, "show", GR_Show)],
		[ADAPTER_TOOLTIP_RENDERER, Map("hide", TooltipRHide, "isVisible", TooltipRIsVisible, "show", TooltipRShow,
			"updateElement", TooltipRUpdateElement)]
	] {
		for Name, Fn in Row[2]
			AssertTrue(Row[1].Has(Name) && Row[1][Name] == Fn, "the port's " . Name)
		AssertEqual(Row[2].Count, Row[1].Count, "and no other door")
	}
}
Test("window adapters: each port offers the doors of its contract (window-adapter-ports)", _WAPT_Doors)

_WAPT_DarkCaption() {
	global WEBVIEW_DARK_CAPTION_BUILD
	AssertTrue(VerCompare("10.0.18363", WEBVIEW_DARK_CAPTION_BUILD) < 0, "Windows 10 1909 keeps its light title bar")
	AssertTrue(VerCompare("10.0.19041", WEBVIEW_DARK_CAPTION_BUILD) >= 0, "Windows 10 2004 takes the dark one")
}
Test("page background: the dark title bar starts with Windows 10 2004 (window-adapter-ports)", _WAPT_DarkCaption)
