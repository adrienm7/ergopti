; tests/unit/tray/test_menu_font_paint_calls.ahk

; ==============================================================================
; MODULE: Tray Menu Font Painter Calls
; DESCRIPTION:
; What a reading-font menu row asks of GDI and of the visual style, answered by a
; stand-in: a row 300 pixels wide with a check mark of 20 by 17, so that every
; rectangle, state, color and flag can be worked out by hand. The host needs no
; visual style, no face and no second color scheme.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The stand-in =======
; ===============================
; ===============================

; The drawing calls: their library, argument types and return type; « ? » marks an
; answer the module may leave out.
_MPC_Api() {
	static Api := Map("GetSystemMetrics", "user32 int int", "GetDC", "user32 ptr ptr", "ReleaseDC", "user32 ptr ptr int?",
		"SelectObject", "gdi32 ptr ptr ptr?", "SaveDC", "gdi32 ptr int", "RestoreDC", "gdi32 ptr int int?",
		"DrawTextW", "user32 ptr wstr int ptr uint int?", "GetSysColor", "user32 int uint",
		"GetSysColorBrush", "user32 int ptr", "FillRect", "user32 ptr ptr ptr int?", "SetBkMode", "gdi32 ptr int int?",
		"SetTextColor", "gdi32 ptr uint uint?", "GetObjectW", "gdi32 ptr int ptr int",
		"CreateCompatibleDC", "gdi32 ptr ptr", "DeleteDC", "gdi32 ptr int?", "RtlMoveMemory", "kernel32 ptr ptr uptr int?",
		"AlphaBlend", "msimg32 ptr int int int int ptr int int int int uint int?",
		"DrawThemeBackground", "uxtheme ptr ptr int int ptr ptr int?",
		"GetThemeColor", "uxtheme ptr int int int uint* int")
	return Api
}

; Runs Body on the stand-in. Give is a map of name to Answer(Values, Args) for the
; calls whose answer matters; the others answer 0.
; @returns {Object} { Lines, Faults, Value }
_MPC_Run(Give, Body) {
	Told := { Lines: [], Faults: [], Value: "" }, Targets := Map()
	for Name, Types in _MPC_Api()
		Targets[Name] := _MSC_Target(StrSplit(Types, " ")[1], Name)
	_MSC_Recorded(DllCall, () => Told.Value := Body(), Answer)
	return Told
	Answer(Args) {
		for Name, Signature in _MPC_Api() {
			if !_MSC_Is(Args, Targets[Name])
				continue
			Values := _MPC_Values(Name, Signature, Args, Told)
			if Name == "RtlMoveMemory"
				return 0
			if !Give.Has(Name)
				return { Value: 0 }
			Fn := Give[Name]
			return { Value: Fn(Values, Args) }
		}
		return 0
	}
}

; The values of one call, told as text; its types are compared with the signature.
_MPC_Values(Name, Signature, Args, Told) {
	Types := StrSplit(Signature, " "), Types.RemoveAt(1)
	Last := Types.Pop(), Given := [], Values := [], Shown := []
	loop Args.Length // 2
		Given.Push(StrLower(Args[2 * A_Index]))
	if !(SubStr(Last, -1) == "?" && Given.Length == Types.Length)
		Types.Push(RTrim(Last, "?"))
	if _NIL_Join(Types) != _NIL_Join(Given)
		Told.Faults.Push(Name . " was called with " . _NIL_Join(Given))
	loop (Args.Length - 1) // 2 {
		Value := Args[2 * A_Index + 1]
		Values.Push(Value)
		if !(Value is VarRef)
			Shown.Push(Value is Buffer ? _MPC_Rect(Value) : Value)
	}
	if Name == "RtlMoveMemory"
		Told.Lines.Push("copy " . Values[3])
	else if Name != "GetSystemMetrics"
		Told.Lines.Push(Name . "(" . StrReplace(_NIL_Join(Shown), ",", " ") . ")")
	return Values
}

_MPC_Rect(Data) {
	return Data.Size > 17 ? "info" : Format("[{} {} {} {}]", NumGet(Data, 0, "int"), NumGet(Data, 4, "int"),
		NumGet(Data, 8, "int"), NumGet(Data, 12, "int"))
}

