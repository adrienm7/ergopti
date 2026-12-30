; tests/unit/core/ui/tooltip/test_preview_bubble_pixels.ahk

; ==============================================================================
; MODULE: Preview Bubble Pixel Tests
; DESCRIPTION:
; A person used to look at the hotstring preview to judge its category glyphs:
; whether each chip shows a real symbol, whether the symbol can be read on its
; chip, whether text is cut. These tests make that look objective. They build a
; real preview stack through the production drawing path (_TooltipBuildGui),
; one row per category glyph (✓ autocorrection, ✦ magic key, ✎ personal,
; • other), print the bubble's own pixels (PrintWindow into a DIB, the window
; never shown) and measure:
;
; 1. Each chip lies where the layout puts it (TooltipGlyphBadge geometry) and
;    is filled with the chip colour.
; 2. Each chip holds glyph ink, inside its edges, whose shape differs from the
;    box Windows draws for a code point no font has (no « tofu »).
; 3. The ink measured on pixels against the chip fill reaches 7:1 (WCAG 2.2
;    1.4.6, AAA). The glyph is drawn at the hint size, 11 pt, below WCAG's
;    large text (18 pt, or 14 pt bold), so 4.5:1 would not be enough.
; 4. The row text reaches 7:1 on its tint, and no text control is narrower or
;    shorter than its text, so nothing is cut by its control or the bubble.
;
; The high-contrast variant runs the same checks with the theme colours the
; production style mapping assigns. A dimmed row (an alternate that will not
; fire) is measured too: its chip is deliberately faint, so its contrast is
; reported, not asserted ({docs.audits}/accessibility). Captures are saved as
; BMP when ERGOPTI_A11Y_SHOTS names a folder (tests/support/pixel_probe.ahk).
;
; ROOT CAUSE ENCODED: the chip grey (glyph_badge_white 0.667) gave the glyph
; 4.84:1 on the yellow-green tints and 6.68:1 on the plain panel, below AAA.
; ==============================================================================

#Requires AutoHotkey v2.0

; The contrast every glyph and row text must reach (WCAG 2.2 1.4.6, normal text).
global _PBP_AAA := 7.0
; A code point no font maps: Windows draws its missing-glyph box for it.
global _PBP_MISSING := Chr(0x10FFFD)





; ==========================================
; ==========================================
; ======= 1/ The real style and rows =======
; ==========================================
; ==========================================

; The tooltip globals the bubble reads, saved and restored around a case.
global _PBP_STYLE_NAMES := ["_TOOLTIP_FONT_NAME", "_TOOLTIP_FONT_SIZE", "_TOOLTIP_LABEL_FONT_SIZE",
	"_TOOLTIP_PADDING_X", "_TOOLTIP_PADDING_Y", "_TOOLTIP_LABEL_GAP", "_TOOLTIP_TEXT_HEX",
	"_TOOLTIP_DEFAULT_BG_HEX", "_TOOLTIP_SEP_COLOR_HEX", "_TOOLTIP_DIM_COLOR_HEX", "_TOOLTIP_LABEL_COLOR_HEX",
	"_TOOLTIP_GLYPH_BADGE_HEX", "_TOOLTIP_GLYPH_BADGE_PAD_X", "_TOOLTIP_GLYPH_BADGE_PAD_Y",
	"_TOOLTIP_GLYPH_BADGE_GAP", "_TOOLTIP_LIGHTNESS", "_TOOLTIP_SATURATION", "_TOOLTIP_CORNER_RADIUS",
	"UI_HIGH_CONTRAST"]

_PBP_ReadStyle() {
	global
	local Saved := Map(), Name
	Saved := Map()
	for Name in _PBP_STYLE_NAMES
		Saved[Name] := %Name%
	return Saved
}

_PBP_WriteStyle(Values) {
	global
	local Name, Value
	for Name, Value in Values
		%Name% := Value
}

