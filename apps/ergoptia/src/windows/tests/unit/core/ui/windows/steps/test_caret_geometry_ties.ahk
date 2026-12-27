; tests/unit/core/ui/windows/steps/test_caret_geometry_ties.ahk

; ==============================================================================
; MODULE: Caret Geometry Tie Tests
; DESCRIPTION:
; Which monitor owns the last pixel beside its neighbor, whichever is listed
; first, how two distances add up, and names that look like nothing special.
; ==============================================================================

#Requires AutoHotkey v2.0

; A monitor whose driver rectangle starts at Mark, so that the answer names it.
_CGT_Monitor(X, Y, W, H, Mark) => { Physical: { X: X, Y: Y, W: W, H: H }, Driver: { X: Mark, Y: Mark, W: W, H: H } }

; The mark of the monitor a caret of no height belongs to.
_CGT_Owner(X, Y, Monitors) {
	At := CaretGeomToDriver({ X: X, Y: Y, W: 0, H: 0 }, Monitors)
	for Monitor in Monitors
		if (At.X - X == Monitor.Driver.X - Monitor.Physical.X)
			return Monitor.Driver.X
	return "none"
}

_CGT_LastPixels() {
	Left := _CGT_Monitor(0, 0, 1000, 800, 10000)
	Right := _CGT_Monitor(1000, 0, 1000, 800, 30000)
	Below := _CGT_Monitor(0, 800, 1000, 800, 50000)
	for Pair in [[Left, Right], [Right, Left]] {
		AssertEqual(10000, _CGT_Owner(999, 400, Pair), "the last column is the left monitor's, listed first or last")
		AssertEqual(30000, _CGT_Owner(1000, 400, Pair), "and the next one its neighbor's")
	}
	for Pair in [[Left, Below], [Below, Left]] {
		AssertEqual(10000, _CGT_Owner(400, 799, Pair), "the last row is the upper monitor's, listed first or last")
		AssertEqual(50000, _CGT_Owner(400, 800, Pair), "and the next one the lower monitor's")
	}
}
Test("caret geometry: the edge between two monitors does not depend on their order (caret-geometry-ties)", _CGT_LastPixels)

_CGT_BothDistances() {
	Beside := _CGT_Monitor(0, 0, 100, 100, 1000), Diagonal := _CGT_Monitor(115, 130, 100, 100, 5000)
	for Pair in [[Beside, Diagonal], [Diagonal, Beside]]
		AssertEqual(1000, _CGT_Owner(109, 50, Pair), "10 pixels beside is nearer than 6 beside and 80 above")
}
Test("caret geometry: the distances of both directions add up (caret-geometry-ties)", _CGT_BothDistances)

_CGT_AnyName() {
	AssertEqual("gui|", ArrayJoin(CaretGeomOrderLayers(["gui", ""], ""), "|"), "no memory brings no unnamed source forward")
	Memory := CaretGeomMemory(50, () => 0)
	for Name in ["app.exe", "mutated", "0"] {
		Memory.Remember(Name, "uia")
		AssertEqual("uia", Memory.Learned(Name), "a process of any name is remembered")
	}
}
Test("caret geometry: no name is taken for the absent one (caret-geometry-ties)", _CGT_AnyName)

_CGT_NothingKept() {
	Answer := CaretGeomRectFromBoxes(0, 0, 0)
	AssertTrue(Answer is Integer && Answer == 0, "without any box the answer is 0, as documented")
	Now := 0
	Memory := CaretGeomMemory(50, () => Now)
	Memory.Remember("closed.exe", "uia")
	Now := 50
	Memory.Remember("app.exe", "msaa")
	AssertEqual(1, Memory.Entries.Count, "a write lets the expired processes go")
	AssertEqual("msaa", Memory.Learned("app.exe"))
}
Test("caret geometry: what is unknown or expired leaves nothing (caret-geometry-ties)", _CGT_NothingKept)
