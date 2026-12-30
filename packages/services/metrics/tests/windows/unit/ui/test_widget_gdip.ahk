; tests/unit/metrics/ui/test_widget_gdip.ahk

; ==============================================================================
; MODULE: Widget GDI+ Ownership Tests
; DESCRIPTION:
; What the graph's GDI+ adapters set on the real library, read back from it, and
; who owns each handle after a refusal at every step of the start and of a frame.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk
#Include %A_ScriptDir%/support/metrics/native_recorder.ahk





; ==============================
; ==============================
; ======= 1/ The library =======
; ==============================
; ==============================

; One value the library holds: Name is a "Get" function taking the handle and a pointer.
_KLGD_Get(Name, Handle, Kind := "Int") {
	Value := 0
	AssertEqual(0, DllCall("gdiplus\" . Name, "Ptr", Handle, Kind . "*", &Value), Name)
	return Value
}

; Starts the library through the adapters, with the first font this computer has: a
; test computer may have neither of the two the widget asks for, or no font at all.
; @returns {Map} The receipt of what was taken; its font is 0 without any font.
_KLGD_StartLibrary() {
	Native := _WPMGdipNative, Receipt := _WPMGdipNewReceipt(), Input := Buffer(24, 0)
	Token := 0, Family := 0, Font := 0, Format_ := 0
	AssertEqual("0 0 0 0 0", Receipt["module"] . " " . Receipt["token"] . " " . Receipt["family"] . " " . Receipt["font"] . " "
		. Receipt["format"])
	Receipt["module"] := Native.LoadModule()
	AssertTrue(Receipt["module"] is Integer && Receipt["module"] != 0)
	NumPut("UInt", 1, Input)
	AssertEqual(0, Native.Startup(Input, &Token))
	Receipt["token"] := Token
	for Name in ["Segoe UI", "Arial", "Tahoma"]
		if Native.CreateFamily(Name, &Family) == 0
			break
	Receipt["family"] := Family
	if Family
		AssertEqual(0, Native.CreateFont(Family, 15, &Font))
	Receipt["font"] := Font
	AssertEqual(0, Native.CreateFormat(&Format_))
	Receipt["format"] := Format_
	AssertEqual("0 0", Native.SetFormatAlign(Format_) . " " . Native.SetFormatLineAlign(Format_))
	return Receipt
}

; Runs Body(Graphics) over a bitmap in memory of 60 by 40, GDI+ being started.
_KLGD_WithGraphics(Body) {
	Receipt := _KLGD_StartLibrary()
	Dc := DllCall("Gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
	Info := Buffer(40, 0)
	NumPut("UInt", 40, "Int", 60, "Int", -40, "UShort", 1, "UShort", 32, Info)
	Bitmap := DllCall("Gdi32\CreateDIBSection", "Ptr", Dc, "Ptr", Info, "UInt", 0, "Ptr*", &Pixels := 0, "Ptr", 0, "UInt", 0, "Ptr")
	Before := DllCall("Gdi32\SelectObject", "Ptr", Dc, "Ptr", Bitmap, "Ptr")
	Graphics := 0, Deleted := 0
	try {
		AssertEqual(0, _WPMGdipFrameNative.CreateGraphics(Dc, &Graphics))
		Body.Call(Graphics, Receipt, (X, Y) => NumGet(Pixels, (Y * 60 + X) * 4, "UInt"))
	} finally {
		if Graphics
			Deleted := _WPMGdipFrameNative.DeleteGraphics(Graphics)
		DllCall("Gdi32\SelectObject", "Ptr", Dc, "Ptr", Before)
		DllCall("Gdi32\DeleteObject", "Ptr", Bitmap), DllCall("Gdi32\DeleteDC", "Ptr", Dc)
		AssertTrue(_WPMGdipRelease(Receipt))
	}
	AssertEqual(0, Deleted, "the library takes the surface back")
}

_KLGD_Settings() {
	_KLGD_WithGraphics(_Body)
	_Body(Graphics, Receipt, Pixel) {
		Native := _WPMGdipFrameNative
		AssertEqual("0 0 0", Native.SetSmoothing(Graphics) . " " . Native.SetTextRendering(Graphics) . " " . Native.ScaleWorld(Graphics, 1.5))
		AssertEqual(4, _KLGD_Get("GdipGetSmoothingMode", Graphics), "smooth edges")
		AssertEqual(4, _KLGD_Get("GdipGetTextRenderingHint", Graphics), "smooth text without color fringes")
		Matrix := 0, Values := Buffer(24)
		DllCall("gdiplus\GdipCreateMatrix", "Ptr*", &Matrix)
		DllCall("gdiplus\GdipGetWorldTransform", "Ptr", Graphics, "Ptr", Matrix)
		DllCall("gdiplus\GdipGetMatrixElements", "Ptr", Matrix, "Ptr", Values)
		DllCall("gdiplus\GdipDeleteMatrix", "Ptr", Matrix)
		AssertEqual("[1.5,0,0,1.5,0,0]", NativeRecorder.Spell(Values))
		AssertEqual(1, _KLGD_Get("GdipGetStringFormatAlign", Receipt["format"]), "centred")
		AssertEqual(1, _KLGD_Get("GdipGetStringFormatLineAlign", Receipt["format"]))
		Pen := 0, Brush := 0
		AssertEqual(0, Native.CreatePen(0x80102030, 3, &Pen))
		AssertEqual(0x80102030, _KLGD_Get("GdipGetPenColor", Pen, "UInt"))
		AssertEqual(3.0, _KLGD_Get("GdipGetPenWidth", Pen, "Float"))
		AssertEqual(2, _KLGD_Get("GdipGetPenUnit", Pen))
		AssertEqual(0, Native.DeletePen(Pen))
		AssertEqual(0, Native.CreateBrush(0x80102030, &Brush))
		AssertEqual(0x80102030, _KLGD_Get("GdipGetSolidFillColor", Brush, "UInt"))
		AssertEqual(0, Native.DeleteBrush(Brush))
	}
}
Test("Widget GDI+: the library holds what the adapters set (widget-gdip-native)", _KLGD_Settings)

_KLGD_Shapes() {
	_KLGD_WithGraphics(_Body)
	_Body(Graphics, Receipt, Pixel) {
		Native := _WPMGdipFrameNative, Path := 0, Brush := 0, Pen := 0
		AssertEqual(0, Native.CreatePath(&Path))
		; A half disc, closed: its middle is filled, its other half is not
		AssertEqual(0, Native.AddPathArc(Path, 0, 0, 20, 20, 0, 180))
		AssertEqual(0, Native.ClosePath(Path))
		Native.CreateBrush(0xFF112233, &Brush), Native.CreatePen(0xFF445566, 1, &Pen)
		AssertEqual(0, Native.FillPath(Graphics, Brush, Path))
		AssertEqual("112233 0", Format("{:x} {:x}", Pixel(10, 14) & 0xFFFFFF, Pixel(10, 5)))
		AssertEqual(0, Native.DrawPath(Graphics, Pen, Path))
		AssertEqual("445566", Format("{:x}", Pixel(10, 20) & 0xFFFFFF), "the outline")
		Square := Buffer(32)
		NumPut("Float", 0, "Float", 0, "Float", 60, "Float", 0, "Float", 60, "Float", 40, "Float", 0, "Float", 40, Square)
		Native.DeleteBrush(Brush), Native.CreateBrush(0xFF778899, &Brush)
		AssertEqual(0, Native.SetClipPath(Graphics, Path))
		AssertEqual(0, Native.FillPolygon(Graphics, Brush, Square, 4))
		AssertEqual("778899 0", Format("{:x} {:x}", Pixel(10, 14) & 0xFFFFFF, Pixel(40, 30)), "only inside the clip")
		AssertEqual(0, Native.ResetClip(Graphics))
		AssertEqual(0, Native.FillPolygon(Graphics, Brush, Square, 4))
		AssertEqual("778899", Format("{:x}", Pixel(40, 30) & 0xFFFFFF))
		Line := Buffer(16)
		NumPut("Float", 30, "Float", 35, "Float", 50, "Float", 35, Line)
		AssertEqual(0, Native.DrawLines(Graphics, Pen, Line, 2))
		AssertEqual("445566", Format("{:x}", Pixel(40, 35) & 0xFFFFFF))
		AssertEqual("0 0 0", Native.DeletePath(Path) . " " . Native.DeletePen(Pen) . " " . Native.DeleteBrush(Brush))
	}
}
Test("Widget GDI+: shapes and clip reach the bitmap (widget-gdip-native)", _KLGD_Shapes)

; What a drawing holds already is kept, replaced or crossed as the widget means it.
_KLGD_Rules() {
	_KLGD_WithGraphics(_Body)
	_Body(Graphics, Receipt, Pixel) {
		Native := _WPMGdipFrameNative, Path := 0, Other := 0, Brush := 0
		AssertEqual(0, _KLGD_Get("GdipGetStringFormatFlags", Receipt["format"]), "written from left to right")
		Native.CreatePath(&Path), Native.CreatePath(&Other), Native.CreateBrush(0xFF112233, &Brush)
		AssertEqual(0, _KLGD_Get("GdipGetPathFillMode", Path), "a line crossed twice bounds a hole")
		Native.AddPathArc(Path, 0, 0, 20, 20, 0, 360), Native.AddPathArc(Other, 30, 0, 20, 20, 0, 360)
		Square := Buffer(64)
		loop 2
			NumPut("Float", 0, "Float", 0, "Float", 60, "Float", 0, "Float", 60, "Float", 40, "Float", 0, "Float", 40, Square, (A_Index - 1) * 32)
		AssertEqual(0, Native.FillPolygon(Graphics, Brush, Square, 8))
		AssertEqual(0, Pixel(40, 30), "an outline drawn twice holds nothing")
		AssertEqual("0 0", Native.SetClipPath(Graphics, Path) . " " . Native.SetClipPath(Graphics, Other))
		AssertEqual(0, Native.FillPolygon(Graphics, Brush, Square, 4))
		AssertEqual("0 112233", Format("{:x} {:x}", Pixel(10, 10), Pixel(40, 10) & 0xFFFFFF), "the last clip replaces the one before")
		Matrix := 0, Values := Buffer(24)
		DllCall("gdiplus\GdipTranslateWorldTransform", "Ptr", Graphics, "Float", 10, "Float", 4, "Int", 0)
		AssertEqual(0, Native.ScaleWorld(Graphics, 1.5))
		DllCall("gdiplus\GdipCreateMatrix", "Ptr*", &Matrix)
		DllCall("gdiplus\GdipGetWorldTransform", "Ptr", Graphics, "Ptr", Matrix)
		DllCall("gdiplus\GdipGetMatrixElements", "Ptr", Matrix, "Ptr", Values)
		DllCall("gdiplus\GdipDeleteMatrix", "Ptr", Matrix)
		AssertEqual("[1.5,0,0,1.5,10,4]", NativeRecorder.Spell(Values), "the origin stays where it was")
		Native.DeletePath(Path), Native.DeletePath(Other), Native.DeleteBrush(Brush)
	}
}
Test("Widget GDI+: what a drawing holds already is replaced, not added to (widget-gdip-native)", _KLGD_Rules)

_KLGD_Label() {
	_KLGD_WithGraphics(_Body)
	_Body(Graphics, Receipt, Pixel) {
		if !Receipt["font"]
			TestNotExecuted("GDI+ finds no font on this computer; install one of the widget's fonts.")
		Native := _WPMGdipFrameNative, Brush := 0, Rect := Buffer(16), Changed := 0
		AssertEqual(15.0, _KLGD_Get("GdipGetFontSize", Receipt["font"], "Float"))
		AssertEqual(0, _KLGD_Get("GdipGetFontStyle", Receipt["font"]))
		AssertEqual(2, _KLGD_Get("GdipGetFontUnit", Receipt["font"]), "in pixels")
		Native.CreateBrush(0xFFFFFFFF, &Brush)
		NumPut("Float", 25, "Float", 0, "Float", 35, "Float", 30, Rect)
		AssertEqual(0, Native.DrawString(Graphics, "88", Receipt["font"], Rect, Receipt["format"], Brush))
		loop 35 * 30
			Changed += Pixel(25 + Mod(A_Index - 1, 35), (A_Index - 1) // 35) != 0
		AssertTrue(Changed > 20, "the label is written, " . Changed . " points")
		Native.DeleteBrush(Brush)
	}
}
Test("Widget GDI+: the label is written in its font (widget-gdip-native)", _KLGD_Label)





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================

; The adapters of the start: refuses the call Refused, at every use or for the
; family Named alone; KeepHandle hands out a handle all the same.
class _KLGD_Start extends NativeRecorder {
	__New(Refused := "", KeepHandle := false, Named := "") {
		super.__New(Refused, KeepHandle)
		this.Named := Named
	}

	__Call(Name, Params) {
		Wanted := this.Refused
		if Name == "CreateFamily" && this.Named != "" && Params[1] != this.Named
			this.Refused := ""
		Status := super.__Call(Name, Params)
		this.Refused := Wanted
		if Name == "LoadModule"
			return Status ? 0 : 91
		return Name == "Shutdown" || Name == "FreeModule" ? !Status : Status
	}
}

_KLGD_Input() {
	Input := Buffer(24, 0)
	NumPut("UInt", 1, Input)
	return NativeRecorder.Spell(Input)
}

_KLGD_Acquire() {
	Up := "LoadModule`nStartup " . _KLGD_Input() . " >101`nCreateFamily Segoe UI >102`nCreateFont 102 15 >103`nCreateFormat >104`n"
		. "SetFormatAlign 104`nSetFormatLineAlign 104"
	Native := _KLGD_Start()
	Result := _WPMGdipAcquire(15, Native)
	AssertEqual("1 ", Result["ok"] . " " . Result["error"])
	AssertEqual(Up, Native.Take())
	Receipt := Result["receipt"]
	AssertEqual("91 101 102 103 104", Receipt["module"] . " " . Receipt["token"] . " " . Receipt["family"] . " " . Receipt["font"] . " "
		. Receipt["format"])
	AssertEqual(true, _WPMGdipRelease(Receipt, Native))
	AssertEqual("DeleteFormat 104`nDeleteFont 103`nDeleteFamily 102`nShutdown 101`nFreeModule 91", Native.Take())
	AssertEqual(true, _WPMGdipRelease(Receipt, Native))
	AssertEqual("", Native.Take(), "nothing is released twice")
	AssertEqual(true, _WPMGdipRelease(0, Native))
	Native := _KLGD_Start("CreateFamily", , "Segoe UI")
	AssertEqual(true, _WPMGdipAcquire(15, Native)["ok"])
	AssertEqual("CreateFamily Arial >102", Native.Calls[4], "another font serves when the first is not there")
}
Test("Widget GDI+: the start takes each handle once and gives them back in reverse (widget-gdip-start)", _KLGD_Acquire)

_KLGD_AcquireRefused() {
	for Row in [["LoadModule", "LoadLibraryW refused gdiplus.dll", 1], ["Startup", "GdiplusStartup failed with status 7", 3],
		["CreateFamily", "no WPM font family could be created", 6], ["CreateFont", "the WPM label font could not be created", 7],
		["CreateFormat", "the WPM string format could not be created", 9],
		["SetFormatAlign", "the WPM horizontal string alignment was refused", 11],
		["SetFormatLineAlign", "the WPM vertical string alignment was refused", 12]] {
		Native := _KLGD_Start(Row[1])
		Result := _WPMGdipAcquire(15, Native)
		AssertEqual("0 " . Row[2] . " 0", Result["ok"] . " " . Result["error"] . " " . Result["receipt"])
		AssertEqual(Row[3], Native.Calls.Length, Row[1] . ": what was taken is given back")
	}
	for Row in [["Startup", "Shutdown 101"], ["CreateFont", "DeleteFont 103"], ["CreateFormat", "DeleteFormat 104"]] {
		Native := _KLGD_Start(Row[1], true)
		AssertEqual(0, _WPMGdipAcquire(15, Native)["receipt"])
		AssertContains(Native.Take(), Row[2], "a handle given with a refusal is released")
	}
	Native := _KLGD_Start("CreateFamily", true)
	Result := _WPMGdipAcquire(15, Native)
	AssertEqual("Segoe UI family returned an ambiguous failed handle", Result["error"])
	AssertContains(Native.Take(), "DeleteFamily 102")
	for Size in [0, -1, "", "big"] {
		Native := _KLGD_Start()
		AssertEqual("WPM GDI+ label size must be positive", _WPMGdipAcquire(Size, Native)["error"])
		AssertEqual("", Native.Take())
	}
}
Test("Widget GDI+: a refused start keeps nothing and says which step (widget-gdip-start)", _KLGD_AcquireRefused)

_KLGD_ReleaseRefused() {
	Owned := ["format", "font", "family", "token", "module"]
	for Refused in ["DeleteFormat", "DeleteFont", "DeleteFamily", "Shutdown", "FreeModule"] {
		Receipt := Map("module", 1, "token", 2, "family", 3, "font", 4, "format", 5), Native := _KLGD_Start(Refused)
		AssertEqual(false, _WPMGdipRelease(Receipt, Native), Refused)
		Step := A_Index
		for Key in Owned
			AssertEqual(A_Index < Step ? 0 : 6 - A_Index, Receipt[Key], Refused . ": " . Key)
		AssertEqual(Step, Native.Calls.Length)
	}
	Native := {DeleteFormat: _KLGD_Throw}
	AssertEqual(false, _WPMGdipRelease(Map("format", 5), Native), "an adapter that throws refuses")
	; A start that fails and cannot give back keeps its receipt for a later try
	Native := _KLGD_Start("CreateFont")
	Native.DefineProp("Shutdown", {Call: (This, Token) => false})
	Result := _WPMGdipAcquire(15, Native)
	AssertEqual("0 the WPM label font could not be created", Result["ok"] . " " . Result["error"])
	AssertEqual("91 101 0", Result["receipt"]["module"] . " " . Result["receipt"]["token"] . " " . Result["receipt"]["family"])
}

_KLGD_Throw(*) {
	throw Error("the library is gone")
}
Test("Widget GDI+: a refused release keeps its handle and what it stands on (widget-gdip-start)", _KLGD_ReleaseRefused)

_KLGD_Ensure(Home) {
	WPMWidgetConst.GRAPH_LABEL_PX := 15
	Reset(Debt := 0) => (WPMWidget._gdip_started := false, WPMWidget._gdip_initializing := false, WPMWidget._gdip_cleanup_debt := Debt,
		JournalHome_ForgetLines(Home))
	Failed := "[ERROR] [WPMWidget] GDI+ initialization failed — graph mode unavailable: "
	Reset()
	Native := _KLGD_Start()
	WidgetHome_KeepsCritical(() => AssertEqual(true, WPMWidget_EnsureGdip(Native)))
	AssertEqual("91 101 102 103 104 1 0", WPMWidget._gdip_module . " " . WPMWidget._gdip_token . " " . WPMWidget._gdip_family . " "
		. WPMWidget._gdip_font . " " . WPMWidget._gdip_fmt . " " . WPMWidget._gdip_started . " " . WPMWidget._gdip_initializing)
	AssertEqual(7, Native.Calls.Length, "started once, and nothing given back")
	AssertEqual(0, Home.Lines.Length)
	Reset()
	WPMWidget._gdip_initializing := true
	AssertEqual(false, WPMWidget_EnsureGdip(Native), "another thread is starting it")
	AssertEqual("7 1", Native.Calls.Length . " " . WPMWidget._gdip_initializing)
	Reset()
	AssertEqual(false, WPMWidget_EnsureGdip(_KLGD_Start("LoadModule")))
	AssertEqual("0 0 0", WPMWidget._gdip_started . " " . WPMWidget._gdip_initializing . " " . WPMWidget._gdip_cleanup_debt)
	AssertEqual(1, JournalHome_Logged(Home, Failed . "LoadLibraryW refused gdiplus.dll."))
	Reset(Map("module", 5))
	AssertEqual(false, WPMWidget_EnsureGdip(_KLGD_Start("FreeModule")))
	AssertEqual(5, WPMWidget._gdip_cleanup_debt["module"])
	AssertEqual(1, JournalHome_Logged(Home, Failed . "previous partial initialization still owns cleanup debt."))
	Reset(Map("module", 5))
	Native := _KLGD_Start()
	AssertEqual(true, WPMWidget_EnsureGdip(Native))
	AssertEqual("FreeModule 5 0", Native.Calls[1] . " " . WPMWidget._gdip_cleanup_debt, "a debt is paid before a new start")
	Reset()
	Native := _KLGD_Start("CreateFont")
	Native.DefineProp("FreeModule", {Call: (This, Module) => false})
	AssertEqual(false, WPMWidget_EnsureGdip(Native))
	AssertEqual(91, WPMWidget._gdip_cleanup_debt["module"], "what could not be given back is owed")
}
Test("Widget GDI+: it starts once, and a failed start is told and owed (widget-gdip-start)",
	WidgetHome_Run.Bind(_KLGD_Ensure))





; =================================
; =================================
; ======= 3/ Frame receipts =======
; =================================
; =================================

; What a callback throws, "" when it does not.
_KLGD_Message(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_KLGD_Receipts() {
	Receipt := _WPMGdipNewFrameReceipt()
	AssertEqual(5, _WPMGdipFrameOwn(Receipt, "pen", 5))
	AssertEqual("1 pen 5", Receipt["resources"].Length . " " . Receipt["resources"][1]["kind"] . " " . Receipt["resources"][1]["handle"])
	for Bad in [0, Map(), Map("resources", 1)]
		AssertEqual("TypeError: WPM GDI+ frame receipt is invalid", _KLGD_Message(_WPMGdipFrameOwn.Bind(Bad, "pen", 5)), "receipt " . A_Index)
	AssertEqual("ValueError: WPM GDI+ cannot own a null pen handle", _KLGD_Message(() => _WPMGdipFrameOwn(Receipt, "pen", 0)))
	AssertEqual(6, _WPMGdipFrameRequireCreated(Receipt, "brush", 0, 6, "A brush"))
	AssertEqual("Error: A brush failed with status 3", _KLGD_Message(() => _WPMGdipFrameRequireCreated(Receipt, "brush", 3, 7, "A brush")))
	AssertEqual(3, Receipt["resources"].Length, "a handle given with a refusal is owned")
	AssertEqual("Error: A brush failed with status 0", _KLGD_Message(() => _WPMGdipFrameRequireCreated(Receipt, "brush", 0, 0, "A brush")))
	AssertEqual(3, Receipt["resources"].Length)
	AssertEqual("", _KLGD_Message(() => _WPMGdipFrameRequireOk(0, "It")))
	AssertEqual("Error: It failed with status 2", _KLGD_Message(() => _WPMGdipFrameRequireOk(2, "It")))
}
Test("Widget GDI+: a frame owns each handle it is given (widget-gdip-frame)", _KLGD_Receipts)

_KLGD_FrameRelease() {
	Full() {
		Receipt := _WPMGdipNewFrameReceipt()
		for Kind in ["graphics", "path", "brush", "pen"]
			_WPMGdipFrameOwn(Receipt, Kind, A_Index)
		return Receipt
	}
	Native := NativeRecorder(), Receipt := Full()
	AssertEqual(true, _WPMGdipFrameRelease(Receipt, Native))
	AssertEqual("DeletePen 4`nDeleteBrush 3`nDeletePath 2`nDeleteGraphics 1", Native.Take())
	AssertEqual(0, Receipt["resources"].Length)
	for Refused in ["DeletePen", "DeleteBrush", "DeletePath", "DeleteGraphics"] {
		Receipt := Full()
		AssertEqual(false, _WPMGdipFrameRelease(Receipt, NativeRecorder(Refused)))
		AssertEqual(5 - A_Index, Receipt["resources"].Length, Refused)
	}
	for None in [0, Map(), Map("resources", 1)]
		AssertEqual(true, _WPMGdipFrameRelease(None, Native))
	Receipt := _WPMGdipNewFrameReceipt()
	_WPMGdipFrameOwn(Receipt, "font", 9)
	AssertEqual(false, _WPMGdipFrameRelease(Receipt, Native), "a kind nobody releases is not taken for released")
	Receipt := Full()
	AssertEqual(false, _WPMGdipFrameRelease(Receipt, {DeletePen: _KLGD_Throw}))
	AssertEqual(4, Receipt["resources"].Length)
}
Test("Widget GDI+: a frame gives its handles back in reverse, or keeps them (widget-gdip-frame)", _KLGD_FrameRelease)

_KLGD_RunFrame() {
	Drawn := ""
	Draw(Graphics, Receipt, Native) {
		Drawn .= Graphics . " " . Type(Receipt) . " "
		_WPMGdipFrameOwn(Receipt, "pen", 9)
	}
	Run(Native, DrawFn := Draw) {
		Result := _WPMGdipRunFrame(77, DrawFn, Native)
		return Result["ok"] . "|" . Result["error"] . "|" . (Result["receipt"] is Map ? Result["receipt"]["resources"].Length : Result["receipt"])
	}
	Native := NativeRecorder()
	AssertEqual("1||0", Run(Native))
	AssertEqual("CreateGraphics 77 >101`nSetSmoothing 101`nSetTextRendering 101`nDeletePen 9`nDeleteGraphics 101", Native.Take())
	AssertEqual("101 Map ", Drawn)
	for Name, Text in Map("CreateGraphics", "GdipCreateFromHDC", "SetSmoothing", "GdipSetSmoothingMode",
		"SetTextRendering", "GdipSetTextRenderingHint")
		AssertEqual("0|" . Text . " failed with status 7|0", Run(NativeRecorder(Name)))
	AssertEqual("101 Map ", Drawn, "a frame that did not start draws nothing")
	AssertEqual("0|native frame cleanup was refused|2", Run(NativeRecorder("DeletePen")))
	AssertEqual("0|the library is gone|1", Run(NativeRecorder("DeleteGraphics"), _KLGD_Throw), "the first failure is the one told")
	Native := NativeRecorder()
	AssertEqual("0|WPM GDI+ frame draw callback is not callable|0", Run(Native, 5))
	AssertEqual("", Native.Take())
}
Test("Widget GDI+: a frame is whole, or it says why (widget-gdip-frame)", _KLGD_RunFrame)
