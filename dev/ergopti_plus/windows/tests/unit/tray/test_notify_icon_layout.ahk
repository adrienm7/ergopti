; tests/unit/tray/test_notify_icon_layout.ahk

; ==============================================================================
; MODULE: Notification Icon Layout Tests
; DESCRIPTION:
; Boundaries and refusals of tray/adapters/notify_icon.ahk: the text fit, the
; parity snap, the digit layout when rounding widens a row, the painted fill and
; corners, and the answers of the adapter without a running worker.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Fit and snap ========
; ================================
; ================================

_NIL_AssertValueError(Fn, Why) {
	Caught := 0
	try Fn()
	catch ValueError as Err
		Caught := Err
	AssertTrue(Caught is ValueError, Why)
}

_NIL_FitBoundaries() {
	Fit := NotifyIcon_FitText(14, 12, 14, 0.75)
	AssertEqual(12, Fit.px), AssertEqual(1, Fit.scaleX)
	Fit := NotifyIcon_FitText(20, 12, 15, 0.75)
	AssertEqual(12, Fit.px, "narrowed exactly to the minimum keeps the size"), AssertEqual(0.75, Fit.scaleX)
	Fit := NotifyIcon_FitText(28, 12, 14, 1)
	AssertEqual(6, Fit.px, "a minimum of 1 only shrinks"), AssertEqual(1, Fit.scaleX)
	_NIL_AssertValueError(() => NotifyIcon_FitText(10, 12, 14, 1.01), "a scale above 1")
	_NIL_AssertValueError(() => NotifyIcon_FitText(10, 12, 0, 0.75), "no room")
	_NIL_AssertValueError(() => NotifyIcon_FitText(10, 0, 14, 0.75), "no font size")
}
Test("notify icon layout: the fit is exact at its boundaries and refuses nonsense", _NIL_FitBoundaries)

_NIL_Snap() {
	; [height, side, expected]
	for Vector in [[9.1, 16, 10], [8.9, 16, 8], [9, 16, 8], [12, 21, 11], [12.5, 21, 13], [30, 16, 14],
			[30, 21, 19], [0.4, 16, 2], [0.4, 21, 1]]
		AssertEqual(Vector[3], _NotifyIcon_SnapToParity(Vector[1], Vector[2]),
			Format("height {1} on a side of {2}", Vector[1], Vector[2]))
}
Test("notify icon layout: a height snaps to the side's parity within its bounds", _NIL_Snap)

_NIL_Join(Values) {
	Out := ""
	for Value in Values
		Out .= (A_Index > 1 ? "," : "") . Value
	return Out
}

_NIL_RoundedRowIsNarrowed() {
	Row := NotifyIcon_DigitLayout([5, 5, 5], 0, 10, 32, 15, 0.75)
	AssertEqual("4,4,4", _NIL_Join(Row.widths), "rounding to whole columns must not overflow the room")
	AssertEqual("9,14,19", _NIL_Join(Row.lefts), "a gap of at least one column separates the digits")
	AssertEqual(10, Row.height)
	AssertEqual(1.0, Row.scaleY)
	AssertEqual(11, Row.top)
	Row := NotifyIcon_DigitLayout([4, 4], 3, 8, 16, 14, 0.75)
	AssertEqual("4,4", _NIL_Join(Row.widths))
	AssertEqual("2,9", _NIL_Join(Row.lefts), "a wide gap is kept in whole columns")
}
Test("notify icon layout: a row widened by rounding is narrowed back", _NIL_RoundedRowIsNarrowed)

_NIL_LayoutRefusals() {
	_NIL_AssertValueError(() => NotifyIcon_DigitLayout([2], -1, 9, 16, 14, 0.75), "a negative gap")
	_NIL_AssertValueError(() => NotifyIcon_DigitLayout([2], 1, 0, 16, 14, 0.75), "no height")
	_NIL_AssertValueError(() => NotifyIcon_DigitLayout([2, -1], 1, 9, 16, 14, 0.75), "a negative width")
}
Test("notify icon layout: impossible digit measures are refused", _NIL_LayoutRefusals)