; The module's state for one row of the token 9, with fonts 701 and 702.
_MPC_WithRow(Text, Body, Options := Map()) {
	global _TrayMenuFont, _TrayMenuStyle
	Saved := [_TrayMenuFont, _TrayMenuStyle]
	_TrayMenuStyle := { Dark: Options.Get("dark", false) }
	_TrayMenuFont := { Items: Map(9, { Text: Text, Bitmap: Options.Get("bitmap", 0), Position: 0, Menu: 0 }),
		Font: 701, CheckFont: Options.Get("check_font", 702), Theme: Options.Get("theme", 0), ThemeOpened: true,
		ThemeDark: Options.Get("dark", false), DarkRefused: false }
	try return Body()
	finally _TrayMenuFont := Saved[1], _TrayMenuStyle := Saved[2]
}

_MPC_Metrics(Values, *) => Values[1] == 71 ? 20 : Values[1] == 72 ? 17 : -1

; Draws the row in the rectangle [10 4 310 36] and returns the calls between the save
; and the restore of the caller's device, as one text.
_MPC_Draw(Text, State, Options := Map(), Give := Map()) {
	Data := Buffer(64, 0)
	NumPut("uint", 1, Data, 0), NumPut("uint", State, Data, 16), NumPut("ptr", 500, Data, 32)
	NumPut("int", 10, "int", 4, "int", 310, "int", 36, Data, 40), NumPut("uptr", 9, Data, 56)
	Answers := Map("GetSystemMetrics", _MPC_Metrics, "SaveDC", (*) => 3, "SelectObject", (*) => 900,
		"GetSysColor", (Values, *) => 2000 + Values[1], "GetSysColorBrush", (Values, *) => 1000 + Values[1],
		"GetThemeColor", _MPC_ThemeColor)
	for Name, Fn in Give
		Answers[Name] := Fn
	Told := _MPC_WithRow(Text, () => _MPC_Run(Answers, () => TrayMenuFont_OnDrawItem(0, Data.Ptr, 0x2B, 0)), Options)
	AssertTrue(Told.Value, "the row is painted by the module")
	AssertEqual("", _NIL_Join(Told.Faults), "each call has the signature Windows declares")
	Lines := Told.Lines
	AssertEqual("copy 16", Lines.RemoveAt(1), "the row's own rectangle, and no more")
	AssertEqual("SaveDC(500)", Lines.RemoveAt(1))
	AssertEqual("RestoreDC(500 3)", Lines.Pop(), "the caller's device is given back as it was")
	return _TMN_Joined(Lines)
}

_MPC_ThemeColor(Values, Args) {
	Ref := Args[11], %Ref% := 3000 + Values[3]
	return 0
}

; The text of a row, last: transparent, in Color, in the reading font.
_MPC_Text(Color, Label, Flags := 0x24) {
	return Format("SetBkMode(500 1) | SetTextColor(500 {1}) | SelectObject(500 701) | DrawTextW(500 {2} -1 [50 4 280 36] {3})",
		Color, Label, Flags)
}





; ==================================
; ==================================
; ======= 2/ The painted row =======
; ==================================
; ==================================

_MPC_AThemedRow() {
	Themed := Map("theme", 800)
	Part := (Id, State, Rect) => Format("DrawThemeBackground(800 500 {1} {2} {3} 0) | ", Id, State, Rect)
	Row := "[10 4 310 36]", Box := "[20 11 40 28]"
	Ground := Part(9, 0, Row)
	Color := (State) => "GetThemeColor(800 14 " . State . " 3803) | "
	for State, Expected in Map(
			0x0, Ground . Color(1) . _MPC_Text(3001, "&Item"),
			0x1, Ground . Part(14, 2, Row) . Color(2) . _MPC_Text(3002, "&Item"),
			0x2, Ground . Color(3) . _MPC_Text(3003, "&Item"),
			0x5, Ground . Part(14, 4, Row) . Color(4) . _MPC_Text(3004, "&Item"),
			0x8, Ground . Part(12, 2, Box) . Part(11, 1, Box) . Color(1) . _MPC_Text(3001, "&Item"),
			0xC, Ground . Part(12, 1, Box) . Part(11, 2, Box) . Color(3) . _MPC_Text(3003, "&Item"),
			0x100, Ground . Color(1) . _MPC_Text(3001, "&Item", 0x100024))
		AssertEqual(Expected, _MPC_Draw("&Item", State, Themed), Format("state {:#x}", State))
}
Test("menu font paint calls: a themed row draws its ground, highlight, mark and text (menu-font-calls)", _MPC_AThemedRow)

