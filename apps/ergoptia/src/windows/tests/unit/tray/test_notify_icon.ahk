; tests/unit/tray/test_notify_icon.ahk

; ==============================================================================
; MODULE: Notification Icon Adapter Tests
; DESCRIPTION:
; The WPM readout's notification icon (tray/adapters/notify_icon.ahk) against the
; real shell and real GDI+: a painted number yields a usable icon handle at the
; shell's small-icon size, and the native worker adds the icon beside the script
; window, updates and hides it, counts what Explorer refuses and deletes it on
; stop. Its behaviour against a slow Explorer is tray_icon_worker_test.c.
; ==============================================================================

#Requires AutoHotkey v2.0

; An id distinct from the readout's own (0x4550) and AutoHotkey's (1028).
global _NIT_ICON_ID := 0x4551

_NIT_StartGdip() {
	static Token := 0
	if Token
		return true
	AssertTrue(DllCall("Kernel32\LoadLibraryW", "Str", "gdiplus.dll", "Ptr") != 0, "gdiplus.dll must load")
	Input := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
	NumPut("UInt", 1, Input, 0)
	AssertEqual(0, DllCall("gdiplus\GdiplusStartup", "Ptr*", &Token, "Ptr", Input, "Ptr", 0), "GDI+ must start")
	return true
}

; Whether the shell reports an icon for (A_ScriptHwnd, Id).
_NIT_ShellHasIcon(Id) {
	Ident := Buffer(A_PtrSize = 8 ? 40 : 28, 0)
	NumPut("UInt", Ident.Size, Ident, 0)
	NumPut("Ptr", A_ScriptHwnd, Ident, A_PtrSize = 8 ? 8 : 4)
	NumPut("UInt", Id, Ident, A_PtrSize = 8 ? 16 : 8)
	Rect := Buffer(16, 0)
	return DllCall("Shell32\Shell_NotifyIconGetRect", "Ptr", Ident, "Ptr", Rect, "Int") = 0
}

; The icon's colour bitmap width, from GetIconInfo.
_NIT_IconWidth(HIcon) {
	Info := Buffer(A_PtrSize = 8 ? 32 : 20, 0)
	AssertTrue(DllCall("User32\GetIconInfo", "Ptr", HIcon, "Ptr", Info, "Int") != 0, "the handle must be an icon")
	MaskAt := A_PtrSize = 8 ? 16 : 12
	Mask := NumGet(Info, MaskAt, "Ptr"), Colour := NumGet(Info, MaskAt + A_PtrSize, "Ptr")
	try {
		Bitmap := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
		AssertTrue(DllCall("Gdi32\GetObjectW", "Ptr", Colour, "Int", Bitmap.Size, "Ptr", Bitmap, "Int") > 0)
		return NumGet(Bitmap, 4, "Int")
	} finally {
		DllCall("Gdi32\DeleteObject", "Ptr", Mask)
		DllCall("Gdi32\DeleteObject", "Ptr", Colour)
	}
}

_NIT_PaintsAtTheSmallIconSize() {
	_NIT_StartGdip()
	Size := SysGet(49)
	for Text in ["0", "87", "142"] {
		HIcon := NotifyIcon_PaintNumber(Size, Text, 0x80123456, 0xFFFFFF, Size * 0.8,
			Size * 0.1, Size * 0.04, Size * 0.2, 0.75)
		AssertTrue(HIcon != 0, "a painted number must yield an icon: " . Text)
		try AssertEqual(Size, _NIT_IconWidth(HIcon), "the icon is drawn at the shell's small-icon side")
		finally AssertTrue(NotifyIcon_DestroyIcon(HIcon), "the caller can release the icon")
	}
}
Test("notify icon: a painted number yields an icon at the small-icon size (wpm-tray-readout)",
	_NIT_PaintsAtTheSmallIconSize)

