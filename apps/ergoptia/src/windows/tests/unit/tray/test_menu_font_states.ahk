; tests/unit/tray/test_menu_font_states.ahk

; ==============================================================================
; MODULE: Tray Menu Font Row State Tests
; DESCRIPTION:
; Looks at what tray/adapters/menu_font.ahk measures and paints for each row
; state: the accelerator column and height, the check mark, the selection, the
; greyed text, the mnemonic underline and the row's own icon.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ A painted row =======
; ================================
; ================================

_TMFS_With(Body) {
	global _TrayMenuFont, _ReadingPrefsValues
	SavedState := _TrayMenuFont, SavedPrefs := _ReadingPrefsValues
	_TrayMenuFont := 0
	_ReadingPrefsValues := Map(ConfigLeaf.READING_FONT, "dyslexic",
		ConfigLeaf.READING_SPACING, ReadingPrefs_Default(ConfigLeaf.READING_SPACING))
	try {
		TrayMenuFont_Init()
		Face := _TrayMenuFont_Face("dyslexic")
		_TrayMenuFont_Handle(Face.Family)
		M := Menu()
		for Text in ["&Item", "&Item`tCtrl+I", "&Item label much longer"]
			M.Add(Text, (*) => 0)
		TrayMenuFont_ConvertPopup(M.Handle, Face)
		Tokens := []
		loop 3
			Tokens.Push(_TrayMenuFont_ReadItem(M.Handle, A_Index - 1).Data)
		Body(Tokens)
	} finally {
		TrayMenuFont_Uninstall()
		if IsObject(_TrayMenuFont) {
			_TrayMenuFont_ReleaseTheme()
			if _TrayMenuFont.Font
				DllCall("gdi32\DeleteObject", "ptr", _TrayMenuFont.Font)
		}
		_TrayMenuFont := SavedState
		_ReadingPrefsValues := SavedPrefs
	}
}

_TMFS_Measure(Token) {
	P := A_PtrSize
	Data := Buffer(P == 8 ? 32 : 24, 0)
	NumPut("uint", 1, Data, 0)
	NumPut("uptr", Token, Data, P == 8 ? 24 : 20)
	TrayMenuFont_OnMeasureItem(0, Data.Ptr, 0x2C, A_ScriptHwnd)
	return { W: NumGet(Data, 12, "uint"), H: NumGet(Data, 16, "uint") }
}

_TMFS_Draw(Token, State, Type := 1) {
	Size := _TMFS_Measure(Token)
	P := A_PtrSize
	Answer := { Value: "" }
	Painter(Dc) {
		Data := Buffer(P == 8 ? 64 : 48, 0)
		NumPut("uint", Type, Data, 0)
		NumPut("uint", State, Data, 16)
		NumPut("ptr", Dc, Data, P == 8 ? 32 : 24)
		NumPut("int", 0, "int", 0, "int", Size.W, "int", Size.H, Data, P == 8 ? 40 : 28)
		NumPut("uptr", Token, Data, P == 8 ? 56 : 44)
		Answer.Value := TrayMenuFont_OnDrawItem(0, Data.Ptr, 0x2B, A_ScriptHwnd)
	}
	Shot := PixelProbe_Draw(Size.W, Size.H, Painter, 0xFF00FF)
	return { Shot: Shot, Size: Size, Answer: Answer.Value }
}

; The number of pixels that differ between two paints inside a column range.
_TMFS_Differences(A, B, From, To) {
	Count := 0
	loop A.Size.H {
		Y := A_Index - 1
		loop To - From
			Count += A.Shot.Get(From + A_Index - 1, Y) != B.Shot.Get(From + A_Index - 1, Y)
	}
	return Count
}





; ===========================
; ===========================
; ======= 2/ Measures =======
; ===========================
; ===========================

