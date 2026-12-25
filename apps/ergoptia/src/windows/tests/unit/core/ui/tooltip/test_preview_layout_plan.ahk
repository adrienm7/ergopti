; tests/unit/core/ui/tooltip/test_preview_layout_plan.ahk

; ==============================================================================
; MODULE: Tooltip Preview Layout Plan Tests
; DESCRIPTION:
; The hotstring stack is laid out as data before any window exists. With a
; measuring font where a character of an N-pixel font is N wide and N + 4 high,
; every control of a stack is a rectangle worked out by hand: bands, chips,
; labels, dimmed rows, separators, and the signature that decides whether the
; visible window can be redrawn.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ A known measure =======
; ==================================
; ==================================

; Runs a body where text measures StrLen * N by N + 4, N the font's pixels
; (half as wide again in bold), at 96 DPI; a text holding Ŧ is 10 higher. Font sizes 12 and 9 are 16 and 12 pixels.
_TTK_WithMeasure(Body) {
	Native := _TooltipMeasureGdiNative
	Font := { Px: 0, Bold: false }
	Fakes := Map(
		"GetScreenDC", (This) => 201,
		"ReleaseScreenDC", (This, Dc) => true,
		"GetVerticalDpi", (This, Dc) => 96,
		"CreateFont", (This, HeightPx, Name, Bold := false) => 1000 - HeightPx + (Bold ? 500 : 0),
		"DeleteObject", (This, Handle) => true,
		"SelectObject", (This, Dc, Handle) => (Handle >= 1000
			? (Font.Bold := Handle >= 1500, Font.Px := Mod(Handle - 1000, 500)) : 0, 401),
		"MeasureText", (This, Dc, Text, Size) => (NumPut(
			"Int", StrLen(Text) * Font.Px * (Font.Bold ? 1.5 : 1), "Int", Font.Px + 4 + (InStr(Text, "Ŧ") ? 10 : 0), Size), true))
	Saved := Map()
	for Name, Fake in Fakes {
		Saved[Name] := Native.GetOwnPropDesc(Name)
		Native.DefineProp(Name, { Call: Fake })
	}
	try return _TTK_WithGlobals(Map("_TooltipMeasureFontCache", Map(), "_TooltipMeasureGdiCleanupDebt", [],
		"_TOOLTIP_FONT_NAME", "Known", "_TOOLTIP_FONT_SIZE", 12, "_TOOLTIP_LABEL_FONT_SIZE", 9,
		"_TOOLTIP_INFO_FONT_SIZE", 6,
		"_TOOLTIP_PADDING_X", 14, "_TOOLTIP_PADDING_Y", 7, "_TOOLTIP_LABEL_GAP", 16,
		"_TOOLTIP_GLYPH_BADGE_PAD_X", 4, "_TOOLTIP_GLYPH_BADGE_PAD_Y", 1, "_TOOLTIP_GLYPH_BADGE_GAP", 8,
		"_TOOLTIP_TEXT_HEX", "FFFFFF", "_TOOLTIP_DIM_COLOR_HEX", "8C8C8C", "_TOOLTIP_LABEL_COLOR_HEX", "AAAAAA",
		"_TOOLTIP_SEP_COLOR_HEX", "545454", "_TOOLTIP_GLYPH_BADGE_HEX", "D1D1D1", "UI_HIGH_CONTRAST", false,
		"_TOOLTIP_DEFAULT_BG_HEX", "242424", "_TOOLTIP_LIGHTNESS", 0.13, "_TOOLTIP_SATURATION", 0.85,
		"_TOOLTIP_CORNER_RADIUS", 14), Body)
	finally {
		for Name, Descriptor in Saved
			Native.DefineProp(Name, Descriptor)
	}
}

; One control as "text x,y wxh font / style".
_TTK_Control(Control) {
	return "« " . Control.Text . " » " . Control.X . "," . Control.Y . " " . Control.W . "x" . Control.H
		. " " . Control.Font . " / " . Control.Style
}

