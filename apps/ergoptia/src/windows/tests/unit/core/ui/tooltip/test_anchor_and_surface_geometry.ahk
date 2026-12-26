; tests/unit/core/ui/tooltip/test_anchor_and_surface_geometry.ahk

; ==============================================================================
; MODULE: Tooltip Anchor and Surface Geometry Tests
; DESCRIPTION:
; Pins where a tooltip goes for an anchor and a frame, on both sides of every
; edge it may touch, and the small pure rules the rows are laid out with: the
; physical size of the window, the glyph chip, the row height, the annotation
; style. Every expectation is a coordinate worked out by hand from the frame.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Shared kit =======
; =============================
; =============================

; Runs a body with some globals replaced, and puts every one back.
; @param Values {Map} Global name to its value for the body.
; @param Body {Func} () => ; what it returns is returned.
_TTK_WithGlobals(Values, Body) {
	global
	local Saved := Map(), Missing := []
	local Name, Value
	for Name in Values {
		; A global the headless suite never sets goes back to being unset.
		try Saved[Name] := %Name%
		catch UnsetError
			Missing.Push(Name)
	}
	try {
		for Name, Value in Values
			%Name% := Value
		return Body.Call()
	} finally {
		for Name, Value in Saved
			%Name% := Value
		for Name in Missing
			%Name% := unset
	}
}

; Runs a body while other functions answer in place of real ones.
; @param Hooks {Map} Function object to its replacement; { Direct } receives the
;   call as it is, its function object first, which a ByRef argument needs.
; @param Body {Func} () => ; what it returns is returned.
_TTK_WithHooks(Hooks, Body) {
	Installed := []
	try {
		for Fn, Replacement in Hooks {
			AssertFalse(Fn.HasOwnProp("Call"), "another observer already holds " . Fn.Name)
			Fn.DefineProp("Call", { Call: HasProp(Replacement, "Direct") ? Replacement.Direct
				: _TTK_Forward.Bind(Replacement) })
			Installed.Push(Fn)
			TestTimersHold(Fn, true)
		}
		return Body.Call()
	} finally {
		for Fn in Installed {
			Fn.DeleteProp("Call")
			TestTimersHold(Fn, false)
		}
	}
}

_TTK_Forward(Replacement, This, Args*) {
	return Replacement.Call(Args*)
}

; Stands for the presenter: Then receives its arguments without the breakdown.
_TTK_PresentHook(Then) {
	return { Direct: _TTK_Presented.Bind(Then) }
}

_TTK_Presented(Then, This, Pos, Row, ArmSafety, Items, Generation, ClearDequeue := false, Serial := -1, Plan := 0,
		CommitFn := 0, &Breakdown := unset, PositionContext := 0) {
	Breakdown := []
	return Then.Call({ Pos: Pos, Row: Row, ArmSafety: ArmSafety, Items: Items, Generation: Generation,
		ClearDequeue: ClearDequeue, Serial: Serial, Plan: Plan, CommitFn: CommitFn, PositionContext: PositionContext })
}

; "X,Y" of a placement, so one comparison pins both coordinates.
_TTK_XY(Pos) {
	return Round(Pos.X, 1) . "," . Round(Pos.Y, 1)
}

; A list as one comparable text.
_TTK_Join(Values, Separator := ",") {
	Out := ""
	for Index, Value in Values
		Out .= (Index == 1 ? "" : Separator) . Value
	return Out
}





; =================================
; =================================
; ======= 2/ Clamp and flip =======
; =================================
; =================================

_TAGE_ClampKeepsTheMarginAtEveryEdge() {
	Clamp := (X, Y) => _TTK_XY(_TooltipClampRect(X, Y, 200, 100, 0, 0, 1000, 800, 10))
	AssertEqual("500.0,400.0", Clamp(500, 400), "a rectangle inside the frame does not move")
	AssertEqual("10.0,400.0", Clamp(-50, 400), "left edge")
	AssertEqual("790.0,400.0", Clamp(900, 400), "right edge")
	AssertEqual("500.0,10.0", Clamp(500, 3), "top edge")
	AssertEqual("500.0,690.0", Clamp(500, 750), "bottom edge")
	AssertEqual("-990.0,-490.0", _TTK_XY(_TooltipClampRect(-5000, -5000, 200, 100, -1000, -500, 0, 300, 10)),
		"a monitor left of and above the primary keeps its own origin")
	AssertEqual("-210.0,190.0", _TTK_XY(_TooltipClampRect(5000, 5000, 200, 100, -1000, -500, 0, 300, 10)))
	AssertEqual("10.0,10.0", _TTK_XY(_TooltipClampRect(300, 300, 2000, 2000, 0, 0, 1000, 800, 10)),
		"a tooltip larger than the frame shows its start, not its end")
}
Test("tooltip geometry: the clamp keeps the margin at each edge of the frame", _TAGE_ClampKeepsTheMarginAtEveryEdge)

