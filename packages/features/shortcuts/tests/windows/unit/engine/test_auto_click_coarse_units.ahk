; tests/unit/shortcuts/engine/test_auto_click_coarse_units.ahk

; ==============================================================================
; MODULE: Auto-Click Coarse Search (Windows)
; DESCRIPTION:
; The coarse-to-fine search of shortcuts/engine/auto_click_matcher.ahk
; (AutoClickFindAtScale): how deep it halves, which coarse positions it
; refines, how far around them it looks and which of two equal matches it
; answers. The halved captures are given through the search's cache.
;
; ROOT CAUSE ENCODED:
; The coarse pass decides where the full-size pass looks at all: one dropped
; candidate or one pixel too few around it loses a button that is on screen.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Doubled quarters: it halves exactly to _TACK_Small.
_TACK_Big() {
	return AutoClickFromRows([[0, 0, 60, 60], [0, 0, 60, 60], [120, 120, 180, 180], [120, 120, 180, 180]])
}

_TACK_Small() {
	return AutoClickFromRows([[0, 60], [120, 180]])
}

; A flat capture with the button pasted at each given [x, y].
_TACK_Capture(Places*) {
	Pixels := []
	Loop 144
		Pixels.Push(200)
	Image := { Width: 12, Height: 12, Pixels: Pixels }
	Button := _TACK_Big()
	for Place in Places {
		Loop 4 {
			Py := A_Index - 1
			Loop 4
				Image.Pixels[(Place[2] + Py) * 12 + Place[1] + A_Index] := Button.Pixels[Py * 4 + A_Index]
		}
	}
	return Image
}

; A cache whose one halving of the capture is replaced by these, so that each
; coarse candidate is exactly at the variant's offset.
_TACK_Cache(Variants*) {
	Cache := { Variants: Map(), Sum: "", Sq: "" }
	if Variants.Length
		Cache.Variants["1:2:2"] := Variants
	return Cache
}

_TACK_Variant(Ox, Oy, Image := 0) {
	return { Image: Image ? Image : _TACK_Small(), Ox: Ox, Oy: Oy }
}

; "x.y" of the match, "" for none.
_TACK_Search(Capture, Cache, Changes := 0, Template := 0) {
	Options := Map("threshold", 0.9, "coarse_min_px", 2, "coarse_margin", 0.1, "coarse_candidates", 8)
	if Changes is Map {
		for Key, Value in Changes
			Options[Key] := Value
	}
	Prepared := _AutoClickPrepare(Template ? Template : _TACK_Big())
	Match := AutoClickFindAtScale(Capture, Prepared, Options["threshold"], Options, Cache)
	return IsObject(Match) ? Match.X . "." . Match.Y : Match
}

_TACK_Keys(Cache) {
	Out := ""
	for Key in Cache.Variants
		Out .= (Out = "" ? "" : " ") . Key
	return Out
}





; ========================
; ========================
; ======= 2/ Depth =======
; ========================
; ========================

_TACK_Depth() {
	Cache := _TACK_Cache()
	AssertEqual("5.5", _TACK_Search(_TACK_Capture([5, 5]), Cache))
	AssertEqual("1:2:2", _TACK_Keys(Cache), "halved once, down to 2 pixels")
	AssertEqual(4, Cache.Variants["1:2:2"].Length, "one halving per pixel phase")
	Flat := _TACK_Cache()
	AssertEqual("5.5", _TACK_Search(_TACK_Capture([5, 5]), Flat, Map("coarse_min_px", 3)))
	AssertEqual("", _TACK_Keys(Flat), "too small to halve: the whole capture is searched")
	Big := AutoClickDouble(_TACK_Big())
	Deep := _TACK_Cache()
	Pixels := []
	Loop 400
		Pixels.Push(200)
	Capture := { Width: 20, Height: 20, Pixels: Pixels }
	_TACK_Search(Capture, Deep, 0, Big)
	AssertEqual("2:2:2", _TACK_Keys(Deep), "an 8 pixel template is halved twice")
	Wide := _TACK_Cache()
	_TACK_Search(Capture, Wide, 0, AutoClickFromRows([[0, 0, 60, 60, 0, 0, 60, 60], [0, 0, 60, 60, 0, 0, 60, 60],
		[120, 120, 180, 180, 120, 120, 180, 180], [120, 120, 180, 180, 120, 120, 180, 180]]))
	AssertEqual("1:4:2", _TACK_Keys(Wide), "the shorter side sets the depth")
}
Test("auto-click coarse search: the template is halved while its short side allows it", _TACK_Depth)

_TACK_FlatWhenHalved() {
	Fine := AutoClickFromRows([[0, 100, 0, 100], [100, 0, 100, 0], [0, 100, 0, 100], [100, 0, 100, 0]])
	Cache := _TACK_Cache()
	AssertEqual("", _TACK_Search(_TACK_Capture([5, 5]), Cache, 0, Fine))
	AssertFalse(IsObject(Cache.Sum), "nothing is searched for a template flat when halved")
	AssertEqual("", _TACK_Keys(Cache))
}
Test("auto-click coarse search: a template flat once halved matches nothing", _TACK_FlatWhenHalved)





