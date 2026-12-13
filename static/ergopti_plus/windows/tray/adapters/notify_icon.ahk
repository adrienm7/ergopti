; tray/adapters/notify_icon.ahk

; ==============================================================================
; MODULE: Notification Icon Adapter (AutoHotkey)
; DESCRIPTION:
; Owns one extra notification-area icon beside the AutoHotkey tray icon, and
; paints a short number into an icon handle. metrics/ui/wpm/tray_readout.ahk uses it
; for the live typing speed, the Windows counterpart of the macOS menu bar
; readout and of linux/metrics/ui/wpm/tray_readout.lua.
;
; FEATURES & RATIONALE:
; 1. One icon per (window, id) pair. AutoHotkey keeps uID 1028 for its own icon,
;    so a distinct id beside the same hidden script window never disturbs it.
; 2. No callback message: like the macOS readout, the icon does nothing on a
;    click; the Metrics menu is where it is switched off.
; 3. Shown and hidden through NIS_HIDDEN once added, so the icon keeps its place
;    in the notification area instead of being re-added on every burst.
; 4. Explorer forgets every icon when it restarts and broadcasts the
;    registered "TaskbarCreated" message; the owner re-adds its icon on it.
; 5. The painter needs GDI+ already started by its caller (the WPM widget owns
;    the process-lifetime token) and returns an HICON the caller destroys once
;    the shell has taken a newer one.
; ==============================================================================

#Requires AutoHotkey v2.0

; Shell_NotifyIconW messages, flags and states.
global NOTIFY_ICON_NIM_ADD := 0
global NOTIFY_ICON_NIM_MODIFY := 1
global NOTIFY_ICON_NIM_DELETE := 2
global NOTIFY_ICON_NIF_ICON := 0x2
global NOTIFY_ICON_NIF_TIP := 0x4
global NOTIFY_ICON_NIF_STATE := 0x8
global NOTIFY_ICON_NIF_SHOWTIP := 0x80
global NOTIFY_ICON_NIS_HIDDEN := 0x1
; szTip holds 128 UTF-16 units, terminator included.
global NOTIFY_ICON_TIP_CHARS := 127





; =========================================
; =========================================
; ======= 1/ Notification-area icon =======
; =========================================
; =========================================

; The message Explorer broadcasts once it has (re)built the notification area.
; @returns {Integer} The registered message id, 0 when registration failed.
NotifyIcon_TaskbarCreatedMessage() {
	return DllCall("User32\RegisterWindowMessageW", "Str", "TaskbarCreated", "UInt")
}

; Builds a NOTIFYICONDATAW for (Hwnd, Id). Offsets follow the documented
; layout for both pointer sizes: hIcon is pointer-aligned after four 32-bit
; fields, szTip follows it, dwState and dwStateMask follow the 128-unit tip.
_NotifyIcon_Data(Hwnd, Id, Flags) {
	IconAt := A_PtrSize = 8 ? 32 : 20
	TipAt := IconAt + A_PtrSize
	Data := Buffer(A_PtrSize = 8 ? 976 : 956, 0)
	NumPut("UInt", Data.Size, Data, 0)
	NumPut("Ptr", Hwnd, Data, A_PtrSize = 8 ? 8 : 4)
	NumPut("UInt", Id, Data, A_PtrSize = 8 ? 16 : 8)
	NumPut("UInt", Flags, Data, A_PtrSize = 8 ? 20 : 12)
	return {Data: Data, IconAt: IconAt, TipAt: TipAt, StateAt: TipAt + 256}
}

