; tests/unit/shortcuts/engine/test_auto_click_correlation_units.ahk

; ==============================================================================
; MODULE: Auto-Click Correlation (Windows), function by function
; DESCRIPTION:
; The pieces of shortcuts/engine/auto_click_matcher.ahk that score a position:
; the summed tables, the score of a window, the bounded list of the best
; candidates, the halvings per pixel phase and the point a match is clicked at.
;
; ROOT CAUSE ENCODED:
; A wrong sum, rank or phase hides the button that is on screen or ranks
; another one first, and the click lands there.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================
; ===================================
; ======= 1/ Helpers ================
; ===================================
; ===================================

_TACR_Join(Values) {
	Out := ""
	for Index, Value in Values
		Out .= (Index = 1 ? "" : ",") . Value
	return Out
}

; The score of the template at one position of an image given as rows.
_TACR_Score(TemplateRows, ImageRows, X := 0, Y := 0) {
	Image := AutoClickFromRows(ImageRows)
	_AutoClickIntegrals(Image, &Sum, &Sq)
	Prepared := _AutoClickPrepare(AutoClickFromRows(TemplateRows))
	return _AutoClickScoreAt(Image, Sum, Sq, Image.Width + 1, Prepared, X, Y)
}

; The candidates of a list as "score@x.y" words.
_TACR_Names(List) {
	Out := ""
	for Candidate in List
		Out .= (A_Index = 1 ? "" : " ") . Round(Candidate.Score, 1) . "@" . Candidate.X . "." . Candidate.Y
	return Out
}

_TACR_Candidate(Score, X, Y) {
	return { Score: Score, X: X, Y: Y }
}




; ===================================
; ===================================
; ======= 2/ Sums and scores ========
; ===================================
; ===================================

_TACR_Integrals() {
	_AutoClickIntegrals(AutoClickFromRows([[1, 2, 3], [4, 5, 6]]), &Sum, &Sq)
	AssertEqual("0,0,0,0,0,1,3,6,0,5,12,21", _TACR_Join(Sum))
	AssertEqual("0,0,0,0,0,1,5,14,0,17,46,91", _TACR_Join(Sq))
	AssertEqual(21, _AutoClickWindowSum(Sum, 4, 0, 0, 3, 2), "the whole image")
	AssertEqual(16, _AutoClickWindowSum(Sum, 4, 1, 0, 2, 2))
	AssertEqual(5, _AutoClickWindowSum(Sum, 4, 1, 1, 1, 1))
}
Test("auto-click correlation: the summed tables give the sum of any window", _TACR_Integrals)

_TACR_Prepare() {
	Prepared := _AutoClickPrepare(AutoClickFromRows([[0, 10], [20, 30]]))
	AssertEqual(4, Prepared.N)
	AssertEqual(60, Prepared.Sum)
	AssertEqual(2000, Prepared.Variance)
	AssertEqual(30, Prepared.Image.Pixels[4])
	AssertEqual("", _AutoClickPrepare(AutoClickFromRows([[7, 7], [7, 7]])), "a flat template")
	AssertTrue(IsObject(_AutoClickPrepare(AutoClickFromRows([[0, 1]]))), "the smallest variance can match")
}
Test("auto-click correlation: a template keeps its size, sum and variance, a flat one nothing", _TACR_Prepare)

_TACR_Scores() {
	Template := [[0, 10], [20, 30]]
	AssertTrue(_TACR_Score(Template, [[0, 10], [20, 30]]) = 1, "the same pixels score 1")
	AssertTrue(_TACR_Score(Template, [[100, 110], [120, 130]]) = 1, "brighter pixels score 1")
	AssertTrue(_TACR_Score(Template, [[30, 20], [10, 0]]) = -1, "inverted pixels score -1")
	AssertTrue(Abs(_TACR_Score(Template, [[0, 10], [30, 20]]) - 0.8) < 1.0e-12, "two swapped pixels")
	AssertTrue(_TACR_Score(Template, [[9, 9], [9, 9]]) = 0, "a flat window matches nothing")
	Image := [[9, 9, 9, 9], [9, 9, 0, 10], [9, 9, 20, 30]]
	AssertTrue(_TACR_Score(Template, Image, 2, 1) = 1, "the window at column 2 row 1")
	AssertTrue(_TACR_Score(Template, Image, 1, 1) < 0.9, "the window beside it")
}
Test("auto-click correlation: a window scores its correlation with the template", _TACR_Scores)




; ===================================
; ===================================
; ======= 3/ Best candidates ========
; ===================================
; ===================================

_TACR_Ranks() {
	Base := _TACR_Candidate(0.5, 4, 4)
	AssertTrue(_AutoClickRanksBefore(_TACR_Candidate(0.9, 9, 9), Base), "a higher score")
	AssertFalse(_AutoClickRanksBefore(_TACR_Candidate(0.1, 0, 0), Base), "a lower score")
	AssertTrue(_AutoClickRanksBefore(_TACR_Candidate(0.5, 9, 3), Base), "the higher row")
	AssertFalse(_AutoClickRanksBefore(_TACR_Candidate(0.5, 0, 5), Base), "a lower row")
	AssertTrue(_AutoClickRanksBefore(_TACR_Candidate(0.5, 3, 4), Base), "the left of a row")
	AssertFalse(_AutoClickRanksBefore(_TACR_Candidate(0.5, 5, 4), Base), "the right of a row")
	AssertFalse(_AutoClickRanksBefore(_TACR_Candidate(0.5, 4, 4), Base), "not before itself")
}
Test("auto-click correlation: candidates rank by score, then row, then column", _TACR_Ranks)

