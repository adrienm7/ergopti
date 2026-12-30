; tests/fixtures/metrics/widget/surface_steps_body.ahk

; ==============================================================================
; MODULE: Widget Surface Steps Child
; DESCRIPTION:
; How the widget's windows are wired, when its drawing starts and stops, and what a
; frame that fails half way leaves. The windows are real and stay hidden; the drawing
; library and the upload are doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../metrics/ui/wpm/widget.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Identifiers {
	class ProductNames {
		static ByName := Map("app", "App")
	}
}

class WPMWidget {
	static scale := 1.0, visible := true, show_graph := true, _dragging := false
	static _gui := false, _graph_gui := false, _lbl_wpm := false, _lbl_unit := false, _lbl_strip := false
	static _gdip_started := false, _gdip_initializing := false, _gdip_cleanup_debt := 0, _gdip_module := 0, _gdip_token := 0
	static _gdip_family := 0, _gdip_font := 0, _gdip_fmt := 0, _gdip_frame_rendering := false, _gdip_frame_cleanup_debt := 0
	static _graph_upload_refused := false, _graph_hist := [10, 20]
}

class WPMWidgetConst {
	static W := 80, H := 60, H_NUMBER := 40, H_GAP := 2, H_UNIT := 18, NUMBER_FONT_SIZE := 20, UNIT_FONT_SIZE := 8, UNIT_DARKEN := 0.5
	static CORNER_R := 6, COLOR_BG_IDLE := "202020", COLOR_TXT_IDLE := "FFFFFF", COLOR_BG_MANUAL := "010203"
	static GRAPH_W := 200, GRAPH_H := 100, GRAPH_PAD := 4, GRAPH_CORNER_R := 8, GRAPH_LABEL_PX := 12, GRAPH_SCALE_MAX := 100
	static GRAPH_BG := "000001", GRAPH_BG_ALPHA := 1.0, GRAPH_BORDER := "000002", GRAPH_BORDER_ALPHA := 1.0, GRAPH_BORDER_W := 1
	static GRAPH_TEXT := "000003", GRAPH_FILL_ALPHA := 1.0, GRAPH_LINE_ALPHA := 1.0, GRAPH_LINE_W := 2
}

class _WPMGdipNative {
}

; The drawing library: hands out a handle per object, and refuses the FailAt-th.
class _WPMGdipFrameNative {
	static made := 0, failAt := 0

	static Create(&Handle) {
		if ++this.made == this.failAt
			return 3
		Handle := 100 + this.made
		return 0
	}
	static CreatePath(&Handle) => this.Create(&Handle)
	static CreateBrush(Colour, &Handle) => (Called("brush", Format("{:08X}", Colour)), this.Create(&Handle))
	static CreatePen(Colour, Width, &Handle) => (Called("pen", Format("{:08X}", Colour), Width), this.Create(&Handle))
	static ScaleWorld(Gfx, Scale) => (Called("scale", Round(Scale, 4)), 0)
	static __Call(Name, Args) => 0
}

t(Key) => Key
WMHandleOwnedByThisProcess(Hwnd) => Child.answers.Get("owned", true)
OnMessage(Message, Callback, Count := 1) => Called("listen", Message, Callback, Count)
WPMWidget_Px(Length) => Round(Length * WPMWidget.scale)
WPMWidget_SaveVisible(Visible, WriterFn, NotifyFn) => Called("save", Visible)
WPMWidget_Hide() => Called("hide")
PostMessage(Message, WParam, LParam, Control := "", Window := "") => Called("post", Message, WParam, LParam, Type(Window))
WPMWidget_SavePosition(X, Y, StoreFn, NotifyFn) => Called("place", X, Y)
_WPMWidget_ApplySurfaceGeometry(Window) => Called("put back", Type(Window))
_WPMGdipAcquire(LabelPx, Native) => Called("acquire", LabelPx)
_WPMGdipRelease(Receipt, Native) => Called("release", Receipt)
_WPMGdipFrameRelease(Receipt, Native) => Called("release-frame", Receipt)
_WPMGdipFrameRequireOk(Status, What) => 0
_WPMGdipFrameRequireCreated(Receipt, Kind, Status, Handle, What) {
	Child.answers["created"] := Kind . " " . Status . " " . Handle
	if Status != 0
		throw Error("refused")
}
_WPMGdipRunFrame(MemDC, DrawFn, Native) {
	try DrawFn.Call(1, Map(), Native)
	catch Error as Failure
		return Map("ok", false, "receipt", 0, "error", Failure.Message)
	return Map("ok", true, "receipt", 0, "error", "")
}
GR_DrawBitmap(Hwnd, DrawFn) {
	DrawFn.Call(1, 200, 100)
	return Called("upload")
}
; The one native question of a frame; the harness arms its own end through the same name.
DllCall(Name, Args*) => Name == "GetDpiForWindow" ? Child.answers["dpi"] : 0