_TMFS_Measures(Tokens) {
	Plain := _TMFS_Measure(Tokens[1]), Keyed := _TMFS_Measure(Tokens[2]), Long := _TMFS_Measure(Tokens[3])
	Metrics := _TrayMenuFont_Metrics()
	AssertTrue(Keyed.W >= Plain.W + 4 * Metrics.Pad, "the accelerator column keeps its own room and spacing")
	AssertTrue(Long.W > Plain.W, "a longer text is wider")
	AssertTrue(Plain.W > Metrics.Gutter + Metrics.Arrow, "gutter, text and arrow")
	AssertEqual(Plain.H, Long.H)
	AssertTrue(Plain.H >= Metrics.CheckHeight + 2 * Metrics.Pad, "the check mark fits the row")
	Data := Buffer(64, 0)
	NumPut("uint", 2, Data, 0)
	NumPut("uptr", Tokens[1], Data, A_PtrSize == 8 ? 24 : 20)
	AssertEqual("", TrayMenuFont_OnMeasureItem(0, Data.Ptr, 0x2C, A_ScriptHwnd), "another control is not measured")
	AssertEqual("", _TMFS_Draw(Tokens[1], 0, 2).Answer, "nor painted")
	AssertEqual("", _TrayMenuFont_Split("a")[2])
	AssertEqual("a", _TrayMenuFont_Split("a`tb")[1])
	AssertEqual("b", _TrayMenuFont_Split("a`tb")[2])
}
Test("tray menu font states: a row is measured for its two columns", (*) => _TMFS_With(_TMFS_Measures))





; ==========================
; ==========================
; ======= 3/ States ========
; ==========================
; ==========================

_TMFS_States(Tokens) {
	Metrics := _TrayMenuFont_Metrics()
	Token := Tokens[1]
	Normal := _TMFS_Draw(Token, 0)
	Width := Normal.Size.W, Gutter := Metrics.Gutter
	AssertTrue(_TMFS_Differences(Normal, _TMFS_Draw(Token, 0x8), 0, Gutter) > 0,
		"a checked row shows its mark in the gutter")
	AssertEqual(0, _TMFS_Differences(Normal, _TMFS_Draw(Token, 0x8), Gutter, Width), "only there")
	AssertTrue(_TMFS_Differences(Normal, _TMFS_Draw(Token, 0x1), 0, Width) > 0, "the selected row stands out")
	AssertTrue(_TMFS_Differences(Normal, _TMFS_Draw(Token, 0x2), Gutter, Width) > 0, "a greyed row is greyed")
	AssertEqual(0, _TMFS_Differences(_TMFS_Draw(Token, 0x2), _TMFS_Draw(Token, 0x4), 0, Width),
		"disabled and greyed look alike")
	Keyed := _TMFS_Draw(Tokens[2], 0)
	RightInk := 0
	Background := Keyed.Shot.Get(1, 1)
	loop Keyed.Size.H {
		Y := A_Index - 1
		loop Metrics.Arrow + 20
			RightInk += Keyed.Shot.Get(Keyed.Size.W - Metrics.Arrow - A_Index, Y) != Background
	}
	AssertTrue(RightInk > 0, "the accelerator is painted at the right of the text column")
}
Test("tray menu font states: check, selection, greying and mnemonic show", (*) => _TMFS_With(_TMFS_States))

; Whether this host's DrawText leaves the mnemonic underline out on request.
_TMFS_HostHidesPrefixes() {
	Inks := []
	for Flags in [0x20, 0x20 | 0x100000]
		Inks.Push(PixelProbe_Draw(40, 24, _TMFS_PrefixPainter.Bind(Flags), 0xFFFFFF))
	loop 24 {
		Y := A_Index - 1
		loop 40
			if Inks[1].Get(A_Index - 1, Y) != Inks[2].Get(A_Index - 1, Y)
				return true
	}
	return false
}

_TMFS_PrefixPainter(Flags, Dc) {
	Rect := Buffer(16, 0)
	NumPut("int", 0, "int", 0, "int", 40, "int", 24, Rect)
	DllCall("DrawTextW", "ptr", Dc, "wstr", "&Item", "int", -1, "ptr", Rect, "uint", Flags)
}

_TMFS_HiddenPrefix(Tokens) {
	if !_TMFS_HostHidesPrefixes()
		TestNotExecuted("This host's DrawText underlines the mnemonic even with DT_HIDEPREFIX.")
	Normal := _TMFS_Draw(Tokens[1], 0)
	AssertTrue(_TMFS_Differences(Normal, _TMFS_Draw(Tokens[1], 0x100), 0, Normal.Size.W) > 0,
		"ODS_NOACCEL hides the underline")
}
Test("tray menu font states: ODS_NOACCEL hides the mnemonic underline", (*) => _TMFS_With(_TMFS_HiddenPrefix))





