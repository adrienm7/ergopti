; tests/unit/tray/test_menu_font_pixels.ahk

; ==============================================================================
; MODULE: Tray Menu Reading Font Pixel Tests
; DESCRIPTION:
; test_menu_font.ahk proves the tray rows become owner-drawn in the reading
; font. These cases look at what the production routine paints, as a reader
; would: each row is measured (WM_MEASUREITEM) and painted (WM_DRAWITEM) by
; tray/adapters/menu_font.ahk into a 32-bit memory bitmap a margin larger than
; the row, for OpenDyslexic and Atkinson Hyperlegible, normal and highlighted:
;
; 1. The face GDI realises is the one asked for (GetTextFace), and the ink
;    differs from the same row painted in the system menu font.
; 2. Nothing is painted outside the row, the text's ink keeps off the row's
;    top and bottom edges, and the text fits its column: OpenDyslexic's tall
;    ascenders and descenders are not cut.
; 3. The text's ink against the row background reaches 7:1 (WCAG 2.2 1.4.6,
;    AAA), measured on the pixels, in the normal and the highlighted row.
;
; A greyed row is an inactive control, outside 1.4.6: its contrast is
; reported only. Captures are saved as BMP when ERGOPTI_A11Y_SHOTS names a
; folder (tests/support/pixel_probe.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; Empty space painted around the row: anything drawn there left the row.
global _TMFP_MARGIN := 8
; The pixel nobody paints: the margin's colour.
global _TMFP_UNTOUCHED := 0xFF00FF
; ODS_* states of a WM_DRAWITEM.
global _TMFP_STATES := Map("normal", 0x0, "highlighted", 0x1, "greyed", 0x2)
; A text pixel stands out of its row this much; a themed highlight's own
; rounded edge, a shade off the menu background, does not.
global _TMFP_INK_CONTRAST := 1.5
; Rows whose letters reach high and low: accented capitals, descenders.
global _TMFP_ROWS := ["&Écrire jpgqy ÀÉÎ", "Réglages typographiques`tCtrl+É"]





; ===================================
; ===================================
; ======= 1/ Paint a real row =======
; ===================================
; ===================================

; The size Windows would give the converted row whose item data is Token.
_TMFP_Measure(Token) {
	P := A_PtrSize
	Measure := Buffer(P == 8 ? 32 : 24, 0)
	NumPut("uint", 1, Measure, 0)
	NumPut("uptr", Token, Measure, P == 8 ? 24 : 20)
	AssertTrue(TrayMenuFont_OnMeasureItem(0, Measure.Ptr, TRAY_MENU_FONT_WM_MEASUREITEM, A_ScriptHwnd) == true,
		"the row is measured by the module")
	return { W: NumGet(Measure, 12, "uint"), H: NumGet(Measure, 16, "uint") }
}

; Paints the row through WM_DRAWITEM at (margin, margin) of a bitmap a margin
; larger on each side, and returns the capture.
_TMFP_Paint(Token, Size, State) {
	global _TMFP_MARGIN, _TMFP_UNTOUCHED
	M := _TMFP_MARGIN
	return PixelProbe_Draw(Size.W + 2 * M, Size.H + 2 * M, (Dc) => _TMFP_DrawItem(Dc, Token, Size, State, M),
		_TMFP_UNTOUCHED)
}

_TMFP_DrawItem(Dc, Token, Size, State, M) {
	P := A_PtrSize
	Draw := Buffer(P == 8 ? 64 : 48, 0)
	NumPut("uint", 1, Draw, 0)
	NumPut("uint", State, Draw, 16)
	NumPut("ptr", Dc, Draw, P == 8 ? 32 : 24)
	NumPut("int", M, "int", M, "int", M + Size.W, "int", M + Size.H, Draw, P == 8 ? 40 : 28)
	NumPut("uptr", Token, Draw, P == 8 ? 56 : 44)
	AssertTrue(TrayMenuFont_OnDrawItem(0, Draw.Ptr, TRAY_MENU_FONT_WM_DRAWITEM, A_ScriptHwnd) == true,
		"the row is painted by the module")
}

; The text column of a row painted at the margin: right of the check gutter,
; left of the submenu arrow, as _TrayMenuFont_Paint lays it out.
_TMFP_TextColumn(Size) {
	global _TMFP_MARGIN
	Metrics := _TrayMenuFont_Metrics()
	return { X: _TMFP_MARGIN + Metrics.Gutter, Y: _TMFP_MARGIN, W: Size.W - Metrics.Gutter - Metrics.Arrow,
		H: Size.H }
}

; The face GDI realises for an HFONT.
_TMFP_RealisedFace(Font) {
	Dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
	Previous := DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Font, "Ptr")
	Name := Buffer(64 * 2, 0)
	DllCall("gdi32\GetTextFaceW", "Ptr", Dc, "Int", 64, "Ptr", Name)
	DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Previous)
	DllCall("gdi32\DeleteDC", "Ptr", Dc)
	return StrGet(Name, "UTF-16")
}

