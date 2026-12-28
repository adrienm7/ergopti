; tests/unit/core/ui/windows/steps/test_new_frame_pixels.ahk

; ==============================================================================
; MODULE: Pixels Of A New Frame
; DESCRIPTION:
; Windows is asked for the bitmap of a frame with no address of pixels yet: a
; request that fails cannot be taken for one that gave some. Runs on the recorded
; Windows calls of the layered window tests.
; ==============================================================================

#Requires AutoHotkey v2.0

class _NFP_Native extends _LWR_Native {
	CreateBitmap(ScreenDC, Info, &Pixels) {
		this.Address := Pixels
		return super.CreateBitmap(ScreenDC, Info, &Pixels)
	}
}

_NFP_NoAddressYet() {
	Native := _NFP_Native()
	AssertTrue(_GRDrawBitmapRun(77, (*) => 0, Native))
	AssertEqual(0, Native.Address, "no pixels before Windows gives them")
}
Test("layered window: a new frame has no pixels yet (new-frame-pixels)", (*) => _LWR_NoDebt(_NFP_NoAddressYet))
