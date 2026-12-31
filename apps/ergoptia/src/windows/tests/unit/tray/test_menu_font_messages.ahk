; tests/unit/tray/test_menu_font_messages.ahk

; ==============================================================================
; MODULE: Tray Menu Font Message And Paint Tests
; DESCRIPTION:
; Drives tray/adapters/menu_font.ahk the way Windows does, by window message, and
; reads what it gives back: the registered handlers, the face it loads, the font
; it asks GDI for, the refusal of the dark theme class, the row's size, and what
; the classic and the themed paints leave on the pixels.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ By message ========
; ==============================
; ==============================

_MWF_Send(Message, WParam, LParam) {
	return DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", Message, "uptr", WParam, "ptr", LParam, "ptr")
}

_MWF_Handlers(Tokens) {
	P := A_PtrSize
	Measure := Buffer(P == 8 ? 32 : 24, 0)
	NumPut("uint", 1, Measure, 0)
	NumPut("uptr", Tokens[1], Measure, P == 8 ? 24 : 20)
	AssertEqual(1, _MWF_Send(0x2C, 0, Measure.Ptr), "WM_MEASUREITEM is answered")
	AssertTrue(NumGet(Measure, 12, "uint") > 0 && NumGet(Measure, 16, "uint") > 0, "with a size")
	Draw := Buffer(P == 8 ? 64 : 48, 0)
	NumPut("uint", 1, Draw, 0)
	Dc := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
	try {
		NumPut("ptr", Dc, Draw, P == 8 ? 32 : 24)
		NumPut("uptr", Tokens[1], Draw, P == 8 ? 56 : 44)
		AssertEqual(1, _MWF_Send(0x2B, 0, Draw.Ptr), "WM_DRAWITEM is answered")
	} finally DllCall("gdi32\DeleteDC", "ptr", Dc)
	Handle := 0
	for Key in _TrayMenuFont.MenuTokens
		Handle := Key
	AssertEqual((2 << 16) | 0, _MWF_Send(0x120, Ord("i"), Handle), "WM_MENUCHAR runs the row of the key")
	TrayMenuFont_Uninstall()
	NumPut("uint", 0, Measure, 12)
	AssertEqual(0, _MWF_Send(0x2C, 0, Measure.Ptr), "uninstalled, nothing is measured")
	AssertEqual(0, NumGet(Measure, 12, "uint"))
}
Test("tray menu font: Windows reaches the handlers by their messages (font-messages)",
	(*) => _TMFS_With(_MWF_Handlers))

_MWF_FaceIsLoadedOnce() {
	global _TrayMenuFont
	_TrayMenuFont.Loaded := Map()
	Face := 0
	Lines := _MWT_Logged(() => Face := _TrayMenuFont_Face("dyslexic"))
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [TrayMenuFont]", "Loaded the tray menu face", Face.Path),
		"the face file is given to GDI and said so")
	AssertTrue(_TrayMenuFont.Loaded.Has(Face.Path))
	Lines := _MWT_Logged(() => _TrayMenuFont_Face("dyslexic"))
	AssertEqual(0, _MWT_Count(Lines, "Loaded the tray menu face"), "a loaded face is not added twice")
}
Test("tray menu font: a face is added to the process once (font-messages)",
	(*) => _TMFL_With("dyslexic", _MWF_FaceIsLoadedOnce))

_MWF_LongFamilyIsCut() {
	Family := "Abcdefghij Klmnopqrst Uvwxyzabcd Efghijklm"
	Handle := _TrayMenuFont_Handle(Family)
	AssertTrue(Handle != 0, "a family longer than a LOGFONT holds still gives a font")
	LogFont := Buffer(92, 0)
	DllCall("gdi32\GetObjectW", "ptr", Handle, "int", 92, "ptr", LogFont, "int")
	AssertEqual(SubStr(Family, 1, 31), StrGet(LogFont.Ptr + 28, 32, "UTF-16"), "31 characters and the terminator")
}
Test("tray menu font: a long family name is cut to what GDI holds (font-messages)",
	(*) => _TMFL_With("dyslexic", _MWF_LongFamilyIsCut))