; Waits until the worker has settled Count requests, published or refused.
_NIT_WaitSettled(Count) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	loop {
		Stats := NotifyIcon_WorkerStats()
		if Stats.published + Stats.superseded + Stats.failures >= Count
			return Stats
		AssertTrue(A_TickCount < Deadline, "the worker settles " . Count . " request(s) within 5 s")
		Sleep(10)
	}
}

_NIT_PaintTestIcon(Text) {
	Size := SysGet(49)
	return NotifyIcon_PaintNumber(Size, Text, 0xFF333344, 0xFFFFFF, Round(Size / 2), 1, 1, 2, 0.75)
}

_NIT_WorkerAddsHidesAndReAdds() {
	global _NIT_ICON_ID
	_NIT_StartGdip()
	AssertFalse(_NIT_ShellHasIcon(_NIT_ICON_ID), "control: no icon before the add")
	AssertEqual(NOTIFY_ICON_WORKER_OK, NotifyIcon_WorkerStart(A_ScriptHwnd, _NIT_ICON_ID), "the worker starts")
	try {
		AssertEqual(NOTIFY_ICON_WORKER_ALREADY_STARTED, NotifyIcon_WorkerStart(A_ScriptHwnd, _NIT_ICON_ID),
			"one worker per process")
		AssertTrue(NotifyIcon_WorkerShow(_NIT_PaintTestIcon("42"), "42 WPM"), "the worker takes the frame")
		Stats := _NIT_WaitSettled(1)
		AssertEqual(0, Stats.failures, "the shell accepts the add")
		AssertTrue(_NIT_ShellHasIcon(_NIT_ICON_ID), "the shell reports the added icon")
		AssertTrue(NotifyIcon_WorkerShow(_NIT_PaintTestIcon("43"), "43 WPM"), "an update is handed over")
		AssertTrue(NotifyIcon_WorkerHide(), "the icon can be hidden")
		Stats := _NIT_WaitSettled(3)
		AssertEqual(0, Stats.failures, "the shell accepts the update and the hide")
		; As after TaskbarCreated: Explorer forgot the icon, the next frame adds it.
		AssertTrue(NotifyIcon_WorkerReset(), "the worker takes the Explorer restart")
		AssertTrue(NotifyIcon_WorkerShow(_NIT_PaintTestIcon("44"), "44 WPM"), "a frame after the restart")
		Stats := _NIT_WaitSettled(4)
		; The icon still exists here, so the shell refuses the second NIM_ADD:
		; the counter is what tells the readout to paint again.
		AssertEqual(1, Stats.failures, "a re-add of a live icon is refused and counted")
	} finally {
		AssertEqual(NOTIFY_ICON_WORKER_OK, NotifyIcon_WorkerStop(5000), "the worker stops")
	}
	AssertFalse(_NIT_ShellHasIcon(_NIT_ICON_ID), "a stopped worker leaves no icon")
	AssertFalse(NotifyIcon_WorkerShow(1, "x"), "a stopped worker refuses frames, the caller keeps the icon")
}
Test("notify icon: the worker adds, updates, hides, re-adds and deletes against the real shell (wpm-tray-readout)",
	_NIT_WorkerAddsHidesAndReAdds)

; The white ink of a number painted with the canon's geometry at Size, drawn
; on the fill's own colour so only the digits count.
_NIT_InkOf(Size, Text, MinContrast := 3) {
	Fill := 0x333344
	HIcon := NotifyIcon_PaintNumber(Size, Text, 0xFF000000 | Fill, 0xFFFFFF,
		Size * WPMWidgetConst.ICON_FONT_RATIO, Size * WPMWidgetConst.ICON_FONT_RATIO * WPMWidgetConst.ICON_DIGIT_GAP_RATIO,
		Size * WPMWidgetConst.ICON_INSET_RATIO, Size * WPMWidgetConst.ICON_RADIUS_RATIO,
		WPMWidgetConst.ICON_MIN_WIDTH_SCALE)
	try {
		Shot := PixelProbe_Draw(Size, Size,
			(Dc) => DllCall("User32\DrawIconEx", "Ptr", Dc, "Int", 0, "Int", 0, "Ptr", HIcon,
				"Int", Size, "Int", Size, "UInt", 0, "Ptr", 0, "UInt", 3), Fill)
		return PixelProbe_Ink(Shot, 0, 0, Size, Size, Fill, MinContrast)
	} finally NotifyIcon_DestroyIcon(HIcon)
}