; Runs Body with the tooltip style read from constants.toml, as
; UiStyle_LoadSharedConst would set it on a system without a text scale (this
; headless harness does not run the loader, and the host's own text scale
; would make the measures depend on the machine). HighContrast applies the
; production theme mapping (UiStyle_AccessibleValues) with a black and yellow
; tooltip theme.
_PBP_WithStyle(HighContrast, Body) {
	global _SharedDir
	Saved := _PBP_ReadStyle()
	C := ParseTomlFile(_SharedDir . "\core\ui\data\tooltip\constants.toml")
	Bg := _UiStyleRequireHex(C, "colors", "bg_hex")
	SepAlpha := Float(_UiStyleRequire(C, "colors", "sep_alpha_ahk"))
	SepLevel := Round(Integer("0x" . SubStr(Bg, 1, 2)) * (1 - SepAlpha) + 255 * SepAlpha)
	Base := Map("UI_BG_HEX", Bg,
		"UI_TEXT_HEX", UiStyle_GreyHex(_UiStyleRequire(C, "colors", "text_white")),
		"UI_LABEL_COLOR_HEX", _UiStyleRequireHex(C, "colors", "label_hex"),
		"UI_GLYPH_BADGE_HEX", UiStyle_GreyHex(_UiStyleRequire(C, "colors", "glyph_badge_white")),
		"UI_DIM_COLOR_HEX", _UiStyleRequireHex(C, "colors", "dim_hex"),
		"UI_SEP_COLOR_HEX", Format("{1:02X}{1:02X}{1:02X}", SepLevel),
		"UI_FONT_SIZE_MAIN", Integer(_UiStyleRequire(C, "typography", "font_size_main_ahk")),
		"UI_FONT_SIZE_HINT", Integer(_UiStyleRequire(C, "typography", "font_size_hint_ahk")),
		"UI_FONT_SIZE_INFO", Integer(_UiStyleRequire(C, "typography", "font_size_info_ahk")))
	for Name in UI_STYLE_TEXT_COLOR_NAMES
		if !Base.Has(Name)
			Base[Name] := Base["UI_TEXT_HEX"]
	V := UiStyle_AccessibleValues(Base, {HighContrast: HighContrast, TextScalePercent: 100,
		InfoBkHex: "000000", InfoTextHex: "FFFF00"})
	try {
		_PBP_WriteStyle(Map(
			"_TOOLTIP_FONT_NAME", _UiStyleRequire(C, "typography", "font_main_ahk"),
			"_TOOLTIP_FONT_SIZE", V["UI_FONT_SIZE_MAIN"],
			"_TOOLTIP_LABEL_FONT_SIZE", V["UI_FONT_SIZE_HINT"],
			"_TOOLTIP_PADDING_X", Integer(_UiStyleRequire(C, "layout", "pad_x")),
			"_TOOLTIP_PADDING_Y", Integer(_UiStyleRequire(C, "layout", "pad_y")),
			"_TOOLTIP_LABEL_GAP", Integer(_UiStyleRequire(C, "layout", "label_gap")),
			"_TOOLTIP_TEXT_HEX", V["UI_TEXT_HEX"],
			"_TOOLTIP_DEFAULT_BG_HEX", V["UI_BG_HEX"],
			"_TOOLTIP_SEP_COLOR_HEX", V["UI_SEP_COLOR_HEX"],
			"_TOOLTIP_DIM_COLOR_HEX", V["UI_DIM_COLOR_HEX"],
			"_TOOLTIP_LABEL_COLOR_HEX", V["UI_LABEL_COLOR_HEX"],
			"_TOOLTIP_GLYPH_BADGE_HEX", V["UI_GLYPH_BADGE_HEX"],
			"_TOOLTIP_GLYPH_BADGE_PAD_X", Integer(_UiStyleRequire(C, "layout", "glyph_badge_pad_x")),
			"_TOOLTIP_GLYPH_BADGE_PAD_Y", Integer(_UiStyleRequire(C, "layout", "glyph_badge_pad_y")),
			"_TOOLTIP_GLYPH_BADGE_GAP", Integer(_UiStyleRequire(C, "layout", "glyph_badge_gap")),
			"_TOOLTIP_LIGHTNESS", Float(_UiStyleRequire(C, "tint", "lightness")),
			"_TOOLTIP_SATURATION", Float(_UiStyleRequire(C, "tint", "saturation")),
			"_TOOLTIP_CORNER_RADIUS", Integer(_UiStyleRequire(C, "layout", "corner_radius")) * 2,
			"UI_HIGH_CONTRAST", V["UI_HIGH_CONTRAST"]))
		Body()
	} finally _PBP_WriteStyle(Saved)
}