; =============================
; =============================
; ======= 3/ Refinement =======
; =============================
; =============================

_TACK_Around() {
	Capture := _TACK_Capture([5, 5])
	for Offset in [[5, 5], [4, 4], [6, 6], [4, 6], [6, 4]]
		AssertEqual("5.5", _TACK_Search(Capture, _TACK_Cache(_TACK_Variant(Offset[1], Offset[2]))),
			"one pixel around " . Offset[1] . "." . Offset[2])
	for Offset in [[3, 5], [7, 5], [5, 3], [5, 7]]
		AssertEqual("", _TACK_Search(Capture, _TACK_Cache(_TACK_Variant(Offset[1], Offset[2]))),
			"two pixels away " . Offset[1] . "." . Offset[2])
	; At the corners the neighborhood is cut to the capture.
	AssertEqual("0.0", _TACK_Search(_TACK_Capture([0, 0]), _TACK_Cache(_TACK_Variant(0, 0))))
	AssertEqual("8.8", _TACK_Search(_TACK_Capture([8, 8]), _TACK_Cache(_TACK_Variant(8, 8))))
	AssertEqual("", _TACK_Search(Capture, _TACK_Cache(_TACK_Variant(20, 20))), "nothing outside the capture")
}
Test("auto-click coarse search: each candidate is refined one pixel around it, inside the capture", _TACK_Around)

_TACK_Margin() {
	; Its correlation with the halved template is 0.8.
	Near := AutoClickFromRows([[0, 60], [180, 120]])
	Capture := _TACK_Capture([5, 5])
	AssertEqual("5.5", _TACK_Search(Capture, _TACK_Cache(_TACK_Variant(5, 5, Near))), "at threshold minus margin")
	AssertEqual("", _TACK_Search(Capture, _TACK_Cache(_TACK_Variant(5, 5, Near)), Map("coarse_margin", 0.09)))
	; The exact candidate points nowhere, the weaker one at the button.
	Two := () => _TACK_Cache(_TACK_Variant(0, 0), _TACK_Variant(5, 5, Near))
	AssertEqual("", _TACK_Search(Capture, Two(), Map("coarse_candidates", 1)), "only the best is refined")
	AssertEqual("5.5", _TACK_Search(Capture, Two(), Map("coarse_candidates", 2)))
}
Test("auto-click coarse search: the best candidates within the margin are refined", _TACK_Margin)

_TACK_Threshold() {
	Capture := _TACK_Capture([5, 5])
	AssertEqual("5.5", _TACK_Search(Capture, _TACK_Cache(), Map("threshold", 1)), "an exact copy reaches 1")
	Capture.Pixels[5 * 12 + 5 + 1] := 40
	AssertEqual("", _TACK_Search(Capture, _TACK_Cache(), Map("threshold", 1)))
}
Test("auto-click coarse search: a match at the threshold counts, one below does not", _TACK_Threshold)

_TACK_Ties() {
	Near := AutoClickFromRows([[0, 60], [180, 120]])
	; The later of two equal copies has the better coarse score: reading order still wins.
	for Pair in [[[1, 1], [6, 6]], [[1, 6], [7, 6]], [[7, 1], [1, 6]]] {
		First := Pair[1], Later := Pair[2]
		Expected := First[1] . "." . First[2]
		Cache := _TACK_Cache(_TACK_Variant(Later[1], Later[2]), _TACK_Variant(First[1], First[2], Near))
		AssertEqual(Expected, _TACK_Search(_TACK_Capture(First, Later), Cache), "refined second " . A_Index)
		Cache := _TACK_Cache(_TACK_Variant(First[1], First[2]), _TACK_Variant(Later[1], Later[2], Near))
		AssertEqual(Expected, _TACK_Search(_TACK_Capture(First, Later), Cache), "refined first " . A_Index)
	}
	; Searching the whole capture keeps the first in reading order.
	AssertEqual("7.1", _TACK_Search(_TACK_Capture([7, 1], [1, 6]), _TACK_Cache(), Map("coarse_min_px", 3)))
}
Test("auto-click coarse search: of two equal matches the first in reading order wins", _TACK_Ties)

_TACK_SumsKept() {
	Capture := _TACK_Capture([5, 5])
	Cache := _TACK_Cache(_TACK_Variant(5, 5))
	AssertEqual("5.5", _TACK_Search(Capture, Cache))
	AssertEqual(169, Cache.Sum.Length, "the capture's sums are kept for the next scale")
	Loop 169
		Cache.Sum[A_Index] := 0, Cache.Sq[A_Index] := 0
	AssertEqual("", _TACK_Search(Capture, Cache), "the kept sums are used, not computed again")
}
Test("auto-click coarse search: the sums of a capture are computed once", _TACK_SumsKept)
