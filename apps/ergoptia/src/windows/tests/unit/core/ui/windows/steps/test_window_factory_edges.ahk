; tests/unit/core/ui/windows/steps/test_window_factory_edges.ahk

; ==============================================================================
; MODULE: Window Factory Edge Tests
; DESCRIPTION:
; A window asked for without a name or options, one whose extended style only
; resembles the topmost one, one that refuses to go when the driver exits, and
; a text scale that is none.
; ==============================================================================

#Requires AutoHotkey v2.0

_WFE_Titled(Expected, Arguments*) {
	Window := Gui_Create(Arguments*)
	try AssertEqual(Expected, Window.Title)
	finally Window.Destroy()
}

_WFE_Creation() {
	_WFE_Titled(WindowTitle(""))
	_WFE_Titled(WindowTitle(""), "+Resize")
	; WS_EX_DLGMODALFRAME (0x1) and every style but WS_EX_TOPMOST (0x8) may be asked for.
	_WFE_Titled(WindowTitle("Framed"), "+E0x1", "Framed")
}
Test("window factory: a window needs neither name nor options (window-factory-edges)", _WFE_Creation)

_WFE_RefusalAtExit() {
	Held := Gui_Create("", "Held"), Free := Gui_Create("", "Free")
	Hwnd := Free.Hwnd
	Held.DefineProp("Destroy", { Call: (*) => Map()["still busy"] })
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertEqual(2, Gui_DestroyAll(() => [Held.Hwnd, Hwnd, 0]))
		AssertFalse(DllCall("IsWindow", "Ptr", Hwnd), "the one after it still goes")
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "A window could not be destroyed for the exit: ")
	} finally {
		LoggerClearTestSink()
		Held.DeleteProp("Destroy")
		Held.Destroy()
	}
}
Test("window factory: a window that refuses to go is told and holds no other (window-factory-edges)", _WFE_RefusalAtExit)

_WFE_ScaleRefusal() {
	Told := ""
	try Gui_FontOptions("s10", 99)
	catch ValueError as Err
		Told := Err.What . ": " . Err.Message
	AssertEqual("Gui_FontOptions: Gui_FontOptions: the text scale is a percentage of at least 100", Told)
}
Test("window factory: a refused text scale names the function called wrongly (window-factory-edges)", _WFE_ScaleRefusal)
