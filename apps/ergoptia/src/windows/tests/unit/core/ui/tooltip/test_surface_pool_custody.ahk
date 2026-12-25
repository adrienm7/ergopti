; tests/unit/core/ui/tooltip/test_surface_pool_custody.ahk

; ==============================================================================
; MODULE: Tooltip Surface Pool Custody Tests
; DESCRIPTION:
; Hidden borders are pooled and one hidden preview window is parked, so the next
; preview creates no window. These tests follow each window through the pool,
; the park, the reveal and the disposal: who holds it, in what order one is
; taken or evicted, and that a window already gone is never handed out.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A Gui stand-in that records its destruction.
class _TBPO_Window {
	__New(Name, Hwnd := 0, PoolKey := "", FailDestroy := false) {
		this.Name := Name
		this.Hwnd := Hwnd
		this.Destroyed := 0
		this.FailDestroy := FailDestroy
		if (PoolKey != "")
			this._TooltipPoolKey := PoolKey
	}

	Destroy() {
		if this.FailDestroy
			throw Error("injected refusal")
		this.Destroyed += 1
	}
}

; Runs a body over an empty pool and park, and puts the live ones back.
_TBPO_With(Body, Max := 8) {
	Stats := {}
	for Name in ["created", "reused", "destroyed", "pooled"] {
		Stats.%Name% := TooltipBorderPoolStats.%Name%
		TooltipBorderPoolStats.%Name% := 0
	}
	try _TTK_WithGlobals(Map("_TooltipBorderPool", Map(), "_TooltipBorderPoolOrder", [],
		"_TooltipParkedSurface", 0, "TOOLTIP_BORDER_POOL_MAX", Max), Body)
	finally {
		for Name, Value in Stats.OwnProps()
			TooltipBorderPoolStats.%Name% := Value
	}
}

; The pool as "key=names" in key order, then the eviction order, then the counters.
_TBPO_State() {
	global _TooltipBorderPool, _TooltipBorderPoolOrder
	Buckets := [], Order := []
	for Key, Bucket in _TooltipBorderPool {
		Names := []
		for Border in Bucket
			Names.Push(Border.Name)
		Buckets.Push(Key . "=" . _TTK_Join(Names))
	}
	for Border in _TooltipBorderPoolOrder
		Order.Push(Border.Name)
	return _TTK_Join(Buckets, " ") . " | " . _TTK_Join(Order) . " | pooled " . TooltipBorderPoolStats.pooled
		. " reused " . TooltipBorderPoolStats.reused . " destroyed " . TooltipBorderPoolStats.destroyed
}

_TBPO_Rect(Hwnd) {
	Rect := Buffer(16, 0)
	DllCall("User32\GetWindowRect", "Ptr", Hwnd, "Ptr", Rect, "Int")
	return _TTK_Join([NumGet(Rect, 0, "Int"), NumGet(Rect, 4, "Int"),
		NumGet(Rect, 8, "Int") - NumGet(Rect, 0, "Int"), NumGet(Rect, 12, "Int") - NumGet(Rect, 4, "Int")])
}





; ==============================
; ==============================
; ======= 2/ Border pool =======
; ==============================
; ==============================

_TBPO_KeyNamesTheWholeRing() {
	AssertEqual("100x40:14:64", _TooltipBorderPoolKey(100, 40, 14, 64))
}
Test("tooltip surface pool: a border's key is its size, corner and opacity", _TBPO_KeyNamesTheWholeRing)

_TBPO_OldestIsEvictedFirst() {
	A := _TBPO_Window("A", 0, "small"), B := _TBPO_Window("B", 0, "small"), C := _TBPO_Window("C", 0, "large")
	AssertTrue(_TooltipRecycleBorder(A) == true)
	AssertTrue(_TooltipRecycleBorder(B) == true)
	AssertEqual("small=A,B | A,B | pooled 2 reused 0 destroyed 0", _TBPO_State(), "the cap itself is allowed")
	AssertTrue(_TooltipRecycleBorder(C) == true)
	AssertEqual("large=C small=B | B,C | pooled 2 reused 0 destroyed 1", _TBPO_State())
	AssertEqual(1, A.Destroyed, "the oldest border made room")
	AssertEqual(0, B.Destroyed + C.Destroyed)
	AssertTrue(_TooltipRecycleBorder(_TBPO_Window("D", 0, "large")) == true)
	AssertEqual("large=C,D | C,D | pooled 2 reused 0 destroyed 2", _TBPO_State(), "an emptied size is forgotten")
}
Test("tooltip surface pool: the oldest border is evicted at the cap", () => _TBPO_With(_TBPO_OldestIsEvictedFirst, 2))

