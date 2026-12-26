; tests/unit/core/ui/windows/test_spotlight_drawn_pixels.ahk

; ==============================================================================
; MODULE: Spotlight Drawn Pixel Tests
; DESCRIPTION:
; The mouse highlight drawn by the real GDI+ into a bitmap in memory: the disc
; and the cross have their translucent fill, their brighter stroke and clear
; surroundings. Nothing is shown on screen.
; ==============================================================================

#Requires AutoHotkey v2.0

; Draws with Paint(Graphics, W, H) into a cleared 144 x 144 bitmap and hands
; Check a function answering the 0xAARRGGBB of one of its pixels.
_SDPX_Drawn(Paint, Check) {
	static SIZE := 144
	Receipt := _SpotlightSessionNewReceipt()
	Screen := _GRBitmapNative.GetScreenDC()
	Memory := _GRBitmapNative.CreateMemoryDC(Screen)
	Info := Buffer(40, 0)
	NumPut("UInt", 40, "Int", SIZE, "Int", -SIZE, "UShort", 1, "UShort", 32, Info)
	Pixels := 0
	Bitmap := _GRBitmapNative.CreateBitmap(Screen, Info, &Pixels)
	Former := _GRBitmapNative.SelectObject(Memory, Bitmap)
	try {
		_SpotlightSessionAcquireGdi(Receipt)
		AssertTrue(Receipt["module"] != 0 && Receipt["token"] != 0, "GDI+ is started")
		_SpotlightDrawWithGdiPlus(Paint, Memory, SIZE, SIZE)
		DllCall("Gdi32\GdiFlush")
		Check((X, Y) => NumGet(Pixels, (Y * SIZE + X) * 4, "UInt"))
	} finally {
		AssertTrue(_SpotlightSessionRelease(Receipt), "GDI+ and its library are given back")
		_GRBitmapNative.SelectObject(Memory, Former)
		AssertTrue(_GRBitmapNative.DeleteObject(Bitmap))
		AssertTrue(_GRBitmapNative.DeleteMemoryDC(Memory))
		AssertTrue(_GRBitmapNative.ReleaseScreenDC(Screen))
	}
}

; Checks a pixel's opacity and premultiplied colour, two levels of rounding aside.
_SDPX_Is(Pixel, Alpha, Red, Green, Blue, What) {
	Actual := [Pixel >> 24, (Pixel >> 16) & 0xFF, (Pixel >> 8) & 0xFF, Pixel & 0xFF]
	for Index, Expected in [Alpha, Red, Green, Blue]
		AssertTrue(Abs(Actual[Index] - Expected) <= 2, What . ": " . ArrayJoin(Actual, ","))
}

_SDPX_Disc() {
	_SDPX_Drawn((Graphics, W, H) => _SpotlightDrawCircleResources(Graphics, 12, 60, 6, 0x66FFDA00, 0xE6FFDA00), _SDPX_CheckDisc)
}
_SDPX_CheckDisc(At) {
	for Point in [[72, 72], [72, 22], [22, 72], [121, 72], [72, 121]]
		_SDPX_Is(At(Point[1], Point[2]), 102, 102, 87, 0, "the yellow fill lets the screen through")
	for Point in [[72, 15], [15, 72], [128, 72], [72, 128]]
		_SDPX_Is(At(Point[1], Point[2]), 240, 240, 206, 0, "the ring stands out")
	for Point in [[2, 2], [16, 16], [72, 9], [9, 72], [134, 72], [72, 134]]
		AssertEqual(0, At(Point[1], Point[2]), "nothing is drawn around the disc")
}
Test("spotlight pixels: a translucent disc in a brighter ring (spotlight-drawn-pixels)", _SDPX_Disc)

_SDPX_Cross() {
	_SDPX_Drawn((Graphics, W, H) => _SpotlightDrawCrossResources(Graphics, 12, 60, 14, 6, 0x66E61A0D, 0xE6E61A0D), _SDPX_CheckCross)
}
_SDPX_CheckCross(At) {
	for Point in [[30, 72], [110, 72], [72, 30], [72, 110]]
		_SDPX_Is(At(Point[1], Point[2]), 102, 92, 10, 5, "the red fill of each arm")
	_SDPX_Is(At(72, 72), 163, 147, 16, 8, "the arms add up where they cross")
	for Point in [[14, 72], [128, 72], [72, 14], [72, 128], [30, 68], [30, 76], [68, 30], [76, 30]]
		_SDPX_Is(At(Point[1], Point[2]), 240, 216, 24, 12, "the outline of each arm")
	for Point in [[60, 60], [84, 84], [30, 62], [62, 30], [30, 81], [81, 30], [10, 72], [133, 72], [72, 10], [72, 133]]
		AssertEqual(0, At(Point[1], Point[2]), "nothing is drawn between or past the arms")
}
Test("spotlight pixels: a red cross of two outlined arms (spotlight-drawn-pixels)", _SDPX_Cross)
