; tests/unit/core/ui/windows/test_caret_geometry_boundaries.ahk

; ==============================================================================
; MODULE: Caret Geometry Boundary Tests
; DESCRIPTION:
; The edges the shared caret vectors leave open: the smallest usable box, how
; far outside the focused window a caret may be, which monitor a caret belongs
; to, and when a remembered caret source expires.
; ==============================================================================

#Requires AutoHotkey v2.0

_CGB_Box(X, Y, W, H) => { X: X, Y: Y, W: W, H: H }

_CGB_UsableBox() {
	AssertTrue(CaretGeomIsUsableBox(_CGB_Box(10, 20, 0, 1)), "a caret has no width")
	AssertTrue(CaretGeomIsUsableBox(_CGB_Box(10, 20, 3, 0.5)), "any positive height")
	AssertTrue(CaretGeomIsUsableBox(_CGB_Box(0, 5, 0, 10)), "the left edge of the screen")
	AssertTrue(CaretGeomIsUsableBox(_CGB_Box(5, 0, 0, 10)), "the top edge of the screen")
	AssertTrue(CaretGeomIsUsableBox(_CGB_Box(-300, -20, 0, 10)), "a monitor on the left has negative coordinates")
	AssertFalse(CaretGeomIsUsableBox(_CGB_Box(0, 0, 0, 10)), "the bare origin means unknown")
	AssertFalse(CaretGeomIsUsableBox(_CGB_Box(10, 20, 3, 0)), "no height")
	AssertFalse(CaretGeomIsUsableBox(_CGB_Box(10, 20, 3, -4)))
	AssertFalse(CaretGeomIsUsableBox(_CGB_Box(10, 20, -1, 4)), "a negative width")
	AssertFalse(CaretGeomIsUsableBox(0), "no answer")
	for Name in ["X", "Y", "W", "H"] {
		Box := _CGB_Box(10, 20, 1, 4)
		Box.%Name% := "wide"
		AssertFalse(CaretGeomIsUsableBox(Box), Name . " must be a number")
		Box.DeleteProp(Name)
		AssertFalse(CaretGeomIsUsableBox(Box), Name . " must be there")
	}
}
Test("caret geometry: which box can locate a caret (caret-geometry-boundaries)", _CGB_UsableBox)

_CGB_RectText(Rect) => IsObject(Rect) ? Rect.X . "," . Rect.Y . "," . Rect.W . "," . Rect.H . "," . Rect.From : "none"

_CGB_RectFromNeighbours() {
	Empty := _CGB_Box(4, 5, 6, 0)
	AssertEqual("10,20,0,14,caret", _CGB_RectText(CaretGeomRectFromBoxes(_CGB_Box(10, 20, 8, 14),
		_CGB_Box(1, 2, 3, 4), _CGB_Box(5, 6, 7, 8))), "the caret's own box wins")
	AssertEqual("4,2,0,9,previous", _CGB_RectText(CaretGeomRectFromBoxes(Empty, _CGB_Box(1, 2, 3, 9), _CGB_Box(5, 6, 7, 8))),
		"the right edge of the character before")
	AssertEqual("5,6,0,8,next", _CGB_RectText(CaretGeomRectFromBoxes(0, 0, _CGB_Box(5, 6, 7, 8))),
		"the left edge of the character after")
	AssertEqual("none", _CGB_RectText(CaretGeomRectFromBoxes(0, Empty, Empty)))
}
Test("caret geometry: a neighbour's edge stands in for a boxless caret (caret-geometry-boundaries)", _CGB_RectFromNeighbours)

_CGB_PlausibleEdges() {
	Frame := _CGB_Box(100, 200, 300, 400)
	Near := (X, MidY) => CaretGeomIsPlausible(_CGB_Box(X, MidY - 5, 0, 10), Frame, 50)
	AssertTrue(Near(50, 300), "one caret height left of the window")
	AssertFalse(Near(49, 300))
	AssertTrue(Near(450, 300), "one caret height right of it")
	AssertFalse(Near(451, 300))
	AssertTrue(Near(200, 150), "one caret height above it, by the caret's middle")
	AssertFalse(Near(200, 149))
	AssertTrue(Near(200, 650), "one caret height below it")
	AssertFalse(Near(200, 651))
	AssertTrue(CaretGeomIsPlausible(_CGB_Box(9000, 9000, 0, 50), 0, 50), "without a window any place is plausible")
	AssertFalse(CaretGeomIsPlausible(_CGB_Box(9000, 9000, 0, 51), 0, 50), "but not a taller caret")
	AssertFalse(CaretGeomIsPlausible(_CGB_Box(0, 0, 0, 10), 0, 50), "nor the bare origin")
}
Test("caret geometry: a caret may leave its window by one caret height (caret-geometry-boundaries)", _CGB_PlausibleEdges)

_CGB_Place(Rect, Monitors) {
	At := CaretGeomToDriver(Rect, Monitors)
	return Format("{1:.2f},{2:.2f},{3:.2f},{4:.2f}", At.X, At.Y, At.W, At.H)
}

