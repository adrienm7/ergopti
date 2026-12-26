; tests/unit/metrics/ui/test_widget_surfaces.ahk

; ==============================================================================
; MODULE: Widget Surface Tests
; DESCRIPTION:
; The pill and the graph window as they are built, always hidden, then what their
; close, their drag and a screen reader do. The controls' options are recorded on
; their way to the real, hidden windows.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk





; ==========================
; ==========================
; ======= 1/ Windows =======
; ==========================
; ==========================

; Runs Body(Options) with the canon loaded at a size of 1.5; Options receives each
; font and text a window is given. No window of the body is shown.
_KLSF_Build(Home, Body) {
	AssertTrue(WPMWidget_LoadSharedConst())
	WPMWidgetConst.COLOR_BG_IDLE := "1A1A2E", WPMWidgetConst.COLOR_TXT_IDLE := "555577", WPMWidget.scale := 1.5
	Options := [], Text := Gui.Prototype.GetOwnPropDesc("AddText"), Font := Gui.Prototype.GetOwnPropDesc("SetFont")
	Gui.Prototype.DefineProp("AddText", {Call: (This, Given*) => (Options.Push("text " . Given[1] . "|" . Given[2]), (Text.Call)(This, Given*))})
	Gui.Prototype.DefineProp("SetFont", {Call: (This, Given*) => (Options.Push("font " . Given[1] . "|" . Given[2]), (Font.Call)(This, Given*))})
	try Body.Call(Options)
	finally {
		Gui.Prototype.DefineProp("AddText", Text), Gui.Prototype.DefineProp("SetFont", Font)
		for Window in [WPMWidget._gui, WPMWidget._graph_gui]
			if Window is Gui
				Window.Destroy()
		WPMWidget._gui := false, WPMWidget._graph_gui := false
		WPMWidget_ShutdownHandlers()
	}
}

; The styles that make a frameless window above the others, out of the task bar.
_KLSF_Styles(Window) {
	Style := DllCall("GetWindowLongW", "Ptr", Window.Hwnd, "Int", -16, "UInt")
	Extended := DllCall("GetWindowLongW", "Ptr", Window.Hwnd, "Int", -20, "UInt")
	return ((Style & 0xC00000) == 0xC00000 ? "caption " : "") . (Style & 0x10000000 ? "visible " : "") . (Extended & 8 ? "top " : "")
		. (Extended & 0x80 ? "tool " : "") . (Extended & 0x80000 ? "layered" : "")
}

_KLSF_Pill(Home) {
	_KLSF_Build(Home, _Body)
	_Body(Options) {
		Window := WPMWidget_BuildCompact()
		for Expected in ["font s30 w700 c555577|Segoe UI", "text x0 y0 w120 h66 Center BackgroundTrans +0x200|—", "font s1|Segoe UI",
			"text x0 y72 w120 h30 Background0a0a12|", "font s12 w600 c555577|Segoe UI",
			"text x0 y72 w120 h30 Center BackgroundTrans|" . t("menu.metrics.wpm_unit")]
			AssertEqual(Expected, Options[A_Index])
		AssertEqual(6, Options.Length)
		AssertEqual("top tool layered", _KLSF_Styles(Window))
		AssertEqual(Identifiers.ProductNames.ByName["app"] . " WPM", Window.Title)
		AssertEqual("1A1A2E 0 0", Window.BackColor . " " . Window.MarginX . " " . Window.MarginY)
		AssertEqual(true, WPMWidget._gui == Window)
		AssertEqual("— " . t("menu.metrics.wpm_unit") . " ", WPMWidget._lbl_wpm.Value . " " . WPMWidget._lbl_unit.Value . " "
			. WPMWidget._lbl_strip.Value)
		Region := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
		try {
			AssertTrue(DllCall("GetWindowRgn", "Ptr", Window.Hwnd, "Ptr", Region) > 1, "the pill is cut to its shape")
			Inside(X, Y) => DllCall("PtInRegion", "Ptr", Region, "Int", X, "Int", Y)
			AssertEqual("1 0 0 0", Inside(60, 50) . " " . Inside(1, 1) . " " . Inside(118, 100) . " " . Inside(60, 103))
			AssertEqual("0 1", Inside(3, 3) . " " . Inside(6, 6), "a corner of 15")
		} finally DllCall("DeleteObject", "Ptr", Region)
	}
}
Test("Widget surfaces: the pill is built hidden, at the widget's size (widget-surface)",
	WidgetHome_Run.Bind(_KLSF_Pill))