_TBPO_CapOfOneKeepsOne(Lines) {
	Body() {
		Stuck := _TBPO_Window("S", 0, "small", true)
		_TooltipRecycleBorder(Stuck)
		AssertEqual("small=S | S | pooled 1 reused 0 destroyed 0", _TBPO_State())
		AssertTrue(_TooltipRecycleBorder(_TBPO_Window("A", 0, "small")) == true, "the new one is pooled all the same")
		AssertEqual("small=A | A | pooled 1 reused 0 destroyed 0", _TBPO_State())
		AssertEqual(1, _TUBC_CountLines(Lines, "Could not destroy an evicted layered-border owner"))
		AssertTrue(_TooltipRecycleBorder(_TBPO_Window("B", 0, "small")) == true)
		AssertEqual("small=B | B | pooled 1 reused 0 destroyed 1", _TBPO_State())
	}
	_TBPO_With(Body, 1)
	AssertEqual(1, _TUBC_CountLines(Lines, "Could not destroy an evicted layered-border owner"),
		"only the refused destruction is logged")
}
Test("tooltip surface pool: an evicted border Windows keeps is logged", () => _TUBC_WithLog(_TBPO_CapOfOneKeepsOne))

_TBPO_UnpoolableBorderIsDestroyed() {
	global TOOLTIP_BORDER_POOL_MAX
	NoKey := _TBPO_Window("K")
	AssertTrue(_TooltipRecycleBorder(NoKey) == true, "destroyed, so settled")
	AssertEqual(1, NoKey.Destroyed)
	AssertTrue(_TooltipRecycleBorder(0) == false)
	Unreadable := _TBPO_Window("U", 0, "small")
	Unreadable.DeleteProp("Hwnd")
	AssertTrue(_TooltipRecycleBorder(Unreadable) == true)
	AssertEqual(1, Unreadable.Destroyed, "a border that cannot be hidden is not kept")
	Stuck := _TBPO_Window("S", 0, "", true)
	AssertTrue(_TooltipRecycleBorder(Stuck) == false, "a refused destruction is reported")
	TOOLTIP_BORDER_POOL_MAX := 0
	Off := _TBPO_Window("O", 0, "small")
	AssertTrue(_TooltipRecycleBorder(Off) == true)
	AssertEqual(1, Off.Destroyed)
	AssertEqual(" |  | pooled 0 reused 0 destroyed 3", _TBPO_State(), "nothing was pooled")
}
Test("tooltip surface pool: a border that cannot be pooled is destroyed", () => _TBPO_With(_TBPO_UnpoolableBorderIsDestroyed))

_TBPO_OnlyTheExactBorderIsRemoved() {
	global _TooltipBorderPool, _TooltipBorderPoolOrder
	A := _TBPO_Window("A", 0, "small"), B := _TBPO_Window("B", 0, "small")
	_TooltipBorderPool["small"] := [A, B], _TooltipBorderPoolOrder.Push(A, B)
	AssertTrue(_TooltipBorderPoolRemoveObject(_TBPO_Window("X", 0, "small")) == false, "an equal border is not that one")
	AssertTrue(_TooltipBorderPoolRemoveObject(_TBPO_Window("X", 0, "large")) == false)
	AssertTrue(_TooltipBorderPoolRemoveObject(_TBPO_Window("X")) == false)
	AssertTrue(_TooltipBorderPoolForgetOrder(_TBPO_Window("X", 0, "small")) == false)
	AssertEqual("small=A,B | A,B | pooled 0 reused 0 destroyed 0", _TBPO_State())
	AssertTrue(_TooltipBorderPoolRemoveObject(B) == true)
	AssertTrue(_TooltipBorderPoolForgetOrder(B) == true)
	AssertEqual("small=A | A | pooled 0 reused 0 destroyed 0", _TBPO_State())
	AssertTrue(_TooltipBorderPoolRemoveObject(A) == true)
	AssertEqual(0, _TooltipBorderPool.Count, "the last border takes its size with it")
	AssertTrue(_TooltipDestroyBorder(0) == false)
}
Test("tooltip surface pool: only the exact border leaves the pool", () => _TBPO_With(_TBPO_OnlyTheExactBorderIsRemoved))

