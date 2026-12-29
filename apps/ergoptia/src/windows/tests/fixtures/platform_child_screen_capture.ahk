; tests/fixtures/platform_child_screen_capture.ahk

; ==============================================================================
; MODULE: Screen Capture Fixture
; DESCRIPTION:
; Loads platform/system/screen_capture.ahk over a recorder standing for GDI, GDI+
; and the clipboard. A clean run writes each call with its arguments; a run where
; Windows refuses some calls writes what was given back, then the error.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\screen_capture.ahk

global GESTURE_SCREENSHOT_PNG_ENCODER := "{png}"
; The calls Windows refuses, the size of every image, whether each call is written.
global Refused := [], Width := 400, Height := 1, Full := true, Released := ""

; What a call answers when it succeeds and when it is refused, and what it writes in
; its output argument. A call that is absent answers 0, GDI+'s success.
global ANSWERS := Map("CreateFileW", [900, -1], "CloseHandle", [1, 0], "LoadLibraryW", [10, 0], "GetDC", [40, 0],
	"CreateCompatibleDC", [41, 0], "CreateDIBSection", [42, 0], "SelectObject", [43, 0], "BitBlt", [1, 0],
	"DeleteObject", [1, 0], "GetClipboardSequenceNumber", [7, 8], "GetClipboardData", [50, 0], "CopyImage", [51, 0],
	"CloseClipboard", [1, 0], "CLSIDFromString", [0, 9])
global OUTPUTS := Map("GdiplusStartup", 11, "GdipCreateBitmapFromHBITMAP", 21, "GdipCreateBitmapFromScan0", 22,
	"GdipGetImageGraphicsContext", 31)

IsRefused(Name) {
	for Other in Refused
		if (Other == Name)
			return true
	return false
}

Show(Value) {
	if Value is VarRef
		return "&" . (IsSetRef(Value) ? %Value% : "unset")
	if !(Value is Buffer)
		return Value
	Words := ""
	loop Value.Size // 4
		Words .= "." . NumGet(Value, (A_Index - 1) * 4, "Int")
	return "buffer" . Value.Size . Words
}

DllCall(Name, A*) {
	global Released
	Short := RegExReplace(Name, "^.*\\")
	Line := ""
	for Value in A
		Line .= (A_Index > 1 ? " " : "") . Show(Value)
	if Full
		Out(Short . "(" . Line . ")")
	else if RegExMatch(Short, "^(Delete|Release|Free|Close|SelectObject|Gdi.*(Dispose|Shutdown|Delete))")
		Released .= " " . Short . "(" . (A.Length > 1 ? A[2] : "") . (Short == "ReleaseDC" ? " " . A[4] : "") . ")"
	A_LastError := 5
	No := IsRefused(Short)
	for Value in A
		if (Value is VarRef) && !No
			%Value% := Short == "GdipGetImageWidth" ? Width : Short == "GdipGetImageHeight" ? Height : OUTPUTS.Get(Short, 0)
	return ANSWERS.Has(Short) ? ANSWERS[Short][No ? 2 : 1] : (No ? 7 : 0)
}

CB_OpenClipboardWithin(Owner, Contended) {
	Contended.Call()
	return !IsRefused("open")
}
_GestureScreenshotNativeProbe(Stage, Handle) {
	if Full
		Out("probe " . Stage . " " . Handle)
}
_GestureScreenshotRequireMaxEdge(MaxEdge) {
	if (MaxEdge < 0)
		throw ValueError("a negative edge")
}

; Runs Fn while Windows refuses some calls.
Try_(Fn, Names*) {
	global Refused, Released
	Refused := Names, Released := ""
	try {
		Result := Fn.Call()
		Line := "answered " . Result
	} catch OSError as Err {
		Line := "OSError " . Err.Number . " in " . Err.What . ": " . Err.Extra
	} catch Error as Err {
		Line := Type(Err) . ": " . Err.Message
	}
	Text := ""
	for Name in Names
		Text .= Name . " "
	Out((Full ? "" : Text . "|" . Released . " | ") . Line)
	Refused := []
}

Leases() {
	Acquire := _GestureScreenshotAcquireStageLease.Bind("C:\stage.png"), Close := _GestureScreenshotCloseStageLease.Bind(900)
	for Fn in [Acquire, Close]
		Try_(Fn)
	Try_(Acquire, "CreateFileW")
	Try_(Close, "CloseHandle")
}

Gdiplus() {
	global Full
	Run := _GestureScreenshotWithGdiplus.Bind(() => (Out("work"), "done"))
	Try_(Run)
	Full := false
	for Name in ["LoadLibraryW", "GdiplusStartup"]
		Try_(Run, Name)
	Broken() {
		throw Error("work failed")
	}
	Try_(_GestureScreenshotWithGdiplus.Bind(Broken))
	Full := true
	Try_(_GestureScreenshotGdipDispose.Bind(0))
}

; The image left to the caller, after a write bounded to MaxEdge.
Write(MaxEdge) {
	Image := 20
	try _GestureScreenshotGdipWrite(&Image, "C:\stage.png", "{png}", MaxEdge)
	finally Out("the caller owns " . Image)
	return "written"
}

Writes() {
	global Full, Width, Height
	Try_(Write.Bind(0))
	Try_(Write.Bind(400))
	Try_(Write.Bind(100))
	Width := 1, Height := 400
	Try_(Write.Bind(100))
	Full := false
	Try_(Write.Bind(-1))
	for Name in ["GdipGetImageWidth", "GdipGetImageHeight", "GdipCreateBitmapFromScan0", "GdipGetImageGraphicsContext",
			"GdipSetInterpolationMode", "GdipDrawImageRectI", "CLSIDFromString", "GdipSaveImageToFile"]
		Try_(Write.Bind(100), Name)
}

Screen() {
	global Full
	Capture := _GestureScreenshotCaptureScreenGdip.Bind(5, 6, 30, 20, "{png}", "C:\stage.png", 0)
	Try_(Capture)
	Full := false
	for Name in ["GetDC", "CreateCompatibleDC", "CreateDIBSection", "SelectObject", "BitBlt", "GdipCreateBitmapFromHBITMAP",
			"GdipSaveImageToFile"]
		Try_(Capture, Name)
}

Clipboard() {
	global Full
	Capture := _GestureScreenshotCaptureClipboardImage.Bind("C:\stage.png", 7, 0)
	Try_(Capture)
	Full := false
	Try_(_GestureScreenshotCaptureClipboardImage.Bind("C:\stage.png", 0, 0))
	for Names in [["open"], ["GetClipboardSequenceNumber"], ["GetClipboardData"], ["CopyImage"],
			["GdipCreateBitmapFromHBITMAP"], ["DeleteObject"], ["CloseClipboard"], ["GdipSaveImageToFile"],
			["GdipCreateBitmapFromHBITMAP", "CloseClipboard"], ["DeleteObject", "CloseClipboard"]]
		Try_(Capture, Names*)
	; A Windows that cannot number the clipboard answers 0, which proves nothing.
	ANSWERS["GetClipboardSequenceNumber"][1] := 0
	Try_(_GestureScreenshotCaptureClipboardImage.Bind("C:\\stage.png", 0, 0))
}

ChildMain(Map("leases", Leases, "gdiplus", Gdiplus, "writes", Writes, "screen", Screen, "clipboard", Clipboard))
