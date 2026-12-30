; tests/unit/core/ui/tooltip/test_lifecycle_plan_deadlines.ahk

; ==============================================================================
; MODULE: Tooltip Lifecycle Plan Deadline Tests
; DESCRIPTION:
; A preview hides a beat before the expansion it announces stops firing. These
; tests pin how durations become deadlines (shortened, floored, per row or one
; for the stack), what an expired row does at its exact millisecond, and who
; owns the surface when two renders compete.
; ==============================================================================

#Requires AutoHotkey v2.0

_TLPB_With(Body) {
	return () => _TTK_WithGlobals(
		Map("_TOOLTIP_TIMEOUT_DECREMENT_SEC", 0.2, "_TOOLTIP_TIMEOUT_FLOOR_SEC", 0.05), Body)
}

; A plan as text: active, exact timer, the deadlines "origin+duration", then the
; destacked rows "text@origin+duration", or "-" when no row leaves on its own.
_TLPB_Plan(Items, DurationSec := 0) {
	Plan := _TooltipCreateLifecyclePlan(Items, DurationSec, 5000)
	Deadlines := []
	for Item in Plan.DeadlineItems
		Deadlines.Push(Item.ExpireOriginTick . "+" . Item.ExpireDurationMs)
	Rows := []
	if IsObject(Plan.DequeueItems)
		for Item in Plan.DequeueItems
			Rows.Push(Item.Text . "@" . Item.ExpireOriginTick . "+" . Item.ExpireDurationMs)
	if !IsObject(Plan.DequeueItems)
		AssertEqual(0, Plan.DequeueItems, "no row leaves on its own")
	return (Plan.DequeueActive ? "active" : "idle") . (Plan.ArmExactDeadline ? " exact" : "")
		. " [" . _TTK_Join(Deadlines) . "] " . (IsObject(Plan.DequeueItems) ? _TTK_Join(Rows) : "-")
}





; =============================================
; =============================================
; ======= 1/ Durations become deadlines =======
; =============================================
; =============================================

_TLPB_OneDeadlineForTheStack() {
	AssertEqual("idle [] -", _TLPB_Plan([{ Text: "a" }]), "no duration, no deadline")
	AssertEqual("active [5000+800] -", _TLPB_Plan([{ Text: "a", DurationSec: 1 }, { Text: "b", DurationSec: 1 }]),
		"equal durations hide the stack at once, shortened by the decrement")
	AssertEqual("active [5000+1800] -", _TLPB_Plan([{ Text: "a", DurationSec: 0 }, { Text: "b", DurationSec: 2 }]),
		"a row without a duration does not make the durations differ")
	AssertEqual("active [5000+1800] -", _TLPB_Plan([{ Text: "a" }, { Text: "b", DurationSec: 2 }]))
	AssertEqual("active [5000+1800] -", _TLPB_Plan([{ Text: "a", DurationSec: 2 }, { Text: "b", DurationSec: 0 }]))
	AssertEqual("active [5000+1800] -", _TLPB_Plan([{ Text: "a", DurationSec: 2 }, { Text: "b" }]))
	AssertEqual("active [5000+2800] -", _TLPB_Plan([{ Text: "a" }], 3), "the caller's own duration")
	AssertEqual("active [5000+800] -", _TLPB_Plan([{ Text: "a", DurationSec: 1 }], 3), "the shorter of the two")
	AssertEqual("active [5000+1800] -", _TLPB_Plan([{ Text: "a", DurationSec: 3 }], 2))
	AssertEqual("active [5000+50] -", _TLPB_Plan([{ Text: "a", DurationSec: 0.1 }]), "never below the floor")
	AssertEqual("active [5000+50] -", _TLPB_Plan([{ Text: "a", DurationSec: 0.25 }]))
	AssertEqual("active [5000+60] -", _TLPB_Plan([{ Text: "a", DurationSec: 0.26 }]))
}
Test("tooltip lifecycle: equal durations give the stack one shortened deadline",
	_TLPB_With(_TLPB_OneDeadlineForTheStack))