_TBPO_ALiveBorderIsTakenAndMoved() {
	global _TooltipBorderPool, _TooltipBorderPoolOrder
	Live := Gui("-Caption +ToolWindow +E0x20")
	try {
		Live.Name := "live"
		Live._TooltipPoolKey := "small"
		_TooltipRecycleBorder(Live)
		Dead := _TBPO_Window("dead", 0x7FFFFFF1, "small"), NoWindow := _TBPO_Window("none", 0, "small")
		_TooltipRecycleBorder(Dead), _TooltipRecycleBorder(NoWindow)
		AssertEqual(0, _TooltipTakePooledBorder("large", 1, 2), "no border of that size")
		Size := StrSplit(_TBPO_Rect(Live.Hwnd), ",")
		Assert(_TooltipTakePooledBorder("small", 123, 77) == Live, "the borders whose window is gone are skipped")
		AssertEqual("123,77," . Size[3] . "," . Size[4], _TBPO_Rect(Live.Hwnd), "moved, not resized")
		AssertEqual("1,1", Dead.Destroyed . "," . NoWindow.Destroyed)
		AssertEqual(" |  | pooled 0 reused 1 destroyed 2", _TBPO_State())
		_TooltipBorderPool["small"] := []
		AssertEqual(0, _TooltipTakePooledBorder("small", 1, 2))
		AssertEqual(0, _TooltipBorderPool.Count, "an empty size is forgotten")
		AssertFalse(A_IsCritical)
	} finally Live.Destroy()
}
Test("tooltip surface pool: a pooled border is moved, and one whose window is gone skipped",
	() => _TBPO_With(_TBPO_ALiveBorderIsTakenAndMoved))

_TBPO_ReleaseEmptiesEverything() {
	global _TooltipParkedSurface
	A := _TBPO_Window("A", 0, "small"), B := _TBPO_Window("B", 0, "large"), Stuck := _TBPO_Window("S", 0, "large", true)
	_TooltipRecycleBorder(A), _TooltipRecycleBorder(B), _TooltipRecycleBorder(Stuck)
	Content := _TBPO_Window("content")
	_TooltipParkedSurface := { Generation: 1, ContentHwnds: [], Rows: [{ Gui: Content }], Border: 0, LlmPresented: 0 }
	AssertEqual(2, TooltipReleaseRenderResources(), "the count is of the borders destroyed")
	AssertEqual("1,1,1", _TTK_Join([A.Destroyed, B.Destroyed, Content.Destroyed]))
	AssertEqual(0, _TooltipParkedSurface)
	AssertEqual(" |  | pooled 0 reused 0 destroyed 2", _TBPO_State())
	AssertEqual(0, TooltipReleaseRenderResources())
}
Test("tooltip surface pool: the release destroys the pool and the parked window",
	() => _TBPO_With(_TBPO_ReleaseEmptiesEverything))





; ====================================
; ====================================
; ======= 3/ The parked window =======
; ====================================
; ====================================

_TBPO_Surface(Changes := Map(), Hwnd := 0x7FFFFFF1) {
	Row := { Gui: _TBPO_Window("content", Hwnd), W: 40, H: 20, Controls: [], Signature: "One" }
	Surface := { Gui: Row.Gui, Rows: [Row], Border: _TBPO_Window("border", 0, "small"), Generation: 1,
		ContentHwnds: [], BorderHwnds: [], LlmPresented: 0 }
	for Name, Value in Changes
		Surface.%Name% := Value
	return Surface
}

class _TBPO_GoneGui {
	Hwnd {
		get {
			throw Error(this.Message)
		}
	}
}