_TTK_AssertControls(Expected, Controls) {
	Actual := []
	for Control in Controls
		Actual.Push(_TTK_Control(Control))
	for Index, Line in Expected
		AssertEqual(Line, Index <= Actual.Length ? Actual[Index] : "(none)", "control " . Index)
	AssertEqual(Expected.Length, Actual.Length, "no other control: " . _TTK_Join(Actual, " · "))
}





; ============================
; ============================
; ======= 2/ The stack =======
; ============================
; ============================

_TSTL_KnownMeasure() {
	Size := _TooltipMeasureText("abc")
	AssertEqual("48x20", Size.W . "x" . Size.H)
	Size := _TooltipMeasureText("abc", true)
	AssertEqual("72x20", Size.W . "x" . Size.H, "bold is measured in bold")
	Size := _TooltipMeasureTextSize("abc", 9)
	AssertEqual("36x16", Size.W . "x" . Size.H)
}
Test("tooltip layout plan: text is measured at the main size, bold on demand", () => _TTK_WithMeasure(_TSTL_KnownMeasure))

_TSTL_OneRow() {
	Plan := _TooltipLayoutPlan([{ Text: "abcd" }])
	AssertEqual("92x34 242424", Plan.W . "x" . Plan.H . " " . Plan.BackColor)
	_TTK_AssertControls(["« abcd » 14,7 64x20 norm cFFFFFF s12 / BackgroundTrans"], Plan.Controls)
	AssertEqual("Known`nnorm cFFFFFF s12|BackgroundTrans`n", Plan.Signature)
}
Test("tooltip layout plan: one plain row is padded text and nothing else", () => _TTK_WithMeasure(_TSTL_OneRow))

_TSTL_MixedStack() {
	Plan := _TooltipLayoutPlan([
		{ Text: "abcd", TriggerLabel: "ab", ColorHex: "#FF0000" },
		{ Text: "abcdef", ColorHex: "#00FF00", Glyph: "g", IsDimmed: true, TriggerLabel: "x" },
		{ Text: "a", ColorHex: "#FF0000", IsDimmed: false }])
	AssertEqual("192x104 3D0505", Plan.W . "x" . Plan.H . " " . Plan.BackColor, "the window is tinted as its first row")
	_TTK_AssertControls([
		"« ab » 154,9 24x16 norm cAAAAAA s9 / BackgroundTrans",
		"« abcd » 42,7 96x20 norm cFFFFFF s12 / BackgroundTrans",
		"«  » 0,34 192x1 s1 / Background545454",
		"«  » 0,35 192x34 norm s1 / Background053D05",
		"« g » 14,43 20x18 norm c053D05 s9 / Center +0x200 Background707070",
		"« x » 154,44 24x16 norm c707070 s9 / BackgroundTrans",
		"« abcdef » 42,42 96x20 norm c8C8C8C strike s12 / BackgroundTrans",
		"«  » 0,69 192x1 s1 / Background545454",
		"« a » 42,77 96x20 norm cFFFFFF s12 / BackgroundTrans"], Plan.Controls)
}
Test("tooltip layout plan: a mixed stack aligns its columns and separates its rows", () => _TTK_WithMeasure(_TSTL_MixedStack))