; One preview row per category glyph, each in its category's own colour, as
; the catalogue resolves them; Dimmed marks every row as a non-firing alternate.
; @returns {Array} Row objects as the preview hands them to the renderer.
_PBP_Rows(Dimmed := false) {
	global HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS, HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	global HOTSTRINGS_DEFAULT_GLYPH, HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, GLOBAL_DEFAULT_COLOR
	Auto := HotstringsResolve("autocorrection")
	Magic := HotstringsResolve("magickey")
	Personal := HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS["personal"]
	Specs := [
		["autocorrection", Auto.Glyph, Auto.GlyphNameKey, Auto.Color, "déjà"],
		["magic key", Magic.Glyph, Magic.GlyphNameKey, Magic.Color, "c’est"],
		["personal", Personal.Glyph, Personal.NameKey, HOTSTRINGS_CATEGORY_DEFAULT_COLORS["personal"], "Ergopti"],
		["other", HOTSTRINGS_DEFAULT_GLYPH, HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, GLOBAL_DEFAULT_COLOR, "quelque"]]
	Rows := []
	for Spec in Specs {
		AssertTrue(Spec[2] != "" && Spec[4] != "", "sanity: the " . Spec[1] . " category resolves a glyph and a colour")
		Rows.Push({ Text: Spec[5], ColorHex: Spec[4], Glyph: Spec[2], GlyphNameKey: Spec[3],
			TriggerLabel: ScriptInformation["MagicKey"], IsDimmed: Dimmed, Category: Spec[1] })
	}
	; Each glyph once: a shared one would let one chip vouch for another.
	Seen := Map()
	for Row in Rows {
		AssertFalse(Seen.Has(Row.Glyph), "sanity: the glyph of " . Row.Category . " is its own")
		Seen[Row.Glyph] := true
	}
	return Rows
}





; =====================================
; =====================================
; ======= 2/ Capture and layout =======
; =====================================
; =====================================

; Builds the bubble for Rows through the production path, prints its pixels
; and hands Body the capture and the built Gui; the bubble is retired as the
; renderer retires one.
_PBP_WithBubble(Rows, Name, Body) {
	Built := _TooltipBuildGui(Rows)
	Surface := _TooltipCreateDetachedSurface(Built, 1)
	; A hidden window prints black: it is shown far outside every monitor,
	; without activation, and hidden again before it is retired.
	static SWP_NOSIZE := 0x1, SWP_NOZORDER := 0x4, SWP_NOACTIVATE := 0x10, SWP_SHOWWINDOW := 0x40
	try {
		if !DllCall("SetWindowPos", "Ptr", Built.Gui.Hwnd, "Ptr", 0, "Int", -32000, "Int", -32000, "Int", 0, "Int", 0,
				"UInt", SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW)
			throw OSError(A_LastError, -1, "the bubble could not be shown off screen")
		Shot := PixelProbe_Window(Built.Gui.Hwnd)
		DllCall("ShowWindow", "Ptr", Built.Gui.Hwnd, "Int", 0)
		PixelProbe_Save(Shot, Name)
		Body(Shot, Built)
	} finally _TooltipDisposeRetired(Surface)
}

; The rectangle of a control in its window's client pixels.
_PBP_ControlRect(Hwnd) {
	Rect := Buffer(16, 0)
	DllCall("GetWindowRect", "Ptr", Hwnd, "Ptr", Rect)
	Parent := DllCall("GetParent", "Ptr", Hwnd, "Ptr")
	DllCall("MapWindowPoints", "Ptr", 0, "Ptr", Parent, "Ptr", Rect, "UInt", 2)
	L := NumGet(Rect, 0, "Int"), T := NumGet(Rect, 4, "Int")
	return { X: L, Y: T, W: NumGet(Rect, 8, "Int") - L, H: NumGet(Rect, 12, "Int") - T }
}

; The text controls of a built bubble, as { Hwnd, Text, X, Y, W, H }.
_PBP_TextControls(G) {
	Found := []
	for Ctrl in G {
		if (Ctrl.Text == "")
			continue
		R := _PBP_ControlRect(Ctrl.Hwnd)
		Found.Push({ Hwnd: Ctrl.Hwnd, Text: Ctrl.Text, X: R.X, Y: R.Y, W: R.W, H: R.H })
	}
	return Found
}