_TBPO_OnlyAPlainPreviewIsReusable() {
	Good := _TBPO_Surface()
	Assert(_TooltipReusableSurface(Good) == Good)
	AssertEqual(0, _TooltipReusableSurface(0))
	AssertEqual(0, _TooltipReusableSurface({ Border: 1 }), "no rows")
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(Map("Rows", 0))))
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(Map("Rows", []))), "its window was given away")
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(Map("Rows", [Good.Rows[1], Good.Rows[1]]))))
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(Map("Border", 0))))
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(Map("LlmPresented", { Kind: "loading" }))), "a prediction's window")
	for Name in ["Controls", "Signature"] {
		Surface := _TBPO_Surface()
		Surface.Rows[1].DeleteProp(Name)
		AssertEqual(0, _TooltipReusableSurface(Surface), "a row without its " . Name)
	}
	AssertEqual(0, _TooltipReusableSurface(_TBPO_Surface(, 0)), "a window already gone")
	Gone := _TBPO_GoneGui()
	Gone.Message := "Gui has no window."
	AssertTrue(_TooltipGuiHasWindow(Gone) == false)
	Gone.Message := "another failure"
	AssertThrows(() => _TooltipGuiHasWindow(Gone), "any other failure is not a missing window")
	AssertTrue(_TooltipGuiHasWindow({ Hwnd: 5 }) == true)
}
Test("tooltip surface pool: only a plain preview's window can be redrawn", _TBPO_OnlyAPlainPreviewIsReusable)

_TBPO_OneWindowIsParked() {
	global _TooltipParkedSurface
	First := _TBPO_Surface(), Second := _TBPO_Surface()
	AssertTrue(_TooltipParkSurface(_TBPO_Surface(Map("Border", 0))) == false)
	AssertTrue(_TooltipParkSurface(_TBPO_Surface(, DllCall("User32\GetDesktopWindow", "Ptr"))) == false,
		"a window still on screen is not parked")
	AssertEqual(0, _TooltipParkedSurface)
	Released := []
	_TTK_WithHooks(Map(LLM_NavEventOwner_ReleaseSurface, (Surface) => Released.Push(Surface == First)),
		() => _TooltipQueueSurfaceDisposal(First))
	AssertEqual("1", _TTK_Join(Released), "a parked surface leaves the navigation owner")
	_TooltipParkedSurface := 0
	AssertTrue(_TooltipParkSurface(First) == true)
	AssertTrue(_TooltipParkSurface(Second) == false, "the park holds one")
	Assert(_TooltipParkedSurface == First)
	Assert(_TooltipTakeParkedSurface("One") == First, "the same shape is taken")
	AssertEqual(0, _TooltipParkedSurface, "and belongs to that render alone")
	AssertEqual(0, _TooltipTakeParkedSurface("One"))
	AssertEqual(0, First.Rows[1].Gui.Destroyed)

	_TooltipParkSurface(Second)
	AssertEqual(0, _TooltipTakeParkedSurface("one"), "another signature, even by its case")
	AssertEqual(1, Second.Rows[1].Gui.Destroyed, "a window of another shape is destroyed")
	AssertEqual("small=border | border | pooled 1 reused 0 destroyed 0", _TBPO_State(), "its border is kept for reuse")
	AssertEqual(0, _TooltipParkedSurface)
}
Test("tooltip surface pool: one hidden preview is parked and taken by shape", () => _TBPO_With(_TBPO_OneWindowIsParked))

_TBPO_ARefusedCandidateIsGivenBack() {
	global _TooltipParkedSurface
	Visible := _TBPO_Surface()
	_TooltipReleaseCandidateRow({ ReuseFrom: Visible }, 1)
	AssertEqual(0, _TooltipParkedSurface, "a redraw of the visible window owns nothing")
	_TooltipReleaseCandidateRow(0, 1)
	_TooltipReleaseCandidateRow({ ReuseFrom: Visible, Parked: true }, 1)
	Assert(_TooltipParkedSurface == Visible, "a parked window goes back to the park")
	Fresh := _TBPO_Window("fresh")
	_TooltipReleaseCandidateRow({ Gui: Fresh, W: 1, H: 1 }, 1)
	AssertEqual(0, Fresh.Destroyed, "destroyed after the caller's turn, not in it")
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Fresh.Destroyed && A_TickCount < Deadline
		Sleep(5)
	AssertEqual(1, Fresh.Destroyed)
	_TooltipQueueSurfaceDisposal(0)
	Assert(_TooltipParkedSurface == Visible)
}
Test("tooltip surface pool: a refused candidate returns only what it owns",
	() => _TBPO_With(_TBPO_ARefusedCandidateIsGivenBack))

