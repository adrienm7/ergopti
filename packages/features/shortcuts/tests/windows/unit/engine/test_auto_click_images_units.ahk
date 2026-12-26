; tests/unit/shortcuts/engine/test_auto_click_images_units.ahk

; ==============================================================================
; MODULE: Auto-Click Images (Windows), function by function
; DESCRIPTION:
; What shortcuts/engine/auto_click_matcher.ahk answers about images and scales:
; the gray of a pixel, the images it refuses and why, the halved, doubled and
; resized pixels, and which factor between two display scales it accepts.
;
; ROOT CAUSE ENCODED:
; A button is found by the correlation of its resized pixels: one wrong weight,
; rounding or refusal finds another button, or clicks where macOS and Linux do
; not.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================
; ===================================
; ======= 1/ Helpers ================
; ===================================
; ===================================

; The message of the error a call raises, with its class; "" when it raises none.
_TACI_Error(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_TACI_Join(Values) {
	Out := ""
	for Index, Value in Values
		Out .= (Index = 1 ? "" : ",") . Value
	return Out
}

_TACI_AssertImage(Image, Width, Height, Pixels, What) {
	AssertEqual(Width, Image.Width, What . " width")
	AssertEqual(Height, Image.Height, What . " height")
	AssertEqual(Pixels, _TACI_Join(Image.Pixels), What . " pixels")
}




; ===================================
; ===================================
; ======= 2/ Gray and images ========
; ===================================
; ===================================

_TACI_Gray() {
	AssertEqual(0, AutoClickGray(0, 0, 0))
	AssertEqual(255, AutoClickGray(255, 255, 255))
	; 299 + 1174 + 1026 + 500 = 2999: one more on any weight gives 3.
	AssertEqual(2, AutoClickGray(1, 2, 9), "just under the next gray")
	; 299 + 587 + 28614 + 500 = 30000: one less on any weight gives 29.
	AssertEqual(30, AutoClickGray(1, 1, 251), "exactly a gray")
}
Test("auto-click images: the gray of a pixel is the rounded BT.601 luminance", _TACI_Gray)

_TACI_Refusals() {
	Good := Map("Width", 2, "Height", 1, "Pixels", [1, 2])
	for Refusal in [["text", "TypeError: The capture must be an image object."],
		[{ Height: 1, Pixels: [1] }, "TypeError: The capture must be an image object."],
		[{ Width: 1, Pixels: [1] }, "TypeError: The capture must be an image object."],
		[{ Width: 1, Height: 1 }, "TypeError: The capture must be an image object."],
		[{ Width: 1.5, Height: 1, Pixels: [1] }, "ValueError: The capture needs a positive integer width and height."],
		[{ Width: 0, Height: 1, Pixels: [] }, "ValueError: The capture needs a positive integer width and height."],
		[{ Width: 1, Height: 1.5, Pixels: [1] }, "ValueError: The capture needs a positive integer width and height."],
		[{ Width: 1, Height: 0, Pixels: [] }, "ValueError: The capture needs a positive integer width and height."],
		[{ Width: 1, Height: 1, Pixels: "1" }, "ValueError: The capture needs width * height pixels."],
		[{ Width: 2, Height: 2, Pixels: [1, 2, 3] }, "ValueError: The capture needs width * height pixels."],
		[{ Width: 2, Height: 2, Pixels: [1, 2, 3, 4, 5] }, "ValueError: The capture needs width * height pixels."]]
		AssertEqual(Refusal[2], _TACI_Error(_AutoClickCheckImage.Bind(Refusal[1], "The capture")), "refusal " . A_Index)
	AssertEqual("", _TACI_Error(() => _AutoClickCheckImage({ Width: 1, Height: 1, Pixels: [7] }, "The capture")),
		"a one pixel image is an image")
	AssertEqual("", _TACI_Error(() => _AutoClickCheckImage({ Width: 2, Height: 3, Pixels: [1, 2, 3, 4, 5, 6] }, "x")))
}
Test("auto-click images: an image without whole positive sides and its pixels is refused", _TACI_Refusals)

_TACI_FromRows() {
	_TACI_AssertImage(AutoClickFromRows([[1, 2, 3], [4, 5, 6]]), 3, 2, "1,2,3,4,5,6", "rows")
	_TACI_AssertImage(AutoClickFromRows([[9]]), 1, 1, "9", "one row")
	AssertEqual("ValueError: An image needs at least one row.", _TACI_Error(() => AutoClickFromRows([])))
	AssertEqual("ValueError: An image needs at least one row.", _TACI_Error(() => AutoClickFromRows("12")))
	AssertEqual("ValueError: Every row of an image has the same width.",
		_TACI_Error(() => AutoClickFromRows([[1, 2], [3]])))
}
Test("auto-click images: rows become one row-major image and uneven rows are refused", _TACI_FromRows)

_TACI_Halve() {
	Image := AutoClickFromRows([[0, 4, 8, 12], [16, 20, 24, 28], [32, 36, 40, 44], [48, 52, 56, 63]])
	_TACI_AssertImage(AutoClickHalve(Image), 2, 2, "10,18,42,51", "phase 0 0")
	_TACI_AssertImage(AutoClickHalve(Image, 1, 0), 1, 2, "14,46", "phase 1 0")
	_TACI_AssertImage(AutoClickHalve(Image, 0, 1), 2, 1, "26,34", "phase 0 1")
	_TACI_AssertImage(AutoClickHalve(Image, 1, 1), 1, 1, "30", "phase 1 1")
	_TACI_AssertImage(AutoClickHalve(AutoClickFromRows([[1, 1], [2, 2]])), 1, 1, "2", "6 quarters round up")
	_TACI_AssertImage(AutoClickHalve(AutoClickFromRows([[1, 1], [1, 2]])), 1, 1, "1", "5 quarters round down")
	for Small in [[[1], [2], [3], [4]], [[1, 2, 3, 4]]]
		AssertEqual("ValueError: An image this small cannot be halved.",
			_TACI_Error(AutoClickHalve.Bind(AutoClickFromRows(Small))), "a one pixel side")
	AssertEqual("ValueError: An image this small cannot be halved.",
		_TACI_Error(() => AutoClickHalve(AutoClickFromRows([[1, 2], [3, 4]]), 1, 0)), "the phase takes the column")
}
Test("auto-click images: halving averages each 2x2 box from its phase", _TACI_Halve)

_TACI_Double() {
	_TACI_AssertImage(AutoClickDouble(AutoClickFromRows([[1, 2], [3, 4]])), 4, 4,
		"1,1,2,2,1,1,2,2,3,3,4,4,3,3,4,4", "2x2")
	_TACI_AssertImage(AutoClickDouble(AutoClickFromRows([[5, 6, 7]])), 6, 2, "5,5,6,6,7,7,5,5,6,6,7,7", "3x1")
}
Test("auto-click images: doubling copies each pixel into a 2x2 block", _TACI_Double)

_TACI_Rational() {
	_TACI_AssertImage(AutoClickResizeRational(AutoClickFromRows([[0, 30, 60]]), 3, 2), 4, 1, "0,15,30,60", "3/2")
	_TACI_AssertImage(AutoClickResizeRational(AutoClickFromRows([[0, 0], [0, 1]]), 1, 2), 1, 1, "0", "1 quarter")
	_TACI_AssertImage(AutoClickResizeRational(AutoClickFromRows([[1, 1], [0, 0]]), 1, 2), 1, 1, "1", "2 quarters")
	_TACI_AssertImage(AutoClickResizeRational(AutoClickFromRows([[8]]), 2, 1), 2, 2, "8,8,8,8", "2/1")
	for Small in [[[1], [2]], [[1, 2]]]
		AssertEqual("ValueError: An image this small cannot be resized.",
			_TACI_Error(AutoClickResizeRational.Bind(AutoClickFromRows(Small), 1, 2)), "a side resizes to nothing")
}
Test("auto-click images: a rational resize is the rounded box mean of the enlarged pixels", _TACI_Rational)




; ===================================
; ===================================
; ======= 3/ Scales =================
; ===================================
; ===================================

_TACI_Percent() {
	AssertEqual(125, _AutoClickPercent(1.25))
	AssertEqual(100000, _AutoClickPercent(1000), "1000 is the last accepted factor")
	AssertEqual("", _AutoClickPercent(1000.01))
	AssertEqual("", _AutoClickPercent(0))
	AssertEqual("", _AutoClickPercent(-1))
	AssertEqual("", _AutoClickPercent("wide"))
	AssertEqual(1, _AutoClickPercent(0.01))
	AssertEqual(200, _AutoClickPercent(1.999999999), "rounded to the nearest percent")
	AssertEqual(100, _AutoClickPercent(1.000000005), "half a millionth of a percent off is that percent")
	AssertEqual("", _AutoClickPercent(1.00000002), "two millionths off is not a display scale")
	AssertEqual("", _AutoClickPercent(1.004))
}
Test("auto-click images: only a whole percent up to 1000 is a display scale", _TACI_Percent)

_TACI_Ratios() {
	Known := [1, 1.25, 1.5, 1.75, 2, 2.5, 3]
	AssertEqual(6, _AutoClickGcd(48, 18))
	AssertEqual(7, _AutoClickGcd(7, 0))
	AssertEqual(1, _AutoClickGcd(7, 5))
	Ratio := AutoClickRatio(2.5, 1.5, Known)
	AssertEqual(3, Ratio.P)
	AssertEqual(5, Ratio.Q)
	for Pair in [["x", 1], [1, "x"], [1.1, 1], [1, 1.1], [1.1, 1.1]]
		AssertEqual("", AutoClickRatio(Pair[1], Pair[2], Known), "unknown scale " . A_Index)
	Fraction := _AutoClickFractionOf(1.4, Known)
	AssertEqual(7, Fraction.P)
	AssertEqual(5, Fraction.Q)
	AssertEqual(7, _AutoClickFractionOf(1.4 + 1.0e-12, Known).P, "a rounding error is the same factor")
	AssertEqual("", _AutoClickFractionOf(1.4 + 1.0e-6, Known))
	AssertEqual("", _AutoClickFractionOf(1, Known), "a scale onto itself is no fraction")
	AssertEqual("", _AutoClickFractionOf(1.3, Known))
}
Test("auto-click images: the ratio of two known display scales is reduced, any other refused", _TACI_Ratios)

_TACI_PowersOfTwo() {
	for Factor in [1, 2, 4, 8, 0.5, 0.25]
		AssertTrue(_AutoClickIsPowerOfTwo(Factor), Factor . " is a power of two")
	for Factor in [3, 6, 0.75, 1.5, 0.3]
		AssertFalse(_AutoClickIsPowerOfTwo(Factor), Factor . " is no power of two")
}
Test("auto-click images: powers of two are told apart from other factors", _TACI_PowersOfTwo)

_TACI_Scale() {
	Image := AutoClickFromRows([[10, 20], [30, 40]])
	Message := "ValueError: A scale factor must be a positive number."
	for Bad in ["x", 0, -2]
		AssertEqual(Message, _TACI_Error(AutoClickScale.Bind(Image, Bad)), "factor " . Bad)
	AssertTrue(AutoClickScale(Image, 1) == Image, "factor 1 is the image itself")
	_TACI_AssertImage(AutoClickScale(Image, 2), 4, 4, "10,10,20,20,10,10,20,20,30,30,40,40,30,30,40,40", "x2")
	Four := AutoClickScale(Image, 4)
	AssertEqual(8, Four.Width)
	AssertEqual(8, Four.Height)
	AssertEqual(20, Four.Pixels[5])
	Big := AutoClickFromRows([[10, 10, 20, 20], [10, 10, 20, 20], [30, 30, 40, 40], [30, 30, 40, 40]])
	_TACI_AssertImage(AutoClickScale(Big, 0.5), 2, 2, "10,20,30,40", "half")
	_TACI_AssertImage(AutoClickScale(Big, 0.25), 1, 1, "25", "quarter")
	_TACI_AssertImage(AutoClickScale(AutoClickFromRows([[0, 30, 60, 90], [0, 30, 60, 90]]), 1.5), 6, 3,
		"0,15,30,60,75,90,0,15,30,60,75,90,0,15,30,60,75,90", "x1.5")
	Five := AutoClickScale(AutoClickFromRows([[0, 40, 80, 120], [0, 40, 80, 120], [0, 40, 80, 120],
		[0, 40, 80, 120]]), 1.25)
	AssertEqual(5, Five.Width)
	Refusal := "ValueError: A scale factor must be a power of two or a ratio of known display scales."
	AssertEqual(Refusal, _TACI_Error(() => AutoClickScale(Image, 3)))
	AssertEqual(Refusal, _TACI_Error(() => AutoClickScale(Image, 1.4)), "1.4 needs the display scales")
	Known := [1, 1.25, 1.75]
	AssertEqual(2, AutoClickScale(Image, 1.4, Known).Width, "7/5 of a 2 pixel side")
	AssertEqual(Refusal, _TACI_Error(() => AutoClickScale(Image, 0.9, Known)))
}
Test("auto-click images: a factor is applied as doubling, halving or a known fraction, else refused", _TACI_Scale)