_KLSF_Graph(Home) {
	_KLSF_Build(Home, _Body)
	_Body(Options) {
		Window := WPMWidget_BuildGraph()
		AssertEqual("1 text x0 y0 w324 h108 BackgroundTrans|", Options.Length . " " . Options[1])
		AssertEqual("top tool layered", _KLSF_Styles(Window))
		AssertEqual(Identifiers.ProductNames.ByName["app"] . " WPM Graph", Window.Title)
		AssertEqual("1A1A2E 0 0", Window.BackColor . " " . Window.MarginX . " " . Window.MarginY)
		AssertEqual(true, WPMWidget._graph_gui == Window)
		Bar := _WPMWidget_NewOverlayGui("a bar", false)
		try AssertEqual("top tool ", _KLSF_Styles(Bar), "a bar of plain controls is not layered")
		finally Bar.Destroy()
	}
}
Test("Widget surfaces: the graph is built hidden, whole under the pointer (widget-surface)",
	WidgetHome_Run.Bind(_KLSF_Graph))

; Another thread builds the same surface while this one does: the first published stays.
_KLSF_BuildRace(Home) {
	_KLSF_Build(Home, _Body)
	_Body(Options) {
		for Row in [["_gui", WPMWidget_BuildCompact], ["_graph_gui", WPMWidget_BuildGraph]] {
			Other := {Hwnd: 0}, Mine := 0, Name := Row[1]
			Text := Gui.Prototype.GetOwnPropDesc("AddText")
			Gui.Prototype.DefineProp("AddText", {Call: (This, Given*) => (Mine := This, WPMWidget.%Name% := Other, (Text.Call)(This, Given*))})
			try AssertEqual(false, Row[2].Call())
			finally Gui.Prototype.DefineProp("AddText", Text)
			AssertEqual(true, WPMWidget.%Name% == Other)
			AssertThrows(() => Mine.Hwnd, "the late window is destroyed")
			; A window that cannot be finished is destroyed too, and the failure is not hidden
			WPMWidget.%Name% := false
			Refuse(This, Given*) {
				Mine := This
				throw Error("no more controls")
			}
			Gui.Prototype.DefineProp("AddText", {Call: Refuse})
			Message := ""
			try Row[2].Call()
			catch as Err
				Message := Err.Message
			finally Gui.Prototype.DefineProp("AddText", Text)
			AssertEqual("no more controls 0", Message . " " . WPMWidget.%Name%)
			AssertThrows(() => Mine.Hwnd)
		}
	}
}
Test("Widget surfaces: one that is not published is destroyed (widget-surface)", WidgetHome_Run.Bind(_KLSF_BuildRace))





; ==========================
; ==========================
; ======= 2/ Closing =======
; ==========================
; ==========================

_KLSF_Close(Home) {
	Order := "", Window := {Hide: (This) => Order .= "window "}
	Hide := () => Order .= "hide" . WPMWidget.visible . A_IsCritical . " "
	Fail(*) {
		throw Error("it broke")
	}
	WPMWidget.visible := true, Home.Accept := 0
	AssertEqual(true, WPMWidget_Close(Window, Home.Writer, Home.Notify, Hide), "Windows never hides it by itself")
	AssertEqual("1", Order . WPMWidget.visible, "a choice that is not saved closes nothing")
	Home.Accept := 1
	WidgetHome_KeepsCritical(() => AssertEqual(true, WPMWidget_Close(Window, Home.Writer, Home.Notify, Hide)))
	AssertEqual("hide00 hide00 ", Order)
	AssertEqual("wpm_widget_visible=0", Home.Writes[2])
	Order := ""
	AssertEqual(true, WPMWidget_Close(Window, Home.Writer, Home.Notify, Fail))
	AssertEqual("window ", Order, "the window itself is hidden")
	AssertEqual(1, JournalHome_Logged(Home,
		"[ERROR] [WPMWidget] Could not hide the widget after its close preference was persisted: it broke."))
	AssertEqual(0, JournalHome_Logged(Home, "native close fallback"))
	AssertEqual(true, WPMWidget_Close({Hide: Fail}, Home.Writer, Home.Notify, Fail))
	AssertEqual(1, JournalHome_Logged(Home,
		"[ERROR] [WPMWidget] Could not apply the native close fallback after persistence: it broke."))
}
Test("Widget surfaces: a close is saved, then hides (widget-close)", WidgetHome_Run.Bind(_KLSF_Close))