_TBPO_ReuseRowKeepsTheWindow() {
	Surface := _TBPO_Surface()
	Plan := { W: 90, H: 33, Signature: "One", BackColor: "112233", Controls: [] }
	Row := _TooltipReuseRow(Surface, Plan)
	Assert(Row.Gui == Surface.Rows[1].Gui && Row.Controls == Surface.Rows[1].Controls)
	Assert(Row.ReuseFrom == Surface && Row.Plan == Plan)
	AssertEqual("90,33,0,One,112233,1,1", _TTK_Join([Row.W, Row.H, Row.IsSep, Row.Signature, Row.BackColor,
		Row.ContentPrepared, Row.CornersApplied]))
	AssertEqual("40,20", Surface.Rows[1].W . "," . Surface.Rows[1].H, "the visible row is not changed yet")
	Row.Controls := ["extra"]
	AssertThrows(() => _TooltipApplyPlanInPlace(Row, 0, 0, 0), "another control set cannot be redrawn in place")
}
Test("tooltip surface pool: a reuse candidate borrows the window without changing it", _TBPO_ReuseRowKeepsTheWindow)





; ========================================
; ========================================
; ======= 4/ Reveal, hide, dispose =======
; ========================================
; ========================================

_TBPO_RevealReportsEachStep() {
	Marks := []
	_TBZ_Native.Reset()
	_TooltipRevealPreparedSurfaces({ Rows: [{ Gui: { Hwnd: 501 } }], Border: { Hwnd: 502 } }, _TBZ_Native, Marks)
	Labels := []
	for Mark in Marks
		Labels.Push(Mark.L)
	AssertEqual("reveal_content,reveal_paint,reveal_border", _TTK_Join(Labels), "the caller's breakdown names each step")
	_TBZ_Native.Reset()
	_TooltipRevealPreparedSurfaces({ Rows: [], Border: { Hwnd: 502 } }, _TBZ_Native)
	AssertEqual("top:502", _TBZ_Join(_TBZ_Native.Events))
	_TBZ_Native.Reset()
	_TooltipRevealPreparedSurfaces({ Rows: [{ Gui: { Hwnd: 501 } }], Border: 0 }, _TBZ_Native)
	AssertEqual("top:501,paint:501", _TBZ_Join(_TBZ_Native.Events))
	_TBZ_Native.Reset(501)
	AssertThrows(() => _TooltipRevealPreparedSurfaces({ Rows: [{ Gui: { Hwnd: 501 } }], Border: { Hwnd: 502 } }, _TBZ_Native))
	AssertEqual("top:501", _TBZ_Join(_TBZ_Native.Events), "a refused content shows no border alone")
	AssertTrue(_TooltipRevealNative.ShowOnTop(0) == false)
	AssertTrue(_TooltipRevealNative.PaintNow(0) == false)
}
Test("tooltip surface pool: the reveal names its steps and stops at a refusal", _TBPO_RevealReportsEachStep)

_TBPO_HideThenDispose() {
	global _TooltipBorderPool
	Content := Gui("-Caption +ToolWindow +E0x20"), Border := Gui("-Caption +ToolWindow +E0x20")
	Border.Name := "border"
	Border._TooltipPoolKey := "small"
	IsVisible := (Hwnd) => DllCall("User32\IsWindowVisible", "Ptr", Hwnd, "Int")
	Exists := (Hwnd) => DllCall("User32\IsWindow", "Ptr", Hwnd, "Int")
	try {
		ContentHwnd := Content.Hwnd, BorderHwnd := Border.Hwnd
		for Hwnd in [ContentHwnd, BorderHwnd]
			AssertTrue(_TooltipRevealNative.ShowOnTop(Hwnd) == true)
		AssertEqual("1,1", IsVisible(ContentHwnd) . "," . IsVisible(BorderHwnd))
		Surface := _TooltipCreateDetachedSurface({ Gui: Content, W: 10, H: 10 }, 1)
		Surface.Border := Border
		_TooltipHideSurfaceObjects(0)
		_TooltipHideSurfaceObjects(Surface)
		AssertEqual("0,0", IsVisible(ContentHwnd) . "," . IsVisible(BorderHwnd), "both windows are hidden at once")
		AssertEqual("1,1", Exists(ContentHwnd) . "," . Exists(BorderHwnd))
		_TooltipDisposeRetired(0)
		_TooltipDisposeRetired(Surface)
		AssertEqual("0,1", Exists(ContentHwnd) . "," . Exists(BorderHwnd), "the content is destroyed, the border pooled")
		AssertEqual("small=border | border | pooled 1 reused 0 destroyed 0", _TBPO_State())
		Content := Gui("-Caption +ToolWindow +E0x20")
		ContentHwnd := Content.Hwnd
		Released := []
		_TTK_WithHooks(Map(LLM_NavEventOwner_ReleaseSurface, (Surface) => Released.Push(Surface.Border)),
			() => _TooltipDisposeRetired({ ContentHwnds: [ContentHwnd], Rows: [], Border: 0 }))
		AssertEqual("0,0", Exists(ContentHwnd) . "," . _TTK_Join(Released), "a window without its row is destroyed too")
	} finally {
		try Content.Destroy()
		Border.Destroy()
	}
}
Test("tooltip surface pool: a retired surface is hidden, then its content destroyed",
	() => _TBPO_With(_TBPO_HideThenDispose))