_TACR_KeepBest() {
	List := []
	for Score in [0.5, 0.9, 0.7, 0.1, 0.8]
		_AutoClickKeepBest(List, _TACR_Candidate(Score, 0, 0), 3)
	AssertEqual("0.9@0.0 0.8@0.0 0.7@0.0", _TACR_Names(List))
	One := []
	_AutoClickKeepBest(One, _TACR_Candidate(0.5, 0, 0), 1)
	AssertEqual("0.5@0.0", _TACR_Names(One), "the first candidate is kept")
	_AutoClickKeepBest(One, _TACR_Candidate(0.6, 1, 0), 1)
	_AutoClickKeepBest(One, _TACR_Candidate(0.2, 2, 0), 1)
	AssertEqual("0.6@1.0", _TACR_Names(One))
}
Test("auto-click correlation: only the best candidates are kept, best first", _TACR_KeepBest)




; ===================================
; ===================================
; ======= 4/ Phases =================
; ===================================
; ===================================

; A square image whose pixels all differ.
_TACR_Square(Side) {
	Rows := []
	Loop Side {
		Y := A_Index - 1, Row := []
		Loop Side
			Row.Push(Mod((Y * Side + A_Index - 1) * 37, 251))
		Rows.Push(Row)
	}
	return AutoClickFromRows(Rows)
}

_TACR_Offsets(Variants) {
	Out := ""
	for V in Variants
		Out .= (A_Index = 1 ? "" : " ") . V.Ox . "." . V.Oy . ":" . V.Image.Width . "x" . V.Image.Height
	return Out
}

_TACR_OnePhaseLevel() {
	Image := _TACR_Square(6)
	None := _AutoClickPhaseVariants(Image, 0, 1, 1)
	AssertEqual("0.0:6x6", _TACR_Offsets(None))
	AssertTrue(None[1].Image == Image, "no level keeps the image")
	One := _AutoClickPhaseVariants(Image, 1, 2, 2)
	AssertEqual("0.0:3x3 1.0:2x3 0.1:3x2 1.1:2x2", _TACR_Offsets(One))
	AssertEqual(_TACR_Join(AutoClickHalve(Image, 1, 1).Pixels), _TACR_Join(One[4].Image.Pixels))
	AssertEqual("0.0:3x3 0.1:3x2", _TACR_Offsets(_AutoClickPhaseVariants(Image, 1, 3, 2)), "too narrow dropped")
	AssertEqual("0.0:3x3 1.0:2x3", _TACR_Offsets(_AutoClickPhaseVariants(Image, 1, 2, 3)), "too low dropped")
}
Test("auto-click correlation: one halving covers the four pixel phases that are large enough", _TACR_OnePhaseLevel)

_TACR_TwoPhaseLevels() {
	Image := _TACR_Square(8)
	Variants := _AutoClickPhaseVariants(Image, 2, 1, 1)
	AssertEqual(16, Variants.Length)
	Seen := Map()
	for V in Variants {
		Expected := AutoClickHalve(AutoClickHalve(Image, Mod(V.Ox, 2), Mod(V.Oy, 2)), V.Ox // 2, V.Oy // 2)
		AssertEqual(_TACR_Join(Expected.Pixels), _TACR_Join(V.Image.Pixels), "phase " . V.Ox . "." . V.Oy)
		AssertTrue(V.Ox >= 0 && V.Ox <= 3 && V.Oy >= 0 && V.Oy <= 3, "offsets stay below 4")
		Seen[V.Ox . "." . V.Oy] := true
	}
	AssertEqual(16, Seen.Count, "each full-size phase once")
}
Test("auto-click correlation: two halvings cover each full-size phase once", _TACR_TwoPhaseLevels)




; ===================================
; ===================================
; ======= 5/ Click point ============
; ===================================
; ===================================

_TACR_ClickPoint() {
	AutoClickClickPoint(10, 20, 1, { X: 3, Y: 5, Width: 7, Height: 9 }, &X, &Y)
	AssertEqual(16, X, "10 + 3 + 3.5, floored")
	AssertEqual(29, Y, "20 + 5 + 4.5, floored")
	AutoClickClickPoint(-100, -50, 0.5, { X: 1, Y: 2, Width: 2, Height: 4 }, &X, &Y)
	AssertEqual(-96, X)
	AssertEqual(-42, Y)
	Match := { X: 0, Y: 0, Width: 2, Height: 2 }
	for Bad in ["x", 0, -1]
		AssertThrows(((Scale) => AutoClickClickPoint(0, 0, Scale, Match, &A, &B)).Bind(Bad), "scale " . Bad)
}
Test("auto-click correlation: a match is clicked at its center in screen pixels", _TACR_ClickPoint)