_PBP_Find(Controls, Text) {
	for Control in Controls
		if (Control.Text == Text)
			return Control
	AssertTrue(false, "the bubble draws « " . Text . " »")
}

; The chip rectangles the layout gives, in layout units: column at the
; padding, as wide and tall as TooltipGlyphBadge says, centred in its row.
_PBP_LayoutChips(Rows) {
	global _TOOLTIP_FONT_SIZE, _TOOLTIP_PADDING_X, _TOOLTIP_PADDING_Y
	Badge := _TooltipMeasureGlyphBadge(Rows)
	Chips := []
	RowY := 0
	for Row in Rows {
		ContentH := _TooltipRowContentH(_TooltipMeasureTextSize(Row.Text, _TOOLTIP_FONT_SIZE).H, Row.Glyph, Badge)
		Chips.Push({ X: _TOOLTIP_PADDING_X, Y: RowY + _TOOLTIP_PADDING_Y + (ContentH - Badge.H) // 2,
			W: Badge.W, H: Badge.H })
		RowY += 2 * _TOOLTIP_PADDING_Y + ContentH + 1
	}
	return Chips
}

; Whether a pixel length matches a layout length at this DPI, within a pixel
; of rounding.
_PBP_Scaled(Layout, Pixels) {
	return Abs(Round(Layout * A_ScreenDPI / 96) - Pixels) <= 1
}





; ============================================
; ============================================
; ======= 3/ What the pixels must show =======
; ============================================
; ============================================

; The ink of a glyph alone on its chip, in a bubble of its own: the reference
; a real glyph must not look like.
_PBP_MissingGlyphInk(Template) {
	Ink := 0
	Row := { Text: Template.Text, ColorHex: Template.ColorHex, Glyph: _PBP_MISSING, GlyphNameKey: "",
		TriggerLabel: Template.TriggerLabel, IsDimmed: false }
	_PBP_WithBubble([Row], "preview_missing_glyph", (Shot, Built) =>
		Ink := _PBP_ChipInk(Shot, _PBP_Find(_PBP_TextControls(Built.Gui), _PBP_MISSING),
			PixelProbe_Hex(_TooltipAnnotationColorHex(_TOOLTIP_GLYPH_BADGE_HEX, false))))
	return Ink
}

_PBP_ChipInk(Shot, Chip, Fill) {
	return PixelProbe_Ink(Shot, Chip.X, Chip.Y, Chip.W, Chip.H, Fill)
}

; Checks every chip and row text of a bubble; returns one report line per row.
; @param AssertContrast {Boolean} False for dimmed rows, whose contrast is reported only.
_PBP_CheckBubble(Rows, Name, AssertContrast, Missing) {
	global _PBP_AAA, _TOOLTIP_GLYPH_BADGE_HEX, _TOOLTIP_TEXT_HEX, _TOOLTIP_DIM_COLOR_HEX
	Report := []
	_PBP_WithBubble(Rows, Name, (Shot, Built) => _PBP_CheckShot(Rows, Shot, Built, AssertContrast, Missing, Report))
	return Report
}