_TSTL_LabelNudges() {
	global _TOOLTIP_LABEL_FONT_SIZE
	LabelAt := (Label) => (Control := _TooltipLayoutPlan([{ Text: "a", TriggerLabel: Label }]).Controls[1],
		Control.X . "," . Control.Y)
	; Text 16 wide, a one-character label 12 wide: the window is 72, the label at 46.
	AssertEqual("46,9", LabelAt("x"), "centred on the taller text")
	AssertEqual("46,10", LabelAt("*"), "the star sits high in its box: one down")
	AssertEqual("49,5", LabelAt("↵"), "the return sign sits right and low: three right, four up")
	_TOOLTIP_LABEL_FONT_SIZE := 10
	AssertEqual("49,4", LabelAt("↵"), "one spare pixel is enough to lift it")
	_TOOLTIP_LABEL_FONT_SIZE := 12
	AssertEqual("46,7", LabelAt("x"), "no room to centre in")
	AssertEqual("49,7", LabelAt("↵"), "so the return sign is not lifted either")
	_TOOLTIP_LABEL_FONT_SIZE := 18
	AssertEqual("46,7", LabelAt("x"), "a label taller than its text starts with it")
}
Test("tooltip layout plan: a label is centred, its star and return sign nudged", () => _TTK_WithMeasure(_TSTL_LabelNudges))

_TSTL_TallChip() {
	global _TOOLTIP_LABEL_FONT_SIZE
	_TOOLTIP_LABEL_FONT_SIZE := 18
	Plan := _TooltipLayoutPlan([{ Text: "a", Glyph: "g" }, { Text: "b" }])
	AssertEqual("84x79", Plan.W . "x" . Plan.H, "only the row that shows the chip grows")
	_TTK_AssertControls([
		"« g » 14,7 32x30 norm c242424 s18 / Center +0x200 BackgroundD1D1D1",
		"« a » 54,12 16x20 norm cFFFFFF s12 / BackgroundTrans",
		"«  » 0,44 84x1 s1 / Background545454",
		"« b » 54,52 16x20 norm cFFFFFF s12 / BackgroundTrans"], Plan.Controls)
	Badge := _TooltipMeasureGlyphBadge([{ Text: "a", Glyph: "ggg" }, { Glyph: "g" }, {}])
	AssertEqual("80,30,88", _TTK_Join([Badge.W, Badge.H, Badge.Zone]), "the column is as wide as its widest glyph")
	Badge := _TooltipMeasureGlyphBadge([{ Text: "a" }])
	AssertEqual("0,0,0", _TTK_Join([Badge.W, Badge.H, Badge.Zone]))
}
Test("tooltip layout plan: a chip taller than its text centres it", () => _TTK_WithMeasure(_TSTL_TallChip))

_TSTL_RowsOfTheirOwnHeight() {
	Plan := _TooltipLayoutPlan([{ Text: "a" }, { Text: "Ŧ", TriggerLabel: "Ŧ" }, { Text: "b", TriggerLabel: "x" }])
	AssertEqual("72x114", Plan.W . "x" . Plan.H, "34 + 1 + 44 + 1 + 34")
	_TTK_AssertControls([
		"« a » 14,7 16x20 norm cFFFFFF s12 / BackgroundTrans",
		"«  » 0,34 72x1 s1 / Background545454",
		"« Ŧ » 46,44 12x26 norm cAAAAAA s9 / BackgroundTrans",
		"« Ŧ » 14,42 16x30 norm cFFFFFF s12 / BackgroundTrans",
		"«  » 0,79 72x1 s1 / Background545454",
		"« x » 46,89 12x16 norm cAAAAAA s9 / BackgroundTrans",
		"« b » 14,87 16x20 norm cFFFFFF s12 / BackgroundTrans"], Plan.Controls)
}
Test("tooltip layout plan: each row has its own height and label", () => _TTK_WithMeasure(_TSTL_RowsOfTheirOwnHeight))

_TSTL_LoadingText() {
	Plan := _TooltipLayoutPlan([{ Text: "a", TextColorHex: "CCCCCC", IsDimmed: false }])
	AssertEqual("norm italic cCCCCCC s12", Plan.Controls[1].Font)
	Plan := _TooltipLayoutPlan([{ Text: "a", TextColorHex: "CCCCCC", IsDimmed: true }])
	AssertEqual("norm c8C8C8C strike s12", Plan.Controls[1].Font, "a dimmed row is struck whatever its colour")
}
Test("tooltip layout plan: a coloured row is italic, unless dimmed", () => _TTK_WithMeasure(_TSTL_LoadingText))