; (wpm-readout-size) The maintainer found the readout too small (2026-12-12):
; the number was capped at 24/44 of the icon and shrunk again for the default
; string format's padding, so « 42 » stood 6 px tall in a 16 px icon and
; « 142 » was clipped to « 14 ». At every DPI side the digits now fill most of
; the icon's height, and a three-digit number stays whole and centred.
_NIT_NumberFillsTheIcon() {
	_NIT_StartGdip()
	AssertTrue(WPMWidget_LoadSharedConst(), "the canon must load")
	for Size in [16, 20, 24, 32] {
		for Text in ["42", "87"] {
			Ink := _NIT_InkOf(Size, Text)
			Height := Ink.Bottom - Ink.Top + 1
			AssertTrue(Height >= Size * 0.5, Format("« {1} » at {2} px is {3} px tall: too small", Text, Size, Height))
			AssertTrue(Ink.Right - Ink.Left + 1 >= Size * 0.7, Format("« {1} » at {2} px is too narrow", Text, Size))
		}
		Ink := _NIT_InkOf(Size, "142")
		; A clipped number runs into an edge; a whole one keeps a margin both sides,
		; centred within a pixel.
		AssertTrue(Ink.Left >= 1 && Ink.Right <= Size - 2,
			Format("« 142 » at {1} px runs into an edge ({2}..{3})", Size, Ink.Left, Ink.Right))
		AssertTrue(Abs(Ink.Left - (Size - 1 - Ink.Right)) <= 1,
			Format("« 142 » at {1} px is off centre ({2}..{3})", Size, Ink.Left, Ink.Right))
		AssertTrue(Ink.Bottom - Ink.Top + 1 >= Size * 0.4, Format("« 142 » at {1} px is too small", Size))
	}
}
Test("notify icon: the readout number fills the icon at every scale (wpm-readout-size)",
	_NIT_NumberFillsTheIcon)

; The fit mirrors Model.icon_text_fit, which Linux paints with: the same vectors
; as tests/unit/ui/metrics/test_wpm_readouts.lua.
_NIT_FitNarrowsBeforeShrinking() {
	Fit := NotifyIcon_FitText(10, 12, 14, 0.75)
	AssertEqual(12, Fit.px), AssertEqual(1, Fit.scaleX)
	Fit := NotifyIcon_FitText(16, 12, 14, 0.75)
	AssertEqual(12, Fit.px), AssertEqual(14 / 16, Fit.scaleX)
	Fit := NotifyIcon_FitText(28, 12, 14, 0.75)
	AssertEqual(0.75, Fit.scaleX)
	AssertTrue(Abs(28 * (Fit.px / 12) * Fit.scaleX - 14) < 1e-9, "the shrunk, narrowed text fills the width")
	AssertThrows(() => NotifyIcon_FitText(10, 12, 14, 0), "a zero scale is refused")
}
Test("notify icon: a wide number is narrowed before it shrinks (wpm-readout-size)",
	_NIT_FitNarrowsBeforeShrinking)