_MPC_AStyleWithoutAColor() {
	for Refusal in [1, -2147467259] {
		Give := Map("GetThemeColor", ((Answer, *) => Answer).Bind(Refusal))
		for State, Index in Map(0x0, 7, 0x2, 17)
			AssertContains(_MPC_Draw("a", State, Map("theme", 800), Give), "SetTextColor(500 " . (2000 + Index) . ")",
				"without a color from the style, the system's own")
		for State, Disabled in Map(0x0, false, 0x2, true)
			AssertContains(_MPC_Draw("a", State, Map("theme", 800, "dark", true), Give),
				"SetTextColor(500 " . TrayMenuStyle_DarkTextColor(Disabled) . ")", "on a dark row, the dark menus' own")
	}
}
Test("menu font paint calls: a style without a text color leaves a readable one (menu-font-calls)", _MPC_AStyleWithoutAColor)

_MPC_AClassicRow() {
	Fill := (Index) => Format("GetSysColorBrush({1}) | FillRect(500 [10 4 310 36] {2}) | ", Index, 1000 + Index)
	Mark := (Color) => Format("SetBkMode(500 1) | SetTextColor(500 {1}) | SelectObject(500 702) | "
		. "DrawTextW(500 a 1 [20 11 40 28] 37) | ", Color)
	Color := (Index) => "GetSysColor(" . Index . ") | "
	for State, Expected in Map(
			0x0, Fill(4) . Color(7) . _MPC_Text(2007, "&Item"), 0x1, Fill(13) . Color(14) . _MPC_Text(2014, "&Item"),
			0x2, Fill(4) . Color(17) . _MPC_Text(2017, "&Item"), 0x3, Fill(4) . Color(17) . _MPC_Text(2017, "&Item"),
			0x8, Fill(4) . Color(7) . Mark(2007) . _MPC_Text(2007, "&Item"))
		AssertEqual(Expected, _MPC_Draw("&Item", State), Format("state {:#x}", State))
	AssertEqual(Fill(4) . Color(7) . _MPC_Text(2007, "&Item"), _MPC_Draw("&Item", 0x8, Map("check_font", 0)),
		"without its face the mark is left out, not drawn as a letter")
}
Test("menu font paint calls: without visual styles the system's colors draw the row (menu-font-calls)", _MPC_AClassicRow)

_MPC_AnAcceleratorIsOnTheRight() {
	Drawn := _MPC_Draw("&Item`tCtrl+I", 0)
	AssertContains(Drawn, "DrawTextW(500 &Item -1 [50 4 280 36] 36) | DrawTextW(500 Ctrl+I -1 [50 4 280 36] 38)")
	AssertEqual(1, _TMFM_Count(_MPC_Draw("mutated`t", 0), "DrawTextW"), "an empty accelerator draws nothing")
	AssertEqual(2, _TMFM_Count(_MPC_Draw("a`tmutated", 0), "DrawTextW"), "any other text is one")
}
_TMFM_Count(Text, Needle) {
	StrReplace(Text, Needle, , , &Count)
	return Count
}
Test("menu font paint calls: the accelerator is drawn at the right of its row (menu-font-calls)",
	_MPC_AnAcceleratorIsOnTheRight)





; =================================
; =================================
; ======= 3/ The row's icon =======
; =================================
; =================================

; A bitmap 8 wide and 6 high, stored from the top, of Bits per pixel.
_MPC_Icon(Bits, Values, *) {
	NumPut("int", 8, "int", -6, Values[3], 4)
	NumPut("ushort", Bits, Values[3], 18)
	return 32
}

