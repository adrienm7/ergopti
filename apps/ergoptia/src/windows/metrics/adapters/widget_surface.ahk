; metrics/adapters/widget_surface.ahk

; ==============================================================================
; MODULE: Desktop Widgets, Their Windows (Windows)
; DESCRIPTION:
; One layered window for each widget, painted with GDI+ from the shapes of the shared
; engine (metrics/engine/view/widgets/widget_drawing.ahk), and the mouse that moves and
; resizes it.
;
; FEATURES & RATIONALE:
; 1. No WebView: GDI+ is in every Windows, a widget costs its own bitmap and no process.
; 2. A window never takes the focus, and one under the others is put back at the bottom.
; 3. A locked widget lets the mouse through to what is under it.
; 4. While the widgets are discreet, Windows leaves them out of every capture of the
;    screen: a recording or a shared screen shows what is behind them.
; 5. The messages of the mouse are listened to only while there is a widget.
; ==============================================================================

#Requires AutoHotkey v2.0

; What starts GDI+ for the widgets. A Windows whose fonts were removed still has the one
; the system gives for letters without serifs.
class _WidgetGdipStart extends _WPMGdipNative {
	static CreateFamily(Name, &Family) {
		static LAST := "Arial"
		Status := super.CreateFamily(Name, &Family)
		if Status = 0 || Name != LAST
			return Status
		return DllCall("gdiplus\GdipGetGenericFontFamilySansSerif", "Ptr*", &Family := 0)
	}
}

; What GDI+ does here and not for the speed widget.
class _WidgetGdip extends _WPMGdipFrameNative {
	; A length in the units of the drawing, which the size of the widget magnifies.
	static UNIT_WORLD := 0 ; system-api: UnitWorld
	static ROUND_END := 2 ; system-api: LineCapRound
	; GDI+ gives no line break and no clipping, so a text measured at a width is drawn whole.
	static ONE_LINE := 0x1000 | 0x4000
	static RIGHT_TO_LEFT := 0x1 ; system-api: StringFormatFlagsDirectionRightToLeft

	static CreateFont(Family, Size, IsStrong, &Font) => DllCall("gdiplus\GdipCreateFont", "Ptr", Family, "Float", Size,
		"Int", IsStrong ? 1 : 0, "Int", this.UNIT_WORLD, "Ptr*", &Font := 0)
	static DeleteFont(Font) => DllCall("gdiplus\GdipDeleteFont", "Ptr", Font)

	; The format that adds no margin around a text.
	static CreateFormat(Flags, &Format_) {
		Status := DllCall("gdiplus\GdipStringFormatGetGenericTypographic", "Ptr*", &Shared := 0)
		if Status != 0
			return Status
		Status := DllCall("gdiplus\GdipCloneStringFormat", "Ptr", Shared, "Ptr*", &Format_ := 0)
		return Status != 0 ? Status : DllCall("gdiplus\GdipSetStringFormatFlags", "Ptr", Format_, "Int", Flags)
	}
	static DeleteFormat(Format_) => DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", Format_)

	static MeasureString(Graphics, Text, Font, Rect, Format_, Bounds) => DllCall("gdiplus\GdipMeasureString",
		"Ptr", Graphics, "WStr", Text, "Int", -1, "Ptr", Font, "Ptr", Rect, "Ptr", Format_, "Ptr", Bounds, "Ptr", 0, "Ptr", 0)

	; How far under the top of a line its letters stand, for letters one unit tall.
	static Baseline(Family, IsStrong, &Ratio) {
		Style := IsStrong ? 1 : 0
		Status := DllCall("gdiplus\GdipGetCellAscent", "Ptr", Family, "Int", Style, "UShort*", &Ascent := 0)
		if Status != 0
			return Status
		Status := DllCall("gdiplus\GdipGetEmHeight", "Ptr", Family, "Int", Style, "UShort*", &Em := 0)
		Ratio := Em ? Ascent / Em : 0
		return Status
	}