_TSTL_SignatureIsTheShape() {
	Signature := (Items*) => _TooltipLayoutPlan(Items).Signature
	One := Signature({ Text: "a", TriggerLabel: "x" })
	AssertEqual(One, Signature({ Text: "longer text", TriggerLabel: "yz", ColorHex: "#FF0000" }),
		"other texts and another window colour redraw the same window")
	for Name, Other in Map("no label", Signature({ Text: "a" }), "dimmed", Signature({ Text: "a", TriggerLabel: "x",
			IsDimmed: true }), "two rows", Signature({ Text: "a", TriggerLabel: "x" }, { Text: "b" }))
		Assert(One !== Other, Name . " is another shape")
	global _TOOLTIP_FONT_NAME := "Another"
	Assert(One !== Signature({ Text: "a", TriggerLabel: "x" }), "another family is another shape")
}
Test("tooltip layout plan: the signature names the shape, not the texts", () => _TTK_WithMeasure(_TSTL_SignatureIsTheShape))

_TSTL_BuiltWindowMatchesItsPlan() {
	Plan := _TooltipLayoutPlan([{ Text: "abcd", TriggerLabel: "ab", ColorHex: "#FF0000" }, { Text: "b" }])
	Row := _TooltipBuildGuiFromPlan(Plan)
	try {
		AssertEqual("132x69 3D0505 0", Row.W . "x" . Row.H . " " . Row.BackColor . " " . Row.IsSep)
		AssertEqual("3D0505", Row.Gui.BackColor)
		AssertEqual(Plan.Signature, Row.Signature)
		AssertEqual(Plan.Controls.Length, Row.Controls.Length)
		for Index, Control in Row.Controls {
			Control.GetPos(&X, &Y, &W, &H)
			AssertEqual(_TTK_Join([Plan.Controls[Index].X, Plan.Controls[Index].Y, Plan.Controls[Index].W,
				Plan.Controls[Index].H, Plan.Controls[Index].Text]), _TTK_Join([X, Y, W, H, Control.Text]), "control " . Index)
		}
		AssertFalse(DllCall("User32\IsWindowVisible", "Ptr", Row.Gui.Hwnd, "Int"), "built hidden")
		AssertTrue(Row.ContentPrepared == true)
		AssertEqual("0,0", Row.Gui.MarginX . "," . Row.Gui.MarginY)
		AssertEqual("-12,-16", _TSTL_FontHeight(Row.Controls[1]) . "," . _TSTL_FontHeight(Row.Controls[2]),
			"each control has the font its plan gives it")
		Style := WinGetExStyle("ahk_id " . Row.Gui.Hwnd)
		AssertEqual(0xA8, Style & 0xA8, "on top, clicked through, and no taskbar button")
		AssertEqual(0, WinGetStyle("ahk_id " . Row.Gui.Hwnd) & 0xC00000, "no caption")
	} finally Row.Gui.Destroy()
}
Test("tooltip layout plan: the built window holds the plan's controls", () => _TTK_WithMeasure(
	() => _TTK_WithHidden(_TSTL_BuiltWindowMatchesItsPlan)))

_TSTL_FontHeight(Control) {
	LogFont := Buffer(92, 0)
	DllCall("Gdi32\GetObjectW", "Ptr", SendMessage(0x31, 0, 0, Control), "Int", 92, "Ptr", LogFont, "Int")
	return Round(NumGet(LogFont, 0, "Int") * 96 / A_ScreenDPI)
}

_TTK_WithHidden(Body) {
	Previous := DetectHiddenWindows(true)
	try return Body.Call()
	finally DetectHiddenWindows(Previous)
}