; ================================
; ================================
; ======= 2/ Paint and ABI =======
; ================================
; ================================

_NIL_Gdip() {
	static Token := 0
	if Token
		return
	DllCall("Kernel32\LoadLibraryW", "Str", "gdiplus.dll", "Ptr")
	Input := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
	NumPut("UInt", 1, Input, 0)
	AssertEqual(0, DllCall("gdiplus\GdiplusStartup", "Ptr*", &Token, "Ptr", Input, "Ptr", 0))
}

_NIL_Paint(Text) {
	return NotifyIcon_PaintNumber(32, Text, 0xFF336699, 0xFFCC00, 24, 3, 2, 10, 0.75)
}

_NIL_FillCornersAndInk() {
	_NIL_Gdip()
	Family := 0
	if DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &Family) != 0
		TestNotExecuted("Segoe UI, the face the readout paints in, is not installed on this host.")
	DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", Family)
	HIcon := _NIL_Paint("17")
	try {
		Shot := PixelProbe_Draw(32, 32, (Dc) => DllCall("User32\DrawIconEx", "Ptr", Dc, "Int", 0, "Int", 0,
			"Ptr", HIcon, "Int", 32, "Int", 32, "UInt", 0, "Ptr", 0, "UInt", 3), 0x00FF00)
		for Corner in [[0, 0], [31, 0], [0, 31], [31, 31]]
			AssertEqual(0x00FF00, Shot.Get(Corner[1], Corner[2]), "each corner is rounded away")
		AssertEqual(0x336699, Shot.Get(16, 1), "the fill has the asked colour")
		AssertEqual(0x336699, Shot.Get(1, 16))
		Ink := 0
		loop 32 {
			Y := A_Index - 1
			loop 32
				Ink += Shot.Get(A_Index - 1, Y) == 0xFFCC00
		}
		AssertTrue(Ink > 20, "the digits are painted in the asked colour: " . Ink . " pixels")
	} finally NotifyIcon_DestroyIcon(HIcon)
}
Test("notify icon layout: the icon is a rounded fill with the number in the text colour", _NIL_FillCornersAndInk)

_NIL_DigitsOnly() {
	_NIL_Gdip()
	for Text in ["", "1a", "-1", "1.5", " 1"]
		_NIL_AssertValueError(_NIL_Paint.Bind(Text), "digits only: '" . Text . "'")
}
Test("notify icon layout: anything but digits is refused", _NIL_DigitsOnly)

_NIL_GdiFailures() {
	_NIL_Gdip()
	_NotifyIcon_Ok(0)
	Caught := 0
	try _NotifyIcon_Ok(2)
	catch OSError as Err
		Caught := Err
	AssertTrue(Caught is OSError && InStr(Caught.Message, "2"), "a failed status names itself")
	Caught := 0
	try NotifyIcon_PaintNumber(0, "1", 0xFF000000, 0, 12, 1, 1, 2, 0.75)
	catch OSError as Err
		Caught := Err
	AssertTrue(Caught is OSError, "a side GDI+ refuses fails the paint")
}
Test("notify icon layout: a GDI+ failure fails the paint", _NIL_GdiFailures)

_NIL_NativeAnswers() {
	AssertTrue(NotifyIcon_DestroyIcon(0), "nothing to release is released")
	AssertFalse(NotifyIcon_DestroyIcon(0x7FFFFFF0), "a handle Windows refuses is reported")
	Message := NotifyIcon_TaskbarCreatedMessage()
	AssertEqual(DllCall("User32\RegisterWindowMessageW", "Str", "TaskbarCreated", "UInt"), Message)
	AssertTrue(Message >= 0xC000, "a registered message")
}
Test("notify icon layout: the shell message and the handle release answer", _NIL_NativeAnswers)

_NIL_StoppedWorkerRefuses() {
	AssertFalse(NotifyIcon_WorkerHide(), "no worker to hide the icon")
	AssertFalse(NotifyIcon_WorkerReset(), "no worker to re-add the icon")
}
Test("notify icon layout: a worker that does not run refuses hide and reset", _NIL_StoppedWorkerRefuses)