_MWF_DarkRefusalIsSaidOnce() {
	global _TrayMenuStyle, _TrayMenuFont, TRAY_MENU_STYLE_DARK_THEME_CLASS
	if !DllCall("uxtheme\IsThemeActive", "int")
		TestNotExecuted("No visual style runs on this host.")
	SavedStyle := _TrayMenuStyle, SavedClass := TRAY_MENU_STYLE_DARK_THEME_CLASS
	_TrayMenuStyle := { Dark: true }
	TRAY_MENU_STYLE_DARK_THEME_CLASS := "NoSuchPopupClass"
	try {
		Themes := []
		; Each opening is captured apart: the logger folds a repeated line.
		Open() {
			Themes.Push(_TrayMenuFont_Theme())
			_TrayMenuFont_ReleaseTheme()
		}
		Lines := _MWT_Logged(Open)
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuFont]", "NoSuchPopupClass", "could not be opened"),
			"the refused dark class is said")
		Lines := _MWT_Logged(Open)
		AssertEqual(0, _MWT_Count(Lines, "NoSuchPopupClass"), "and not again at the next opening")
		AssertTrue(Themes[1] != 0 && Themes[2] != 0, "the rows are drawn with the light menu's class")
		AssertTrue(_TrayMenuFont.DarkRefused)
	} finally {
		_TrayMenuFont_ReleaseTheme()
		_TrayMenuStyle := SavedStyle, TRAY_MENU_STYLE_DARK_THEME_CLASS := SavedClass
	}
}
Test("tray menu font: a refused dark theme class is logged once (font-messages)",
	(*) => _TMFL_With("dyslexic", _MWF_DarkRefusalIsSaidOnce))

_MWF_RowSize(Tokens) {
	global _TrayMenuFont
	Plain := _TMFS_Measure(Tokens[1]), Keyed := _TMFS_Measure(Tokens[2])
	M := _TrayMenuFont_Metrics()
	Label := _TMFP_TextExtent(_TrayMenuFont.Font, "&Item")
	Key := _TMFP_TextExtent(_TrayMenuFont.Font, "Ctrl+I")
	AssertEqual(M.Gutter + Label.W + M.Arrow, Plain.W, "check gutter, label and submenu arrow")
	AssertEqual(Key.W + 4 * M.Pad, Keyed.W - Plain.W, "the accelerator sits four paddings after the label")
	AssertEqual(Max(Label.H + 2 * M.Pad, M.CheckHeight + 2 * M.Pad), Plain.H)
}
Test("tray menu font: a row is as wide as its columns (font-messages)", (*) => _TMFS_With(_MWF_RowSize))





; The face takes the system menu font's size and weight (LOGFONTW's lfHeight
; and lfWeight), so a reading font changes the face only.
_MWF_FontKeepsTheMenuSize() {
	System := _TMFP_SystemMenuFont()
	Expected := Buffer(92, 0), Actual := Buffer(92, 0)
	DllCall("gdi32\GetObjectW", "ptr", System, "int", 92, "ptr", Expected, "int")
	DllCall("gdi32\DeleteObject", "ptr", System)
	DllCall("gdi32\GetObjectW", "ptr", _TrayMenuFont_Handle("Arial"), "int", 92, "ptr", Actual, "int")
	AssertTrue(NumGet(Expected, 0, "int") != 0, "control: the system menu font states its height")
	AssertEqual(NumGet(Expected, 0, "int"), NumGet(Actual, 0, "int"), "height")
	AssertEqual(NumGet(Expected, 16, "int"), NumGet(Actual, 16, "int"), "weight")
}
Test("tray menu font: the face keeps the menu font's size and weight (font-messages)",
	(*) => _TMFL_With("dyslexic", _MWF_FontKeepsTheMenuSize))

_MWF_UnknownRowIsLeftAlone(Tokens) {
	Draw := Buffer(A_PtrSize == 8 ? 64 : 48, 0)
	NumPut("uint", 1, Draw, 0)
	NumPut("uptr", 987654, Draw, A_PtrSize == 8 ? 56 : 44)
	AssertEqual("", TrayMenuFont_OnDrawItem(0, Draw.Ptr, 0x2B, A_ScriptHwnd), "another owner's row is not painted")
}
Test("tray menu font: a row the module did not convert is not painted (font-messages)",
	(*) => _TMFS_With(_MWF_UnknownRowIsLeftAlone))





; ================================
; ================================
; ======= 2/ On the pixels =======
; ================================
; ================================