_TLPB_EachRowItsOwnDeadline() {
	AssertEqual("active exact [5000+800,5000+1800] a@5000+800,b@5000+1800,c@5000+0",
		_TLPB_Plan([{ Text: "a", DurationSec: 1 }, { Text: "b", DurationSec: 2 }, { Text: "c" }]),
		"different durations destack row by row; a row without one stays")
	AssertEqual("active exact [5000+50,5000+1800] a@5000+50,b@5000+1800",
		_TLPB_Plan([{ Text: "a", DurationSec: 0.1 }, { Text: "b", DurationSec: 2 }]))
	AssertEqual("active exact [900+700] a@900+700",
		_TLPB_Plan([{ Text: "a", DurationSec: 9, ExpireOriginTick: 900, ExpireDurationMs: 700 }]),
		"the engine's own deadline is kept exactly")
	AssertEqual("active exact [900+700,5000+800] a@900+700,b@5000+800,c@5000+0",
		_TLPB_Plan([{ Text: "a", ExpireOriginTick: 900, ExpireDurationMs: 700 }, { Text: "b", DurationSec: 1 },
			{ Text: "c" }]), "rows beside it keep their own duration")
	AssertEqual("active exact [900+1] a@900+1,b@5000+0",
		_TLPB_Plan([{ Text: "a", ExpireOriginTick: 900, ExpireDurationMs: 1 }, { Text: "b" }]),
		"one millisecond is a deadline, and the row after it has its own origin")
	AssertEqual("active [] a@900+0", _TLPB_Plan([{ Text: "a", ExpireOriginTick: 900, ExpireDurationMs: 0 }]),
		"an unlimited row arms no exact timer")
	AssertEqual("active exact [5000+800] a@5000+800",
		_TLPB_Plan([{ Text: "a", DurationSec: 1, ExpireDurationMs: 700 }]),
		"a deadline without its origin cannot be used")
}
Test("tooltip lifecycle: different durations give each row its deadline",
	_TLPB_With(_TLPB_EachRowItsOwnDeadline))

_TLPB_RowsAreCopied() {
	Item := { Text: "a", ColorHex: "FF0000", DurationSec: 1 }
	Plan := _TooltipCreateLifecyclePlan([Item, { Text: "b", DurationSec: 2 }], 0, 5000)
	AssertEqual("FF0000", Plan.DequeueItems[1].ColorHex, "the copy keeps every field of the row")
	AssertFalse(Item.HasOwnProp("ExpireDurationMs"), "the caller's row is not changed")
	Assert(Plan.DequeueItems[1] == Plan.DeadlineItems[1], "one copy serves both lists")
}
Test("tooltip lifecycle: the plan stamps copies of the rows", _TLPB_With(_TLPB_RowsAreCopied))





; ===========================================
; ===========================================
; ======= 2/ At the exact millisecond =======
; ===========================================
; ===========================================

_TLPB_BoundsAt(NowTick, Rows) {
	Items := []
	for Row in Rows
		Items.Push({ ExpireOriginTick: Row[1], ExpireDurationMs: Row[2] })
	Bounds := _TooltipLifecycleDeadlineBounds({ DeadlineItems: Items }, NowTick)
	return (Bounds.Expired ? "expired " : "live ") . Bounds.EarliestMs . ".." . Bounds.LatestMs
}

_TLPB_BoundsAreTheRemainders() {
	Rows := [[1000, 500], [1000, 300], [1000, 900], [1000, 400]]
	AssertEqual("live 1..601", _TLPB_BoundsAt(1299, Rows), "one millisecond before the first one")
	AssertEqual("expired 100..600", _TLPB_BoundsAt(1300, Rows), "at its millisecond it is expired, the others remain")
	AssertEqual("live 0..0", _TLPB_BoundsAt(1300, []))
	for NoPlan in [0, {}] {
		Bounds := _TooltipLifecycleDeadlineBounds(NoPlan, 1300)
		AssertEqual("0,0,0", _TTK_Join([Bounds.Expired, Bounds.EarliestMs, Bounds.LatestMs]), "no plan, no deadline")
	}
	Live := _TooltipLifecycleDeadlineBounds({ DeadlineItems: [{ ExpireOriginTick: A_TickCount, ExpireDurationMs: 60000 }] })
	Assert(Live.LatestMs > 50000 && Live.LatestMs <= 60000, "without a tick the bounds are read now")
}
Test("tooltip lifecycle: the bounds are the first and last remainders", _TLPB_BoundsAreTheRemainders)

