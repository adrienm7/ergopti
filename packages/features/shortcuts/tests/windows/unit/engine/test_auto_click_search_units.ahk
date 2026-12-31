; tests/unit/shortcuts/engine/test_auto_click_search_units.ahk

; ==============================================================================
; MODULE: Auto-Click Search (Windows), function by function
; DESCRIPTION:
; What AutoClickFind of shortcuts/engine/auto_click_matcher.ahk finds in a
; capture: the options it refuses, the scales it tries, which of two buttons it
; answers and why it answers none.
;
; ROOT CAUSE ENCODED:
; The auto-clicker clicks what this search answers: a match of the wrong scale,
; of the second-best position or below the tolerance clicks a button the user
; never captured.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Scenes =======
; =========================
; =========================

; A button of 4x4 pixels that no shifted or doubled copy of itself repeats.
_TACF_Button() {
	return AutoClickFromRows([[0, 90, 30, 60], [150, 10, 210, 40], [70, 250, 120, 20], [230, 50, 180, 100]])
}

_TACF_Blank(Width, Height) {
	Pixels := []
	Loop Width * Height
		Pixels.Push(200)
	return { Width: Width, Height: Height, Pixels: Pixels }
}

_TACF_Paste(Image, Patch, X, Y) {
	Py := 0
	while Py < Patch.Height {
		Px := 0
		while Px < Patch.Width {
			Image.Pixels[(Y + Py) * Image.Width + X + Px + 1] := Patch.Pixels[Py * Patch.Width + Px + 1]
			Px += 1
		}
		Py += 1
	}
	return Image
}

_TACF_Options(Changes := 0) {
	Options := Map("threshold", 0.9, "scales", [1], "coarse_min_px", 6, "coarse_margin", 0.15,
		"coarse_candidates", 8)
	if Changes is Map {
		for Key, Value in Changes
			Options[Key] := Value
	}
	return Options
}

; "x.y.width.height.percent" of a match, "" for none.
_TACF_Found(Match) {
	if !IsObject(Match)
		return Match
	return Match.X . "." . Match.Y . "." . Match.Width . "." . Match.Height . "." . Round(Match.Scale * 100)
}

_TACF_Find(Image, Template, Changes := 0) {
	return _TACF_Found(AutoClickFind(Image, Template, _TACF_Options(Changes)))
}

_TACF_Message(Image, Template, Changes) {
	try AutoClickFind(Image, Template, _TACF_Options(Changes))
	catch as Err
		return Err.Message
	return ""
}





; ==========================
; ==========================
; ======= 2/ Options =======
; ==========================
; ==========================

_TACF_Refusals() {
	Button := _TACF_Button(), Image := _TACF_Paste(_TACF_Blank(12, 10), Button, 5, 3)
	for Bad in [0, -1, 1.01, "high"]
		AssertEqual("The threshold is a number in ]0, 1].", _TACF_Message(Image, Button, Map("threshold", Bad)),
			"threshold " . Bad)
	for Bad in ["1", []] {
		AssertEqual("", _TACF_Message(Image, Button, Map("scales", Bad)), "scales " . A_Index . " raise nothing")
		AssertEqual("", AutoClickFind(Image, Button, _TACF_Options(Map("scales", Bad)), &Reason))
		AssertEqual("invalid_request", Reason, "scales " . A_Index . " are refused")
	}
	for Bad in [Map("coarse_min_px", 1), Map("coarse_margin", -0.1), Map("coarse_candidates", 0)]
		AssertEqual("The coarse search options are out of range.", _TACF_Message(Image, Button, Bad))
	AssertEqual("The capture must be an image object.", _TACF_Message("", Button, 0))
	AssertEqual("The template must be an image object.", _TACF_Message(Image, "", 0))
	; Each option at the edge of its range is accepted and finds the button.
	for Edge in [Map("threshold", 1), Map("coarse_min_px", 2), Map("coarse_margin", 0), Map("coarse_candidates", 1)]
		AssertEqual("5.3.4.4.100", _TACF_Find(Image, Button, Edge), "edge " . A_Index)
}
Test("auto-click search: an option out of its range is refused by name", _TACF_Refusals)





; =====================================
; =====================================
; ======= 3/ Scales and answers =======
; =====================================
; =====================================

_TACF_Answer() {
	Button := _TACF_Button()
	Image := _TACF_Paste(_TACF_Blank(12, 10), Button, 5, 3)
	Reason := "old"
	Match := AutoClickFind(Image, Button, _TACF_Options(), &Reason)
	AssertEqual("5.3.4.4.100", _TACF_Found(Match))
	AssertTrue(Abs(Match.Score - 1) < 1.0e-9, "an exact copy scores 1")
	AssertEqual("", Reason, "a found button has no reason")
	Reason := "old"
	AssertEqual("", AutoClickFind(_TACF_Blank(12, 10), Button, _TACF_Options(), &Reason), "nothing to find")
	AssertEqual("", Reason, "a button that is not there is not a uniform one")
}
Test("auto-click search: a match answers its place, size, score and scale", _TACF_Answer)

_TACF_Sizes() {
	Button := _TACF_Button()
	AssertEqual("0.0.4.4.100", _TACF_Find(_TACF_Paste(_TACF_Blank(4, 4), Button, 0, 0), Button), "the whole capture")
	AssertEqual("", _TACF_Find(_TACF_Blank(3, 10), Button), "wider than the capture")
	AssertEqual("", _TACF_Find(_TACF_Blank(10, 3), Button), "taller than the capture")
	Reason := "old"
	AutoClickFind(_TACF_Blank(3, 10), AutoClickFromRows([[7, 7, 7, 7]]), _TACF_Options(), &Reason)
	AssertEqual("", Reason, "a template that does not fit is not looked at")
}
Test("auto-click search: a template as large as the capture is searched, a larger one is not", _TACF_Sizes)