_TSTL_AFailedBuildLeavesNoWindow() {
	Plan := _TooltipLayoutPlan([{ Text: "a" }])
	Plan.Controls.Push(_TooltipPlanControl("norm s12", "NoSuchOption", 1, 2, 3, 4, "b"))
	_TTK_WithScreen((Timers) => (AssertThrows(() => _TooltipBuildGuiFromPlan(Plan)), AssertEqual(1, Timers.Length,
		"what was built is disposed on another turn"), Timers[1].Fn.Call()))
	Own := "ahk_class AutoHotkeyGUI ahk_pid " . DllCall("GetCurrentProcessId", "UInt")
	Before := WinGetList(Own).Length
	Plan := _TooltipLayoutPlan([{ Text: "a" }])
	Plan.Controls.Push(_TooltipPlanControl("norm s12", "NoSuchOption", 1, 2, 3, 4, "b"))
	AssertThrows(() => _TooltipBuildGuiFromPlan(Plan), "a control that cannot be made is an error")
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while WinGetList(Own).Length > Before && A_TickCount < Deadline
		Sleep(5)
	AssertEqual(Before, WinGetList(Own).Length, "the half-built window is destroyed")
}
Test("tooltip layout plan: a failed build leaves no window behind", () => _TTK_WithMeasure(
	() => _TTK_WithHidden(_TSTL_AFailedBuildLeavesNoWindow)))





; ===================================
; ===================================
; ======= 3/ Redrawn in place =======
; ===================================
; ===================================

; Redraws a window built for Before with the plan of After. The answer is what
; Windows was asked, in order; Visible tells whether the window is on screen.
_TSTL_Redraw(Before, After, Visible := true, Refuse := "") {
	Asked := []
	Window := _TooltipBuildGuiFromPlan(_TooltipLayoutPlan(Before))
	Ask := (Name, Args*) => (Asked.Push(Name . (Args.Length ? " " . _TTK_Join(Args) : "")), Name != Refuse)
	Border := { Hwnd: 502, _TooltipPoolKey: _TooltipBorderPoolKey(Window.W, Window.H, 14, 153) }
	Plan := _TooltipLayoutPlan(After)
	Row := _TooltipReuseRow({ Rows: [Window] }, Plan)
	Answer := ""
	try {
		Answer := _TTK_WithHooks(Map(
			TooltipRWindowIsVisible, (Hwnd) => Visible, TooltipRWindowSetRedraw, (Hwnd, On) => Ask("draw", On),
			_TooltipApplyOwnedRegion, (Hwnd, W, H, Diam, *) => Ask("shape", W, H, Diam),
			TooltipRWindowMoveOnTop, (Hwnd, X, Y) => Ask(Hwnd == 502 ? "border-top" : "top", X, Y),
			TooltipRWindowPlace, (Hwnd, X, Y, W, H, Flags) => Ask("place", X, Y, W, H, Format("{:02X}", Flags)),
			TooltipRWindowRedrawNow, (Hwnd) => Ask("paint"), _TooltipDpiScale, () => 1,
			_TooltipBuildBorder, (X, Y, W, H, Target) => Ask("border", X, Y, W, H, Target == Border)),
			() => _TooltipApplyPlanInPlace(Row, Border, 7, 8))
		for Index, Control in Window.Controls {
			Control.GetPos(&X, &Y, &W, &H)
			Asked.Push("« " . Control.Text . " » " . _TTK_Join([X, Y, W, H]))
		}
		Asked.Push(Window.Gui.BackColor)
	} catch Any as Err
		Asked.Push(Type(Err))
	finally Window.Gui.Destroy()
	return Answer . ": " . _TTK_Join(Asked, " ")
}

