; tests/unit/metrics/ui/test_widget_drawing.ahk

; ==============================================================================
; MODULE: Widget Graph Drawing Tests
; DESCRIPTION:
; Every call the graph makes to GDI+, with its exact coordinates and colors, and
; what a refused call stops: a frame that failed is never taken for a drawn one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk
#Include %A_ScriptDir%/support/metrics/native_recorder.ahk





; =========================
; =========================
; ======= 1/ Colors =======
; =========================
; =========================

_KLDR_Colours(Home) {
	WPMWidgetConst.COLOR_BG_MANUAL := "010203"
	for Row in [["#102030", 0x102030], ["a0B0c0", 0xA0B0C0], [" #FFFFFF ", 0xFFFFFF], ["", 0x010203], ["#12345", 0x010203],
		["1234567", 0x010203], ["12345G", 0x010203], ["##12345", 0x010203]]
		AssertEqual(Row[2], WPMWidget_HexToRgbInt(Row[1]), "colour <" . Row[1] . ">")
	AssertEqual(0xCC102030, _WPMWidget_Argb("102030", 0.8))
	AssertEqual(0x00102030, _WPMWidget_Argb("102030", 0))
	AssertEqual(0xFF102030, _WPMWidget_Argb("102030", 1))
	WPMWidgetConst.UNIT_DARKEN := 0.4
	AssertEqual("06336600", _WPMWidget_DarkenHex("1080FF") . "00")
	WPMWidgetConst.UNIT_DARKEN := 0.5
	AssertEqual("010280", _WPMWidget_DarkenHex("0103FF"), "half a step rounds up")
}
Test("Widget drawing: a color is read exactly, or the usual one is used (widget-drawing)",
	WidgetHome_Run.Bind(_KLDR_Colours))





; ==========================
; ==========================
; ======= 2/ A frame =======
; ==========================
; ==========================

; The look of the graph in these tests: no two values are the same.
_KLDR_Look() {
	WPMWidgetConst.GRAPH_PAD := 5, WPMWidgetConst.GRAPH_CORNER_R := 10
	WPMWidgetConst.GRAPH_BG := "#102030", WPMWidgetConst.GRAPH_BG_ALPHA := 0.8
	WPMWidgetConst.GRAPH_BORDER := "405060", WPMWidgetConst.GRAPH_BORDER_ALPHA := 0.4, WPMWidgetConst.GRAPH_BORDER_W := 3
	WPMWidgetConst.GRAPH_TEXT := "708090", WPMWidgetConst.GRAPH_FILL_ALPHA := 0.2
	WPMWidgetConst.GRAPH_LINE_ALPHA := 0.6, WPMWidgetConst.GRAPH_LINE_W := 2
	WPMWidgetConst.GRAPH_LABEL_PX := 15, WPMWidgetConst.GRAPH_SCALE_MAX := 120
	WPMWidget._gdip_font := 41, WPMWidget._gdip_fmt := 42
}

_KLDR_Path(Home) {
	Native := NativeRecorder(), Receipt := _WPMGdipNewFrameReceipt()
	AssertEqual(101, WPMWidget_MakeRoundRectPath(3, 4, 200, 100, 10, Receipt, Native))
	AssertEqual("CreatePath >101`nAddPathArc 101 3 4 20 20 180 90`nAddPathArc 101 183 4 20 20 270 90`n"
		. "AddPathArc 101 183 84 20 20 0 90`nAddPathArc 101 3 84 20 20 90 90`nClosePath 101", Native.Take())
	AssertEqual("1 path 101", Receipt["resources"].Length . " " . Receipt["resources"][1]["kind"] . " "
		. Receipt["resources"][1]["handle"])
}
Test("Widget drawing: the pill has its four corners (widget-drawing)", WidgetHome_Run.Bind(_KLDR_Path))

; The fixed part of a frame of 200 by 100: the pill, then the label.
_KLDR_Pill() {
	return "CreatePath >101`nAddPathArc 101 0 0 20 20 180 90`nAddPathArc 101 180 0 20 20 270 90`n"
		. "AddPathArc 101 180 80 20 20 0 90`nAddPathArc 101 0 80 20 20 90 90`nClosePath 101`n"
		. "CreateBrush " . 0xCC102030 . " >102`nFillPath 7 102 101`nCreatePen " . 0x66405060 . " 3 >103`nDrawPath 7 103 101`n"
}

_KLDR_Label(Brush, Text) {
	return "CreateBrush " . 0xFF708090 . " >" . Brush . "`nDrawString 7 " . Text . " 41 [0,0,200,30] 42 " . Brush
}