_TLPB_ExpiredRowsLeave() {
	Texts := (Items, Now?) => (Out := [], _TLPB_PushTexts(_TooltipFilterUnexpiredDeadlineItems(Items, Now?), Out),
		_TTK_Join(Out))
	Items := [{ Text: "short", ExpireOriginTick: 1000, ExpireDurationMs: 100 }, "plain",
		{ Text: "free", ExpireOriginTick: 1000, ExpireDurationMs: 0 }, { Text: "half", ExpireDurationMs: 1 },
		{ Text: "long", ExpireOriginTick: 1000, ExpireDurationMs: 200 }]
	AssertEqual("short,plain,free,half,long", Texts(Items, 1099))
	AssertEqual("plain,free,half,long", Texts(Items, 1100), "a row leaves at its exact millisecond")
	AssertEqual("plain,free,half", Texts(Items, 1200), "only a complete deadline can expire")
	AssertTrue(_TooltipAbsoluteDeadlinesStillLive(Items, 1099) == true)
	AssertTrue(_TooltipAbsoluteDeadlinesStillLive(Items, 1100) == false, "one expired row is enough")
	AssertTrue(_TooltipAbsoluteDeadlinesStillLive([], 1100) == true)
	Now := A_TickCount
	Recent := [{ Text: "gone", ExpireOriginTick: Now, ExpireDurationMs: 1 },
		{ Text: "here", ExpireOriginTick: Now, ExpireDurationMs: 60000 }]
	while A_TickCount < Now + 1
		Sleep(1)
	AssertEqual("here", Texts(Recent), "without a tick the deadlines are read now")
	AssertTrue(_TooltipAbsoluteDeadlinesStillLive(Recent) == false)
}

_TLPB_PushTexts(Items, Out) {
	for Item in Items
		Out.Push(IsObject(Item) ? Item.Text : Item)
}
Test("tooltip lifecycle: a row leaves at the millisecond of its deadline", _TLPB_ExpiredRowsLeave)





; ================================================
; ================================================
; ======= 3/ Which render owns the surface =======
; ================================================
; ================================================

_TLPB_OnlyTheExactOwnerMatches() {
	Surface := { Generation: 4 }
	Twin := { Generation: 4 }
	AssertTrue(_TooltipSurfaceOwnerMatches(4, 4, Surface, Surface) == true)
	AssertFalse(_TooltipSurfaceOwnerMatches(4, 5, Surface, Surface), "a newer render was reserved")
	AssertFalse(_TooltipSurfaceOwnerMatches(4, 4, Surface, Twin), "another surface of the same generation")
	AssertFalse(_TooltipSurfaceOwnerMatches(4, 4, 0, Surface))
	AssertFalse(_TooltipSurfaceOwnerMatches(4, 4, Surface, 0))
	AssertFalse(_TooltipSurfaceOwnerMatches(5, 5, Surface, Surface), "the surface was drawn by an older render")
	AssertTrue(_TooltipRequestOwnerMatches(-1, 7) == true, "a direct render has no request to lose")
	AssertTrue(_TooltipRequestOwnerMatches(7, 7) == true)
	AssertFalse(_TooltipRequestOwnerMatches(6, 7))
	AssertFalse(_TooltipRequestOwnerMatches(0, 7))
}
Test("tooltip lifecycle: only the exact surface and request own the screen", _TLPB_OnlyTheExactOwnerMatches)

_TLPB_TheWinnerRetiresTheVisibleSurface() {
	Visible := { Name: "visible" }, Candidate := { Name: "candidate" }
	Won := _TooltipChoosePreparedSurface(3, 3, Visible, Candidate)
	AssertTrue(Won.Committed == true)
	Assert(Won.Active == Candidate && Won.Retired == Visible)
	Lost := _TooltipChoosePreparedSurface(2, 3, Visible, Candidate)
	AssertTrue(Lost.Committed == false)
	Assert(Lost.Active == Visible)
	AssertEqual(0, Lost.Retired)
}
Test("tooltip lifecycle: the winning render retires the visible surface", _TLPB_TheWinnerRetiresTheVisibleSurface)

_TLPB_ADetachedSurfaceOwnsItsWindow() {
	Row := { Gui: { Hwnd: 501 }, W: 40, H: 20 }
	Surface := _TooltipCreateDetachedSurface(Row, 9, { X: 3, Y: 4 })
	Assert(Surface.Gui == Row.Gui && Surface.Rows[1] == Row)
	AssertEqual("1,501,1,0,0,9,0,0", _TTK_Join([Surface.Rows.Length, Surface.ContentHwnds[1], Surface.ContentHwnds.Length,
		Surface.BorderHwnds.Length, Surface.Border, Surface.Generation, Surface.LlmPresented, Surface.DecisionItems.Length]))
	AssertEqual("3.0,4.0", _TTK_XY(Surface.Pos))
	AssertEqual(0, Surface.Anchor)
	Lost := _TooltipCreateDetachedSurface({ Gui: {} }, 1)
	AssertEqual(0, Lost.ContentHwnds.Length, "a window already gone leaves no handle to destroy")
	AssertEqual(0, Lost.Pos)
}
Test("tooltip lifecycle: a detached surface owns its row's window", _TLPB_ADetachedSurfaceOwnsItsWindow)