	static CreatePen(Color, Width, &Pen) => DllCall("gdiplus\GdipCreatePen1", "UInt", Color, "Float", Width,
		"Int", this.UNIT_WORLD, "Ptr*", &Pen := 0)
	static RoundPen(Pen) {
		Status := DllCall("gdiplus\GdipSetPenLineCap197819", "Ptr", Pen, "Int", this.ROUND_END, "Int", this.ROUND_END, "Int", 0)
		return Status != 0 ? Status : DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", Pen, "Int", this.ROUND_END)
	}
	static DrawArc(Graphics, Pen, X, Y, W, Start, Sweep) => DllCall("gdiplus\GdipDrawArc", "Ptr", Graphics, "Ptr", Pen,
		"Float", X, "Float", Y, "Float", W, "Float", W, "Float", Start, "Float", Sweep)
	static FillRectangle(Graphics, Brush, X, Y, W, H) => DllCall("gdiplus\GdipFillRectangle", "Ptr", Graphics, "Ptr", Brush,
		"Float", X, "Float", Y, "Float", W, "Float", H)
}

class WidgetSurface {
	static Windows := Map()
	; { Moving (Id, X, Y) -> area or 0, Dropped (Id, X, Y), Stretched (Id, W, H), Menu (Id) }
	static Handlers := 0
	static Drag := 0
	; What GDI+ keeps while there is a widget (_WPMGdipAcquire), 0 without one.
	static Gdip := 0
	static WasCaptureRefused := false
	static OPAQUE := 255 ; system-api: the alpha of a full color
	; Hebrew and Arabic: a text whose first letter is one of theirs starts at the right.
	static RIGHT_TO_LEFT := "^[^A-Za-z]*[\x{0590}-\x{08FF}]"
	; WM_LBUTTONDOWN, WM_MOUSEMOVE, WM_LBUTTONUP, WM_CAPTURECHANGED, WM_SETCURSOR, WM_RBUTTONUP.
	static MESSAGES := [0x0201, 0x0200, 0x0202, 0x0215, 0x0020, 0x0205]
}





; =====================================
; =====================================
; ======= 1/ Painting =================
; =====================================
; =====================================

; A color of the palette with an opacity from 0 to 255, as GDI+ takes it.
_WidgetSurface_Color(Hex, Opacity) {
	return Opacity << 24 | Integer("0x" . LTrim(Hex, "#"))
}

_WidgetSurface_Brush(Receipt, Native, Color) {
	Brush := 0
	Status := Native.CreateBrush(Color, &Brush)
	return _WPMGdipFrameRequireCreated(Receipt, "brush", Status, Brush, "widget brush")
}

_WidgetSurface_Pen(Receipt, Native, Color, Width) {
	Pen := 0
	Status := Native.CreatePen(Color, Width, &Pen)
	_WPMGdipFrameRequireCreated(Receipt, "pen", Status, Pen, "widget pen")
	_WPMGdipFrameRequireOk(Native.RoundPen(Pen), "line ends")
	return Pen
}

_WidgetSurface_Rect(X, Y, W, H) {
	Rect := Buffer(16)
	NumPut("Float", X, "Float", Y, "Float", W, "Float", H, Rect)
	return Rect
}

_WidgetSurface_Points(Points) {
	Out := Buffer(Points.Length * 4)
	for Index, Place in Points
		NumPut("Float", Place, Out, (Index - 1) * 4)
	return Out
}

; A rectangle with round corners.
_WidgetSurface_Box(Gfx, Receipt, Native, Shape, Color) {
	Brush := _WidgetSurface_Brush(Receipt, Native, Color)
	Radius := Min(Shape.Size, Shape.W / 2, Shape.H / 2)
	if Radius <= 0 {
		_WPMGdipFrameRequireOk(Native.FillRectangle(Gfx, Brush, Shape.X, Shape.Y, Shape.W, Shape.H), "widget box")
		return
	}
	Path := WPMWidget_MakeRoundRectPath(Shape.X, Shape.Y, Shape.W, Shape.H, Radius, Receipt, Native)
	_WPMGdipFrameRequireOk(Native.FillPath(Gfx, Brush, Path), "round box")
}

_WidgetSurface_Ring(Gfx, Receipt, Native, Shape, Color) {
	Pen := _WidgetSurface_Pen(Receipt, Native, Color, Shape.Size)
	_WPMGdipFrameRequireOk(Native.DrawArc(Gfx, Pen, Shape.X + Shape.Size / 2, Shape.Y + Shape.Size / 2,
		Shape.W - Shape.Size, Shape.Turn, Shape.Sweep), "widget ring")
}