_KLDR_Frame(Home) {
	_KLDR_Look()
	Draw(Hist) {
		Native := NativeRecorder(), Receipt := _WPMGdipNewFrameReceipt()
		_WPMWidget_DrawFrame(200, 100, 1.0, "72 WPM", "A0B0C0", Hist, 7, Receipt, Native)
		return Native.Take() . "`n" . Receipt["resources"].Length
	}
	AssertEqual(_KLDR_Pill() . "SetClipPath 7 101`nCreateBrush " . 0x33A0B0C0 . " >104`n"
		. "FillPolygon 7 104 [5,95,100,65,195,35,195,95,5,95] 5`nCreatePen " . 0x99A0B0C0 . " 2 >105`n"
		. "DrawLines 7 105 [5,95,100,65,195,35] 3`nResetClip 7`n" . _KLDR_Label(106, "72 WPM") . "`n6", Draw([0, 60, 120]))
	for Hist in [[], [60]]
		AssertEqual(_KLDR_Pill() . _KLDR_Label(104, "72 WPM") . "`n4", Draw(Hist), "one sample draws no line")
	AssertTrue(InStr(Draw([120, 0]), "DrawLines 7 105 [5,35,195,95] 2") > 0, "two samples draw one")
	Native := NativeRecorder()
	_WPMWidget_DrawFrame(200, 100, 1.5, "72 WPM", "A0B0C0", [], 7, _WPMGdipNewFrameReceipt(), Native)
	AssertEqual("ScaleWorld 7 1.5", Native.Calls[1], "a larger widget is drawn larger")
}
Test("Widget drawing: a frame is drawn to the pixel (widget-drawing)", WidgetHome_Run.Bind(_KLDR_Frame))

_KLDR_FrameRefused(Home) {
	_KLDR_Look()
	for Row in [["ScaleWorld", "GdipScaleWorldTransform", 1], ["CreatePath", "GdipCreatePath for the WPM pill", 2],
		["AddPathArc", "first WPM pill arc", 3], ["ClosePath", "GdipClosePathFigure", 7],
		["CreateBrush", "GdipCreateSolidFill for the WPM background", 8], ["FillPath", "GdipFillPath for the WPM background", 9],
		["CreatePen", "GdipCreatePen1 for the WPM background", 10], ["DrawPath", "GdipDrawPath for the WPM background", 11],
		["SetClipPath", "GdipSetClipPath for the WPM graph", 12], ["FillPolygon", "GdipFillPolygon for the WPM area", 15],
		["DrawLines", "GdipDrawLines for the WPM line", 17], ["ResetClip", "GdipResetClip for the WPM graph", 17],
		["DrawString", "GdipDrawString for the WPM label", 19]] {
		Native := NativeRecorder(Row[1]), Message := ""
		try _WPMWidget_DrawFrame(200, 100, 2, "72", "A0B0C0", [0, 60], 7, _WPMGdipNewFrameReceipt(), Native)
		catch as Err
			Message := Err.Message
		AssertEqual(Row[2] . " failed with status 7", Message)
		AssertEqual(Row[3], Native.Calls.Length, Row[1] . " is the last call, but for the clip")
		if Row[1] == "FillPolygon" || Row[1] == "DrawLines"
			AssertEqual("ResetClip 7", Native.Calls.Pop(), "the clip never outlives the curve")
	}
}
Test("Widget drawing: the first refused call ends the frame (widget-drawing)", WidgetHome_Run.Bind(_KLDR_FrameRefused))

; The later calls of a kind that is refused at its nth use.
_KLDR_FrameRefusedLater(Home) {
	_KLDR_Look()
	for Row in [["AddPathArc", 2, "second WPM pill arc"], ["AddPathArc", 3, "third WPM pill arc"],
		["AddPathArc", 4, "fourth WPM pill arc"], ["CreateBrush", 2, "GdipCreateSolidFill for the WPM area"],
		["CreatePen", 2, "GdipCreatePen1 for the WPM line"], ["CreateBrush", 3, "GdipCreateSolidFill for the WPM label"]] {
		Native := _KLDR_Late(Row[1], Row[2]), Message := ""
		try _WPMWidget_DrawFrame(200, 100, 1, "72", "A0B0C0", [0, 60], 7, _WPMGdipNewFrameReceipt(), Native)
		catch as Err
			Message := Err.Message
		AssertEqual(Row[3] . " failed with status 7", Message)
	}
}

class _KLDR_Late extends NativeRecorder {
	__New(Name, Use) {
		super.__New()
		this.Name := Name, this.Left := Use
	}

