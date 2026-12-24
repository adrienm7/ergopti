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
; 4. Shell_NotifyIconW waits for Explorer, so a worker thread in the driver's
;    native DLL (platform/native/workers/tray_icon/tray_icon_worker.c) makes every call; the
;    script hands it the newest frame and never waits.
; 5. Explorer forgets every icon when it restarts and broadcasts the
;    registered "TaskbarCreated" message; the owner re-adds its icon on it.
; 6. The painter needs GDI+ already started by its caller (the WPM widget owns
;    the process-lifetime token) and returns an HICON the caller owns until
;    the worker accepts it.
; ==============================================================================

#Requires AutoHotkey v2.0

; ErgoptiTrayIcon_* statuses (platform/native/workers/tray_icon/tray_icon_worker.h).
global NOTIFY_ICON_WORKER_OK := 1
global NOTIFY_ICON_WORKER_ALREADY_STARTED := -3
global NOTIFY_ICON_WORKER_STOP_TIMED_OUT := -5
global NOTIFY_ICON_WORKER_EXPORTS := ["Start", "Show", "Hide", "Reset", "Stop", "GetStats"]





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

; The worker's entry points in the driver's native DLL, resolved once. The DLL
; stays loaded for the process lifetime: the worker thread runs its code.
; @param Name {String} One of NOTIFY_ICON_WORKER_EXPORTS.
; @returns {Integer} The export's address.
; @throws {OSError|Error} When the DLL or one of its exports is missing.
_NotifyIcon_WorkerExport(Name) {
	global _VendorDir
	static Exports := 0
	if !Exports {
		Module := DllCall("Kernel32\LoadLibraryW", "Str", _VendorDir . "\ergopti_nav_owner.dll", "Ptr")
		if !Module
			throw OSError(A_LastError, -1, "The notification icon worker DLL could not be loaded")
		Found := Map()
		for Export in NOTIFY_ICON_WORKER_EXPORTS {
			Address := DllCall("Kernel32\GetProcAddress", "Ptr", Module, "AStr", "ErgoptiTrayIcon_" . Export, "Ptr")
			if !Address
				throw Error("The native DLL lacks ErgoptiTrayIcon_" . Export)
			Found[Export] := Address
		}
		Exports := Found
	}
	return Exports[Name]
}

; Starts the thread that talks to Explorer for icon Id beside Hwnd.
; Shell_NotifyIconW waits for Explorer (one readout tick took 1277 ms on the
; script thread, stalling the keyboard hook): only the worker calls it.
; @returns {Integer} An ErgoptiTrayIcon status, NOTIFY_ICON_WORKER_OK on success.
NotifyIcon_WorkerStart(Hwnd, Id) {
	return DllCall(_NotifyIcon_WorkerExport("Start"), "Ptr", Hwnd, "UInt", Id, "Int")
}

; Hands the worker the image and tip to show; returns without waiting. Only the
; newest request is published, so a slow Explorer drops intermediate frames.
; @param HIcon {Integer} On success the worker owns and releases it.
; @param Tip {String} Hover text; the shell keeps 127 characters.
; @returns {Boolean} False when the worker is not running: the caller keeps HIcon.
NotifyIcon_WorkerShow(HIcon, Tip) {
	return DllCall(_NotifyIcon_WorkerExport("Show"), "Ptr", HIcon, "WStr", Tip, "Int") = NOTIFY_ICON_WORKER_OK
}

; Asks the worker to hide the icon, which keeps its place; returns without waiting.
; @returns {Boolean} False when the worker is not running.
NotifyIcon_WorkerHide() {
	return DllCall(_NotifyIcon_WorkerExport("Hide"), "Int") = NOTIFY_ICON_WORKER_OK
}

; Explorer forgot every icon (TaskbarCreated): the next show adds it again.
; @returns {Boolean} False when the worker is not running.
NotifyIcon_WorkerReset() {
	return DllCall(_NotifyIcon_WorkerExport("Reset"), "Int") = NOTIFY_ICON_WORKER_OK
}

; Deletes the icon and ends the worker, waiting at most TimeoutMs for Explorer.
; @returns {Integer} NOTIFY_ICON_WORKER_OK, or NOTIFY_ICON_WORKER_STOP_TIMED_OUT when
;   the worker still waits for Explorer (it finishes on its own; a later stop waits again).
NotifyIcon_WorkerStop(TimeoutMs) {
	return DllCall(_NotifyIcon_WorkerExport("Stop"), "UInt", TimeoutMs, "Int")
}

; The worker's counters: what Explorer refused cannot be returned to a caller
; that never waits, so the caller compares these between frames.
; @returns {Object} { published, superseded, failures, lastOsError }
NotifyIcon_WorkerStats() {
	Stats := Buffer(16, 0)
	Status := DllCall(_NotifyIcon_WorkerExport("GetStats"), "Ptr", Stats, "Int")
	if Status != NOTIFY_ICON_WORKER_OK
		throw Error("The notification icon worker refused its counters", -1, Status)
	return { published: NumGet(Stats, 0, "UInt"), superseded: NumGet(Stats, 4, "UInt"),
		failures: NumGet(Stats, 8, "UInt"), lastOsError: NumGet(Stats, 12, "UInt") }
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
