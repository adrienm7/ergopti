; tests/unit/core/ui/windows/test_layered_window_renderer.ahk

; ==============================================================================
; MODULE: Layered Window Renderer Tests
; DESCRIPTION:
; The graphics port: the style of the windows it creates, the bitmap it hands
; to a painter and uploads, and the order in which every GDI object is given
; back, now or at the next frame when Windows refuses. The upload runs on a
; recorded native boundary; the window calls run on real windows.
; ==============================================================================

#Requires AutoHotkey v2.0

; A native boundary that records its calls; FailAt names the one that refuses.
class _LWR_Native {
	__New(FailAt := "", W := 20, H := 10) {
		this.FailAt := FailAt, this.W := W, this.H := H
		this.Events := [], this.Header := "", this.Upload := ""
	}
	Do(Name, Value) {
		this.Events.Push(Name)
		return InStr("," . this.FailAt . ",", "," . Name . ",") ? 0 : Value
	}
	Text() => ArrayJoin(this.Events, " ")
	GetClientRect(Handle, Rect) {
		NumPut("Int", this.W, "Int", this.H, Rect, 8)
		return this.Do("client", true)
	}
	GetScreenDC() => this.Do("screen", 11)
	CreateMemoryDC(ScreenDC) => this.Do("memory:" . ScreenDC, 12)
	CreateBitmap(ScreenDC, Info, &Pixels) {
		this.Header := NumGet(Info, 0, "UInt") . "," . NumGet(Info, 4, "Int") . "," . NumGet(Info, 8, "Int") . ","
			. NumGet(Info, 12, "UShort") . "," . NumGet(Info, 14, "UShort") . "," . NumGet(Info, 16, "UInt")
		return this.Do("bitmap:" . ScreenDC, 13)
	}
	SelectObject(MemoryDC, ObjectHandle) => this.Do("select:" . MemoryDC . ":" . ObjectHandle, ObjectHandle == 13 ? 14 : 13)
	GetWindowRect(Handle, Rect) {
		NumPut("Int", 300, "Int", 400, Rect, 0)
		return this.Do("window", true)
	}
	UpdateLayeredWindow(Handle, Dest, Size, MemoryDC, Source, Blend) {
		this.Upload := Handle . "|" . NumGet(Dest, 0, "Int") . "," . NumGet(Dest, 4, "Int") . "|" . NumGet(Size, 0, "Int")
			. "," . NumGet(Size, 4, "Int") . "|" . MemoryDC . "|" . NumGet(Source, 0, "Int") . "," . NumGet(Source, 4, "Int")
			. "|" . NumGet(Blend, 0, "UChar") . "," . NumGet(Blend, 1, "UChar") . "," . NumGet(Blend, 2, "UChar") . ","
			. NumGet(Blend, 3, "UChar")
		return this.Do("upload", true)
	}
	DeleteObject(ObjectHandle) => this.Do("delete:" . ObjectHandle, true)
	DeleteMemoryDC(MemoryDC) => this.Do("deletedc:" . MemoryDC, true)
	ReleaseScreenDC(ScreenDC) => this.Do("release:" . ScreenDC, true)
}

; Runs Body without any earlier cleanup debt, then restores it.
_LWR_NoDebt(Body) {
	global _GRBitmapCleanupDebt
	Saved := _GRBitmapCleanupDebt
	_GRBitmapCleanupDebt := []
	try Body()
	finally _GRBitmapCleanupDebt := Saved
}

_LWR_OneFrame() {
	Native := _LWR_Native()
	Painted := []
	AssertTrue(_GRDrawBitmapRun(77, (Dc, W, H) => (Painted.Push(Dc, W, H), Native.Events.Push("paint")), Native) == true)
	AssertEqual("12,20,10", ArrayJoin(Painted, ","), "the painter gets the memory context and the client size")
	AssertEqual("40,20,-10,1,32,0", Native.Header, "one top-down 32-bit uncompressed plane")
	AssertEqual("77|300,400|20,10|12|0,0|0,0,255,1", Native.Upload, "uploaded in place with per-pixel alpha")
	AssertEqual("client screen memory:11 bitmap:11 select:12:13 paint window upload select:12:14 delete:13 deletedc:12 release:11",
		Native.Text(), "everything acquired is given back in reverse")
	AssertEqual(0, _GRBitmapCleanupDebt.Length)
}
Test("layered window: one frame is painted, uploaded and released (layered-window-renderer)", (*) => _LWR_NoDebt(_LWR_OneFrame))