; The system menu font, the face Windows draws a menu in.
_TMFP_SystemMenuFont() {
	static SPI_GETNONCLIENTMETRICS := 0x29, METRICS_SIZE := 504, MENU_FONT := 224
	Metrics := Buffer(METRICS_SIZE, 0)
	NumPut("uint", METRICS_SIZE, Metrics, 0)
	AssertTrue(DllCall("SystemParametersInfoW", "uint", SPI_GETNONCLIENTMETRICS, "uint", METRICS_SIZE, "ptr", Metrics,
		"uint", 0), "sanity: the system menu font is readable")
	return DllCall("gdi32\CreateFontIndirectW", "ptr", Metrics.Ptr + MENU_FONT, "ptr")
}

; The width and height a text takes in a font, single line.
_TMFP_TextExtent(Font, Text) {
	static DT_CALCRECT := 0x400, DT_SINGLELINE := 0x20
	Dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
	Previous := DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Font, "Ptr")
	Rect := Buffer(16, 0)
	DllCall("DrawTextW", "Ptr", Dc, "WStr", Text, "Int", -1, "Ptr", Rect, "UInt", DT_CALCRECT | DT_SINGLELINE)
	DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Previous)
	DllCall("gdi32\DeleteDC", "Ptr", Dc)
	return { W: NumGet(Rect, 8, "Int"), H: NumGet(Rect, 12, "Int") }
}





; ============================================
; ============================================
; ======= 2/ What the pixels must show =======
; ============================================
; ============================================

; Nothing outside the row rectangle changed.
_TMFP_AssertOnlyTheRow(Shot, Size, Where) {
	global _TMFP_MARGIN, _TMFP_UNTOUCHED
	M := _TMFP_MARGIN
	loop Shot.H {
		Y := A_Index - 1
		loop Shot.W {
			X := A_Index - 1
			if (X >= M && X < M + Size.W && Y >= M && Y < M + Size.H)
				continue
			if (Shot.Get(X, Y) != _TMFP_UNTOUCHED)
				AssertTrue(false, Where . ": the row paints outside its rectangle, at " . X . "," . Y)
		}
	}
}

; Checks one painted row and returns its report line.
_TMFP_CheckRow(Font, Face, Text, RowIndex, Token, Size, StateName, AssertContrast) {
	global _TMFP_STATES, _TrayMenuFont
	Where := Face.Family . " « " . Text . " » " . StateName
	Shot := _TMFP_Paint(Token, Size, _TMFP_STATES[StateName])
	PixelProbe_Save(Shot, "tray_menu_" . Font . "_" . RowIndex . "_" . StateName)
	_TMFP_AssertOnlyTheRow(Shot, Size, Where)
	Column := _TMFP_TextColumn(Size)
	Background := PixelProbe_Dominant(Shot, Column.X, Column.Y, Column.W, Column.H).Rgb
	Ink := PixelProbe_Ink(Shot, Column.X, Column.Y, Column.W, Column.H, Background, _TMFP_INK_CONTRAST)
	AssertTrue(Ink.Count > 0 && Ink.Shapes >= 3, Where . ": the text is drawn, " . Ink.Shapes . " shapes")
	AssertTrue(Ink.Top > Column.Y && Ink.Bottom < Column.Y + Column.H - 1,
		Where . ": the text's ink touches the row's edge (rows " . Ink.Top . " to " . Ink.Bottom . " in "
		. Column.Y . " to " . (Column.Y + Column.H - 1) . "): it is cut")
	; The text fits its column: DrawText would otherwise cut its end.
	Parts := _TrayMenuFont_Split(Text)
	Left := _TMFP_TextExtent(_TrayMenuFont.Font, StrReplace(Parts[1], "&"))
	Right := _TMFP_TextExtent(_TrayMenuFont.Font, Parts[2])
	AssertTrue(Left.W + (Parts[2] != "" ? Right.W : 0) <= Column.W && Left.H <= Column.H,
		Where . ": the text needs " . Left.W . "+" . Right.W . "x" . Left.H . " px in a " . Column.W . "x"
		. Column.H . " column")
	if AssertContrast
		AssertTrue(Ink.Contrast >= 7.0, Where . ": the text is " . Round(Ink.Contrast, 2) . ":1 on its row, below 7:1"
			. " (WCAG 1.4.6)")
	return { Line: Format("{1}: {2:.2f}:1, ink #{3:06X} on #{4:06X}, row {5}x{6} px", Where, Ink.Contrast, Ink.Rgb,
		Background, Size.W, Size.H), Ink: Ink }
}