_TBPO_ABrokenRecordIsLogged(Lines) {
	_TTK_WithGlobals(Map("_LOGGER_WARN_ENABLED", true), () => (_TooltipDisposeRetired({ Generation: 5, Border: 0 }),
		_TooltipDisposeRetired({ Border: 0 })))
	AssertEqual("1,1", _TUBC_CountLines(Lines, "Deferred tooltip teardown failed for generation 5: ") . ","
		. _TUBC_CountLines(Lines, "Deferred tooltip teardown failed for generation 0: "))
}
Test("tooltip surface pool: a record that cannot be taken down is logged", () => _TUBC_WithLog(_TBPO_ABrokenRecordIsLogged))

_TBPO_PreparedContentIsShapedAndMoved() {
	global _TooltipBorderPool
	Window := Gui("-Caption +ToolWindow +E0x20 -DPIScale")
	Unit := (Value) => Round(Value * A_ScreenDPI / 96)
	try {
		Row := { Gui: Window, W: 120, H: 50 }
		Squared := []
		_TTK_WithHooks(Map(_TooltipDisableDwmRounding, (Hwnd) => Squared.Push(Hwnd)),
			() => AssertTrue(_TooltipPrepareContent(Row) == true))
		AssertEqual(Window.Hwnd, _TTK_Join(Squared), "Windows' own corner rounding is turned off")
		AssertTrue(Row.ContentPrepared == true && Row.CornersApplied == true)
		AssertFalse(DllCall("User32\IsWindowVisible", "Ptr", Window.Hwnd, "Int"), "prepared while hidden")
		Box := Buffer(16, 0)
		DllCall("User32\GetWindowRgnBox", "Ptr", Window.Hwnd, "Ptr", Box, "Int")
		AssertEqual("0,0," . Unit(120) . "," . Unit(50), _TTK_Join([NumGet(Box, 0, "Int"), NumGet(Box, 4, "Int"),
			NumGet(Box, 8, "Int"), NumGet(Box, 12, "Int")]), "the window is clipped to its rounded region")
		AssertTrue(_TooltipPositionPreparedContent(Row, 31, 47) == true)
		AssertEqual("31,47,120,50", _TBPO_Rect(Window.Hwnd), "moved, not resized")
		; Already prepared: the size of the row is not applied a second time.
		Row.W := 300
		AssertTrue(_TooltipPrepareContent(Row) == true)
		AssertEqual("31,47,120,50", _TBPO_Rect(Window.Hwnd))
		Thin := { Gui: Window, W: 1, H: 1 }
		_TooltipApplyStackedCorners(Thin)
		AssertTrue(Thin.CornersApplied == true, "one pixel is a window")
		Fresh := { Gui: Window, W: 80, H: 40 }
		_TooltipPositionPreparedContent(Fresh, 5, 6)
		AssertTrue(Fresh.ContentPrepared == true, "a row not prepared yet is, before it moves")
		AssertEqual("5,6,80,40", _TBPO_Rect(Window.Hwnd))
		Flat := { Gui: Window, W: 0, H: 50 }
		_TooltipApplyStackedCorners(Flat)
		AssertFalse(Flat.HasOwnProp("CornersApplied"), "a window without width has no corners")
		Flat := { Gui: Window, W: 50, H: 0 }
		_TooltipApplyStackedCorners(Flat)
		AssertFalse(Flat.HasOwnProp("CornersApplied"))
	} finally Window.Destroy()
	AssertThrows(() => _TooltipPrepareContent(0), "a row is required")
	AssertEqual("", _TooltipApplyStackedCorners(0))
	AssertThrows(() => _TooltipPositionPreparedContent({ Gui: { Hwnd: 0x7FFFFFF1 }, ContentPrepared: true }, 1, 1),
		"a window that cannot be moved is an error")
}
Test("tooltip surface pool: a prepared window is shaped once, then only moved",
	() => _TTK_WithGlobals(Map("_TOOLTIP_CORNER_RADIUS", 14), _TBPO_PreparedContentIsShapedAndMoved))