_LWR_EachRefusal() {
	Back := " select:12:14 delete:13 deletedc:12 release:11"
	Start := "client screen memory:11 bitmap:11 select:12:13"
	for FailAt, Expected in Map(
		"client", "client",
		"screen", "client screen",
		"memory:11", "client screen memory:11 release:11",
		"bitmap:11", "client screen memory:11 bitmap:11 deletedc:12 release:11",
		"select:12:13", Start . " delete:13 deletedc:12 release:11",
		"window", Start . " window" . Back,
		"upload", Start . " window upload" . Back
	) {
		Native := _LWR_Native(FailAt)
		AssertFalse(_GRDrawBitmapRun(77, (*) => 0, Native), "a refused step is no frame: " . FailAt)
		AssertEqual(Expected, Native.Text(), "after a refusal of " . FailAt)
		AssertEqual(0, _GRBitmapCleanupDebt.Length)
	}
	for Size in [[0, 10], [20, 0], [-1, 10], [20, -1]] {
		Native := _LWR_Native("", Size[1], Size[2])
		AssertFalse(_GRDrawBitmapRun(77, (*) => 0, Native))
		AssertEqual("client", Native.Text(), "an empty window allocates nothing")
	}
	Native := _LWR_Native("", 1, 1)
	AssertTrue(_GRDrawBitmapRun(77, (*) => 0, Native), "one pixel is a frame")
	Native := _LWR_Native()
	AssertFalse(_GRDrawBitmapRun(0, (*) => 0, Native), "no window")
	AssertFalse(_GRDrawBitmapRun(77, "not callable", Native), "no painter")
	AssertEqual("", Native.Text())
}
Test("layered window: a refused step releases what came before it (layered-window-renderer)", (*) => _LWR_NoDebt(_LWR_EachRefusal))

_LWR_PainterFailure() {
	Native := _LWR_Native()
	Told := ""
	Fail(*) {
		throw Error("the painter broke")
	}
	try _GRDrawBitmapRun(77, Fail, Native)
	catch as Err
		Told := Err.Message
	AssertEqual("the painter broke", Told, "the painter's own error is the one told")
	AssertEqual("client screen memory:11 bitmap:11 select:12:13 select:12:14 delete:13 deletedc:12 release:11",
		Native.Text(), "a half-painted bitmap is never uploaded")
}
Test("layered window: a failed painter uploads nothing (layered-window-renderer)", (*) => _LWR_NoDebt(_LWR_PainterFailure))

_LWR_DebtIsPaidFirst() {
	for FailAt, Kept in Map("select:12:14", "14,13,12,11", "delete:13", "0,13,12,11", "deletedc:12", "0,0,12,11",
			"release:11", "0,0,0,11") {
		Native := _LWR_Native(FailAt)
		AssertFalse(_GRDrawBitmapRun(77, (*) => 0, Native), "an unreleased frame is refused: " . FailAt)
		AssertEqual(1, _GRBitmapCleanupDebt.Length)
		Debt := _GRBitmapCleanupDebt[1]
		AssertEqual(Kept, Debt["old_bitmap"] . "," . Debt["bitmap"] . "," . Debt["memory_dc"] . "," . Debt["screen_dc"],
			"what depends on the refused step stays owned")
		Native.Events := []
		AssertFalse(_GRDrawBitmapRun(77, (*) => 0, Native))
		AssertEqual(FailAt, Native.Text(), "no new frame while the debt is refused")
		AssertEqual(1, _GRBitmapCleanupDebt.Length, "the debt is kept once")
		Native.FailAt := "", Native.Events := []
		AssertTrue(_GRDrawBitmapRun(77, (*) => 0, Native), "a paid debt lets the next frame through")
		AssertEqual(FailAt, Native.Events[1], "the debt is paid first")
		AssertEqual(0, _GRBitmapCleanupDebt.Length)
	}
}
Test("layered window: a refused release blocks the next frame until it is done (layered-window-renderer)",
	(*) => _LWR_NoDebt(_LWR_DebtIsPaidFirst))