; Paints one row Width pixels wide, however narrow its text is.
_MWF_Paint(Token, State, Width := 0) {
	Size := _TMFS_Measure(Token)
	Width := Width ? Width : Size.W
	P := A_PtrSize
	Painter(Dc) {
		Data := Buffer(P == 8 ? 64 : 48, 0)
		NumPut("uint", 1, Data, 0)
		NumPut("uint", State, Data, 16)
		NumPut("ptr", Dc, Data, P == 8 ? 32 : 24)
		NumPut("int", 0, "int", 0, "int", Width, "int", Size.H, Data, P == 8 ? 40 : 28)
		NumPut("uptr", Token, Data, P == 8 ? 56 : 44)
		TrayMenuFont_OnDrawItem(0, Data.Ptr, 0x2B, A_ScriptHwnd)
	}
	return { Shot: PixelProbe_Draw(Width, Size.H, Painter, 0xFF00FF), W: Width, H: Size.H }
}

; The pixels of the columns [From, To) that have a color.
_MWF_CountColour(Paint, Colour, From, To) {
	Count := 0
	loop Paint.H {
		Y := A_Index - 1
		loop To - From
			Count += Paint.Shot.Get(From + A_Index - 1, Y) == Colour
	}
	return Count
}

; The first column of [From, To) that differs from the row's background, -1 when none does.
_MWF_FirstInk(Paint, From, To) {
	Background := Paint.Shot.Get(To - 1, 0)
	loop To - From {
		X := From + A_Index - 1
		loop Paint.H
			if Paint.Shot.Get(X, A_Index - 1) != Background
				return X
	}
	return -1
}

_MWF_TextColumns(Tokens) {
	global _TrayMenuFont
	M := _TrayMenuFont_Metrics()
	Wide := 420
	Plain := _MWF_Paint(Tokens[1], 0, Wide)
	First := _MWF_FirstInk(Plain, M.Gutter, Wide - M.Arrow)
	AssertTrue(First >= M.Gutter && First < M.Gutter + 8, "the label starts at the gutter, not centered: " . First)
	Keyed := _MWF_Paint(Tokens[2], 0, Wide)
	Label := _TMFP_TextExtent(_TrayMenuFont.Font, "&Item")
	Key := _TMFP_TextExtent(_TrayMenuFont.Font, "Ctrl+I")
	Start := _MWF_FirstInk(Keyed, M.Gutter + Label.W + 4, Wide - M.Arrow)
	AssertTrue(Start >= Wide - M.Arrow - Key.W && Start < Wide - M.Arrow - Key.W + 8,
		"the whole accelerator ends at the submenu arrow: it starts at " . Start)
}
Test("tray menu font: the label is left aligned and the accelerator right aligned (font-paint)",
	(*) => _TMFS_With(_MWF_TextColumns))

; A COLORREF (0x00BBGGRR) as the capture reads it (0x00RRGGBB).
_MWF_Rgb(ColorRef) {
	return ((ColorRef & 0xFF) << 16) | (ColorRef & 0xFF00) | ((ColorRef >> 16) & 0xFF)
}

_MWF_SetColours(Indexes, Values) {
	Count := Indexes.Length
	Which := Buffer(4 * Count, 0), What := Buffer(4 * Count, 0)
	for Index in Indexes {
		NumPut("int", Index, Which, 4 * (A_Index - 1))
		NumPut("uint", Values[A_Index], What, 4 * (A_Index - 1))
	}
	AssertTrue(DllCall("SetSysColors", "int", Count, "ptr", Which, "ptr", What), "setup: the system colors are set")
}

; The same font drawn without smoothing: a host that smooths may leave a small sign
; no pixel in its full color, and a color is then told by none of them.
_MWF_Unsmoothed(Font) {
	static LOGFONT_SIZE := 92, QUALITY := 26, NONANTIALIASED_QUALITY := 3
	LogFont := Buffer(LOGFONT_SIZE, 0)
	AssertEqual(LOGFONT_SIZE, DllCall("gdi32\GetObjectW", "ptr", Font, "int", LOGFONT_SIZE, "ptr", LogFont), "setup: the font is read")
	NumPut("uchar", NONANTIALIASED_QUALITY, LogFont, QUALITY)
	Unsmoothed := DllCall("gdi32\CreateFontIndirectW", "ptr", LogFont, "ptr")
	AssertTrue(Unsmoothed, "setup: the font is drawn unsmoothed")
	return Unsmoothed
}