_PBP_CheckShot(Rows, Shot, Built, AssertContrast, Missing, Report) {
	global _PBP_AAA, _TOOLTIP_GLYPH_BADGE_HEX, _TOOLTIP_TEXT_HEX
	Controls := _PBP_TextControls(Built.Gui)
	Layout := _PBP_LayoutChips(Rows)
	for Index, Row in Rows {
		Where := Row.Category . (Row.IsDimmed ? " (dimmed)" : "") . (UI_HIGH_CONTRAST ? " (high contrast)" : "")
		Chip := _PBP_Find(Controls, Row.Glyph)
		Expected := Layout[Index]
		AssertTrue(_PBP_Scaled(Expected.X, Chip.X) && _PBP_Scaled(Expected.Y, Chip.Y)
			&& _PBP_Scaled(Expected.W, Chip.W) && _PBP_Scaled(Expected.H, Chip.H),
			Where . ": the chip lies where the layout puts it (" . Chip.X . "," . Chip.Y . " " . Chip.W . "x" . Chip.H . ")")
		; The fill: the chip's own colour covers most of it.
		Fill := PixelProbe_Hex(_TooltipAnnotationColorHex(_TOOLTIP_GLYPH_BADGE_HEX, Row.IsDimmed))
		Painted := PixelProbe_Dominant(Shot, Chip.X, Chip.Y, Chip.W, Chip.H)
		AssertEqual(Format("{:06X}", Fill), Format("{:06X}", Painted.Rgb), Where . ": the chip is filled in its colour")
		AssertTrue(Painted.Share >= 0.5, Where . ": the fill covers the chip, not only its edge")
		; The glyph: ink, inside the chip, not the missing-glyph box.
		Ink := _PBP_ChipInk(Shot, Chip, Fill)
		AssertTrue(Ink.Count >= 6 && Ink.Shapes >= 1, Where . ": the chip holds glyph ink (" . Ink.Count . " pixels)")
		AssertTrue(Ink.Left > Chip.X && Ink.Right < Chip.X + Chip.W - 1 && Ink.Top > Chip.Y
			&& Ink.Bottom < Chip.Y + Chip.H - 1, Where . ": the glyph stays inside its chip, uncut")
		Overlap := PixelProbe_MaskOverlap(Ink, Missing)
		AssertTrue(Overlap < 0.6, Where . ": « " . Row.Glyph . " » is drawn, not the missing-glyph box (overlap "
			. Round(Overlap, 2) . ")")
		; The contrast measured on the ink's own pixels.
		if AssertContrast
			AssertTrue(Ink.Contrast >= _PBP_AAA, Where . ": the glyph is " . Round(Ink.Contrast, 2)
				. ":1 on its chip, below " . _PBP_AAA . ":1 (WCAG 1.4.6)")
		; The row text on its tint.
		Text := _PBP_Find(Controls, Row.Text)
		Tint := PixelProbe_Hex(_TooltipMixTintHex(Row.ColorHex))
		TextInk := PixelProbe_Ink(Shot, Text.X, Text.Y, Text.W, Text.H, Tint)
		AssertTrue(TextInk.Count > 0, Where . ": the row text is drawn")
		if AssertContrast
			AssertTrue(TextInk.Contrast >= _PBP_AAA, Where . ": the row text is " . Round(TextInk.Contrast, 2)
				. ":1 on its tint, below " . _PBP_AAA . ":1")
		Report.Push(Format("{1}: glyph {2:.2f}:1 on #{3:06X}, text {4:.2f}:1 on #{5:06X}", Where, Ink.Contrast, Fill,
			TextInk.Contrast, Tint))
	}
	_PBP_AssertNothingCut(Controls, Shot)
}

; Every text control is at least as large as its text and lies inside the
; bubble: a Static control silently cuts what does not fit.
_PBP_AssertNothingCut(Controls, Shot) {
	static WM_GETFONT := 0x31, DT_CALCRECT := 0x400, DT_WORDBREAK := 0x10, DT_NOPREFIX := 0x800
	for Control in Controls {
		AssertTrue(Control.X >= 0 && Control.Y >= 0 && Control.X + Control.W <= Shot.W
			&& Control.Y + Control.H <= Shot.H, "« " . Control.Text . " » lies inside the bubble")
		Dc := DllCall("GetDC", "Ptr", Control.Hwnd, "Ptr")
		Font := SendMessage(WM_GETFONT, 0, 0, Control.Hwnd)
		Previous := DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Font, "Ptr")
		Rect := Buffer(16, 0)
		NumPut("Int", Control.W, Rect, 8)
		DllCall("DrawTextW", "Ptr", Dc, "WStr", Control.Text, "Int", -1, "Ptr", Rect,
			"UInt", DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX)
		DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Previous)
		DllCall("ReleaseDC", "Ptr", Control.Hwnd, "Ptr", Dc)
		NeedW := NumGet(Rect, 8, "Int"), NeedH := NumGet(Rect, 12, "Int")
		AssertTrue(NeedW <= Control.W && NeedH <= Control.H, "« " . Control.Text . " » needs " . NeedW . "x" . NeedH
			. " px and its control is " . Control.W . "x" . Control.H . ": the text is cut")
	}
}

; Runs Check and returns the message of the assertion it fails, "" when it passes.
_PBP_Refusal(Check) {
	try Check()
	catch Error as Err
		return Err.Message
	return ""
}