; Runs every row of one reading font through the checks; the face's ink must
; also differ from the same rows in the system menu font.
_TMFP_CheckFont(Font, Family) {
	global _TrayMenuFont, _TMFP_ROWS
	Face := _TrayMenuFont_Face(Font)
	AssertTrue(IsObject(Face) && Face.Family == Family, Font . ": the face is " . Family)
	Handle := _TrayMenuFont_Handle(Face.Family)
	AssertEqual(Family, _TMFP_RealisedFace(Handle), Font . ": GDI realises the face asked for, not a substitute")
	M := Menu()
	for Text in _TMFP_ROWS
		M.Add(Text, (*) => 0)
	AssertEqual(_TMFP_ROWS.Length, TrayMenuFont_ConvertPopup(M.Handle, Face), Font . ": every row is owner-drawn")
	Report := []
	for Index, Text in _TMFP_ROWS {
		Token := _TrayMenuFont_ReadItem(M.Handle, A_Index - 1).Data
		Size := _TMFP_Measure(Token)
		Normal := _TMFP_CheckRow(Font, Face, Text, Index, Token, Size, "normal", true)
		Report.Push(Normal.Line)
		Report.Push(_TMFP_CheckRow(Font, Face, Text, Index, Token, Size, "highlighted", true).Line)
		Report.Push(_TMFP_CheckRow(Font, Face, Text, Index, Token, Size, "greyed", false).Line)
		; The same row painted by the same routine in the system menu font.
		System := _TMFP_SystemMenuFont()
		Saved := _TrayMenuFont.Font
		try {
			_TrayMenuFont.Font := System
			Plain := _TMFP_Paint(Token, Size, 0)
		} finally {
			_TrayMenuFont.Font := Saved
			DllCall("gdi32\DeleteObject", "Ptr", System)
		}
		Column := _TMFP_TextColumn(Size)
		PlainInk := PixelProbe_Ink(Plain, Column.X, Column.Y, Column.W, Column.H,
			PixelProbe_Dominant(Plain, Column.X, Column.Y, Column.W, Column.H).Rgb, _TMFP_INK_CONTRAST)
		Overlap := PixelProbe_MaskOverlap(Normal.Ink, PlainInk)
		AssertTrue(Overlap < 0.8, Font . " « " . Text . " »: the ink is the system font's (overlap " . Round(Overlap, 2)
			. "), not " . Family . "'s")
	}
	return Report
}

_TMFP_Note(Lines) {
	for Line in Lines
		_TestAppendProgress("# tray menu pixels: " . Line)
}





; ============================
; ============================
; ======= 3/ The cases =======
; ============================
; ============================

_TMFP_OpenDyslexic() {
	_TMF_With("dyslexic", () => _TMFP_Note(_TMFP_CheckFont("dyslexic", "OpenDyslexic")))
}
Test("tray menu font pixels: OpenDyslexic rows are drawn in their face, uncut, at 7:1 (a11y-pixels-2026-12-07)",
	_TMFP_OpenDyslexic)

_TMFP_Hyperlegible() {
	_TMF_With("hyperlegible", () => _TMFP_Note(_TMFP_CheckFont("hyperlegible", "Atkinson Hyperlegible")))
}
Test("tray menu font pixels: Atkinson Hyperlegible rows are drawn in their face, uncut, at 7:1 (a11y-pixels-2026-12-07)",
	_TMFP_Hyperlegible)

; The checks see pixels: a row measured too short for its face has its ink
; cut at the edge, and the case must say so.
_TMFP_RefusesACutRow() {
	_TMF_With("dyslexic", () => _TMFP_RefusesACutRowBody())
}
_TMFP_RefusesACutRowBody() {
	Face := _TrayMenuFont_Face("dyslexic")
	_TrayMenuFont_Handle(Face.Family)
	M := Menu()
	M.Add(_TMFP_ROWS[1], (*) => 0)
	TrayMenuFont_ConvertPopup(M.Handle, Face)
	Token := _TrayMenuFont_ReadItem(M.Handle, 0).Data
	Size := _TMFP_Measure(Token)
	Short := { W: Size.W, H: Size.H // 2 }
	Message := ""
	try _TMFP_CheckRow("dyslexic", Face, _TMFP_ROWS[1], 1, Token, Short, "normal", true)
	catch Error as Err
		Message := Err.Message
	AssertTrue(InStr(Message, "it is cut") || InStr(Message, "px in a"),
		"a row half as tall as its text is refused as cut, got: " . Message)
}
Test("tray menu font pixels: a row too short for its text is refused (a11y-pixels-2026-12-07)", _TMFP_RefusesACutRow)

; A face Windows cannot find is realised as another one: the check refuses it.
_TMFP_RefusesASubstitutedFace() {
	_TMF_With("dyslexic", () => _TMFP_RefusesASubstitutedFaceBody())
}
_TMFP_RefusesASubstitutedFaceBody() {
	Handle := _TrayMenuFont_Handle("Ergopti No Such Face")
	AssertTrue(_TMFP_RealisedFace(Handle) != "Ergopti No Such Face",
		"GetTextFace names the face GDI substituted, so a missing face cannot pass")
}
Test("tray menu font pixels: a face GDI substitutes is told apart (a11y-pixels-2026-12-07)", _TMFP_RefusesASubstitutedFace)
