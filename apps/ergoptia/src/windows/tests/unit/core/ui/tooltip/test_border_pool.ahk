; tests/unit/core/ui/tooltip/test_border_pool.ahk

; ==============================================================================
; MODULE: Tooltip Border Pool Regression Tests
; DESCRIPTION:
; Proves ordinary tooltip updates reuse one immutable layered-border surface
; instead of rebuilding its Gui, DIB, DC and pen. The test makes 100 real
; updates, tracks exact pool ownership, bounds GDI growth and exercises terminal
; cleanup plus pool-cap eviction. The cost is held as work, windows and GDI objects
; made: bench-ahk-keystroke.cjs reports the times.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Native helpers ========
; ==================================
; ==================================

_TBP_AssertNativeRect(Hwnd, X, Y, W, H) {
	Rect := Buffer(16, 0)
	AssertTrue(DllCall("User32\GetWindowRect", "Ptr", Hwnd, "Ptr", Rect, "Int"),
		"native border geometry must be readable before comparing coordinates")
	AssertEqual(X, NumGet(Rect, 0, "Int"), "native border left must match the requested position")
	AssertEqual(Y, NumGet(Rect, 4, "Int"), "native border top must match the requested position")
	AssertEqual(X + Round(W * A_ScreenDPI / 96), NumGet(Rect, 8, "Int"),
		"native border right must preserve the requested physical width")
	AssertEqual(Y + Round(H * A_ScreenDPI / 96), NumGet(Rect, 12, "Int"),
		"native border bottom must preserve the requested physical height")
}

_TBP_GdiCount() {
	return DllCall("User32\GetGuiResources", "Ptr",
		DllCall("Kernel32\GetCurrentProcess", "Ptr"),
		"UInt", 0, "UInt")
}





; =========================================================
; =========================================================
; ======= 2/ Reuse, bounded work and exact cleanup ========
; =========================================================
; =========================================================

_TBP_OrdinaryUpdatesReuseOneBorder() {
	global TOOLTIP_BORDER_POOL_MAX
	SavedMax := TOOLTIP_BORDER_POOL_MAX
	TooltipReleaseRenderResources()
	CreatedBefore := TooltipBorderPoolStats.created
	ReusedBefore := TooltipBorderPoolStats.reused
	DestroyedBefore := TooltipBorderPoolStats.destroyed
	GdiBefore := _TBP_GdiCount()
	FirstHwnd := 0
	try {
		TOOLTIP_BORDER_POOL_MAX := 8
		First := _TooltipBuildBorder(10, 10, 260, 48)
		AssertTrue(IsObject(First), "the real layered border must be created")
		FirstHwnd := First.Hwnd
		_TBP_AssertNativeRect(FirstHwnd, 10, 10, 260, 48)
		AssertTrue(_TooltipRecycleBorder(First),
			"the detached border must enter the bounded pool")

		Loop 100 {
			Border := _TooltipBuildBorder(10 + A_Index, 20, 260, 48)
			AssertEqual(FirstHwnd, Border.Hwnd,
				"ordinary same-size updates must reuse the exact layered window")
			AssertTrue(_TooltipRecycleBorder(Border))
			; Check the real HWND: identity alone accepts a missing move.
			_TBP_AssertNativeRect(FirstHwnd, 10 + A_Index, 20, 260, 48)
		}

		AssertEqual(1, TooltipBorderPoolStats.created - CreatedBefore,
			"100 same-size updates must allocate exactly one layered border")
		AssertEqual(100, TooltipBorderPoolStats.reused - ReusedBefore,
			"every update after warmup must be a pool hit")
		AssertEqual(1, TooltipBorderPoolStats.pooled,
			"the exact reusable owner must be hidden in the pool")
		Assert(_TBP_GdiCount() <= GdiBefore + 2,
			"warm pooled updates must not accumulate GDI handles")

		AssertEqual(1, TooltipReleaseRenderResources(),
			"terminal cleanup must destroy the one pooled border")
		AssertEqual(0, TooltipBorderPoolStats.pooled)
		AssertEqual(1, TooltipBorderPoolStats.destroyed - DestroyedBefore)
		AssertFalse(DllCall("User32\IsWindow", "Ptr", FirstHwnd, "Int"),
			"cleanup must destroy the retained native layered window")
		FirstHwnd := 0
	} finally {
		TooltipReleaseRenderResources()
		TOOLTIP_BORDER_POOL_MAX := SavedMax
		if FirstHwnd && DllCall("User32\IsWindow", "Ptr", FirstHwnd, "Int")
			try DllCall("User32\DestroyWindow", "Ptr", FirstHwnd)
	}
}