_TACF_Uniform() {
	Flat := AutoClickFromRows([[7, 7], [7, 7]])
	Reason := ""
	AssertEqual("", AutoClickFind(_TACF_Blank(8, 8), Flat, _TACF_Options(), &Reason))
	AssertEqual("template_uniform", Reason)
	; A checkerboard halves to one flat pixel, and still matches at its own size.
	Checker := AutoClickFromRows([[0, 100], [100, 0]])
	Reason := "old"
	Match := AutoClickFind(_TACF_Paste(_TACF_Blank(6, 6), Checker, 2, 2), Checker,
		_TACF_Options(Map("scales", [0.5, 1])), &Reason)
	AssertEqual("2.2.2.2.100", _TACF_Found(Match))
	AssertEqual("", Reason, "a match at another scale clears the flat one")
}
Test("auto-click search: only a template flat at every tried scale answers template_uniform", _TACF_Uniform)

; An exact copy of a 1 px dither was silently never found: halved, it is one gray.
_TACF_UnseenByTheCoarsePass() {
	Dither := { Width: 12, Height: 12, Pixels: [] }
	Loop 144
		Dither.Pixels.Push(Mod(((A_Index - 1) // 12) + Mod(A_Index - 1, 12), 2) = 0 ? 40 : 200)
	Reason := ""
	AssertEqual("", AutoClickFind(_TACF_Paste(_TACF_Blank(30, 20), Dither, 5, 3), Dither, _TACF_Options(), &Reason))
	AssertEqual("template_uniform", Reason, "no scale could be searched")
	Reason := "old"
	AssertEqual("", AutoClickFind(_TACF_Blank(30, 20), Dither, _TACF_Options(Map("scales", [1, 1.25])), &Reason))
	AssertEqual("", Reason, "a scale that could be searched gives no verdict on the template")
}
Test("auto-click search: a template the coarse pass cannot see is refused with its reason (auto-click-unseen)",
	_TACF_UnseenByTheCoarsePass)

_TACF_UnsupportedScale() {
	Button := _TACF_Button(), Image := _TACF_Paste(_TACF_Blank(12, 10), Button, 5, 3)
	AssertEqual("5.3.4.4.100", _TACF_Find(Image, Button, Map("scales", [1.3, 1])), "1.3 is skipped")
	Reason := "old"
	AssertEqual("", AutoClickFind(Image, Button, _TACF_Options(Map("scales", [1.3])), &Reason))
	AssertEqual("", Reason)
}
Test("auto-click search: a scale that cannot be applied is skipped", _TACF_UnsupportedScale)

; A capture holding the button at its size (left) and doubled (right).
_TACF_BothSizes(Noisy := 0) {
	Button := _TACF_Button()
	Image := _TACF_Paste(_TACF_Paste(_TACF_Blank(30, 12), Button, 2, 2), AutoClickDouble(Button), 16, 2)
	if Noisy {
		Index := (Noisy = 1) ? 2 * 30 + 2 + 1 : 2 * 30 + 16 + 1
		Image.Pixels[Index] := 30
	}
	return Image
}

_TACF_BestScale() {
	Button := _TACF_Button()
	for Scales in [[1, 2], [2, 1]] {
		AssertEqual("16.2.8.8.200", _TACF_Find(_TACF_BothSizes(1), Button, Map("scales", Scales)), "the doubled one is exact")
		AssertEqual("2.2.4.4.100", _TACF_Find(_TACF_BothSizes(2), Button, Map("scales", Scales)), "the small one is exact")
	}
	AssertEqual("2.2.4.4.100", _TACF_Find(_TACF_BothSizes(), Button, Map("scales", [1, 2])), "a tie keeps the first scale")
	AssertEqual("16.2.8.8.200", _TACF_Find(_TACF_BothSizes(), Button, Map("scales", [2, 1])))
}
Test("auto-click search: the best score of all scales wins, the first listed scale on a tie", _TACF_BestScale)

_TACF_CaptureScale() {
	Button := _TACF_Button()
	Known := [1, 1.25, 1.5, 1.75, 2, 2.5, 3]
	Recorded := Map("display_scales", Known, "capture_scale", 1, "display_scale", 2)
	AssertEqual("16.2.8.8.200", _TACF_Find(_TACF_BothSizes(), Button, Recorded), "only the exact ratio is tried")
	AssertEqual("", _TACF_Find(_TACF_Paste(_TACF_Blank(12, 10), Button, 5, 3), Button, Recorded),
		"the fixed scales are not tried beside it")
	AssertEqual("2.2.4.4.100", _TACF_Find(_TACF_BothSizes(), Button,
		Map("display_scales", Known, "capture_scale", 2, "display_scale", 2)), "the same scale keeps the template")
	; Without the registry, both scales, or a known ratio, the fixed scales are tried.
	for Partial in [Map("capture_scale", 1, "display_scale", 2),
		Map("display_scales", Known, "display_scale", 2), Map("display_scales", Known, "capture_scale", 1),
		Map("display_scales", Known, "capture_scale", 1.1, "display_scale", 2)]
		AssertEqual("2.2.4.4.100", _TACF_Find(_TACF_BothSizes(), Button, Partial), "fixed scales " . A_Index)
}
Test("auto-click search: a recorded capture scale is tried at the exact ratio only", _TACF_CaptureScale)