; ====================================
; ====================================
; ======= 5/ Building a border =======
; ====================================
; ====================================

_TBPO_BorderBuildIsExclusive() {
	global _TooltipBorderGdiBusy, _TooltipBorderGdiCleanupDebt
	AssertEqual("", _TooltipBuildBorder(0, 0, 0, 20), "no width, no border")
	AssertEqual("", _TooltipBuildBorder(0, 0, 20, 0), "no height, no border")
	AssertEqual("", _TooltipBuildBorder(0, 0, -20, -20))
	AssertFalse(_TooltipBorderGdiBusy, "a refused build lets the next one start")
	Target := _TBPO_Window("target", 0, "other")
	_TooltipBorderGdiBusy := true
	AssertEqual("", _TooltipBuildBorder(0, 0, 40, 20))
	AssertThrows(() => _TooltipBuildBorder(0, 0, 40, 20, Target), "a visible ring cannot keep its old size silently")
	AssertTrue(_TooltipBorderGdiBusy, "the build in progress keeps its turn")
	_TooltipBorderGdiBusy := false

	_TooltipBorderGdiCleanupDebt := Map("bitmap", 0x7FFFFFF1)
	AssertThrows(() => _TooltipBuildBorder(0, 0, 40, 20), "an unfreed bitmap blocks another one")
	Assert(_TooltipBorderGdiCleanupDebt is Map)
	AssertFalse(_TooltipBorderGdiBusy)
	_TooltipBorderGdiCleanupDebt := Map("bitmap", 0)
	Border := _TooltipBuildBorder(12, 34, 40, 20)
	try {
		AssertEqual(0, _TooltipBorderGdiCleanupDebt, "a settled debt is forgotten")
		Geometry := _TooltipSurfaceGeometry(40, 20, A_ScreenDPI / 96)
		AssertEqual("12,34," . Geometry.W . "," . Geometry.H, _TBPO_Rect(Border.Hwnd))
		AssertEqual(Geometry.W . "x" . Geometry.H . ":" . Geometry.Diam . ":153", Border._TooltipPoolKey,
			"six tenths of the opacity is 153 of 255")
		AssertEqual(1, TooltipBorderPoolStats.created)
		_TooltipBorderGdiBusy := true
		Assert(_TooltipBuildBorder(15, 36, 40, 20, Border) == Border, "the same size only moves: nothing is drawn")
		_TooltipBorderGdiBusy := false
		AssertEqual("15,36," . Geometry.W . "," . Geometry.H, _TBPO_Rect(Border.Hwnd))
		Assert(_TooltipBuildBorder(16, 37, 60, 30, Border) == Border, "another size repaints the same window")
		Larger := _TooltipSurfaceGeometry(60, 30, A_ScreenDPI / 96)
		AssertEqual("16,37," . Larger.W . "," . Larger.H, _TBPO_Rect(Border.Hwnd))
		AssertEqual(Larger.W . "x" . Larger.H . ":" . Larger.Diam . ":153", Border._TooltipPoolKey)
		AssertEqual(1, TooltipBorderPoolStats.created)
	} finally Border.Destroy()
}
Test("tooltip surface pool: one border is built at a time, and none over a debt", () => _TBPO_With(
	() => _TTK_WithGlobals(Map("_TooltipBorderGdiBusy", false, "_TooltipBorderGdiCleanupDebt", 0,
		"_TOOLTIP_BORDER_ALPHA", 0.6, "_TOOLTIP_CORNER_RADIUS", 14), _TBPO_BorderBuildIsExclusive)))