Reset() {
	for Name in ["_gui", "_graph_gui", "_gdip_started", "_gdip_initializing", "_gdip_frame_rendering", "_graph_upload_refused"]
		WPMWidget.%Name% := false
	WPMWidget._gdip_cleanup_debt := 0, WPMWidget._gdip_frame_cleanup_debt := 0
	_WPMGdipFrameNative.made := 0, _WPMGdipFrameNative.failAt := 0
}





; ==========================
; ==========================
; ======= 2/ Windows =======
; ==========================
; ==========================

; What each window of Build listens to, control by control.
Listened(Build) {
	Seen := ""
	Listen(This, Event, Callback, *) => Seen .= Type(This) . " " . Event . " " . Callback.Name . ", "
	Gui.Prototype.DefineProp("OnEvent", {Call: Listen})
	Gui.Control.Prototype.DefineProp("OnEvent", {Call: Listen})
	try Window := Build.Call()
	finally {
		Gui.Prototype.DeleteProp("OnEvent")
		Gui.Control.Prototype.DeleteProp("OnEvent")
	}
	Window.Destroy()
	return Seen . Calls()
}

Case_Wired() {
	Same("Gui.Text Click WPMWidget_DragStart, Gui.Text Click WPMWidget_DragStart, Gui.Text Click WPMWidget_DragStart, "
		. "Gui Close WPMWidget_Close, listen 562 WPMWidget_DragEnd 1", Listened(WPMWidget_BuildCompact), "every part of the pill moves it")
	Same("Gui.Text Click WPMWidget_DragStart, Gui Close WPMWidget_Close, listen 562 WPMWidget_DragEnd 1", Listened(WPMWidget_BuildGraph))
}

Case_Closed() {
	Same(true, WPMWidget_Close(0))
	Same("save 0, hide", Calls())
}

; The person drags the pill: Windows moves it by its title bar, which it does not have.
Case_Dragged() {
	WPMWidget.show_graph := false, WPMWidget._dragging := false
	WPMWidget._gui := Surface("pill", 11)
	Same(true, WPMWidget_DragStart(0, 0))
	Same("post 161 2 0 Surface", Calls())
	Place(This, &X, &Y) => (X := 30, Y := 40)
	WPMWidget._gui := {GetPos: Place}
	Child.answers["place"] := false
	WPMWidget_DragEnd()
	Same("place 30 40, put back Object", Calls(), "a place that was not kept is given up on the screen too")
	WPMWidget.show_graph := true
}

; Windows can end a move while the driver may not be interrupted: writing the place
; down then waits for nothing, and the protection comes back as it was.
Case_DroppedProtected() {
	WPMWidget.show_graph := false
	Place(This, &X, &Y) => (X := 30, Y := 40)
	WPMWidget._gui := {GetPos: Place}
	Child.answers["place"] := (*) => (Child.answers["protected"] := A_IsCritical, true)
	KeepsCritical(Drop)
	Drop() {
		WPMWidget._dragging := true
		WPMWidget_DragEnd()
		Same("place 30 40", Calls())
		Same(0, Child.answers["protected"], "the place is written with the keyboard free")
	}
	WPMWidget.show_graph := true
}

Case_Region() {
	Child.answers["owned"] := false
	Same(false, _WPMWidget_ApplyRoundedRegion(1, 10, 10, 2))
	Same("debug WPMWidget Rounded region skipped: window 1 no longer exists.", Logs())
}

Case_Named() {
	Names := []
	Name(Window, Value) => _WPMWidget_NameForReaders({Hwnd: Window}, Value, () => true, (Hwnd, Text) => (Names.Push(Hwnd . "=" . Text), true))
	Name(12, "34"), Name(123, "4"), Name(123, "4")
	Same("12=34 menu.metrics.wpm_unit 123=4 menu.metrics.wpm_unit 2", Names[1] . " " . Names[2] . " " . Names.Length, "each window has its own name")
}





; ==========================
; ==========================
; ======= 3/ Drawing =======
; ==========================
; ==========================

Case_Started() {
	Whole := Map("module", 1, "token", 2, "family", 3, "font", 4, "format", 5), Inside := ""
	Child.answers["acquire"] := (*) => (Inside := WPMWidget_EnsureGdip(), Map("ok", true, "receipt", Whole))
	Same(true, WPMWidget_EnsureGdip())
	Same(false, Inside, "a second start waits for the first")
	Same("acquire 12", Calls())
	Same("1 0", WPMWidget._gdip_started . " " . WPMWidget._gdip_initializing)
	; Started by another thread between the first look and the lock
	Reset(), Looks := 0
	WPMWidget.DefineProp("_gdip_started", {Get: (*) => ++Looks > 1, Set: (*) => 0})
	try Same(true, WPMWidget_EnsureGdip())
	finally WPMWidget.DefineProp("_gdip_started", {Value: false})
	Same("", Calls())
}