_MPC_AnIconIsCentered() {
	for Kind in [[32, 0x0, 0x01FF0000], [32, 0x2, 0x01600000], [24, 0x0, 0xFF0000], [24, 0x2, 0x600000]] {
		Drawn := _MPC_Draw("a", Kind[2], Map("bitmap", 5000), Map("GetObjectW", _MPC_Icon.Bind(Kind[1]),
			"CreateCompatibleDC", (*) => 600))
		AssertContains(Drawn, "GetObjectW(5000 32 info) | CreateCompatibleDC(500) | SelectObject(600 5000) | "
			. "AlphaBlend(500 26 16 8 6 600 0 0 8 6 " . Kind[3] . ") | SelectObject(600 900) | DeleteDC(600)",
			Kind[1] . " bits, state " . Kind[2])
	}
	Drawn := _MPC_Draw("a", 0, Map("bitmap", 5000), Map("GetObjectW", (*) => 2, "CreateCompatibleDC", (*) => 600))
	AssertContains(Drawn, "AlphaBlend(500 30 19 0 0 600 0 0 0 0 16711680)", "an object without a size covers nothing")
	AssertFalse(InStr(_MPC_Draw("a", 0x8, Map("bitmap", 5000)), "GetObjectW"), "a checked row shows its mark instead")
	AssertFalse(InStr(_MPC_Draw("a", 0, Map("bitmap", 5000)), "CreateCompatibleDC"), "a bitmap that is gone is not drawn")
}
Test("menu font paint calls: a row's icon is centered, faded when grayed, and its device freed (menu-font-calls)",
	_MPC_AnIconIsCentered)

_MPC_PredefinedIconsAreNoBitmaps() {
	for Bitmap, IsBitmap in Map(-2, true, -1, false, 0, false, 1, false, 11, false, 12, true, 0xFFFFFFFE, true,
			0xFFFFFFFF, false, 0x100000000, true)
		AssertEqual(IsBitmap, InStr(_MPC_Draw("a", 0, Map("bitmap", Bitmap)), "GetObjectW") > 0, "value " . Bitmap)
}
Test("menu font paint calls: Windows' predefined icons are not read as bitmaps (menu-font-calls)",
	_MPC_PredefinedIconsAreNoBitmaps)





; ===============================
; ===============================
; ======= 4/ The measures =======
; ===============================
; ===============================

; Measures the row with a text High pixels high. @returns {Object} { W, H, Lines }
_MPC_Measure(Text, High := 14) {
	static Widths := Map("&Item", 31, "Ctrl+I", 42, " ", 99, "mutated", 50)
	Extent(Values, *) {
		NumPut("int", Widths[Values[2]], "int", High, Values[4], 8)
		return High
	}
	Data := Buffer(32, 0)
	NumPut("uint", 1, Data, 0), NumPut("uptr", 9, Data, 24)
	Told := _MPC_WithRow(Text, () => _MPC_Run(Map("GetSystemMetrics", _MPC_Metrics, "GetDC", (*) => 500,
		"SelectObject", (*) => 900, "DrawTextW", Extent), () => TrayMenuFont_OnMeasureItem(0, Data.Ptr, 0x2C, 0)))
	AssertTrue(Told.Value)
	AssertEqual("", _NIL_Join(Told.Faults))
	return { W: NumGet(Data, 12, "uint"), H: NumGet(Data, 16, "uint"), Lines: _TMN_Joined(Told.Lines) }
}

_MPC_ARowIsMeasured() {
	Ask := (Text) => "DrawTextW(500 " . Text . " -1 [0 0 0 0] 1056) | "
	Plain := _MPC_Measure("&Item")
	AssertEqual("GetDC(0) | SelectObject(500 701) | " . Ask("&Item") . Ask(" ") . "SelectObject(500 900) | ReleaseDC(0 500)",
		Plain.Lines, "in the reading font, on a screen device given back")
	AssertEqual(40 + 31 + 30, Plain.W, "the check column, the text, the submenu arrow")
	AssertEqual(17 + 10, Plain.H, "the check mark and its margins")
	Keyed := _MPC_Measure("&Item`tCtrl+I")
	AssertEqual(40 + 31 + 20 + 42 + 30, Keyed.W, "and the accelerator with its room")
	AssertEqual(40 + 50 + 30, _MPC_Measure("mutated").W, "any text has its width")
	AssertEqual(30 + 10, _MPC_Measure("&Item", 30).H, "a taller text makes a taller row")
	Small := _MPC_Run(Map("GetSystemMetrics", (Values, *) => Values[1] == 71 ? 4 : 3), _TrayMenuFont_Metrics).Value
	AssertEqual(2, Small.Pad, "a small check mark keeps two pixels of margin")
}
Test("menu font paint calls: a row is as large as its mark, texts and margins (menu-font-calls)", _MPC_ARowIsMeasured)
