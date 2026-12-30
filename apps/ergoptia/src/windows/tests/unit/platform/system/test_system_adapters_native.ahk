; tests/unit/platform/system/test_system_adapters_native.ahk

; ==============================================================================
; MODULE: System Adapters, Native Reads
; DESCRIPTION:
; What the accessibility, screen capture and screen vision adapters answer:
; the settings Windows holds, the captured image's size and stage, and the
; calls a stopped or incomplete vision service refuses.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Accessibility ==========
; ===================================
; ===================================

_SAN_HighContrastMatchesWindows() {
	global A11Y_SPI_GETHIGHCONTRAST
	Warned := []
	Size := 8 + A_PtrSize, Info := Buffer(Size, 0)
	NumPut("UInt", Size, Info)
	AssertTrue(DllCall("SystemParametersInfoW", "UInt", A11Y_SPI_GETHIGHCONTRAST, "UInt", Size,
		"Ptr", Info, "UInt", 0, "Int"), "Windows answers the query")
	Expected := (NumGet(Info, 4, "UInt") & 1) == 1
	_SFDM_Stubbed([[LoggerWarn, (Self, Args*) => Warned.Push(Args)]],
		() => AssertEqual(Expected, A11ySystem_HighContrastOn(), "the contrast theme flag is read"))
	AssertEqual(0, Warned.Length, "a successful read warns nobody")
}
Test("a11y system: high contrast is the flag Windows holds (a11y-system-contrast)", _SAN_HighContrastMatchesWindows)

_SAN_ColourIsRgb() {
	loop 31 {
		Index := A_Index - 1
		Bytes := Buffer(4, 0)
		NumPut("UInt", DllCall("GetSysColor", "Int", Index, "UInt"), Bytes)
		AssertEqual(Format("{1:02X}{2:02X}{3:02X}", NumGet(Bytes, 0, "UChar"), NumGet(Bytes, 1, "UChar"),
			NumGet(Bytes, 2, "UChar")), A11ySystem_SysColorHex(Index),
			"COLORREF " . Index . " is stored blue last, a Gui takes red first")
	}
}
Test("a11y system: a system color is written red, green, blue (a11y-system-colour)", _SAN_ColourIsRgb)

_SAN_TextScale() {
	global A11Y_TEXT_SCALE_KEY, A11Y_TEXT_SCALE_VALUE
	SavedKey := A11Y_TEXT_SCALE_KEY
	Root := "HKCU\Software\san-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	Warned := []
	try {
		A11Y_TEXT_SCALE_KEY := Root
		AssertEqual(100, A11ySystem_TextScalePercent(), "never set")
		for _, Pair in [[150, 150], [50, 100], [500, 225]] {
			RegWrite(Pair[1], "REG_DWORD", Root, A11Y_TEXT_SCALE_VALUE)
			AssertEqual(Pair[2], A11ySystem_TextScalePercent(), "stored " . Pair[1])
		}
		RegWrite("big", "REG_SZ", Root, A11Y_TEXT_SCALE_VALUE)
		AssertEqual(100, A11ySystem_TextScalePercent(), "a value that is no number")
		A11Y_TEXT_SCALE_KEY := "NOTAROOT\san"
		_SFDM_Stubbed([[LoggerWarn, (Self, Args*) => Warned.Push(Args)]],
			() => AssertEqual(100, A11ySystem_TextScalePercent(), "an unreadable key"))
		AssertEqual(1, Warned.Length, "and the failure is said")
	} finally {
		A11Y_TEXT_SCALE_KEY := SavedKey
		try RegDeleteKey(Root)
	}
}
Test("a11y system: the text scale is bounded and a bad read is reported (a11y-system-scale)", _SAN_TextScale)





; ======================================
; ======================================
; ======= 2/ Screen capture ============
; ======================================
; ======================================