; Two threads never see a library half taken, or a frame half begun.
Case_DrawnAlone() {
	Child.answers["acquire"] := Map("ok", true, "receipt", Map("module", 1, "token", 2, "family", 3, "font", 4, "format", 5))
	for Field in ["_gdip_module", "_gdip_initializing"] {
		Reset()
		Same(true, InOneStep(WPMWidget, Field, () => WPMWidget_EnsureGdip()), Field)
	}
	Drawable()
	Same(true, InOneStep(WPMWidget, "_gdip_frame_rendering", () => WPMWidget_RenderGraph("50", "ABCDEF")))
}

; Half a receipt: nothing is drawn with it, and what was taken is given back.
Case_StartedHalf() {
	for Released in [true, false] {
		Reset()
		Half := Map("module", 1)
		Child.answers["acquire"] := Map("ok", true, "receipt", Half), Child.answers["release"] := Released
		Same(false, WPMWidget_EnsureGdip())
		Same("acquire 12, release Map", Calls())
		Same(!Released, WPMWidget._gdip_cleanup_debt == Half, "what could not be given back is owed")
		Same("0 0", WPMWidget._gdip_started . " " . WPMWidget._gdip_initializing)
		Same(1, InStr(Logs(), "error WPMWidget GDI+ initialization failed — graph mode unavailable: "))
	}
}

; A graph window the driver believes it has, over a started library.
Drawable(Dpi := 96) {
	Reset()
	Child.answers["dpi"] := Dpi
	WPMWidget._graph_gui := {Hwnd: 7}, WPMWidget._gdip_started := true
}

Case_FrameSize() {
	for Dpi, Expected in Map(0, "", 71, "", 72, "scale 0.7500", 73, "scale 0.7604", 96, "", 192, "scale 2.0000") {
		Drawable(Dpi)
		WPMWidget_RenderGraph("50", "ABCDEF")
		Text := Calls()
		Same(Expected, InStr(Text, "scale") ? RegExReplace(SubStr(Text, InStr(Text, "scale")), ",.*") : "", "at " . Dpi)
	}
}

; The frame is drawn in the lengths of the canon, then enlarged as a whole.
Case_FrameLengths() {
	Drawable(192)
	_WPMGdipFrameNative.DefineProp("AddPathArc", {Call: (This, Path, X, Y, W, H, Start, Sweep) => (Called("arc", X, Y), 0)})
	try WPMWidget_RenderGraph("50", "ABCDEF")
	finally _WPMGdipFrameNative.DeleteProp("AddPathArc")
	Same("scale 2.0000, arc 0 0, arc 84 0, arc 84 34, arc 0 34", RegExReplace(Calls(), ", brush.*"), "200 by 100 points on the screen are 100 by 50")
}

Case_FrameAlone() {
	Drawable()
	Inside := ""
	Child.answers["upload"] := (*) => (Inside .= WPMWidget_RenderGraph("50", "ABCDEF"), true)
	Same(true, WPMWidget_RenderGraph("50", "ABCDEF"))
	Same("0 0", Inside . " " . WPMWidget._gdip_frame_rendering, "one frame is drawn at a time")
	Same("brush FF000001, pen FF000002 1, brush FFABCDEF, pen FFABCDEF 2, brush FF000003, upload", Calls())
}

Case_FrameRefused() {
	Drawable()
	Child.answers["upload"] := false
	loop 3
		Same(false, WPMWidget_RenderGraph("50", "ABCDEF"))
	Same("error WPMWidget Graph frame upload refused by the native bitmap owner; the surface is not revealed.", Logs(), "it is said once")
	Child.answers["upload"] := true
	Same(true, WPMWidget_RenderGraph("50", "ABCDEF"))
	Child.answers["upload"] := false
	WPMWidget_RenderGraph("50", "ABCDEF")
	Same(true, InStr(Logs(), "upload refused") > 0, "and again after a frame that was shown")
}

; An object that was not made has no handle to give back.
Case_NotMade() {
	for Kind in ["path", "brush", "pen", "brush", "pen", "brush"] {
		Drawable()
		_WPMGdipFrameNative.failAt := A_Index
		try WPMWidget_DrawGraph(1, 200, 100, "50", "ABCDEF", [10, 20], Map())
		Same(Kind . " 3 0", Child.answers["created"], "object " . A_Index)
	}
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)
Child_RunCases(Reset, Case_Wired, Case_Closed, Case_Dragged, Case_DroppedProtected, Case_Region, Case_Named, Case_Started, Case_DrawnAlone,
	Case_StartedHalf, Case_FrameSize, Case_FrameLengths, Case_FrameAlone,
	Case_FrameRefused, Case_NotMade)
