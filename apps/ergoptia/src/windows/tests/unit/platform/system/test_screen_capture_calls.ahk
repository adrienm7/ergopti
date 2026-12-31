; tests/unit/platform/system/test_screen_capture_calls.ahk

; ==============================================================================
; MODULE: Screen Capture Native Calls
; DESCRIPTION:
; What platform/system/screen_capture.ahk asks GDI, GDI+ and the clipboard, and
; what it gives back when Windows refuses each call: a leaked handle stays for the
; session, one released twice may belong to another owner. A refused run reads
; « refused calls | what was released | the error ». The calls are recorded in a
; child process (fixtures/platform_child_screen_capture.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_SCNC_Leases() {
	PlatformChildExpect("screen_capture.ahk", "leases",
		"CreateFileW(Str C:\stage.png UInt 2147483648 UInt 3 Ptr 0 UInt 1 UInt 128 Ptr 0 Ptr)",
		"answered 900",
		"CloseHandle(Ptr 900 Int)",
		"answered 1",
		"CreateFileW(Str C:\stage.png UInt 2147483648 UInt 3 Ptr 0 UInt 1 UInt 128 Ptr 0 Ptr)",
		"OSError 5 in _GestureScreenshotAcquireStageLease: Exclusive screenshot stage acquisition was refused.",
		"CloseHandle(Ptr 900 Int)",
		"OSError 5 in _GestureScreenshotCloseStageLease: Screenshot stage lease closure was refused.")
}
Test("screen capture: a stage is taken for this program alone, and a refusal names itself (screen-capture-calls)",
	_SCNC_Leases)

_SCNC_Gdiplus() {
	PlatformChildExpect("screen_capture.ahk", "gdiplus",
		"LoadLibraryW(Str gdiplus.dll Ptr)",
		"GdiplusStartup(Ptr* &0 Ptr buffer24.1.0.0.0.0.0 Ptr 0 Int)",
		"work",
		"GdiplusShutdown(Ptr 11)",
		"FreeLibrary(Ptr 10)",
		"answered done",
		"LoadLibraryW | | OSError 5 in _GestureScreenshotWithGdiplus: gdiplus.dll could not be loaded",
		"GdiplusStartup | FreeLibrary(10) | Error: GdiplusStartup failed with GDI+ status 7.",
		"| GdiplusShutdown(11) FreeLibrary(10) | Error: work failed",
		"answered ")
}
Test("screen capture: GDI+ is closed as often as it is opened, whatever the work does (screen-capture-calls)",
	_SCNC_Gdiplus)

_SCNC_Writes() {
	PlatformChildExpect("screen_capture.ahk", "writes",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 20 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"the caller owns 20",
		"answered written",
		"GdipGetImageWidth(Ptr 20 UInt* &0 Int)",
		"GdipGetImageHeight(Ptr 20 UInt* &0 Int)",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 20 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"the caller owns 20",
		"answered written",
		"GdipGetImageWidth(Ptr 20 UInt* &0 Int)",
		"GdipGetImageHeight(Ptr 20 UInt* &0 Int)",
		"GdipCreateBitmapFromScan0(Int 100 Int 1 Int 0 Int 2498570 Ptr 0 Ptr* &0 Int)",
		"GdipGetImageGraphicsContext(Ptr 22 Ptr* &0 Int)",
		"GdipSetInterpolationMode(Ptr 31 Int 7 Int)",
		"GdipDrawImageRectI(Ptr 31 Ptr 20 Int 0 Int 0 Int 100 Int 1 Int)",
		"GdipDeleteGraphics(Ptr 31)",
		"GdipDisposeImage(Ptr 20)",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 22 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"the caller owns 22",
		"answered written",
		"GdipGetImageWidth(Ptr 20 UInt* &0 Int)",
		"GdipGetImageHeight(Ptr 20 UInt* &0 Int)",
		"GdipCreateBitmapFromScan0(Int 1 Int 100 Int 0 Int 2498570 Ptr 0 Ptr* &0 Int)",
		"GdipGetImageGraphicsContext(Ptr 22 Ptr* &0 Int)",
		"GdipSetInterpolationMode(Ptr 31 Int 7 Int)",
		"GdipDrawImageRectI(Ptr 31 Ptr 20 Int 0 Int 0 Int 1 Int 100 Int)",
		"GdipDeleteGraphics(Ptr 31)",
		"GdipDisposeImage(Ptr 20)",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 22 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"the caller owns 22",
		"answered written",
		"the caller owns 20",
		"| | ValueError: a negative edge",
		"the caller owns 20",
		"GdipGetImageWidth | | Error: GdipGetImageWidth failed with GDI+ status 7.",
		"the caller owns 20",
		"GdipGetImageHeight | | Error: GdipGetImageHeight failed with GDI+ status 7.",
		"the caller owns 20",
		"GdipCreateBitmapFromScan0 | | Error: GdipCreateBitmapFromScan0 failed with GDI+ status 7.",
		"the caller owns 20",
		"GdipGetImageGraphicsContext | GdipDisposeImage(22) | Error: GdipGetImageGraphicsContext failed with GDI+ status 7.",
		"the caller owns 20",
		"GdipSetInterpolationMode | GdipDeleteGraphics(31) GdipDisposeImage(22) | Error: GdipSetInterpolationMode failed with GDI+ status 7.",
		"the caller owns 20",
		"GdipDrawImageRectI | GdipDeleteGraphics(31) GdipDisposeImage(22) | Error: GdipDrawImageRectI failed with GDI+ status 7.",
		"the caller owns 22",
		"CLSIDFromString | GdipDeleteGraphics(31) GdipDisposeImage(20) | Error: The screenshot encoder CLSID is invalid (HRESULT 9).",
		"the caller owns 22",
		"GdipSaveImageToFile | GdipDeleteGraphics(31) GdipDisposeImage(20) | Error: GdipSaveImageToFile failed with GDI+ status 7.")
}
Test("screen capture: an image is shrunk to its longest edge, and a refusal leaves one owner (screen-capture-calls)",
	_SCNC_Writes)

_SCNC_Screen() {
	PlatformChildExpect("screen_capture.ahk", "screen",
		"GetDC(Ptr 0 Ptr)",
		"CreateCompatibleDC(Ptr 40 Ptr)",
		"CreateDIBSection(Ptr 41 Ptr buffer40.40.30.-20.2097153.0.0.0.0.0.0 UInt 0 Ptr* &0 Ptr 0 UInt 0 Ptr)",
		"SelectObject(Ptr 41 Ptr 42 Ptr)",
		"BitBlt(Ptr 41 Int 0 Int 0 Int 30 Int 20 Ptr 40 Int 5 Int 6 UInt 13369376 Int)",
		"SelectObject(Ptr 41 Ptr 43 Ptr)",
		"GdipCreateBitmapFromHBITMAP(Ptr 42 Ptr 0 Ptr* &0 Int)",
		"DeleteObject(Ptr 42)",
		"DeleteDC(Ptr 41)",
		"ReleaseDC(Ptr 0 Ptr 40)",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 21 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"GdipDisposeImage(Ptr 21)",
		"answered ",
		"GetDC | | Error: The screen device context could not be acquired.",
		"CreateCompatibleDC | ReleaseDC(0 40) | Error: The capture device context could not be created.",
		"CreateDIBSection | DeleteDC(41) ReleaseDC(0 40) | Error: The capture bitmap could not be allocated.",
		"SelectObject | SelectObject(41) DeleteObject(42) DeleteDC(41) ReleaseDC(0 40) | Error: The capture bitmap could not be selected.",
		"BitBlt | SelectObject(41) SelectObject(41) DeleteObject(42) DeleteDC(41) ReleaseDC(0 40) | Error: The screen pixels could not be copied.",
		"GdipCreateBitmapFromHBITMAP | SelectObject(41) SelectObject(41) DeleteObject(42) DeleteDC(41) ReleaseDC(0 40) | Error: GdipCreateBitmapFromHBITMAP failed with GDI+ status 7.",
		"GdipSaveImageToFile | SelectObject(41) SelectObject(41) DeleteObject(42) DeleteDC(41) ReleaseDC(0 40) GdipDisposeImage(21) | Error: GdipSaveImageToFile failed with GDI+ status 7.")
}
Test("screen capture: each refusal of a screen capture gives back what was taken (screen-capture-calls)",
	_SCNC_Screen)

_SCNC_Clipboard() {
	PlatformChildExpect("screen_capture.ahk", "clipboard",
		"probe contended 0",
		"GetClipboardSequenceNumber(UInt)",
		"GetClipboardData(UInt 2 Ptr)",
		"probe acquired 50",
		"CopyImage(Ptr 50 UInt 0 Int 0 Int 0 UInt 0 Ptr)",
		"GdipCreateBitmapFromHBITMAP(Ptr 51 Ptr 0 Ptr* &0 Int)",
		"DeleteObject(Ptr 51 Int)",
		"CloseClipboard(Int)",
		"probe detached 0",
		"CLSIDFromString(WStr {png} Ptr buffer16.0.0.0.0 Int)",
		"GdipSaveImageToFile(Ptr 21 WStr C:\stage.png Ptr buffer16.0.0.0.0 Ptr 0 Int)",
		"GdipDisposeImage(Ptr 21)",
		"answered ",
		"| CloseClipboard() | Error: Region clipboard content changed before image acquisition.",
		"open | | Error: The region clipboard is busy.",
		"GetClipboardSequenceNumber | CloseClipboard() | Error: Region clipboard content changed before image acquisition.",
		"GetClipboardData | CloseClipboard() | Error: The admitted region clipboard contains no bitmap.",
		"CopyImage | CloseClipboard() | Error: The admitted region bitmap could not be copied.",
		"GdipCreateBitmapFromHBITMAP | DeleteObject(51) CloseClipboard() | Error: GdipCreateBitmapFromHBITMAP failed with GDI+ status 7.",
		"DeleteObject | DeleteObject(51) GdipDisposeImage(21) CloseClipboard() | Error: The private region bitmap could not be released.",
		"CloseClipboard | DeleteObject(51) CloseClipboard() GdipDisposeImage(21) | Error: The region clipboard lock could not be released.",
		"GdipSaveImageToFile | DeleteObject(51) CloseClipboard() GdipDisposeImage(21) | Error: GdipSaveImageToFile failed with GDI+ status 7.",
		"GdipCreateBitmapFromHBITMAP CloseClipboard | DeleteObject(51) CloseClipboard() | Error: The region clipboard lock could not be released.",
		"DeleteObject CloseClipboard | DeleteObject(51) GdipDisposeImage(21) CloseClipboard() | Error: The region clipboard lock could not be released.",
		"| CloseClipboard() | Error: Region clipboard content changed before image acquisition.")
}
Test("screen capture: each refusal of a clipboard capture gives back what was taken (screen-capture-calls)",
	_SCNC_Clipboard)