_TAGE_Place(Anchor, W := 100, H := 100) {
	return _TTK_XY(_TooltipPlaceAnchor(Anchor, W, H, 0, 0, 1000, 800,
		{ CaretOffsetX: 15, CaretOffsetY: 18, WindowOffsetY: 30, Margin: 5 }))
}

_TAGE_CaretFlipsOnlyWhenItDoesNotFitBelow() {
	AssertEqual("415.0,338.0", _TAGE_Place({ Type: "caret", X: 400, Y: 300, H: 20 }))
	AssertEqual("415.0,695.0", _TAGE_Place({ Type: "caret", X: 400, Y: 657, H: 20 }),
		"a tooltip whose bottom touches the margin still fits below")
	AssertEqual("415.0,540.0", _TAGE_Place({ Type: "caret", X: 400, Y: 658, H: 20 }),
		"one pixel lower it goes above the caret's top, by the same offset")
}
Test("tooltip geometry: a caret tooltip flips above one pixel past the bottom margin",
	_TAGE_CaretFlipsOnlyWhenItDoesNotFitBelow)

_TAGE_BoxIsCentredAndFlipsPastTheFrame() {
	AssertEqual("450.0,330.0", _TAGE_Place({ Type: "input_box", X: 500, Y: 300, H: 0 }), "centred under the box")
	AssertEqual("450.0,330.0", _TAGE_Place({ Type: "window", X: 500, Y: 300, H: 0 }), "a window is placed as a box")
	AssertEqual("450.0,695.0", _TAGE_Place({ Type: "input_box", X: 500, Y: 670, H: 0 }),
		"a tooltip ending on the frame's edge is clamped, not flipped")
	AssertEqual("450.0,541.0", _TAGE_Place({ Type: "input_box", X: 500, Y: 671, H: 0 }), "past the edge it goes above")
	AssertEqual("449.5,330.0", _TAGE_Place({ Type: "input_box", X: 500, Y: 300, H: 0 }, 101), "an odd width is halved exactly")
}
Test("tooltip geometry: a box tooltip is centred and flips past the frame's edge", _TAGE_BoxIsCentredAndFlipsPastTheFrame)

_TAGE_NoAnchorIsBottomCentre() {
	Opts := { CaretOffsetX: 15, CaretOffsetY: 18, WindowOffsetY: 30, Margin: 5 }
	AssertEqual("500.0,770.0", _TTK_XY(_TooltipPlaceAnchor(0, 200, 100, 100, 50, 1100, 900, Opts)),
		"centred between the frame's sides, window_offset_y above its bottom")
}
Test("tooltip geometry: without an anchor the tooltip is at the bottom centre", _TAGE_NoAnchorIsBottomCentre)





; =====================================
; =====================================
; ======= 3/ On the real screen =======
; =====================================
; =====================================