; ===========================
; ===========================
; ======= 3/ Dragging =======
; ===========================
; ===========================

_KLSF_DragStart(Home) {
	Posted := []
	Post := (Args*) => Posted.Push(Args[1] . " " . Args[2] . " " . Args[3] . " " . Args[4] . " " . A_IsCritical)
	WPMWidget._dragging := false
	AssertEqual(false, WPMWidget_DragStart(0, 0, Post), "there is no surface")
	WPMWidget._gui := "pill", WPMWidget._graph_gui := "graph"
	AssertEqual(true, WPMWidget_DragStart(0, 0, Post))
	AssertEqual(true, WPMWidget._dragging)
	AssertEqual(false, WPMWidget_DragStart(0, 0, Post), "one drag at a time")
	WPMWidget._dragging := false, WPMWidget.show_graph := true
	WidgetHome_KeepsCritical(() => (WPMWidget_DragStart(0, 0, Post), WPMWidget._dragging := false))
	AssertEqual(3, Posted.Length)
	AssertTrue(RegExMatch(Posted[1], "\A" . 0xA1 . " 2 0 pill [1-9]") > 0, Posted[1])
	AssertTrue(InStr(Posted[2], 0xA1 . " 2 0 graph ") == 1, Posted[2])
}
Test("Widget drag: Windows moves the surface that shows (widget-drag)", WidgetHome_Run.Bind(_KLSF_DragStart))

_KLSF_DragEnd(Home) {
	WPMWidgetConst.W := 80, WPMWidgetConst.H := 68, WPMWidgetConst.GRAPH_W := 216, WPMWidgetConst.GRAPH_H := 72, WPMWidget.scale := 1.5
	At(X, Y) => {GetPos: (This, &Left, &Top) => (Left := X, Top := Y)}
	Pill := At(300, 400), Moved := []
	End := () => WPMWidget_DragEnd(, , , , (Window) => Moved.Push(Window), Home.Keep, Home.Notify)
	WPMWidget._gui := Pill, WPMWidget._graph_gui := At(500, 600), WPMWidget._dragging := false
	End()
	AssertEqual("none", WidgetHome_Stored(Home), "a move that is not a drag stores nothing")
	WPMWidget._dragging := true
	WidgetHome_KeepsCritical(End)
	AssertEqual("300,400 0 0", WidgetHome_Stored(Home) . " " . WPMWidget._dragging . " " . Home.Criticals[1])
	WPMWidget.show_graph := true, WPMWidget._dragging := true
	End()
	AssertEqual("704,606", WidgetHome_Stored(Home), "the graph stores the place of its pill")
	WPMWidget.show_graph := false, WPMWidget._dragging := true, Home.StoreAccept := false
	End()
	AssertEqual("1 1", Moved.Length . " " . (Moved[1] == Pill), "a refused place puts the window back")
	AssertEqual("704,606", WPMWidget.pos_x . "," . WPMWidget.pos_y)
	Fail(*) {
		throw Error("it broke")
	}
	WPMWidget._dragging := true
	WPMWidget_DragEnd(, , , , Fail, Home.Keep, Home.Notify)
	AssertEqual(1, JournalHome_Logged(Home,
		"[ERROR] [WPMWidget] Could not restore the widget after its dragged position was refused: it broke."))
	WPMWidget._gui := false, WPMWidget._dragging := true, Home.Notices := []
	End()
	AssertEqual("0 0", WPMWidget._dragging . " " . Home.Notices.Length, "a surface that went ends the drag")
}
Test("Widget drag: the place is stored where the drag ends (widget-drag)", WidgetHome_Run.Bind(_KLSF_DragEnd))