; Adds or updates the icon with its image, tooltip and visibility.
; @param Hwnd {Integer} Owner window (the script's hidden main window).
; @param Id {Integer} The icon's id beside that window.
; @param HIcon {Integer} Icon handle; the shell copies it.
; @param Tip {String} Hover text, cut to the shell's limit.
; @param Hidden {Boolean} Whether the icon is hidden.
; @param Add {Boolean} True for the first publication (or after Explorer restarts).
; @returns {Boolean} Whether the shell accepted the call.
NotifyIcon_Publish(Hwnd, Id, HIcon, Tip, Hidden, Add := false) {
	Spec := _NotifyIcon_Data(Hwnd, Id, NOTIFY_ICON_NIF_ICON | NOTIFY_ICON_NIF_TIP
		| NOTIFY_ICON_NIF_STATE | NOTIFY_ICON_NIF_SHOWTIP)
	NumPut("Ptr", HIcon, Spec.Data, Spec.IconAt)
	StrPut(SubStr(Tip, 1, NOTIFY_ICON_TIP_CHARS), Spec.Data.Ptr + Spec.TipAt, NOTIFY_ICON_TIP_CHARS + 1, "UTF-16")
	NumPut("UInt", Hidden ? NOTIFY_ICON_NIS_HIDDEN : 0, Spec.Data, Spec.StateAt)
	NumPut("UInt", NOTIFY_ICON_NIS_HIDDEN, Spec.Data, Spec.StateAt + 4)
	return DllCall("Shell32\Shell_NotifyIconW", "UInt", Add ? NOTIFY_ICON_NIM_ADD : NOTIFY_ICON_NIM_MODIFY,
		"Ptr", Spec.Data, "Int") != 0
}

; Hides or shows the icon without touching its image.
; @returns {Boolean} Whether the shell accepted the call.
NotifyIcon_SetHidden(Hwnd, Id, Hidden) {
	Spec := _NotifyIcon_Data(Hwnd, Id, NOTIFY_ICON_NIF_STATE)
	NumPut("UInt", Hidden ? NOTIFY_ICON_NIS_HIDDEN : 0, Spec.Data, Spec.StateAt)
	NumPut("UInt", NOTIFY_ICON_NIS_HIDDEN, Spec.Data, Spec.StateAt + 4)
	return DllCall("Shell32\Shell_NotifyIconW", "UInt", NOTIFY_ICON_NIM_MODIFY, "Ptr", Spec.Data, "Int") != 0
}

; Removes the icon from the notification area.
; @returns {Boolean} Whether the shell accepted the call.
NotifyIcon_Delete(Hwnd, Id) {
	Spec := _NotifyIcon_Data(Hwnd, Id, 0)
	return DllCall("Shell32\Shell_NotifyIconW", "UInt", NOTIFY_ICON_NIM_DELETE, "Ptr", Spec.Data, "Int") != 0
}

; Releases an icon handle the shell no longer shows.
; @returns {Boolean} Whether Windows released it.
NotifyIcon_DestroyIcon(HIcon) {
	return HIcon = 0 || DllCall("User32\DestroyIcon", "Ptr", HIcon, "Int") != 0
}





; =================================
; =================================
; ======= 2/ Number painter =======
; =================================
; =================================

; Fits a text into a width: Model.icon_text_fit in
; _shared/metrics/engine/wpm_widget_model.lua, which Linux paints with. A text
; too wide is first narrowed, down to MinScale, so it keeps its height; only
; beyond that does the font shrink. Width grows linearly with the font size.
; @param Width {Number} The text's width at FontPx.
; @param FontPx {Number}
; @param Available {Number} The width the text may take.
; @param MinScale {Number} The narrowest horizontal scale allowed (0 < x <= 1).
; @returns {Object} { px, scaleX }
NotifyIcon_FitText(Width, FontPx, Available, MinScale) {
	if !(MinScale > 0 && MinScale <= 1) || !(Available > 0) || !(FontPx > 0)
		throw ValueError("Invalid icon text fit", -1, FontPx . " " . Available . " " . MinScale)
	if Width <= Available
		return { px: FontPx, scaleX: 1 }
	Scale := Available / Width
	if Scale >= MinScale
		return { px: FontPx, scaleX: Scale }
	return { px: FontPx * Available / (Width * MinScale), scaleX: MinScale }
}

; The whole number of pixels nearest to Height with the parity of Side, at
; least the smallest such band and at most Side - 2: snap_to_parity in
; _shared/metrics/engine/wpm_widget_model.lua.
_NotifyIcon_SnapToParity(Height, Side) {
	Low := Floor(Height)
	if Mod(Side - Low, 2) != 0
		Low := (Height - (Low - 1) <= (Low + 1) - Height) ? Low - 1 : Low + 1
	Ceiling := Side - 2
	if Mod(Side - Ceiling, 2) != 0
		Ceiling -= 1
	return Max(Mod(Side, 2) = 0 ? 2 : 1, Min(Low, Ceiling))
}

; Lays the digits out on their ink, pixel-snapped: Model.icon_digit_layout in
; _shared/metrics/engine/wpm_widget_model.lua, which Linux paints with. The
; flat-digit height becomes a whole number of pixels centred on the icon, each
; digit and gap a whole number of columns, and the row is centred.
; @param Widths {Array} Each digit's ink width at the font size (a « 1 » is its stem).
; @param GapPx {Number} The ink gap between two digits at the font size.
; @param HeightPx {Number} A flat digit's ink height at the font size.
; @param Side {Integer} The icon's side in pixels.
; @param Available {Number} The width the row may take.
; @param MinScale {Number} The narrowest horizontal scale allowed.
; @returns {Object} { top, height, scaleY, lefts, widths }
NotifyIcon_DigitLayout(Widths, GapPx, HeightPx, Side, Available, MinScale) {
	if !(Widths.Length > 0 && HeightPx > 0 && GapPx >= 0)
		throw ValueError("Invalid icon digit measures", -1, Widths.Length . " " . HeightPx . " " . GapPx)
	Total := GapPx * (Widths.Length - 1)
	for Width in Widths {
		if !(Width > 0)
			throw ValueError("An icon digit without ink", -1, Width)
		Total += Width
	}
	Fit := NotifyIcon_FitText(Total, 1, Available, MinScale)
	Height := _NotifyIcon_SnapToParity(HeightPx * Fit.px, Side)
	ScaleY := Height / HeightPx
	Sx := ScaleY * Fit.scaleX
	; Snapping the height up, then rounding every digit and gap to whole
	; columns, can widen the row past the whole columns it may take: narrow it
	; until it fits.
	Room := Floor(Available)
	Sx := Min(Sx, Room / Total)
	loop 40 {
		Gap := Widths.Length > 1 ? Max(1, Floor(GapPx * Sx + 0.5)) : 0
		OutWidths := [], Row := 0
		for Width in Widths {
			OutWidths.Push(Max(1, Floor(Width * Sx + 0.5)))
			Row += OutWidths[A_Index] + (A_Index > 1 ? Gap : 0)
		}
		if Row <= Room
			break
		Sx *= 0.98
	}
	Lefts := [], X := Floor((Side - Row) / 2)
	for Width in OutWidths {
		Lefts.Push(X)
		X += Width + Gap
	}
	return { top: (Side - Height) / 2, height: Height, scaleY: ScaleY, lefts: Lefts, widths: OutWidths }
}

; The outline of one character at FontPx, flattened so its bounds are its ink.
; @returns {Object} { path, x, y, w, h } The caller deletes path.
_NotifyIcon_GlyphOutline(Family, Char, FontPx, TextFormat) {
	Path := 0
	_NotifyIcon_Ok(DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &Path))
	try {
		Layout := Buffer(16, 0)
		; Bold (style 1), em size in world pixels.
		_NotifyIcon_Ok(DllCall("gdiplus\GdipAddPathString", "Ptr", Path, "WStr", Char, "Int", -1, "Ptr", Family,
			"Int", 1, "Float", FontPx, "Ptr", Layout, "Ptr", TextFormat))
		; Curves bound by their control points until flattened.
		_NotifyIcon_Ok(DllCall("gdiplus\GdipFlattenPath", "Ptr", Path, "Ptr", 0, "Float", 0.05))
		Bound := Buffer(16, 0)
		_NotifyIcon_Ok(DllCall("gdiplus\GdipGetPathWorldBounds", "Ptr", Path, "Ptr", Bound, "Ptr", 0, "Ptr", 0))
		W := NumGet(Bound, 8, "Float"), H := NumGet(Bound, 12, "Float")
		if !(W > 0 && H > 0)
			throw OSError("The font has no ink for « " . Char . " ».")
		return { path: Path, x: NumGet(Bound, 0, "Float"), y: NumGet(Bound, 4, "Float"), w: W, h: H }
	} catch as Err {
		DllCall("gdiplus\GdipDeletePath", "Ptr", Path)
		throw Err
	}
}