; Without visual styles the row is painted with the system's menu colors.
_MWF_ClassicColours(Tokens) {
	global _TrayMenuFont
	; COLOR_MENU, MENUTEXT, HIGHLIGHT, HIGHLIGHTTEXT, GRAYTEXT, each told apart.
	Indexes := [4, 7, 13, 14, 17]
	Probe := [0x102030, 0x0000FF, 0x00FF00, 0xFF0000, 0x808000]
	Saved := []
	for Index in Indexes
		Saved.Push(DllCall("GetSysColor", "int", Index, "uint"))
	_TrayMenuFont_ReleaseTheme()
	_TrayMenuFont.ThemeOpened := true, _TrayMenuFont.ThemeDark := TrayMenuStyle_IsDark()
	M := _TrayMenuFont_Metrics()
	Smoothed := {Font: _TrayMenuFont.Font, CheckFont: _TrayMenuFont.CheckFont}
	try {
		for Name, Font in Smoothed.OwnProps()
			_TrayMenuFont.%Name% := _MWF_Unsmoothed(Font)
		_MWF_SetColours(Indexes, Probe)
		Rows := Map()
		for State in [0x0, 0x1, 0x2, 0x3, 0x8]
			Rows[State] := _MWF_Paint(Tokens[1], State)
		Width := Rows[0].W
		for State, Background in Map(0x0, Probe[1], 0x1, Probe[3], 0x2, Probe[1], 0x3, Probe[1])
			AssertEqual(_MWF_Rgb(Background), Rows[State].Shot.Get(Width - 1, 0), "background of state " . State)
		for State, Text in Map(0x0, Probe[2], 0x1, Probe[4], 0x2, Probe[5], 0x3, Probe[5])
			AssertTrue(_MWF_CountColour(Rows[State], _MWF_Rgb(Text), M.Gutter, Width) > 0, "text of state " . State)
		AssertEqual(0, _MWF_CountColour(Rows[0], _MWF_Rgb(Probe[2]), 0, M.Gutter), "an unchecked gutter is empty")
		AssertTrue(_MWF_CountColour(Rows[0x8], _MWF_Rgb(Probe[2]), 0, M.Gutter) > 0,
			"the classic check mark is drawn in the text color")
	} finally {
		_MWF_SetColours(Indexes, Saved)
		for Name, Font in Smoothed.OwnProps()
			if _TrayMenuFont.%Name% != Font {
				DllCall("gdi32\DeleteObject", "ptr", _TrayMenuFont.%Name%)
				_TrayMenuFont.%Name% := Font
			}
	}
}
Test("tray menu font: without visual styles the system colors paint the row (font-paint)",
	(*) => _TMFS_With(_MWF_ClassicColours))

; The themed check mark is ink inside the check box, not the box alone.
_MWF_ThemedCheckHasItsMark(Tokens) {
	if !DllCall("uxtheme\IsThemeActive", "int")
		TestNotExecuted("No visual style runs on this host.")
	M := _TrayMenuFont_Metrics()
	Checked := _MWF_Paint(Tokens[1], 0x8)
	Left := (M.Gutter - M.Check) // 2, Top := (Checked.H - M.CheckHeight) // 2
	Ink := 0
	Fill := Checked.Shot.Get(Left + 2, Top + 2)
	loop M.CheckHeight - 6 {
		Y := Top + 2 + A_Index
		loop M.Check - 6
			Ink += PixelProbe_Contrast(Checked.Shot.Get(Left + 2 + A_Index, Y), Fill) >= 1.5
	}
	AssertTrue(Ink > 3, "the check box carries its mark: " . Ink . " pixels")
}
Test("tray menu font: a checked themed row carries the mark in its box (font-paint)",
	(*) => _TMFS_With(_MWF_ThemedCheckHasItsMark))

_MWF_ThemedSelectionFillsTheRow(Tokens) {
	if !DllCall("uxtheme\IsThemeActive", "int")
		TestNotExecuted("No visual style runs on this host.")
	Normal := _MWF_Paint(Tokens[1], 0, 300), Selected := _MWF_Paint(Tokens[1], 0x1, 300)
	Y := Normal.H // 2
	AssertTrue(Normal.Shot.Get(280, Y) != Selected.Shot.Get(280, Y), "the highlight reaches past the text")
}
Test("tray menu font: a selected themed row is highlighted across (font-paint)",
	(*) => _TMFS_With(_MWF_ThemedSelectionFillsTheRow))