_SAN_AtTheEdgeKeepsTheImage(Root) {
	_GestureScreenshotWithGdiplus(Write)
	Write() {
		global GESTURE_SCREENSHOT_PIXEL_FORMAT_32BPP_ARGB, GESTURE_SCREENSHOT_PNG_ENCODER
		Image := 0
		DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 40, "Int", 20, "Int", 0,
			"Int", GESTURE_SCREENSHOT_PIXEL_FORMAT_32BPP_ARGB, "Ptr", 0, "Ptr*", &Image, "Int")
		Original := Image
		try {
			_GestureScreenshotGdipWrite(&Image, Root . "\edge.png", GESTURE_SCREENSHOT_PNG_ENCODER, 40)
			AssertEqual(Original, Image, "an image already within the limit is written as it is")
			Message := ""
			try _GestureScreenshotGdipWrite(&Image, Root . "\absent\x.png", GESTURE_SCREENSHOT_PNG_ENCODER, 0)
			catch Error as Err
				Message := Err.Message
			AssertTrue(!!InStr(Message, "GdipSaveImageToFile"), "a failed save names its step: " . Message)
		} finally {
			_GestureScreenshotGdipDispose(Image)
		}
	}
}
Test("screen capture: an image at the limit is not resampled, a failed save names its step (screen-capture-edge)",
	_SCN_WithFolder.Bind(_SAN_AtTheEdgeKeepsTheImage))

_SAN_EmptyRegionRefused(Root) {
	global GESTURE_SCREENSHOT_PNG_ENCODER
	Message := ""
	try _GestureScreenshotWithGdiplus(_GestureScreenshotCaptureScreenGdip.Bind(0, 0, 0, 0,
		GESTURE_SCREENSHOT_PNG_ENCODER, Root . "\empty.png", 0))
	catch Error as Err
		Message := Err.Message
	AssertTrue(!!InStr(Message, "allocated"), "an empty rectangle stops at its bitmap: " . Message)
	AssertFalse(FileExist(Root . "\empty.png") != "")
}
Test("screen capture: an empty region allocates no bitmap and writes nothing (screen-capture-empty)",
	_SCN_WithFolder.Bind(_SAN_EmptyRegionRefused))





; =====================================
; =====================================
; ======= 3/ Screen vision ============
; =====================================
; =====================================

_SAN_WithVision(Body) {
	Saved := Map()
	for Name in ["state", "queue", "counter", "pending", "handle", "ready", "spawn_fn", "polling"]
		Saved[Name] := ScreenVisionOwner.%Name%
	try {
		ScreenVisionOwner.state := "stopped"
		ScreenVisionOwner.polling := false
		ScreenVisionOwner.spawn_fn := (*) => { start: (*) => true, requestTerminate: (*) => true }
		Body.Call()
	} finally {
		_ScreenVisionArmPoll(false)
		for Name, Value in Saved
			ScreenVisionOwner.%Name% := Value
	}
}

_SAN_VisionRefusals() {
	Message := ""
	try ScreenVisionAvailability()
	catch Error as Err
		Message := Err.Message
	AssertTrue(!!InStr(Message, "is not initialized"), "a stopped service says why: " . Message)
	ScreenVisionOwner.state := "starting"
	AssertThrows(() => ScreenVisionInit(), "a second start is refused")
	AssertEqual("starting", ScreenVisionOwner.state)
	ScreenVisionOwner.state := "stopped"
	Errors := []
	_SFDM_Stubbed([[_ScreenVisionWorkerFiles, (Self) => [A_ScriptDir . "\san-absent.ps1"]],
		[LoggerError, (Self, Args*) => Errors.Push(Args)]], Check)
	Check() {
		AssertFalse(ScreenVisionInit(), "an incomplete bundle refuses")
		AssertEqual(1, Errors.Length, "and says which file is missing")
		AssertTrue(!!InStr(Errors[1][3], "san-absent.ps1"))
	}
}
Test("screen vision: a stopped, started or incomplete service refuses and says why (screen-vision-refusals)",
	_SAN_WithVision.Bind(_SAN_VisionRefusals))

_SAN_AnsweredRequestIsRetired(Root) {
	Answers := []
	ScreenVisionOwner.state := "ready"
	ScreenVisionOwner.queue := Root
	ScreenVisionOwner.counter := 0
	ScreenVisionOwner.pending := Map()
	ScreenVisionOwner.ready := Map("ok", true)
	_ScreenVisionRequest(Map("op", "ocr"), (Answer, Reason) => Answers.Push(Reason))
	AssertEqual(1, ScreenVisionOwner.pending.Count)
	FileAppend('{"ok":false,"reason":"no_text"}', Root . "\00000001.res.json", "UTF-8-RAW")
	_ScreenVisionPoll()
	AssertEqual(1, Answers.Length)
	AssertEqual("no_text", Answers[1])
	AssertEqual(0, ScreenVisionOwner.pending.Count, "an answered request waits no longer")
}
Test("screen vision: an answered request is retired (screen-vision-retired)",
	_SAN_WithVision.Bind(_SCN_WithFolder.Bind(_SAN_AnsweredRequestIsRetired)))