; Paints a number centred on a rounded fill into a square icon. The digits are
; laid out on their ink (NotifyIcon_DigitLayout), not on the font's line box,
; so every number sits on the icon's optical centre; the « 1 » is a plain
; vertical bar, pixel-aligned, as wide as the font's « I » stem: the font's
; own « 1 », with its flag and base, smudges into a blot at this size.
; @param Size {Integer} Icon side in physical pixels.
; @param Text {String} The number to show: digits only.
; @param FillArgb {Integer} 0xAARRGGBB of the rounded background.
; @param TextRgb {Integer} 0xRRGGBB of the number.
; @param FontPx {Number} The font size (em, in pixels) when the number fits.
; @param GapPx {Number} The ink gap between two digits at FontPx.
; @param InsetPx {Number} Margin the number keeps from the left and right edges.
; @param RadiusPx {Number} Corner radius of the fill.
; @param MinWidthScale {Number} How far a wide number is narrowed before it shrinks.
; @returns {Integer} A new HICON the caller owns.
; @throws {Error} When the text is not a number or any GDI+ step fails; nothing is leaked.
NotifyIcon_PaintNumber(Size, Text, FillArgb, TextRgb, FontPx, GapPx, InsetPx, RadiusPx, MinWidthScale) {
	if !RegExMatch(Text, "^\d+$")
		throw ValueError("The readout icon paints digits only", -1, Text)
	Bitmap := 0, Graphics := 0, Path := 0, Fill := 0, Ink := 0
	Family := 0, TextFormat := 0, HIcon := 0, Outlines := []
	try {
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", Size, "Int", Size,
			"Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &Bitmap))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", Bitmap, "Ptr*", &Graphics))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", Graphics, "Int", 4))
		; Pixel i spans [i, i + 1): a bar on whole coordinates fills whole pixels.
		_NotifyIcon_Ok(DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", Graphics, "Int", 4))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipGraphicsClear", "Ptr", Graphics, "UInt", 0))
		D := RadiusPx * 2
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &Path))
		for Arc in [[0, 0, 180], [Size - D, 0, 270], [Size - D, Size - D, 0], [0, Size - D, 90]]
			_NotifyIcon_Ok(DllCall("gdiplus\GdipAddPathArc", "Ptr", Path, "Float", Arc[1], "Float", Arc[2],
				"Float", D, "Float", D, "Float", Arc[3], "Float", 90))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipClosePathFigure", "Ptr", Path))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateSolidFill", "UInt", FillArgb, "Ptr*", &Fill))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipFillPath", "Ptr", Graphics, "Ptr", Fill, "Ptr", Path))

		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &Family))
		; The typographic format: outlines without the default format's padding.
		Generic := 0
		_NotifyIcon_Ok(DllCall("gdiplus\GdipStringFormatGetGenericTypographic", "Ptr*", &Generic))
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCloneStringFormat", "Ptr", Generic, "Ptr*", &TextFormat))
		; The font's own « 1 » gives the flat-digit ink band; its « I » the stem.
		Reference := _NotifyIcon_GlyphOutline(Family, "1", FontPx, TextFormat)
		Outlines.Push(Reference)
		Stem := _NotifyIcon_GlyphOutline(Family, "I", FontPx, TextFormat)
		Outlines.Push(Stem)
		Glyphs := [], Widths := []
		loop parse Text {
			Glyph := A_LoopField = "1" ? 0 : _NotifyIcon_GlyphOutline(Family, A_LoopField, FontPx, TextFormat)
			if Glyph
				Outlines.Push(Glyph)
			Glyphs.Push(Glyph)
			Widths.Push(Glyph ? Glyph.w : Stem.w)
		}
		Row := NotifyIcon_DigitLayout(Widths, GapPx, Reference.h, Size, Size - 2 * InsetPx, MinWidthScale)
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFF000000 | TextRgb, "Ptr*", &Ink))
		for Glyph in Glyphs {
			Left := Row.lefts[A_Index], Width := Row.widths[A_Index]
			if !Glyph {
				_NotifyIcon_Ok(DllCall("gdiplus\GdipFillRectangle", "Ptr", Graphics, "Ptr", Ink,
					"Float", Left, "Float", Row.top, "Float", Width, "Float", Row.height))
				continue
			}
			; Maps the glyph's ink onto its columns and the flat-digit band onto the row's.
			Sx := Width / Glyph.w, Matrix := 0
			_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateMatrix2", "Float", Sx, "Float", 0, "Float", 0,
				"Float", Row.scaleY, "Float", Left - Glyph.x * Sx, "Float", Row.top - Reference.y * Row.scaleY,
				"Ptr*", &Matrix))
			try {
				_NotifyIcon_Ok(DllCall("gdiplus\GdipTransformPath", "Ptr", Glyph.path, "Ptr", Matrix))
			} finally DllCall("gdiplus\GdipDeleteMatrix", "Ptr", Matrix)
			_NotifyIcon_Ok(DllCall("gdiplus\GdipFillPath", "Ptr", Graphics, "Ptr", Ink, "Ptr", Glyph.path))
		}
		_NotifyIcon_Ok(DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", Bitmap, "Ptr*", &HIcon))
		return HIcon
	} finally {
		for Outline in Outlines
			DllCall("gdiplus\GdipDeletePath", "Ptr", Outline.path)
		for Pair in [["GdipDeleteBrush", Ink], ["GdipDeleteStringFormat", TextFormat],
				["GdipDeleteFontFamily", Family], ["GdipDeleteBrush", Fill], ["GdipDeletePath", Path],
				["GdipDeleteGraphics", Graphics], ["GdipDisposeImage", Bitmap]] {
			if Pair[2]
				DllCall("gdiplus\" . Pair[1], "Ptr", Pair[2])
		}
	}
}

; A GDI+ status other than Ok fails the paint.
_NotifyIcon_Ok(Status) {
	if Status != 0
		throw OSError("GDI+ status " . Status . " while painting the readout icon.")
}