_TSTL_RedrawnInPlace() {
	One := [{ Text: "abcd" }]
	AssertEqual("1: top 7,8 border-top 7,8 « abcd » 14,7,64,20 242424", _TSTL_Redraw(One, One),
		"only the caret moved: the windows follow it, nothing is drawn")
	AssertEqual("0: draw 0 draw 1 place 7,8,92,34,15 paint border 7,8,92,34,1 « wxyz » 14,7,64,20 242424",
		_TSTL_Redraw(One, [{ Text: "wxyz" }]), "another text of the same size")
	AssertEqual("0: draw 0 draw 1 place 7,8,92,34,15 paint border 7,8,92,34,1 « ABCD » 14,7,64,20 242424",
		_TSTL_Redraw(One, [{ Text: "ABCD" }]), "another case is another text")
	AssertEqual("0: draw 0 draw 1 place 7,8,92,34,15 paint border 7,8,92,34,1 « abcd » 14,7,64,20 3D0505",
		_TSTL_Redraw(One, [{ Text: "abcd", ColorHex: "#FF0000" }]), "another colour")
	AssertEqual("0: draw 0 shape 108,34,14 draw 1 place 7,8,108,34,14 paint border 7,8,108,34,1 « abcde » 14,7,80,20 242424",
		_TSTL_Redraw(One, [{ Text: "abcde" }]), "a longer text")
	AssertEqual("0: draw 0 shape 92,44,14 draw 1 place 7,8,92,44,14 paint border 7,8,92,44,1 « abcŦ » 14,7,64,30 242424",
		_TSTL_Redraw(One, [{ Text: "abcŦ" }]), "a taller one")
	AssertEqual("0: shape 92,34,14 place 7,8,92,34,14 border 7,8,92,34,1 « abcd » 14,7,64,20 242424",
		_TSTL_Redraw(One, One, false), "a hidden window is drawn in full, and not shown by it")
	AssertEqual("0: shape 92,34,14 place 7,8,92,34,14 border 7,8,92,34,1 « wxyz » 14,7,64,20 3D0505",
		_TSTL_Redraw(One, [{ Text: "wxyz", ColorHex: "#FF0000" }], false))
	AssertEqual(": draw 0 shape 108,34,14 draw 1 Error", _TSTL_Redraw(One, [{ Text: "abcde" }], , "shape"),
		"a refused shape is an error, with the drawing switched on again")
	AssertEqual(": top 7,8 OSError", _TSTL_Redraw(One, One, , "top"))
	AssertEqual(": top 7,8 border-top 7,8 OSError", _TSTL_Redraw(One, One, , "border-top"))
	AssertEqual(": draw 0 draw 1 place 7,8,92,34,15 OSError", _TSTL_Redraw(One, [{ Text: "wxyz" }], , "place"))
}
Test("tooltip layout plan: a window is redrawn with the least it needs", () => _TTK_WithMeasure(
	() => _TTK_WithGlobals(Map("_TOOLTIP_BORDER_ALPHA", 0.6), _TSTL_RedrawnInPlace)))





; ==========================================
; ==========================================
; ======= 4/ Rows above a prediction =======
; ==========================================
; ==========================================

; Records each control with the font set before it.
class _TTK_Canvas {
	__New() {
		this.Font := ""
		this.Controls := []
	}

	SetFont(Options, Name) {
		this.Font := Options . (Name == "Known" ? "" : " (" . Name . ")")
	}

	Add(Kind, Options, Text) {
		this.Controls.Push("« " . Text . " » " . Options . " / " . this.Font)
	}
}

_TTK_AssertLines(Expected, Actual) {
	for Index, Line in Expected
		AssertEqual(Line, Index <= Actual.Length ? Actual[Index] : "(none)", "line " . Index)
	AssertEqual(Expected.Length, Actual.Length, "no other line: " . _TTK_Join(Actual, " · "))
}