; The end of a move reaches the widget as a message of its window.
_KLSF_MoveMessage(Home) {
	for Build in [WPMWidget_BuildCompact, WPMWidget_BuildGraph]
		_KLSF_Build(Home, _KLSF_HearsTheEnd.Bind(Build))
}

_KLSF_HearsTheEnd(Build, Options) {
	Window := Build.Call()
	Ended() {
		; Without the surface of its mode the handler only ends the drag
		WPMWidget._dragging := true, WPMWidget.show_graph := Build == WPMWidget_BuildCompact
		DllCall("SendMessageW", "Ptr", Window.Hwnd, "UInt", 0x232, "Ptr", 0, "Ptr", 0)
		return !WPMWidget._dragging
	}
	AssertEqual(true, Ended() ? true : false, Build.Name)
	WPMWidget_ShutdownHandlers()
	AssertEqual(false, Ended() ? true : false, "an ending driver listens no more")
}
Test("Widget drag: the end of a move is heard until the driver ends (widget-drag)",
	WidgetHome_Run.Bind(_KLSF_MoveMessage))





; ==================================
; ==================================
; ======= 4/ Region and name =======
; ==================================
; ==================================

_KLSF_Region(Home) {
	Window := Gui(), Asked := ""
	Gone(Options, Hwnd) {
		Window.Destroy()
		throw TargetError("gone")
	}
	Hwnd := Window.Hwnd
	try {
		AssertEqual(true, _WPMWidget_ApplyRoundedRegion(Hwnd, 80, 40, 16, (Options, Given) => Asked := Options . "|" . Given))
		AssertEqual("0-0 w80 h40 r16-16|" . Hwnd, Asked)
		AssertEqual(false, _WPMWidget_ApplyRoundedRegion(Hwnd, 80, 40, 16, Gone))
		AssertEqual(1, JournalHome_Logged(Home,
			"[DEBUG] [WPMWidget] Rounded region skipped: window " . Hwnd . " closed while the region was applied."))
		AssertEqual(false, _WPMWidget_ApplyRoundedRegion(Hwnd, 80, 40, 16))
		AssertEqual(1, JournalHome_Logged(Home, "[DEBUG] [WPMWidget] Rounded region skipped: window " . Hwnd . " no longer exists."))
	} finally try Window.Destroy()
	for Bad in [0, -1, "5", ""] {
		Message := ""
		try _WPMWidget_ApplyRoundedRegion(Bad, 80, 40, 16)
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("The WPM region target must be a positive HWND, got " . Type(Bad) . ".", Message)
	}
}
Test("Widget surfaces: a shape is given to a window that is still ours (widget-region)",
	WidgetHome_Run.Bind(_KLSF_Region))

_KLSF_Name() {
	Named := [], Reader := true, Accepts := true, Unit := " " . t("menu.metrics.wpm_unit")
	Name(Window, Value) => _WPMWidget_NameForReaders(Window, Value, () => Reader, (Hwnd, Text) => (Named.Push(Hwnd . Text), Accepts))
	Pill := {Hwnd: 1}, Graph := {Hwnd: 2}
	Reader := false
	AssertEqual(false, Name(Pill, "72"))
	Reader := true
	AssertEqual(false, Name(0, "72"), "there is no window")
	AssertEqual(true, Name(Pill, "72"))
	AssertEqual(false, Name(Pill, "72"), "the same speed is not said again")
	AssertEqual(true, Name(Graph, "72"), "another window has no name yet")
	Accepts := false
	AssertEqual(false, Name(Graph, "73"))
	Accepts := true
	AssertEqual(true, Name(Graph, "73"), "a refused name is given again")
	Reader := false
	AssertEqual(false, Name(Graph, "73"))
	Reader := true
	AssertEqual(true, Name(Graph, "73"), "a reader that starts again hears it")
	Expected := ["172", "272", "273", "273", "273"]
	AssertEqual(Expected.Length, Named.Length)
	for Text in Expected
		AssertEqual(Text . Unit, Named[A_Index])
	Reader := false
	Name(0, "")
}
Test("Widget surfaces: a screen reader hears the speed that is drawn (widget-name)", _KLSF_Name)