; =============================
; =============================
; ======= 4/ Row icons ========
; =============================
; =============================

; A solid 32-bit premultiplied bitmap, or a 24-bit one.
_TMFS_Bitmap(Side, Bits, Argb) {
	Header := Buffer(40, 0)
	NumPut("uint", 40, "int", Side, "int", -Side, "ushort", 1, "ushort", Bits, Header)
	Pixels := 0
	Handle := DllCall("gdi32\CreateDIBSection", "ptr", 0, "ptr", Header, "uint", 0, "ptr*", &Pixels,
		"ptr", 0, "uint", 0, "ptr")
	Stride := ((Side * Bits + 31) // 32) * 4
	loop Side {
		Row := A_Index - 1
		loop Side {
			At := Row * Stride + (A_Index - 1) * (Bits // 8)
			NumPut("uchar", Argb & 0xFF, "uchar", (Argb >> 8) & 0xFF, "uchar", (Argb >> 16) & 0xFF, Pixels + At)
			if Bits == 32
				NumPut("uchar", 0xFF, Pixels + At + 3)
		}
	}
	return Handle
}

; Windows gives drawing handles whose 32nd bit is set or not, as it likes, and reads both the
; same: the sign-extended form of a usual handle stands for the ones it did not give here.
_TMFS_HighHandle(Token, Size, X, Y) {
	global _TrayMenuFont
	Bitmap := _TMFS_Bitmap(8, 32, 0x00CC00)
	try {
		_TrayMenuFont.Items[Token].Bitmap := Bitmap | -0x100000000
		return _TMFS_Draw(Token, 0).Shot.Get(X, Y) == 0x00CC00
	} finally {
		_TrayMenuFont.Items[Token].Bitmap := 0
		DllCall("gdi32\DeleteObject", "ptr", Bitmap)
	}
}

_TMFS_Icons(Tokens) {
	global _TrayMenuFont
	Metrics := _TrayMenuFont_Metrics()
	Token := Tokens[1]
	Size := _TMFS_Measure(Token)
	X := (Metrics.Gutter - Metrics.Check) // 2 + Metrics.Check // 2
	Y := Size.H // 2
	for Bits in [32, 24] {
		Bitmap := _TMFS_Bitmap(8, Bits, 0x00CC00)
		try {
			_TrayMenuFont.Items[Token].Bitmap := Bitmap
			Full := _TMFS_Draw(Token, 0)
			AssertEqual(0x00CC00, Full.Shot.Get(X, Y), Bits . "-bit: the row's icon is centred in the check column")
			AssertTrue(_TMFS_Draw(Token, 0x8).Shot.Get(X, Y) != 0x00CC00 || Metrics.Check < 8,
				"a checked row shows its mark, not its icon")
			Faded := _TMFS_Draw(Token, 0x2).Shot.Get(X, Y)
			AssertTrue(Faded != 0x00CC00, Bits . "-bit: a greyed row's icon is faded")
			AssertTrue(((Faded >> 8) & 0xFF) > 0x20, "faded, not erased")
		} finally {
			_TrayMenuFont.Items[Token].Bitmap := 0
			DllCall("gdi32\DeleteObject", "ptr", Bitmap)
		}
	}
	AssertTrue(_TMFS_HighHandle(Token, Size, X, Y), "an icon whose handle has its 32nd bit set is painted too")
	Plain := _TMFS_Draw(Token, 0)
	for Predefined in [1, 11, 0xFFFFFFFF, -1] {
		_TrayMenuFont.Items[Token].Bitmap := Predefined
		AssertEqual(0, _TMFS_Differences(Plain, _TMFS_Draw(Token, 0), 0, Size.W),
			"a predefined bitmap value paints nothing: " . Predefined)
	}
}
Test("tray menu font states: a row's own icon is painted, faded when greyed", (*) => _TMFS_With(_TMFS_Icons))