	__Call(Name, Params) {
		if Name == this.Name && --this.Left == 0
			this.Refused := Name
		Answer := super.__Call(Name, Params)
		this.Refused := ""
		return Answer
	}
}
Test("Widget drawing: a later refusal names its own step (widget-drawing)", WidgetHome_Run.Bind(_KLDR_FrameRefusedLater))





; ==============================
; ==============================
; ======= 3/ The surface =======
; ==============================
; ==============================

; A hidden graph window of 300 by 150, and GDI+ taken for started.
_KLDR_WithWindow(Home, Body) {
	_KLDR_Look()
	WPMWidgetConst.GRAPH_W := 200, WPMWidgetConst.GRAPH_H := 100, WPMWidgetConst.COLOR_BG_IDLE := "1A1A2E"
	WPMWidget.scale := 1.5, WPMWidget._graph_hist := [], WPMWidget._graph_upload_refused := false
	WPMWidget._gdip_started := true, WPMWidget._gdip_frame_rendering := false, WPMWidget._gdip_frame_cleanup_debt := 0
	Window := WPMWidget_BuildGraph()
	try Body.Call(Window)
	finally {
		Window.Destroy()
		WPMWidget_ShutdownHandlers()
	}
}

_KLDR_Render(Home) {
	_KLDR_WithWindow(Home, _Body)
	_Body(Window) {
		Refused := "[ERROR] [WPMWidget] Graph frame upload refused by the native bitmap owner; the surface is not revealed."
		Render(Native) => WPMWidget_RenderGraph("72 WPM", "A0B0C0", Native)
		loop 2
			AssertEqual(false, Render(NativeRecorder()), "a window without a size receives nothing")
		AssertEqual(1, JournalHome_Logged(Home, Refused), "said once, not at each tick")
		AssertEqual(true, WPMWidget._graph_upload_refused)
		Window.Show("Hide w300 h150")
		Native := NativeRecorder()
		AssertEqual(true, Render(Native))
		AssertEqual(false, WPMWidget._graph_upload_refused)
		AssertEqual(false, WPMWidget._gdip_frame_rendering)
		Dpi := DllCall("GetDpiForWindow", "Ptr", Window.Hwnd, "UInt"), Scale := Dpi / 96 * 1.5
		AssertEqual("ScaleWorld 101 " . Format("{:g}", Scale), Native.Calls[4])
		AssertContains(Native.Take(), "DrawString 101 72 WPM 41 [0,0," . Format("{:g}", 300 / Scale) . ",30] 42 ")
		AssertFalse(DllCall("IsWindowVisible", "Ptr", Window.Hwnd), "drawing shows nothing")
	}
}
Test("Widget drawing: a frame reaches its window, a refused one is told once (widget-render)",
	WidgetHome_Run.Bind(_KLDR_Render))

_KLDR_RenderDebt(Home) {
	_KLDR_WithWindow(Home, _Body)
	_Body(Window) {
		Window.Show("Hide w300 h150")
		Render(Native) => WPMWidget_RenderGraph("72", "A0B0C0", Native)
		WPMWidget._gdip_frame_rendering := true
		Native := NativeRecorder()
		AssertEqual(false, Render(Native), "one frame at a time")
		AssertEqual("", Native.Take())
		AssertEqual(true, WPMWidget._gdip_frame_rendering, "the other frame is still running")
		WPMWidget._gdip_frame_rendering := false
		; A brush that cannot be released is owed until a later frame
		Message := ""
		try Render(NativeRecorder("DeleteBrush"))
		catch as Err
			Message := Err.Message
		AssertEqual("WPM GDI+ frame failed: native frame cleanup was refused", Message)
		AssertTrue(WPMWidget._gdip_frame_cleanup_debt is Map)
		AssertEqual(false, WPMWidget._gdip_frame_rendering)
		AssertEqual(false, Render(NativeRecorder("DeleteBrush")), "nothing is drawn over a debt")
		AssertTrue(WPMWidget._gdip_frame_cleanup_debt is Map)
		Native := NativeRecorder()
		AssertEqual(true, Render(Native))
		AssertEqual(0, WPMWidget._gdip_frame_cleanup_debt)
		AssertEqual("DeleteBrush 105", Native.Calls[1], "the debt is paid first")
		WPMWidget._graph_gui := false
		AssertEqual(false, Render(Native), "without a window there is no frame")
	}
}
Test("Widget drawing: what a frame could not release is owed (widget-render)", WidgetHome_Run.Bind(_KLDR_RenderDebt))