_TAGE_ScreenPlacementScalesOffsets() {
	AssertEqual(A_ScreenDPI, Round(_TooltipDpiScale() * 96), "one layout unit is DPI/96 driver pixels")
	MonitorGetWorkArea(MonitorGetPrimary(), &L, &Top, &R, &B)
	Unit := (Value) => Round(Value * A_ScreenDPI / 96)
	Area := _TooltipWorkAreaAt(L, Top)
	AssertEqual(_TTK_Join([L, Top, R, B]), _TTK_Join([Area.L, Area.T, Area.R, Area.B]), "the primary monitor's work area")
	Area := _TooltipWorkAreaAt(-900000, -900000)
	AssertEqual(_TTK_Join([L, Top, R, B]), _TTK_Join([Area.L, Area.T, Area.R, Area.B]),
		"a point on no monitor falls back to the primary one")

	Place := (Anchor) => _TooltipPlaceOnScreen(Anchor, 60, 30)
	Pos := Place({ Type: "caret", X: L + 100, Y: Top + 90, H: 20 })
	AssertEqual((L + 100 + Unit(15)) . "," . (Top + 110 + Unit(18)), Pos.X . "," . Pos.Y,
		"the caret offsets, right and below")
	Pos := Place({ Type: "input_box", X: L + 200.4, Y: Top + 90, H: 0 })
	AssertEqual((L + 200 - Unit(60) // 2) . "," . (Top + 90 + Unit(25)), Pos.X . "," . Pos.Y,
		"the window offset, and whole pixels")
	Pos := Place({ Type: "caret", X: R - 1, Y: Top + 90, H: 20 })
	AssertEqual(R - Unit(60) - Unit(7), Pos.X, "the scaled width and margin are kept at the right edge")

	Pos := _TooltipClampToScreen(R - 1, B - 1, 60, 30)
	AssertEqual((R - Unit(60) - Unit(7)) . "," . (B - Unit(30) - Unit(7)), Pos.X . "," . Pos.Y)
	Pos := _TooltipClampToScreen(L + 50, Top + 40, 60, 30)
	AssertEqual((L + 50) . "," . (Top + 40), Pos.X . "," . Pos.Y, "a tooltip that fits stays put")
}
Test("tooltip geometry: the screen placement uses the work area and scaled offsets", () => _TTK_WithGlobals(
	Map("_TOOLTIP_OFFSET_RIGHT", 15, "_TOOLTIP_OFFSET_BELOW", 18, "_TOOLTIP_WINDOW_OFFSET_Y", 25,
		"_TOOLTIP_SCREEN_MARGIN", 7), _TAGE_ScreenPlacementScalesOffsets))

; Two monitors stand for the desktop: 1000x800 at the origin, and 2000x1200
; right of it and higher, each with its own task bar.
_TAGE_OnTwoMonitors(Body) {
	static Monitors := [[0, 0, 1000, 800], [1000, -200, 3000, 1000]]
	static WorkAreas := [[0, 0, 1000, 760], [1040, -200, 3000, 1000]]
	Read := (Lists) => _TAGE_ReadMonitor.Bind(Lists)
	return _TTK_WithHooks(Map(MonitorGetCount, () => 2, MonitorGetPrimary, () => 1,
		MonitorGet, { Direct: Read(Monitors) }, MonitorGetWorkArea, { Direct: Read(WorkAreas) }), Body)
}

_TAGE_ReadMonitor(Lists, This, Number, &Left, &Top, &Right, &Bottom) {
	Rect := Lists[Number]
	Left := Rect[1], Top := Rect[2], Right := Rect[3], Bottom := Rect[4]
	return Number
}

_TAGE_PointsBelongToOneMonitor() {
	Area := (X, Y) => (A := _TooltipWorkAreaAt(X, Y), _TTK_Join([A.L, A.T, A.R, A.B]))
	First := "0,0,1000,760", Second := "1040,-200,3000,1000"
	AssertEqual(First, Area(0, 0))
	AssertEqual(First, Area(999, 799))
	AssertEqual(Second, Area(1000, 799), "the first column of the second monitor")
	AssertEqual(Second, Area(1000, -200), "its first line")
	AssertEqual(Second, Area(2999, 999), "its last pixel")
	for Point in [[3000, 0], [2000, 1000], [2000, -201], [500, 800], [-1, 0]]
		AssertEqual(First, Area(Point[1], Point[2]), "a point on no monitor is given the primary one")
	Rects := _TooltipMonitorRects()
	AssertEqual("0,0,1000,800 1000,-200,2000,1200", _TTK_Join([
		_TTK_Join([Rects[1].X, Rects[1].Y, Rects[1].W, Rects[1].H]),
		_TTK_Join([Rects[2].X, Rects[2].Y, Rects[2].W, Rects[2].H])], " "))
	Physical := [{ X: 1 }, { X: 2 }]
	Spaces := (Answer) => _TTK_WithHooks(Map(TooltipRReadPhysical, (Fn) => Answer), _TooltipMonitorSpaces)
	Paired := Spaces(Physical)
	AssertEqual(2, Paired.Length)
	Assert(Paired[2].Physical == Physical[2] && Paired[2].Driver.X == 1000, "each monitor is paired with itself")
	AssertEqual("0,0", Spaces(0).Length . "," . Spaces([Physical[1]]).Length,
		"an unreadable or changed set of monitors is one space")
}
Test("tooltip geometry: a point belongs to one monitor and its work area",
	() => _TAGE_OnTwoMonitors(_TAGE_PointsBelongToOneMonitor))

; Every shared size and offset is a layout unit: at 150 % each counts for half as much again.
_TAGE_SizesAreScaledOnce() {
	Pos := _TooltipPlaceOnScreen({ Type: "caret", X: 100, Y: 100, H: 20 }, 60, 30)
	AssertEqual("130,160", Pos.X . "," . Pos.Y)
	Pos := _TooltipPlaceOnScreen({ Type: "input_box", X: 500, Y: 100, H: 0 }, 60, 30)
	AssertEqual("455,115", Pos.X . "," . Pos.Y)
	Pos := _TooltipPlaceOnScreen({ Type: "caret", X: 990, Y: 750, H: 5 }, 60, 30)
	AssertEqual("904,665", Pos.X . "," . Pos.Y, "the scaled size and margin at the edges")
	Pos := _TooltipClampToScreen(990, 750, 60, 30)
	AssertEqual("904,709", Pos.X . "," . Pos.Y)
}
Test("tooltip geometry: sizes, offsets and margin follow the screen's scale", () => _TAGE_OnTwoMonitors(
	() => _TTK_WithHooks(Map(_TooltipDpiScale, () => 1.5), () => _TTK_WithGlobals(Map("_TOOLTIP_OFFSET_RIGHT", 20,
		"_TOOLTIP_OFFSET_BELOW", 26.6667, "_TOOLTIP_WINDOW_OFFSET_Y", 10, "_TOOLTIP_SCREEN_MARGIN", 4),
		_TAGE_SizesAreScaledOnce))))

_TAGE_MonitorRectsAreTheMonitors() {
	Rects := _TooltipMonitorRects()
	AssertEqual(MonitorGetCount(), Rects.Length)
	for Index, Rect in Rects {
		MonitorGet(Index, &L, &Top, &R, &B)
		AssertEqual(_TTK_Join([L, Top, R - L, B - Top]), _TTK_Join([Rect.X, Rect.Y, Rect.W, Rect.H]))
	}
	for Index, Space in _TooltipMonitorSpaces()
		AssertEqual(_TTK_Join([Rects[Index].X, Rects[Index].Y, Rects[Index].W, Rects[Index].H]),
			_TTK_Join([Space.Driver.X, Space.Driver.Y, Space.Driver.W, Space.Driver.H]), "the driver's own half")
}
Test("tooltip geometry: each monitor is read as origin and size", _TAGE_MonitorRectsAreTheMonitors)





; =======================================
; =======================================
; ======= 4/ Window and row rules =======
; =======================================
; =======================================

_TAGE_SurfaceIsScaledAndItsCornerBounded() {
	Geometry := (W, H, Scale) => (G := _TooltipSurfaceGeometry(W, H, Scale), G.W . "x" . G.H . ":" . G.Diam)
	AssertEqual("100x40:14", Geometry(100, 40, 1))
	AssertEqual("126x51:14", Geometry(101, 41, 1.25), "each side is rounded to a whole pixel")
	AssertEqual("10x40:10", Geometry(10, 40, 1), "a corner is never wider than the window")
	AssertEqual("40x8:8", Geometry(40, 8, 1), "nor taller")
}
Test("tooltip geometry: the physical size is scaled and bounds the corner", () => _TTK_WithGlobals(
	Map("_TOOLTIP_CORNER_RADIUS", 14), _TAGE_SurfaceIsScaledAndItsCornerBounded))

_TAGE_ChipIsPaddedAndAbsentWithoutGlyph() {
	Badge := (W, H) => (B := TooltipGlyphBadge(W, H, 4, 1, 8), _TTK_Join([B.W, B.H, B.Zone]))
	AssertEqual("20,18,28", Badge(12, 16), "padded on both sides; the output starts a gap further")
	AssertEqual("9,18,17", Badge(1, 16), "the narrowest glyph still has a chip")
	AssertEqual("0,0,0", Badge(0, 16), "no glyph, no column and no gap")
}
Test("tooltip geometry: the glyph chip is padded, and absent without a glyph", _TAGE_ChipIsPaddedAndAbsentWithoutGlyph)

_TAGE_RowIsAsTallAsItsChipOnlyWhenItShowsOne() {
	AssertEqual(30, _TooltipRowContentH(20, "g", { H: 30 }))
	AssertEqual(20, _TooltipRowContentH(20, "g", { H: 10 }))
	AssertEqual(20, _TooltipRowContentH(20, "", { H: 30 }), "the chip of another row does not grow this one")
	AssertEqual("g", _TooltipItemGlyph({ Glyph: "g" }))
	AssertEqual("", _TooltipItemGlyph({}))
	AssertEqual("btw", _TooltipItemLabel({ TriggerLabel: "btw" }))
	AssertEqual("", _TooltipItemLabel({}))
}
Test("tooltip geometry: a row grows for its own chip only", _TAGE_RowIsAsTallAsItsChipOnlyWhenItShowsOne)

_TAGE_AnnotationsDimWithTheirRow() {
	global UI_HIGH_CONTRAST
	AssertEqual("AABBCC", _TooltipAnnotationColorHex("AABBCC", false))
	AssertEqual("707070", _TooltipAnnotationColorHex("AABBCC", true), "a dimmed row dims its annotations")
	UI_HIGH_CONTRAST := true
	AssertEqual("AABBCC", _TooltipAnnotationColorHex("AABBCC", false))
	AssertEqual("123456", _TooltipAnnotationColorHex("AABBCC", true), "a contrast theme uses its own dim colour")
	AssertEqual("norm cAABBCC s9", _TooltipAnnotationFont("AABBCC"))
}
Test("tooltip geometry: a row's annotations dim with its text", () => _TTK_WithGlobals(
	Map("UI_HIGH_CONTRAST", false, "_TOOLTIP_DIM_COLOR_HEX", "123456", "_TOOLTIP_LABEL_FONT_SIZE", 9),
	_TAGE_AnnotationsDimWithTheirRow))