_WidgetSurface_Line(Gfx, Receipt, Native, Shape, Color) {
	_WPMGdipFrameRequireOk(Native.DrawLines(Gfx, _WidgetSurface_Pen(Receipt, Native, Color, Shape.Size),
		_WidgetSurface_Points(Shape.Points), Shape.Points.Length // 2), "widget line")
}

_WidgetSurface_Area(Gfx, Receipt, Native, Shape, Color) {
	_WPMGdipFrameRequireOk(Native.FillPolygon(Gfx, _WidgetSurface_Brush(Receipt, Native, Color),
		_WidgetSurface_Points(Shape.Points), Shape.Points.Length // 2), "widget area")
}

; Letters of a size with what lays them out.
_WidgetSurface_Letters(Gfx, Receipt, Native, Shape, Size, Flags) {
	Font := 0, Format_ := 0
	Status := Native.CreateFont(WidgetSurface.Gdip["family"], Size, Shape.Strong, &Font)
	_WPMGdipFrameRequireCreated(Receipt, "font", Status, Font, "widget letters")
	if RegExMatch(Shape.Text, WidgetSurface.RIGHT_TO_LEFT)
		Flags |= Native.RIGHT_TO_LEFT
	Status := Native.CreateFormat(Flags, &Format_)
	_WPMGdipFrameRequireCreated(Receipt, "format", Status, Format_, "text layout")
	return { Font: Font, Format: Format_, Size: Size }
}

; The size a text takes in a box; GDI+ reads a box of no size as one without an end.
_WidgetSurface_Measure(Gfx, Native, Text, Letters, W := 0, H := 0) {
	Bounds := Buffer(16, 0)
	_WPMGdipFrameRequireOk(Native.MeasureString(Gfx, Text, Letters.Font, _WidgetSurface_Rect(0, 0, W, H), Letters.Format,
		Bounds), "text width")
	return { W: NumGet(Bounds, 8, "Float"), H: NumGet(Bounds, 12, "Float") }
}

; One line of text, its letters made smaller when it is wider than its box.
_WidgetSurface_Text(Gfx, Receipt, Native, Shape, Color) {
	Letters := _WidgetSurface_Letters(Gfx, Receipt, Native, Shape, Shape.Size, Native.ONE_LINE)
	Room := _WidgetSurface_Measure(Gfx, Native, Shape.Text, Letters)
	if Room.W > Shape.W {
		Letters := _WidgetSurface_Letters(Gfx, Receipt, Native, Shape, Shape.Size * Shape.W / Room.W, Native.ONE_LINE)
		Room := _WidgetSurface_Measure(Gfx, Native, Shape.Text, Letters)
	}
	X := Shape.X
	if Shape.Align == "center"
		X += (Shape.W - Room.W) / 2
	else if Shape.Align == "end"
		X += Shape.W - Room.W
	Ratio := 0
	_WPMGdipFrameRequireOk(Native.Baseline(WidgetSurface.Gdip["family"], Shape.Strong, &Ratio), "text baseline")
	_WPMGdipFrameRequireOk(Native.DrawString(Gfx, Shape.Text, Letters.Font,
		_WidgetSurface_Rect(X, Shape.Foot - Letters.Size * Ratio, Room.W, Room.H), Letters.Format,
		_WidgetSurface_Brush(Receipt, Native, Color)), "widget text")
}

; Whether a word is wider than a width: it would be cut in two.
_WidgetSurface_CutsAWord(Gfx, Native, Text, Letters, W) {
	loop parse Text, " "
		if A_LoopField != "" && _WidgetSurface_Measure(Gfx, Native, A_LoopField, Letters).W > W
			return true
	return false
}

; A text of several lines, its letters made smaller while it is taller than its box or
; one of its words is wider.
_WidgetSurface_Note(Gfx, Receipt, Native, Shape, Color) {
	Size := Shape.Size
	loop {
		Letters := _WidgetSurface_Letters(Gfx, Receipt, Native, Shape, Size, 0)
		Room := _WidgetSurface_Measure(Gfx, Native, Shape.Text, Letters, Shape.W, 2 * Shape.H)
		IsCut := _WidgetSurface_CutsAWord(Gfx, Native, Shape.Text, Letters, Shape.W)
		Size -= Shape.Step
	} until Room.H <= Shape.H && !IsCut || Size < Shape.Least
	_WPMGdipFrameRequireOk(Native.DrawString(Gfx, Shape.Text, Letters.Font,
		_WidgetSurface_Rect(Shape.X, Shape.Y, Shape.W, Shape.H), Letters.Format,
		_WidgetSurface_Brush(Receipt, Native, Color)), "widget note")
}

; Paints a widget. The live test paints into an image and reads its pixels back.
; @param {Object} Spec { Drawing, Colors, Ground, Zoom }.
_WidgetSurface_Paint(Spec, Gfx, Receipt, Native) {
	static PAINT := Map("box", _WidgetSurface_Box, "ring", _WidgetSurface_Ring, "line", _WidgetSurface_Line,
		"area", _WidgetSurface_Area, "text", _WidgetSurface_Text, "note", _WidgetSurface_Note)
	_WPMGdipFrameRequireOk(Native.ScaleWorld(Gfx, Spec.Zoom), "widget scale")
	for Shape in Spec.Drawing.Shapes {
		Opacity := Shape.Color == "ground" ? Round(WidgetSurface.OPAQUE * Spec.Ground / WidgetChoices_Full())
			: WidgetSurface.OPAQUE
		PAINT[Shape.Kind].Call(Gfx, Receipt, Native, Shape, _WidgetSurface_Color(Spec.Colors.%Shape.Color%, Opacity))
	}
}

_WidgetSurface_PaintInto(Spec, MemDC, *) {
	Result := _WPMGdipRunFrame(MemDC, _WidgetSurface_Paint.Bind(Spec), _WidgetGdip)
	if !Result["ok"]
		throw Error(Result["error"])
}





; =====================================
; =====================================
; ======= 2/ The Mouse ================
; =====================================
; =====================================

_WidgetSurface_Cursor() {
	Point := Buffer(8, 0)
	DllCall("User32\GetCursorPos", "Ptr", Point)
	return { X: NumGet(Point, 0, "Int"), Y: NumGet(Point, 4, "Int") }
}

_WidgetSurface_Entry(Hwnd) {
	for , Entry in WidgetSurface.Windows
		if Entry.Window.Hwnd == Hwnd
			return Entry
	return 0
}

; Whether a place of the screen is in the corner that resizes a widget.
_WidgetSurface_IsGrip(Entry, At) {
	Area := Entry.Spec.Area, Grip := Entry.Spec.Grip
	return At.X >= Area.X + Area.W - Grip && At.Y >= Area.Y + Area.H - Grip
}

; Follows the mouse over the widgets: a message of another window is left alone.
_WidgetSurface_OnMessage(WParam, LParam, Message, Hwnd) {
	static DOWN := 0x0201, MOVE := 0x0200, UP := 0x0202, LOST := 0x0215, CURSOR := 0x0020, RIGHT := 0x0205, SIZE_NWSE := 32642
	Drag := WidgetSurface.Drag
	if Drag && Hwnd == Drag.Hwnd && Message != CURSOR {
		At := _WidgetSurface_Cursor()
		DX := At.X - Drag.At.X, DY := At.Y - Drag.At.Y, Area := Drag.Area
		if Message == MOVE {
			if !Drag.IsResize {
				Place := WidgetSurface.Handlers.Moving.Call(Drag.Id, Area.X + DX, Area.Y + DY)
				if Place
					_WidgetSurface_MoveTo(Hwnd, Place)
			}
			return 0
		}
		if Message == UP || Message == LOST {
			WidgetSurface.Drag := 0
			DllCall("User32\ReleaseCapture")
			if Drag.IsResize
				WidgetSurface.Handlers.Stretched.Call(Drag.Id, Area.W + DX, Area.H + DY)
			else
				WidgetSurface.Handlers.Dropped.Call(Drag.Id, Area.X + DX, Area.Y + DY)
			return 0
		}
	}
	if Message != DOWN && Message != CURSOR && Message != RIGHT
		return
	Entry := _WidgetSurface_Entry(Hwnd)
	if !Entry || Entry.Spec.Locked
		return
	if Message == RIGHT {
		; The menu holds its thread while it is open: the message is answered first.
		TimerSetCallback(WidgetSurface.Handlers.Menu.Bind(Entry.Id), -1)
		return 0
	}
	At := _WidgetSurface_Cursor()
	if Message == DOWN {
		WidgetSurface.Drag := { Id: Entry.Id, Hwnd: Hwnd, At: At, Area: Entry.Spec.Area, IsResize: _WidgetSurface_IsGrip(Entry, At) }
		DllCall("User32\SetCapture", "Ptr", Hwnd, "Ptr")
		return 0
	}
	if !_WidgetSurface_IsGrip(Entry, At)
		return
	DllCall("User32\SetCursor", "Ptr", DllCall("User32\LoadCursorW", "Ptr", 0, "Ptr", SIZE_NWSE, "Ptr"), "Ptr")
	return true
}

_WidgetSurface_MoveTo(Hwnd, Place) {
	static NOSIZE_NOZORDER_NOACTIVATE := 0x0001 | 0x0004 | 0x0010
	DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", 0, "Int", Place.X, "Int", Place.Y, "Int", 0, "Int", 0,
		"UInt", NOSIZE_NOZORDER_NOACTIVATE)
}

_WidgetSurface_Listen(IsOn) {
	for Message in WidgetSurface.MESSAGES
		OnMessage(Message, _WidgetSurface_OnMessage, IsOn ? 1 : 0)
}





; =====================================
; =====================================
; ======= 3/ The Windows ==============
; =====================================
; =====================================

; What every widget needs, at the first one.
_WidgetSurface_Start() {
	if WidgetSurface.Gdip
		return
	; The size of a label only the speed widget writes.
	UnusedLabel := 1
	Result := _WPMGdipAcquire(UnusedLabel, _WidgetGdipStart)
	if !Result["ok"]
		throw Error("GDI+ is not available: " . Result["error"])
	WidgetSurface.Gdip := Result["receipt"]
	_WidgetSurface_Listen(true)
}

; Gives it back after the last one.
_WidgetSurface_Stop() {
	if WidgetSurface.Windows.Count || !WidgetSurface.Gdip
		return
	_WidgetSurface_Listen(false)
	if !_WPMGdipRelease(WidgetSurface.Gdip)
		LoggerWarn("Widgets", "GDI+ kept something of the widgets.")
	WidgetSurface.Gdip := 0
}

; Hands who follows the mouse.
; @param {Object} Handlers { Moving, Dropped, Stretched, Menu }.
WidgetSurface_Follow(Handlers) {
	WidgetSurface.Handlers := Handlers
}

_WidgetSurface_Create(Id) {
	Window := _WPMWidget_NewOverlayGui(Identifiers.ProductNames.ByName["app"] . " · " . t("widgets.title"), true)
	; WS_EX_NOACTIVATE: a click on a widget leaves the focus where it is.
	Window.Opt("+E0x08000000")
	Window.OnEvent("Close", (*) => true)
	return { Id: Id, Window: Window, Spec: 0, Said: "" }
}

; Leaves a window out of the captures of the screen, or puts it back in them.
_WidgetSurface_Capture(Hwnd, IsDiscreet) {
	static NONE := 0, EXCLUDED := 0x11
	if DllCall("User32\SetWindowDisplayAffinity", "Ptr", Hwnd, "UInt", IsDiscreet ? EXCLUDED : NONE, "Int")
		return true
	; Windows 10 before version 2004 cannot: the presentations still hide the widgets.
	if !WidgetSurface.WasCaptureRefused
		LoggerWarn("Widgets", "Windows refused to leave the widgets out of screen captures (error {1}).", A_LastError)
	WidgetSurface.WasCaptureRefused := true
	return false
}

/**
 * Shows a widget, or shows it again as it is now.
 * @param {Integer} Id
 * @param {Object} Spec { Drawing, Area, Colors, Ground, Above, Locked, Discreet, Zoom, Grip }
 */
WidgetSurface_Show(Id, Spec) {
	static NOACTIVATE := 0x0010, TOPMOST := -1, NOT_TOPMOST := -2, BOTTOM := 1
	Entry := WidgetSurface.Windows.Get(Id, 0)
	if !Entry {
		_WidgetSurface_Start()
		Entry := _WidgetSurface_Create(Id)
		WidgetSurface.Windows[Id] := Entry
	}
	Entry.Spec := Spec
	Hwnd := Entry.Window.Hwnd, Area := Spec.Area
	; WS_EX_TRANSPARENT: the mouse goes through.
	Entry.Window.Opt((Spec.Locked ? "+" : "-") . "E0x20")
	for Place in Spec.Above ? [TOPMOST] : [NOT_TOPMOST, BOTTOM]
		DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", Place, "Int", Area.X, "Int", Area.Y, "Int", Area.W, "Int", Area.H,
			"UInt", NOACTIVATE)
	if !GR_DrawBitmap(Hwnd, _WidgetSurface_PaintInto.Bind(Spec))
		throw Error("Windows refused the picture")
	_WidgetSurface_Capture(Hwnd, Spec.Discreet)
	if Entry.Said != Spec.Drawing.Said && A11ySystem_ScreenReaderOn()
		&& A11ySystem_SetAccessibleName(Hwnd, Spec.Drawing.Said)
		Entry.Said := Spec.Drawing.Said
	GR_Show(Hwnd)
}

; @param {Integer} Id
WidgetSurface_Close(Id) {
	if !WidgetSurface.Windows.Has(Id)
		return
	Entry := WidgetSurface.Windows.Delete(Id)
	if WidgetSurface.Drag && WidgetSurface.Drag.Id == Id
		WidgetSurface.Drag := 0
	Entry.Window.Destroy()
	_WidgetSurface_Stop()
}

; Closes every widget; the driver stops.
WidgetSurface_CloseAll() {
	for Id in WidgetSurface.Windows.Clone()
		WidgetSurface_Close(Id)
}

/**
 * Brings the widgets under the windows in front while the desktop is shown, as
 * « Show the desktop » puts it above them.
 * @param {Boolean} IsDesktop Whether the desktop has the focus.
 */
WidgetSurface_Raise(IsDesktop) {
	static KEEP := 0x0001 | 0x0002 | 0x0010, TOPMOST := -1, NOT_TOPMOST := -2, BOTTOM := 1
	for , Entry in WidgetSurface.Windows
		if !Entry.Spec.Above
			for Place in IsDesktop ? [TOPMOST] : [NOT_TOPMOST, BOTTOM]
				DllCall("User32\SetWindowPos", "Ptr", Entry.Window.Hwnd, "Ptr", Place, "Int", 0, "Int", 0, "Int", 0, "Int", 0,
					"UInt", KEEP)
}

; Every screen, the primary first, as the engine places widgets on them.
; @returns {Array} Of { Name, Area, Zoom }.
WidgetSurface_Screens() {
	Screens := [], Primary := MonitorGetPrimary()
	loop MonitorGetCount() {
		MonitorGetWorkArea(A_Index, &Left, &Top, &Right, &Bottom)
		Screen := { Name: MonitorGetName(A_Index), Area: { X: Left, Y: Top, W: Right - Left, H: Bottom - Top },
			Zoom: _WidgetSurface_Zoom(Left, Top) }
		if A_Index == Primary
			Screens.InsertAt(1, Screen)
		else
			Screens.Push(Screen)
	}
	return Screens
}

; The scale of the screen that holds a point, in percent.
_WidgetSurface_Zoom(X, Y) {
	static NEAREST := 2, EFFECTIVE := 0, ONE := 96
	Monitor := DllCall("User32\MonitorFromPoint", "Int64", X & 0xFFFFFFFF | Y << 32, "UInt", NEAREST, "Ptr")
	Refused := DllCall("Shcore\GetDpiForMonitor", "Ptr", Monitor, "Int", EFFECTIVE, "UInt*", &Dpi := 0, "UInt*", &DpiY := 0, "Int")
	if Refused
		throw OSError(Refused, -1, "GetDpiForMonitor")
	return Round(Dpi * WidgetChoices_Full() / ONE)
}

; Whether Windows says that something takes the whole screen or is presented.
; @returns {Boolean}
WidgetSurface_IsPresented() {
	; QUNS_BUSY, QUNS_RUNNING_D3D_FULL_SCREEN, QUNS_PRESENTATION_MODE.
	static PRESENTED := Map(2, true, 3, true, 4, true)
	if DllCall("Shell32\SHQueryUserNotificationState", "Int*", &State := 0, "Int")
		return false
	return PRESENTED.Has(State)
}