; (wpm-glyph) The maintainer asked (2026-12-12) for a « 1 » that is a plain
; vertical stroke: Segoe UI's flag and base smudged into a blot at 16 px. Every
; row of its ink covers the same columns, fully: a bar, with no diagonal pixel.
_NIT_OneIsAPlainBar() {
	_NIT_StartGdip()
	AssertTrue(WPMWidget_LoadSharedConst(), "the canon must load")
	for Size in [16, 20, 24, 32] {
		; Any ink at all, so a faint flag pixel counts.
		Ink := _NIT_InkOf(Size, "1", 1.05)
		AssertTrue(Ink.Count > 0, Format("« 1 » at {1} px has no ink", Size))
		Width := Ink.Right - Ink.Left + 1, Height := Ink.Bottom - Ink.Top + 1
		AssertTrue(Height >= Size * 0.5, Format("« 1 » at {1} px is {2} px tall", Size, Height))
		AssertTrue(Width <= Size // 6, Format("« 1 » at {1} px is {2} px wide: not a stroke", Size, Width))
		AssertEqual(Width * Height, Ink.Count,
			Format("« 1 » at {1} px is not a solid bar: {2} ink pixels in its {3}x{4} box", Size, Ink.Count, Width, Height))
		Solid := _NIT_InkOf(Size, "1", 10)
		AssertEqual(Ink.Count, Solid.Count, Format("« 1 » at {1} px has a soft, partial column", Size))
	}
}
Test("notify icon: the digit 1 is a plain vertical bar at every scale (wpm-glyph)", _NIT_OneIsAPlainBar)

; (wpm-glyph) « Sometimes the digit sits too high or too low »: the number was
; centred on the font's line box, whose descent pushed the digits 1.5 to 2 px
; below the centre at 24 and 32 px. Centred on the ink, every digit and every
; one-, two- and three-digit number has its ink box on the icon's centre within
; half a pixel, both ways, at 100, 125, 150 and 200 % (16, 20, 24, 32 px).
_NIT_InkIsCentred() {
	_NIT_StartGdip()
	AssertTrue(WPMWidget_LoadSharedConst(), "the canon must load")
	Numbers := ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
		"11", "42", "71", "87", "111", "100", "118", "142", "199", "888"]
	for Size in [16, 20, 24, 32] {
		Centre := (Size - 1) / 2
		for Text in Numbers {
			Ink := _NIT_InkOf(Size, Text)
			Dx := (Ink.Left + Ink.Right) / 2 - Centre, Dy := (Ink.Top + Ink.Bottom) / 2 - Centre
			AssertTrue(Abs(Dx) <= 0.5 && Abs(Dy) <= 0.5,
				Format("« {1} » at {2} px is off centre by ({3}, {4}) px", Text, Size, Dx, Dy))
		}
	}
}
Test("notify icon: every number is centered on its ink within half a pixel (wpm-glyph)", _NIT_InkIsCentred)

; The digit layout mirrors Model.icon_digit_layout, which Linux paints with: the
; same vectors as tests/unit/ui/metrics/test_wpm_readouts.lua.
_NIT_Join(Values) {
	Out := ""
	for Value in Values
		Out .= (A_Index > 1 ? "," : "") . Value
	return Out
}

_NIT_DigitLayoutSnapsToPixels() {
	Row := NotifyIcon_DigitLayout([6.4, 1.9, 6.8], 1.5, 9.1, 16, 14.72, 0.75)
	AssertEqual(10, Row.height, "a flat-digit band of 9.1 px snaps to 10, even like the side")
	AssertEqual(3, Row.top)
	AssertEqual("1,7,9|5,1,5", _NIT_Join(Row.lefts) . "|" . _NIT_Join(Row.widths),
		"whole columns within the 14 the inset leaves, centred")
	Row := NotifyIcon_DigitLayout([2], 1, 9.6, 16, 14.72, 0.75)
	AssertEqual(10, Row.height), AssertEqual("7|2", _NIT_Join(Row.lefts) . "|" . _NIT_Join(Row.widths))
	Row := NotifyIcon_DigitLayout([5], 1, 9.6, 21, 19, 0.75)
	AssertEqual(9, Row.height, "an odd side takes an odd band"), AssertEqual(6, Row.top)
	AssertEqual("8|5", _NIT_Join(Row.lefts) . "|" . _NIT_Join(Row.widths))
	AssertThrows(() => NotifyIcon_DigitLayout([], 1, 9, 16, 14, 0.75), "no digit is refused")
	AssertThrows(() => NotifyIcon_DigitLayout([0], 1, 9, 16, 14, 0.75), "a digit without ink is refused")
}
Test("notify icon: digits are laid out on whole pixels around the centre (wpm-glyph)",
	_NIT_DigitLayoutSnapsToPixels)