Test("tooltip border: 100 ordinary updates reuse one bounded GDI owner (tooltip-present-layered-reallocation)",
	_TBP_OrdinaryUpdatesReuseOneBorder)

_TBP_CompletePresentPreparationReusesItsBorder() {
	TooltipReleaseRenderResources()
	ReusedBefore := TooltipBorderPoolStats.reused
	CreatedBefore := TooltipBorderPoolStats.created
	GdiWarm := 0
	try {
		Loop 100 {
			Row := _TooltipBuildGui([{
				Text: "ordinary tooltip update",
				ColorHex: "6A5ACD",
				DurationSec: 1.0
			}])
			Surface := _TooltipCreateDetachedSurface(Row, A_Index)
			Pos := _TooltipClampToScreen(120, 120, Row.W, Row.H)
			_TooltipPositionPreparedContent(Row, Pos.X, Pos.Y)
			_TooltipApplyStackedCorners(Row)
			Surface.Border := _TooltipBuildBorder(
				Pos.X, Pos.Y, Row.W, Row.H)
			if Surface.Border
				Surface.BorderHwnds := [Surface.Border.Hwnd]
			_TooltipDisposeRetired(Surface)
			if A_Index == 1
				GdiWarm := _TBP_GdiCount()
		}
		AssertEqual(1, TooltipBorderPoolStats.created - CreatedBefore,
			"100 complete preparations must draw the border once")
		AssertEqual(99, TooltipBorderPoolStats.reused - ReusedBefore,
			"the complete preparation path must consume the border pool")
		Assert(_TBP_GdiCount() <= GdiWarm + 2,
			"99 more preparations must not accumulate GDI handles")
	} finally {
		TooltipReleaseRenderResources()
	}
}

Test("tooltip present: 100 complete ordinary preparations draw one border (tooltip-present-layered-reallocation)",
	_TBP_CompletePresentPreparationReusesItsBorder)

_TBP_PoolCapEvictsAndCleanupReapsAll() {
	global TOOLTIP_BORDER_POOL_MAX
	SavedMax := TOOLTIP_BORDER_POOL_MAX
	TooltipReleaseRenderResources()
	DestroyedBefore := TooltipBorderPoolStats.destroyed
	try {
		TOOLTIP_BORDER_POOL_MAX := 3
		Loop 7 {
			Border := _TooltipBuildBorder(0, 0, 180 + A_Index, 44)
			AssertTrue(IsObject(Border))
			AssertTrue(_TooltipRecycleBorder(Border))
		}
		AssertEqual(3, TooltipBorderPoolStats.pooled,
			"distinct dimensions must never grow the pool beyond its cap")
		AssertEqual(4, TooltipBorderPoolStats.destroyed - DestroyedBefore,
			"every owner refused by the cap must be destroyed immediately")
		AssertEqual(3, TooltipReleaseRenderResources(),
			"explicit cleanup must reap every retained owner")
		AssertEqual(7, TooltipBorderPoolStats.destroyed - DestroyedBefore)
	} finally {
		TooltipReleaseRenderResources()
		TOOLTIP_BORDER_POOL_MAX := SavedMax
	}
}

Test("tooltip border: pool cap and terminal cleanup own every layered window (tooltip-present-layered-reallocation)",
	_TBP_PoolCapEvictsAndCleanupReapsAll)

; Geometry preparation must not reveal either a new or a repositioned tooltip.
_TBP_ContentPreparationStaysHidden() {
	Row := _TooltipBuildGui([{Text: "hidden preparation", ColorHex: "6A5ACD", DurationSec: 1.0}])
	Surface := _TooltipCreateDetachedSurface(Row, 1)
	try {
		AssertFalse(DllCall("User32\IsWindowVisible", "Ptr", Row.Gui.Hwnd, "Int"),
			"building tooltip content must not reveal it before presentation")
		_TooltipPositionPreparedContent(Row, 120, 120)
		_TBP_AssertNativeRect(Row.Gui.Hwnd, 120, 120, Row.W, Row.H)
		AssertFalse(DllCall("User32\IsWindowVisible", "Ptr", Row.Gui.Hwnd, "Int"),
			"positioning prepared tooltip content must leave it hidden")
		Assert(DllCall("User32\GetForegroundWindow", "Ptr") != Row.Gui.Hwnd,
			"hidden preparation must not activate the tooltip")
	} finally {
		_TooltipDisposeRetired(Surface)
	}
}

Test("tooltip: content stays hidden until presentation (hidden-surface-preparation)",
	_TBP_ContentPreparationStaysHidden)