; What a build draws and hands back, with the drawing itself replaced.
_TBPO_BorderBuildSteps() {
	global _TooltipBorderGdiCleanupDebt, _TooltipBorderGdiBusy
	Steps := [], Receipts := [], Freed := true
	Release := (Receipt, *) => (Receipts.Push(Receipt.Clone()), _TBPO_FreeBorder(Receipt), Freed)
	_TTK_WithHooks(Map(
		_TooltipRasterizeBorderRing, (Dc, Geometry, *) => Steps.Push("ring " . (Dc != 0) . " " . Geometry.W . "x"
			. Geometry.H . ":" . Geometry.Diam),
		_TooltipFixBorderAlpha, (Pixels, W, H, Diam, Color) => Steps.Push(Format("alpha {} {}x{}:{} {:08X}", Pixels != 0,
			W, H, Diam, Color)),
		_TooltipDisableDwmRounding, (Hwnd) => Steps.Push("squared " . (Hwnd != 0)),
		_TooltipDpiScale, () => 1, _TooltipBorderGdiRelease, Release), Body)
	Body() {
		Border := _TooltipBuildBorder(1, 2, 40, 20)
		Border.Destroy()
		AssertEqual("ring 1 40x20:14,alpha 1 40x20:14 99999999,squared 1", _TTK_Join(Steps),
			"ring, then its colour with the opacity in all four channels")
		AssertEqual(1, Receipts.Length)
		AssertEqual("0,1,1,1,1", _TTK_Join([Receipts[1]["screen_dc"], Receipts[1]["bitmap"] != 0,
			Receipts[1]["memory_dc"] != 0, Receipts[1]["old_bitmap"] != 0, Receipts[1]["bitmap_selected"]]),
			"the receipt names all that is still held")
		AssertEqual(0, _TooltipBorderGdiCleanupDebt)
		Freed := false
		AssertThrows(() => _TooltipBuildBorder(1, 2, 40, 20), "a border whose handles were refused is not shown")
		Assert(_TooltipBorderGdiCleanupDebt is Map, "they stay owed")
		AssertFalse(_TooltipBorderGdiBusy)
	}
}

_TBPO_FreeBorder(Receipt) {
	Native := _TooltipBorderGdiNative
	Native.SelectObject(Receipt["memory_dc"], Receipt["old_bitmap"])
	Native.DeleteObject(Receipt["bitmap"]), Native.DeleteDC(Receipt["memory_dc"])
}
Test("tooltip surface pool: a border is ringed, coloured and its handles returned", () => _TBPO_With(
	() => _TTK_WithGlobals(Map("_TooltipBorderGdiBusy", false, "_TooltipBorderGdiCleanupDebt", 0,
		"_TOOLTIP_BORDER_ALPHA", 0.6, "_TOOLTIP_CORNER_RADIUS", 14), _TBPO_BorderBuildSteps)))

; The colour goes to what the ring painted, and is looked for only where a ring
; can be: whole edge rows, the corner columns beside them, the two edge columns.
_TBPO_ColourGoesToTheRing() {
	static PAINTED := 1, COLOUR := 0x40404040
	Map8 := (W, H, Diam, Fill) => _TBPO_Coloured(W, H, Diam, Fill, COLOUR)
	AssertEqual("######## ###..### ###..### #......# #......# ###..### ###..### ########", Map8(8, 8, 3, PAINTED))
	AssertEqual("##### #...# #####", Map8(5, 3, 0, PAINTED), "square corners")
	AssertEqual("#", Map8(1, 1, 0, PAINTED))
	AssertEqual("..... ..... .....", Map8(5, 3, 2, 0), "what GDI left transparent stays so")
	Untouched := Buffer(16, 7)
	_TooltipFixBorderAlpha(Untouched.Ptr, 0, 2, 0, COLOUR), _TooltipFixBorderAlpha(Untouched.Ptr, 2, 0, 0, COLOUR)
	loop 4
		AssertEqual(0x07070707, NumGet(Untouched, (A_Index - 1) * 4, "UInt"), "no size, no pixel")
}

_TBPO_Coloured(W, H, Diam, Fill, Colour) {
	Pixels := Buffer(W * H * 4 + 32, 0)
	loop W * H
		NumPut("UInt", Fill, Pixels, 12 + A_Index * 4)
	_TooltipFixBorderAlpha(Pixels.Ptr + 16, W, H, Diam, Colour)
	Out := ""
	loop W * H
		Out .= (A_Index > 1 && Mod(A_Index, W) == (W == 1 ? 0 : 1) ? " " : "")
			. (NumGet(Pixels, 12 + A_Index * 4, "UInt") == Colour ? "#" : ".")
	AssertEqual(0, NumGet(Pixels, 12, "UInt") + NumGet(Pixels, 16 + W * H * 4, "UInt"), "nothing outside the bitmap")
	return Out
}
Test("tooltip surface pool: only the ring's own pixels are coloured", _TBPO_ColourGoesToTheRing)