_CGB_MonitorOfTheCaret() {
	AssertEqual("7.00,8.00,2.00,20.00", _CGB_Place(_CGB_Box(7, 8, 2, 20), []), "one space needs no mapping")
	Left := { Physical: _CGB_Box(0, 0, 1000, 800), Driver: _CGB_Box(0, 0, 500, 200) }
	Right := { Physical: _CGB_Box(1000, 0, 1000, 800), Driver: _CGB_Box(5000, 100, 2000, 800) }
	Both := [Left, Right]
	AssertEqual("499.50,97.50,1.00,5.00", _CGB_Place(_CGB_Box(999, 390, 2, 20), Both), "the last column is the left monitor's")
	AssertEqual("5000.00,490.00,4.00,20.00", _CGB_Place(_CGB_Box(1000, 390, 2, 20), Both), "the next one the right monitor's")
	AssertEqual("-10.00,97.50,1.00,5.00", _CGB_Place(_CGB_Box(-20, 390, 2, 20), [Right, Left]),
		"a caret outside belongs to the nearest monitor")
	Below := { Physical: _CGB_Box(0, 800, 1000, 800), Driver: _CGB_Box(0, 3000, 1000, 1600) }
	AssertEqual("100.00,2980.00,2.00,40.00", _CGB_Place(_CGB_Box(100, 790, 2, 20), [Left, Below]),
		"the caret's middle decides between two rows")
	AssertEqual("50.00,197.25,1.00,5.00", _CGB_Place(_CGB_Box(100, 789, 2, 20), [Left, Below]),
		"half a line higher it is the upper one")
	AssertEqual("50.00,197.38,1.00,5.00", _CGB_Place(_CGB_Box(100, 789.5, 2, 20), [Left, Below]),
		"between two, the first monitor is kept")
}
Test("caret geometry: a caret is mapped by its nearest monitor (caret-geometry-boundaries)", _CGB_MonitorOfTheCaret)

_CGB_LearnedSource() {
	Entry := { Layer: "uia_caret", AtMs: 1000 }
	AssertEqual("uia_caret", CaretGeomLearnedLayer(Entry, 1000, 500), "known as soon as it is learnt")
	AssertEqual("uia_caret", CaretGeomLearnedLayer(Entry, 1499, 500))
	AssertEqual("", CaretGeomLearnedLayer(Entry, 1500, 500), "forgotten at the end of its life")
	AssertEqual("", CaretGeomLearnedLayer(Entry, 999, 500), "a clock gone back trusts nothing")
	for Bad in [0, { Layer: "uia_caret" }, { AtMs: 1000 }, { Layer: 5, AtMs: 1000 }, { Layer: "uia_caret", AtMs: "x" }]
		AssertEqual("", CaretGeomLearnedLayer(Bad, 1000, 500), "a malformed entry is no memory")
}
Test("caret geometry: a remembered source lives as long as its delay (caret-geometry-boundaries)", _CGB_LearnedSource)

_CGB_SourceOrder() {
	Layers := ["gui", "msaa", "uia"]
	AssertEqual("msaa,gui,uia", ArrayJoin(CaretGeomOrderLayers(Layers, "msaa"), ","), "the remembered source is asked first, once")
	AssertEqual("gui,msaa,uia", ArrayJoin(CaretGeomOrderLayers(Layers, "other"), ","), "an unknown source is never asked")
	AssertEqual("gui,msaa,uia", ArrayJoin(CaretGeomOrderLayers(Layers, ""), ","))
	AssertEqual(",gui", ArrayJoin(CaretGeomOrderLayers(["", "gui"], ""), ","), "no memory reorders nothing")
}
Test("caret geometry: the remembered source is asked first (caret-geometry-boundaries)", _CGB_SourceOrder)

_CGB_Memory() {
	Now := 100
	Memory := CaretGeomMemory(50, () => Now)
	AssertEqual("", Memory.Learned("app.exe"))
	Memory.Remember("app.exe", "uia"), Memory.Remember("other.exe", "msaa"), Memory.Remember("", "gui")
	AssertEqual(2, Memory.Entries.Count, "an unnamed process is not remembered")
	AssertEqual("", Memory.Learned(""))
	Memory.Forget("other.exe"), Memory.Forget("never.exe")
	AssertEqual("", Memory.Learned("other.exe"), "a forgotten process asks in the default order")
	Now := 149
	AssertEqual("uia", Memory.Learned("app.exe"))
	AssertEqual(1, Memory.Entries.Count, "a live entry stays")
	Now := 150
	AssertEqual("", Memory.Learned("app.exe"))
	AssertEqual(0, Memory.Entries.Count, "an expired entry goes when it is asked")
	Memory.Remember("app.exe", "gui"), Memory.Remember("app.exe", "msaa")
	AssertEqual("msaa", Memory.Learned("app.exe"), "the last source wins")
	Refusals := ""
	for Arguments in [[0, () => 0], [-1, () => 0], ["x", () => 0], [50, 0]] {
		try CaretGeomMemory(Arguments[1], Arguments[2])
		catch ValueError as Err
			Refusals .= Err.Message . "|"
	}
	Ttl := "CaretGeomMemory needs a positive TTL|"
	AssertEqual(Ttl . Ttl . Ttl . "CaretGeomMemory needs a clock|", Refusals)
	AssertTrue(IsObject(CaretGeomMemory(1, () => 0)), "one millisecond is a delay")
}
Test("caret geometry: the memory keeps live named processes only (caret-geometry-boundaries)", _CGB_Memory)