_LWR_ReleaseReceipts() {
	Native := _LWR_Native()
	AssertTrue(_GRBitmapRelease(0, Native), "nothing owned, nothing to do")
	AssertTrue(_GRBitmapRelease(_GRBitmapNewReceipt(), Native))
	AssertEqual("", Native.Text())
	Receipt := _GRBitmapNewReceipt()
	Receipt["bitmap"] := 13
	Throwing := { DeleteObject: (*) => Map()["missing"] }
	AssertFalse(_GRBitmapRelease(Receipt, Throwing), "a native failure is a refusal, not an error")
	AssertEqual(13, Receipt["bitmap"], "and keeps the resource")
	AssertTrue(_GRBitmapSelectSucceeded(14))
	AssertFalse(_GRBitmapSelectSucceeded(0))
	AssertFalse(_GRBitmapSelectSucceeded(-1), "HGDI_ERROR is a refusal")
}
Test("layered window: a release keeps what Windows refused (layered-window-renderer)", (*) => _LWR_NoDebt(_LWR_ReleaseReceipts))

_LWR_WindowStyles() {
	for Row in [
		[Map("x", 30, "y", 40, "w", 50, "h", 60), 0x800A8, "30,40,50,60"],
		[Map("clickThrough", false, "alwaysOnTop", false), 0x80080, "0,0,64,64"],
		[Map("clickThrough", true, "alwaysOnTop", false), 0x800A0, "0,0,64,64"],
		[Map("clickThrough", false, "alwaysOnTop", true), 0x80088, "0,0,64,64"]
	] {
		Hwnd := GR_CreateWindow(Row[1])
		try {
			AssertTrue(Hwnd != 0, "a window is created")
			AssertEqual(Row[2], DllCall("GetWindowLongW", "Ptr", Hwnd, "Int", -20, "UInt") & 0x800A8, "its extended style")
			AssertEqual(0x80000000, DllCall("GetWindowLongW", "Ptr", Hwnd, "Int", -16, "UInt") & 0x90C00000,
				"a hidden borderless popup")
			Rect := Buffer(16, 0)
			DllCall("GetWindowRect", "Ptr", Hwnd, "Ptr", Rect)
			X := NumGet(Rect, 0, "Int"), Y := NumGet(Rect, 4, "Int")
			AssertEqual(Row[3], X . "," . Y . "," . (NumGet(Rect, 8, "Int") - X) . "," . (NumGet(Rect, 12, "Int") - Y))
		} finally GR_DestroyWindow(Hwnd)
		AssertFalse(DllCall("IsWindow", "Ptr", Hwnd, "Int"), "destroying gives the window back")
	}
}
Test("layered window: its style follows the caller's options (layered-window-renderer)", _LWR_WindowStyles)

_LWR_ShowAndHide() {
	Hwnd := GR_CreateWindow(Map("x", -4000, "y", -4000, "w", 5, "h", 5))
	try {
		Visible := () => DllCall("IsWindowVisible", "Ptr", Hwnd, "Int") != 0
		AssertFalse(Visible(), "a new window waits for its first frame")
		AssertTrue(GR_DrawBitmap(Hwnd, (*) => 0) == true, "a real frame is uploaded")
		GR_Show(Hwnd)
		AssertTrue(Visible())
		AssertFalse(DllCall("GetForegroundWindow", "Ptr") == Hwnd, "showing never takes the keyboard")
		GR_Hide(Hwnd)
		AssertFalse(Visible())
		GR_Show(0), GR_Hide(0), GR_DestroyWindow(0)
		AssertTrue(DllCall("IsWindow", "Ptr", Hwnd, "Int") != 0, "no window named, none touched")
		AssertFalse(GR_DrawBitmap(0, (*) => 0))
	} finally GR_DestroyWindow(Hwnd)
}
Test("layered window: it is shown without focus and hidden without loss (layered-window-renderer)", _LWR_ShowAndHide)
