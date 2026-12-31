; tests/unit/shortcuts/engine/test_auto_click_bounds_units.ahk

; ==============================================================================
; MODULE: Auto-Click Limits and Memory (Windows)
; DESCRIPTION:
; What shortcuts/engine/auto_click_matcher.ahk answers at the edges: the memory a
; resized image and the summed tables hold, the last value of the display-scale
; tolerance, a registry entry that is no scale, a window of the smallest
; variance, a template reduced to a quarter and the refusals of the import check
; and of the click point.
;
; ROOT CAUSE ENCODED:
; Each of these edges decides whether a button is found or an input is refused by
; name; a resized capture that keeps spare room is kept that way for every phase
; of the coarse search.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Memory =======
; =========================
; =========================

; An array holding room for exactly what it contains.
_TACB_AssertTight(Values, Length, What) {
	AssertEqual(Length, Values.Length, What . " length")
	AssertEqual(Length, Values.Capacity, What . " has no spare room")
}

_TACB_Plain(Width, Height) {
	Pixels := []
	Loop Width * Height
		Pixels.Push(Mod(A_Index * 37, 251))
	return { Width: Width, Height: Height, Pixels: Pixels }
}

_TACB_ResizedMemory() {
	_TACB_AssertTight(AutoClickHalve(_TACB_Plain(10, 10)).Pixels, 25, "a halved image")
	_TACB_AssertTight(AutoClickResizeRational(_TACB_Plain(4, 4), 5, 4).Pixels, 25, "a resized image")
}
Test("auto-click limits: a resized image holds room for its pixels only", _TACB_ResizedMemory)

_TACB_TableMemory() {
	_AutoClickIntegrals(_TACB_Plain(4, 4), &Sum, &Sq)
	_TACB_AssertTight(Sum, 25, "the sums")
	_TACB_AssertTight(Sq, 25, "the sums of squares")
}
Test("auto-click limits: the summed tables hold room for one zero row and column more", _TACB_TableMemory)





; =========================
; =========================
; ======= 2/ Scales =======
; =========================
; =========================

_TACB_Tolerance() {
	; A millionth of a percent on either side of a whole percent.
	for Whole in [1, 100, 250] {
		for Side in [1, -1] {
			AssertEqual(Whole, _AutoClickPercent(Whole / 100 + Side * 0.9e-8), Whole . " %, within it, side " . Side)
			AssertEqual("", _AutoClickPercent(Whole / 100 + Side * 1.1e-8), Whole . " %, beyond it, side " . Side)
		}
	}
	AssertEqual("", _AutoClickPercent(1.0e-8), "within it of no percent at all")
}
Test("auto-click limits: a display scale within a millionth of a whole percent is that percent", _TACB_Tolerance)

_TACB_NoScaleInRegistry() {
	Known := [1, 1.004, 2]
	AssertEqual("", AutoClickRatio(1.004, 1, Known), "an unknown capture scale")
	AssertEqual("", AutoClickRatio(1, 1.004, Known), "an unknown display scale")
}
Test("auto-click limits: a registry entry that is no scale makes no scale known", _TACB_NoScaleInRegistry)

; Its 4x4 quarters average 0.25, 100, 200 and 50: one box over a quarter gives 0
; for the first, two successive halvings would give 1.
_TACB_QuarterTemplate() {
	return AutoClickFromRows([
		[1, 1, 1, 1, 100, 100, 100, 100], [0, 0, 0, 0, 100, 100, 100, 100],
		[0, 0, 0, 0, 100, 100, 100, 100], [0, 0, 0, 0, 100, 100, 100, 100],
		[200, 200, 200, 200, 50, 50, 50, 50], [200, 200, 200, 200, 50, 50, 50, 50],
		[200, 200, 200, 200, 50, 50, 50, 50], [200, 200, 200, 200, 50, 50, 50, 50]])
}

_TACB_Quarter() {
	Image := AutoClickFromRows([[9, 9, 9, 9], [9, 0, 100, 9], [9, 200, 50, 9], [9, 9, 9, 9]])
	Options := Map("threshold", 1, "scales", [1], "coarse_min_px", 6, "coarse_margin", 0.15,
		"coarse_candidates", 8, "display_scales", [1, 4], "capture_scale", 4, "display_scale", 1)
	Match := AutoClickFind(Image, _TACB_QuarterTemplate(), Options)
	AssertTrue(IsObject(Match), "the quarter of the template is on screen")
	AssertEqual("1.1.2.2", Match.X . "." . Match.Y . "." . Match.Width . "." . Match.Height)
}
Test("auto-click limits: a quarter capture scale averages each block of sixteen once", _TACB_Quarter)





; ==========================================
; ==========================================
; ======= 3/ Scores and refusals ===========
; ==========================================
; ==========================================

_TACB_SmallestVariance() {
	; Two pixels one gray apart are the smallest window that is not flat.
	Image := AutoClickFromRows([[5, 6]])
	_AutoClickIntegrals(Image, &Sum, &Sq)
	Prepared := _AutoClickPrepare(AutoClickFromRows([[0, 10]]))
	AssertTrue(_AutoClickScoreAt(Image, Sum, Sq, 3, Prepared, 0, 0) = 1, "it rises like the template")
}
Test("auto-click limits: a window one gray from flat still correlates", _TACB_SmallestVariance)

_TACB_ImportRefusals() {
	for Refusal in [["text", "The template must be an image object."],
		[{ Width: 2, Height: 2, Pixels: [1, 2] }, "The template needs width * height pixels."]] {
		Message := ""
		try AutoClickCheckTemplate(Refusal[1])
		catch as Err
			Message := Err.Message
		AssertEqual(Refusal[2], Message, "refusal " . A_Index)
	}
}
Test("auto-click limits: the import check refuses what is no image", _TACB_ImportRefusals)

_TACB_ZeroCaptureScale() {
	Message := ""
	try AutoClickClickPoint(0, 0, 0, { X: 0, Y: 0, Width: 2, Height: 2 }, &X, &Y)
	catch as Err
		Message := Err.Message
	AssertEqual("The capture scale is a positive number.", Message)
}
Test("auto-click limits: a capture scale of zero is refused by name", _TACB_ZeroCaptureScale)