_TSTL_SharedHeader() {
	Items := [{ Text: "abcd", TriggerLabel: "ab", ColorHex: "#FF0000" },
		{ Text: "abcdef", Glyph: "g", IsDimmed: true, TriggerLabel: "x" }, { Text: "a" }]
	Header := _LLM_TooltipMeasureHeader(Items)
	AssertEqual("192x105 42 96 24", Header.W . "x" . Header.H . " " . Header.TextX . " " . Header.TextW . " " . Header.LabelW)
	AssertEqual("0,35,70 34,34,34 20,20,20", _TTK_Join(Header.RowY) . " " . _TTK_Join(Header.RowH) . " "
		. _TTK_Join(Header.ContentH))
	Canvas := _TTK_Canvas()
	_TooltipDrawSharedHotstringRows(Canvas, Items, Header, 300)
	_TTK_AssertLines([
		"«  » Background3D0505 x0 y0 w300 h34 / norm s1",
		"« abcd » BackgroundTrans x42 y7 w96 h20 / norm cFFFFFF s12",
		"« ab » BackgroundTrans x262 y9 w24 h16 / norm cAAAAAA s9",
		"«  » Background545454 x0 y34 w300 h1 / s1",
		"«  » Background242424 x0 y35 w300 h34 / norm s1",
		"« g » Center +0x200 Background707070 x14 y43 w20 h18 / norm c242424 s9",
		"« abcdef » BackgroundTrans x42 y42 w96 h20 / norm c8C8C8C strike s12",
		"« x » BackgroundTrans x262 y44 w24 h16 / norm c8C8C8C s9",
		"«  » Background545454 x0 y69 w300 h1 / s1",
		"«  » Background242424 x0 y70 w300 h34 / norm s1",
		"« a » BackgroundTrans x42 y77 w96 h20 / norm cFFFFFF s12",
		"«  » Background545454 x0 y104 w300 h1 / s1"], Canvas.Controls)
}
Test("tooltip layout plan: the rows above a prediction are drawn like the stack", () => _TTK_WithMeasure(_TSTL_SharedHeader))

_TSTL_SharedHeaderTallParts() {
	global _TOOLTIP_LABEL_FONT_SIZE
	_TOOLTIP_LABEL_FONT_SIZE := 18
	Items := [{ Text: "a", Glyph: "g", TriggerLabel: "x" }]
	Canvas := _TTK_Canvas()
	_TooltipDrawSharedHotstringRows(Canvas, Items, _LLM_TooltipMeasureHeader(Items), 200)
	_TTK_AssertLines([
		"«  » Background242424 x0 y0 w200 h44 / norm s1",
		"« g » Center +0x200 BackgroundD1D1D1 x14 y7 w32 h30 / norm c242424 s18",
		"« a » BackgroundTrans x54 y12 w16 h20 / norm cFFFFFF s12",
		"« x » BackgroundTrans x162 y12 w24 h28 / norm cAAAAAA s18",
		"«  » Background545454 x0 y44 w200 h1 / s1"], Canvas.Controls)
	; A header laid out without its columns draws neither.
	Style := { PadX: 14, PadY: 7, LabelGap: 16 }
	Bare := _LLM_TooltipHeaderLayout([{ W: 16, H: 20 }], [{ W: 0, H: 0 }], Style)
	Canvas := _TTK_Canvas()
	_TooltipDrawSharedHotstringRows(Canvas, Items, Bare, 200)
	AssertEqual(3, Canvas.Controls.Length, "band, text and rule only")
	AssertEqual("0,0", Bare.Badge.H . "," . Bare.Badge.Zone)
	Thin := _LLM_TooltipHeaderLayout([{ W: 16, H: 20 }], [{ W: 1, H: 1 }], Style, { W: 1, H: 1, Zone: 2 }, ["g"])
	AssertEqual("63,1", Thin.W . "," . Thin.LabelW, "a column one unit wide is a column")
	Canvas := _TTK_Canvas()
	_TooltipDrawSharedHotstringRows(Canvas, Items, Thin, 200)
	AssertEqual(5, Canvas.Controls.Length)
	AssertEqual(0, _LLM_TooltipHeaderLayout([], [], Style).TextW)
	AssertEqual(0, _LLM_TooltipMeasureHeader([{ Text: "a" }]).LabelSizes[1].H)
}
Test("tooltip layout plan: a tall chip and label stay in their row above a prediction",
	() => _TTK_WithMeasure(_TSTL_SharedHeaderTallParts))