_PBP_Note(Lines) {
	for Line in Lines
		_TestAppendProgress("# preview bubble: " . Line)
}





; ============================
; ============================
; ======= 4/ The cases =======
; ============================
; ============================

_PBP_GlyphChipsReachAAA() {
	_PBP_WithStyle(false, () => _PBP_GlyphChipsBody())
}
_PBP_GlyphChipsBody() {
	Rows := _PBP_Rows()
	Missing := _PBP_MissingGlyphInk(Rows[1])
	AssertTrue(Missing.Count > 0, "sanity: the missing code point draws a box to compare against")
	_PBP_Note(_PBP_CheckBubble(Rows, "preview_glyph_chips", true, Missing))
}
Test("preview bubble pixels: each category glyph is drawn on its chip at 7:1 (a11y-pixels-2026-12-07)",
	_PBP_GlyphChipsReachAAA)

; The check measures pixels: a chip whose grey gives the glyph about 2:1
; still holds visible ink, and only its contrast must make the case fail.
_PBP_RefusesALowContrastGlyph() {
	_PBP_WithStyle(false, () => _PBP_RefusesALowContrastGlyphBody())
}
_PBP_RefusesALowContrastGlyphBody() {
	global _TOOLTIP_GLYPH_BADGE_HEX
	Rows := _PBP_Rows()
	Missing := _PBP_MissingGlyphInk(Rows[1])
	for Row in Rows
		Row.ColorHex := ""
	_TOOLTIP_GLYPH_BADGE_HEX := "5A5A5A"
	Message := _PBP_Refusal(() => _PBP_CheckBubble(Rows, "preview_low_contrast_glyph", true, Missing))
	AssertTrue(RegExMatch(Message, "the glyph is [\d.]+:1 on its chip, below 7"),
		"a glyph at about 2:1 on its chip is refused for its contrast, got: " . Message)
}
Test("preview bubble pixels: a glyph below 7:1 on its chip is refused (a11y-pixels-2026-12-07)",
	_PBP_RefusesALowContrastGlyph)

_PBP_RefusesTheMissingGlyphBox() {
	_PBP_WithStyle(false, () => _PBP_RefusesTheMissingGlyphBoxBody())
}
_PBP_RefusesTheMissingGlyphBoxBody() {
	Rows := _PBP_Rows()
	Missing := _PBP_MissingGlyphInk(Rows[1])
	Rows[1].Glyph := _PBP_MISSING
	Message := _PBP_Refusal(() => _PBP_CheckBubble(Rows, "preview_tofu_glyph", true, Missing))
	AssertTrue(InStr(Message, "is drawn, not the missing-glyph box"),
		"a chip that shows the missing-glyph box is refused as such, got: " . Message)
}
Test("preview bubble pixels: a glyph no font draws is refused (a11y-pixels-2026-12-07)", _PBP_RefusesTheMissingGlyphBox)

_PBP_HighContrastChips() {
	_PBP_WithStyle(true, () => _PBP_HighContrastBody())
}
_PBP_HighContrastBody() {
	Rows := _PBP_Rows()
	Missing := _PBP_MissingGlyphInk(Rows[1])
	Report := _PBP_CheckBubble(Rows, "preview_glyph_chips_high_contrast", true, Missing)
	AssertEqual(Rows.Length, Report.Length, "every row's chip is measured under the contrast theme")
	_PBP_Note(Report)
}
Test("preview bubble pixels: the glyphs keep 7:1 under a contrast theme (a11y-pixels-2026-12-07)",
	_PBP_HighContrastChips)

; A dimmed row will not fire: its chip dims with it on purpose. It must still
; show its glyph, uncut; its contrast is measured and reported.
_PBP_DimmedChips() {
	_PBP_WithStyle(false, () => _PBP_DimmedBody())
}
_PBP_DimmedBody() {
	Missing := _PBP_MissingGlyphInk(_PBP_Rows()[1])
	Rows := _PBP_Rows(true)
	Report := _PBP_CheckBubble(Rows, "preview_glyph_chips_dimmed", false, Missing)
	AssertEqual(Rows.Length, Report.Length, "every dimmed row's chip is measured")
	_PBP_Note(Report)
}
Test("preview bubble pixels: a dimmed row still draws its glyph, uncut (a11y-pixels-2026-12-07)", _PBP_DimmedChips)
