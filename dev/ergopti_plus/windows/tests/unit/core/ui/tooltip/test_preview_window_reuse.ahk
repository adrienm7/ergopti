; tests/unit/core/ui/tooltip/test_preview_window_reuse.ahk

; ==============================================================================
; MODULE: Preview Window Reuse And Render Throttle
; DESCRIPTION:
; While a trigger is typed, the hotstring preview used to destroy its window
; and build a new one on every character, and its render ran 1 ms after each
; key, so nothing coalesced: about 40 ms of main-thread time per character,
; run inside the next keyboard callback (2026-12-12). These tests pin the fix:
;
; 1. Consecutive previews of the same shape keep the content window and its
;    border (same HWNDs) and redraw them in place: the controls then sit
;    exactly where a freshly built window puts them, at the new size.
; 2. A preview of another shape (another row count) builds a new window, and
;    a preview hidden at the end of a word is kept hidden for the next one.
; 3. Budget: no update creates a window, and a caret-only update costs a
;    fraction of a rebuild.
; 4. The watcher's render is a throttle: the keystrokes typed inside one
;    window fold into the timer the first one armed, and that timer runs below
;    the keyboard callbacks' priority.
; ==============================================================================

#Requires AutoHotkey v2.0

; A caret-only update in place must cost at most this fraction of a rebuild.
; In the headless harness (2026-12-12) a rebuild measured 6-11 ms and a caret
; move 4-6 ms, most of it the two window moves DWM has to compose; on the
; maintainer's desktop a rebuild costs 15-35 ms.
global _TPWR_MAX_UPDATE_SHARE := 0.75
; How many times the two costs are measured in turn.
global _TPWR_TURNS := 3
; Renders timed per mode in the budget case.
global _TPWR_BUDGET_SAMPLES := 12





; ==============================
; ==============================
; ======= 1/ The fixture =======
; ==============================
; ==============================

; Preview rows as the watcher hands them to the renderer, without a decision.
_TPWR_Rows(Texts*) {
	Rows := []
	for Text in Texts
		Rows.Push({ Text: Text, ColorHex: "", TriggerLabel: "★", Glyph: "" })
	return Rows
}

; Presents Rows through the production renderer at a fixed caret.
_TPWR_Show(Rows) {
	global _TooltipActiveSurface
	_TooltipShowNow(Rows, 0, false, , -1, 0,
		{ Type: "caret", X: 200, Y: 200, H: 16 })
	AssertTrue(IsObject(_TooltipActiveSurface), "the preview must be presented")
	return _TooltipActiveSurface
}

; Runs Body with the real tooltip style and hides whatever it left on screen.
_TPWR_Run(Body) {
	_PBP_WithStyle(false, () => _TPWR_Guarded(Body))
}

_TPWR_Guarded(Body) {
	try Body()
	finally {
		TooltipHide("TestCleanup", true)
		; Let the queued disposal run, then free what it kept for reuse.
		Sleep(30)
		TooltipReleaseRenderResources()
	}
}

; The client rectangle of a control, in its window's pixels.
_TPWR_ControlRects(Surface) {
	Rects := []
	for Ctl in Surface.Rows[1].Controls
		Rects.Push(_PBP_ControlRect(Ctl.Hwnd))
	return Rects
}

_TPWR_WindowSize(Hwnd) {
	Rect := Buffer(16, 0)
	DllCall("User32\GetWindowRect", "Ptr", Hwnd, "Ptr", Rect)
	return { W: NumGet(Rect, 8, "Int") - NumGet(Rect, 0, "Int"),
		H: NumGet(Rect, 12, "Int") - NumGet(Rect, 4, "Int") }
}





; =====================================
; =====================================
; ======= 2/ The window is kept =======
; =====================================
; =====================================

_TPWR_ConsecutiveUpdatesKeepTheWindow() {
	_TPWR_Run(_TPWR_ConsecutiveUpdatesKeepTheWindowBody)
}

_TPWR_ConsecutiveUpdatesKeepTheWindowBody() {
	First := _TPWR_Show(_TPWR_Rows("ab"))
	ContentHwnd := First.Rows[1].Gui.Hwnd
	BorderHwnd := First.Border.Hwnd
	SmallSize := _TPWR_WindowSize(ContentHwnd)

	Second := _TPWR_Show(_TPWR_Rows("abcdefghij klmnop"))
	AssertEqual(ContentHwnd, Second.Rows[1].Gui.Hwnd,
		"a preview of the same shape must redraw the visible window, not build a new one")
	AssertEqual(BorderHwnd, Second.Border.Hwnd, "the border window must be kept too")
	AssertFalse(ObjPtr(First) == ObjPtr(Second),
		"each update is a new surface record, so tokens of the old one stop being current")
	AssertEqual(0, First.Rows.Length, "the retired record must no longer own the window")
	AssertEqual(0, First.Border, "the retired record must no longer own the border")
	AssertTrue(DllCall("User32\IsWindowVisible", "Ptr", ContentHwnd, "Int"),
		"the redrawn window stays on screen")
	Third := _TPWR_Show(_TPWR_Rows("abcdefghij klmnopqrstuv"))
	AssertEqual(ContentHwnd, Third.Rows[1].Gui.Hwnd, "a third update keeps the same window")

	; The redrawn window matches a freshly built one for the same rows.
	Fresh := _TooltipBuildGui(_TPWR_Rows("abcdefghij klmnopqrstuv"))
	FreshSurface := _TooltipCreateDetachedSurface(Fresh, 0)
	try {
		Live := _TPWR_ControlRects(Third)
		Built := _TPWR_ControlRects(FreshSurface)
		AssertEqual(Built.Length, Live.Length, "the same controls")
		for Idx, Rect in Built {
			AssertEqual(Rect.X . "," . Rect.Y . "," . Rect.W . "," . Rect.H,
				Live[Idx].X . "," . Live[Idx].Y . "," . Live[Idx].W . "," . Live[Idx].H,
				"control " . Idx . " must sit where a fresh build puts it")
			AssertEqual(Fresh.Controls[Idx].Text, Third.Rows[1].Controls[Idx].Text,
				"control " . Idx . " must show the new text")
		}
		Geometry := _TooltipSurfaceGeometry(Fresh.W, Fresh.H, _TooltipDpiScale())
		Size := _TPWR_WindowSize(ContentHwnd)
		AssertEqual(Geometry.W . "x" . Geometry.H, Size.W . "x" . Size.H,
			"the window must take the new size")
		AssertTrue(Size.W > SmallSize.W, "sanity: the longer text widened the window")
		AssertEqual(Size.W . "x" . Size.H, _TPWR_WindowSize(BorderHwnd).W . "x"
			. _TPWR_WindowSize(BorderHwnd).H, "the border ring must follow the new size")
	} finally _TooltipDisposeRetired(FreshSurface)
}
Test("tooltip reuse: consecutive preview updates keep the window handle (preview-window-reuse)",
	_TPWR_ConsecutiveUpdatesKeepTheWindow)

_TPWR_AnotherShapeBuildsANewWindow() {
	_TPWR_Run(_TPWR_AnotherShapeBuildsANewWindowBody)
}

_TPWR_AnotherShapeBuildsANewWindowBody() {
	First := _TPWR_Show(_TPWR_Rows("ab"))
	ContentHwnd := First.Rows[1].Gui.Hwnd
	Second := _TPWR_Show(_TPWR_Rows("ab", "cd"))
	AssertFalse(ContentHwnd == Second.Rows[1].Gui.Hwnd,
		"two rows cannot be drawn into the controls of one: a new window is built")
	AssertEqual(1, First.Rows.Length, "the replaced surface keeps its window until it is disposed")
}
Test("tooltip reuse: a preview of another shape builds a new window (preview-window-reuse)",
	_TPWR_AnotherShapeBuildsANewWindow)

_TPWR_NextWordReusesTheHiddenWindow() {
	_TPWR_Run(_TPWR_NextWordReusesTheHiddenWindowBody)
}

_TPWR_NextWordReusesTheHiddenWindowBody() {
	global _TooltipParkedSurface
	First := _TPWR_Show(_TPWR_Rows("ab"))
	ContentHwnd := First.Rows[1].Gui.Hwnd
	BorderHwnd := First.Border.Hwnd
	; The word ends: the preview hides and its disposal runs on the next turn.
	TooltipHide("TestWordEnd", true)
	Sleep(30)
	AssertTrue(IsObject(_TooltipParkedSurface), "the hidden preview is kept for the next one")
	AssertFalse(DllCall("User32\IsWindowVisible", "Ptr", ContentHwnd, "Int"),
		"a kept preview stays hidden")
	Next := _TPWR_Show(_TPWR_Rows("cdefgh"))
	AssertEqual(ContentHwnd, Next.Rows[1].Gui.Hwnd,
		"the next word's preview reuses the hidden window instead of building one")
	AssertEqual(BorderHwnd, Next.Border.Hwnd, "and its border")
	AssertEqual(0, _TooltipParkedSurface, "a reused window leaves the park")
	AssertTrue(DllCall("User32\IsWindowVisible", "Ptr", ContentHwnd, "Int"),
		"the reused window is revealed")
	AssertEqual("cdefgh", Next.Rows[1].Controls[Next.Rows[1].Controls.Length].Text,
		"it shows the new text")
}
Test("tooltip reuse: the next word's preview reuses the hidden window (preview-window-reuse)",
	_TPWR_NextWordReusesTheHiddenWindow)

; Where a window sits, and how many visible windows of Hwnds are above it.
_TPWR_Placement(Hwnd, Hwnds) {
	static GW_HWNDPREV := 3
	Rect := Buffer(16, 0)
	DllCall("User32\GetWindowRect", "Ptr", Hwnd, "Ptr", Rect)
	Above := 0, Walk := Hwnd
	while Walk := DllCall("User32\GetWindow", "Ptr", Walk, "UInt", GW_HWNDPREV, "Ptr") {
		for Other in Hwnds
			Above += Other == Walk
	}
	return { X: NumGet(Rect, 0, "Int"), Y: NumGet(Rect, 4, "Int"), Above: Above }
}

; Each key moved both windows, then placed both on top again in the reveal: four
; window placements for a caret that moved. Two do both.
_TPWR_CaretMoveStaysOnTopInOneCallPerWindow() {
	_TPWR_Run(_TPWR_CaretMoveStaysOnTopInOneCallPerWindowBody)
}

_TPWR_CaretMoveStaysOnTopInOneCallPerWindowBody() {
	Original := _TooltipRevealNative.GetOwnPropDesc("ShowOnTop")
	Raised := []
	Cover := Gui("+AlwaysOnTop -Caption +E0x08000000")
	try {
		_TooltipRevealNative.DefineProp("ShowOnTop",
			{ Call: (Self, Hwnd) => (Raised.Push(Hwnd), (Original.Call)(Self, Hwnd)) })
		First := _TPWR_Show(_TPWR_Rows("abcdef"))
		Content := First.Rows[1].Gui.Hwnd, Border := First.Border.Hwnd
		Before := _TPWR_Placement(Content, [])
		AssertEqual(2, Raised.Length, "the first preview is revealed")
		; Another always-on-top window comes over the preview between two keys.
		Cover.Show("NA x190 y190 w300 h120")
		DllCall("User32\SetWindowPos", "Ptr", Cover.Hwnd, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
		Windows := [Content, Border, Cover.Hwnd]
		AssertEqual(0, _TPWR_Placement(Cover.Hwnd, Windows).Above, "the other window covers the preview")

		_TooltipShowNow(_TPWR_Rows("abcdef"), 0, false, , -1, 0, { Type: "caret", X: 240, Y: 230, H: 16 })
		AssertEqual(2, Raised.Length, "a caret move needs no second placement by the reveal")
		Moved := _TPWR_Placement(Content, Windows), Ring := _TPWR_Placement(Border, Windows)
		AssertEqual(Before.X + 40, Moved.X, "the content follows the caret")
		AssertEqual(Before.Y + 30, Moved.Y, "the content follows the caret down")
		AssertEqual(Moved.X . "," . Moved.Y, Ring.X . "," . Ring.Y, "the border follows its content")
		AssertEqual(0, Ring.Above, "the border is on top of everything")
		AssertEqual(1, Moved.Above, "the content is right below its border, above the other window")

		_TPWR_Show(_TPWR_Rows("abcdefgh ijk"))
		AssertEqual(4, Raised.Length, "a text that changed goes through the reveal")
	} finally {
		_TooltipRevealNative.DefineProp("ShowOnTop", Original)
		Cover.Destroy()
	}
}
Test("tooltip reuse: a caret move places each window once and keeps it on top (preview-window-reuse)",
	_TPWR_CaretMoveStaysOnTopInOneCallPerWindow)





; =======================================
; =======================================
; ======= 3/ The cost of a redraw =======
; =======================================
; =======================================

; Median wall time of one _TooltipShowNow. Mode "rebuild" hides the surface
; first, so each render builds a new window as every character used to; mode
; "text" alternates two texts over the kept window; mode "caret" keeps the text
; and moves the caret, the usual keystroke inside one suggestion.
_TPWR_MedianRenderMs(Mode) {
	global _TPWR_BUDGET_SAMPLES
	Samples := []
	loop _TPWR_BUDGET_SAMPLES + 2 {
		if (Mode == "rebuild")
			TooltipHide("TestRebuild", true)
		Text := (Mode == "caret" || Mod(A_Index, 2)) ? "abcdef" : "abcdefgh ijk"
		Started := PerfClockTicks()
		_TooltipShowNow(_TPWR_Rows(Text), 0, false, , -1, 0,
			{ Type: "caret", X: 200 + 8 * A_Index, Y: 200, H: 16 })
		Elapsed := (PerfClockTicks() - Started) * 1000.0 / PerfClockFrequency()
		if A_Index > 2
			Samples.Push(Elapsed)
	}
	Sorted := ""
	for Ms in Samples
		Sorted .= Format("{:012.4f}", Ms) . "`n"
	Sorted := Sort(RTrim(Sorted, "`n"))
	return Float(StrSplit(Sorted, "`n")[Samples.Length // 2 + 1])
}

_TPWR_InPlaceUpdateStaysWithinBudget() {
	_TPWR_Run(_TPWR_InPlaceUpdateStaysWithinBudgetBody)
}

_TPWR_InPlaceUpdateStaysWithinBudgetBody() {
	global _TPWR_MAX_UPDATE_SHARE, _TPWR_TURNS
	RebuildMs := CaretMs := 0
	; Measured in turns, and each at its best: a machine busy during one of the two
	; measures alone made an update look as dear as a rebuild.
	loop _TPWR_TURNS {
		Rebuild := _TPWR_MedianRenderMs("rebuild")
		Kept := _TPWR_Show(_TPWR_Rows("ab"))
		Hwnd := Kept.Rows[1].Gui.Hwnd
		Created := TooltipBorderPoolStats.created
		; A text change resizes a visible window, which DWM composes at about the
		; cost of a new one: its budget is the deterministic one below.
		_TPWR_MedianRenderMs("text")
		Caret := _TPWR_MedianRenderMs("caret")
		; The deterministic half of the budget: no update creates a window.
		AssertEqual(Hwnd, _TooltipActiveSurface.Rows[1].Gui.Hwnd,
			"every update of the budget run must redraw the same content window")
		AssertEqual(Created, TooltipBorderPoolStats.created,
			"an in-place update must not create a border window")
		RebuildMs := A_Index == 1 ? Rebuild : Min(RebuildMs, Rebuild)
		CaretMs := A_Index == 1 ? Caret : Min(CaretMs, Caret)
	}
	AssertTrue(CaretMs <= RebuildMs * _TPWR_MAX_UPDATE_SHARE,
		Format("a caret-only update (median {1:.2f} ms) must cost at most {2:.0f} % of a rebuild (median {3:.2f} ms)",
			CaretMs, _TPWR_MAX_UPDATE_SHARE * 100, RebuildMs))
}
Test("tooltip reuse: an in-place update costs a fraction of a rebuild (preview-window-reuse)",
	_TPWR_InPlaceUpdateStaysWithinBudget)





; ==========================================
; ==========================================
; ======= 4/ The render is throttled =======
; ==========================================
; ==========================================

_TPWR_KeystrokesFoldIntoOneArmedRender() {
	global _PrefixRenderTimer, _PrefixRenderScheduledGeneration, _PrefixDeferredGeneration
	global PREVIEW_RENDER_TIMER_PRIORITY, _TimingsCache, _PrefixLastDrawWallMs
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	ThrottleMs := TimingsGet("tooltip", "preview_render_throttle_ms")
	SavedDraw := _PrefixLastDrawWallMs
	_PrefixCancelRender()
	try {
		_PrefixLastDrawWallMs := 0
		AssertTrue(_PrefixScheduleRender(), "the first preview arms its render")
		AssertEqual(-1, _PrefixRenderTimer["Interval"], "nothing was drawn yet: it is drawn on the next timer turn")
		_PrefixCancelRender()
		_PrefixLastDrawWallMs := BootClockWallMs() - ThrottleMs - 1
		AssertTrue(_PrefixScheduleRender(), "a preview after the window arms its render")
		AssertEqual(-1, _PrefixRenderTimer["Interval"], "the last draw is older than the window: no wait")
		_PrefixCancelRender()
		_PrefixLastDrawWallMs := BootClockWallMs()
		AssertTrue(_PrefixScheduleRender(), "a keystroke right after a draw arms the render")
		Handle := _PrefixRenderTimer
		AssertTrue(Handle is Map, "the armed render has a timer handle")
		AssertTrue(Handle["Interval"] >= -ThrottleMs && Handle["Interval"] < -ThrottleMs / 2,
			"the render waits the rest of the shared window, [tooltip] preview_render_throttle_ms, from the draw")
		AssertEqual(30, ThrottleMs, "the window is 30 ms (maintainer decision 2026-12-12)")
		AssertTrue(PREVIEW_RENDER_TIMER_PRIORITY < 0,
			"the render runs below the keyboard callbacks' priority 0, so it never interrupts one")
		AssertEqual(PREVIEW_RENDER_TIMER_PRIORITY, Handle["Priority"],
			"the render timer is armed at the preview priority")
		ArmEpoch := Handle["ArmEpoch"]
		loop 5
			AssertTrue(_PrefixScheduleRender(), "a keystroke inside the window is accepted")
		AssertTrue(ObjPtr(Handle) == ObjPtr(_PrefixRenderTimer),
			"keystrokes inside the window reuse the armed render")
		AssertEqual(ArmEpoch, Handle["ArmEpoch"],
			"a keystroke must not restart the window: typing would postpone the preview forever")
		AssertEqual(_PrefixDeferredGeneration, _PrefixRenderScheduledGeneration,
			"the render belongs to the current lifecycle")
		DrawnAt := _PrefixLastDrawWallMs
		_PrefixCancelRender()
		AssertEqual(DrawnAt, _PrefixLastDrawWallMs, "a cancelled draw leaves the window running")
	} finally {
		_PrefixCancelRender()
		_PrefixLastDrawWallMs := SavedDraw
	}
}
Test("prefix preview: keystrokes inside the window fold into one armed render (preview-render-throttle)",
	_TPWR_KeystrokesFoldIntoOneArmedRender)

_TPWR_TheWindowRunsFromTheDraw() {
	global _PrefixLastDrawWallMs
	AssertEqual(0, _PrefixRenderWaitMs(1000, 0, 30), "nothing drawn yet: at once")
	AssertEqual(30, _PrefixRenderWaitMs(1000, 1000, 30), "right after a draw: the whole window")
	AssertEqual(12, _PrefixRenderWaitMs(1018, 1000, 30), "later: what is left of it")
	AssertEqual(0, _PrefixRenderWaitMs(1030, 1000, 30), "at its end: at once")
	AssertEqual(0, _PrefixRenderWaitMs(9000, 1000, 30), "long after: at once")
	SavedDraw := _PrefixLastDrawWallMs
	try _TPWR_Run(_TPWR_TheWindowRunsFromTheDrawBody)
	finally _PrefixLastDrawWallMs := SavedDraw
}

_TPWR_TheWindowRunsFromTheDrawBody() {
	global _PrefixLastDrawWallMs
	_PrefixLastDrawWallMs := 0
	Asked := BootClockWallMs()
	_TPWR_Show(_TPWR_Rows("ab"))
	Sleep(30)
	Drawn := _PrefixLastDrawWallMs
	AssertTrue(Drawn > Asked, "a preview on screen starts the window")
	TooltipHide("Test", true)
	AssertEqual(Drawn, _PrefixLastDrawWallMs, "a hide leaves the window running")
}
Test("prefix preview: the first draw waits for nothing, the next ones run from the last draw (preview-first-draw)",
	_TPWR_TheWindowRunsFromTheDraw)

; The draws the real scheduler makes of one timeline of the shared corpus. Time is
; the timeline's: before each request the last draw is dated as far back as the
; timeline says, and the armed timer's delay tells when the draw falls. Critical
; keeps that timer from firing for real.
_TPWR_ReplayDraws(Events) {
	global _PrefixLastDrawWallMs, _PrefixRenderTimer
	Draws := "", LastDraw := "", Due := "", Rows := ""
	Take() {
		if Due == ""
			return
		Draws .= Due . ":" . Rows . " "
		LastDraw := Due, Due := ""
		_PrefixCancelRender()
	}
	for Event in Events {
		if Due != "" && Due <= Event["at"]
			Take()
		if Event.Has("hide") {
			_PrefixCancelRender()
			Due := ""
			continue
		}
		_PrefixLastDrawWallMs := LastDraw == "" ? 0 : BootClockWallMs() - (Event["at"] - LastDraw)
		AssertTrue(_PrefixScheduleRender(), "a request is accepted")
		Rows := Event["request"]
		; A delay of one millisecond is the next timer turn: at once.
		if Due == ""
			Due := Event["at"] + (_PrefixRenderTimer["Interval"] == -1 ? 0 : -_PrefixRenderTimer["Interval"])
	}
	Take()
	return RTrim(Draws)
}

_TPWR_SharedDrawThrottleCorpus() {
	global _PrefixLastDrawWallMs, _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	Corpus := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\tooltip\draw_throttle_vectors.json", "UTF-8"))
	AssertEqual(Corpus["window_ms"], TimingsGet("tooltip", "preview_render_throttle_ms"), "the corpus and the driver share one window")
	AssertTrue(Corpus["vectors"].Length >= 8, "the corpus holds its timelines")
	SavedDraw := _PrefixLastDrawWallMs
	PreviousCritical := Critical("On")
	try {
		for Vector in Corpus["vectors"] {
			_PrefixCancelRender()
			Expected := ""
			for Draw in Vector["draws"]
				Expected .= Draw["at"] . ":" . Draw["rows"] . " "
			AssertEqual(RTrim(Expected), _TPWR_ReplayDraws(Vector["events"]), Vector["id"])
		}
	} finally {
		_PrefixCancelRender()
		_PrefixLastDrawWallMs := SavedDraw
		Critical(PreviousCritical)
	}
}
Test("prefix preview: the draws of the shared timelines, as on macOS and Linux (preview-first-draw)",
	_TPWR_SharedDrawThrottleCorpus)

_TPWR_PreviewRequestRunsBelowTheKeyboard() {
	global _TooltipPendingRequest, PREVIEW_RENDER_TIMER_PRIORITY
	Body := _DriverFuncBody("_LookupAndRender")
	Assert(Body != "", "_LookupAndRender() must exist in the driver source")
	AssertContains(Body, "TooltipShow(Items, 0, true, 0, PREVIEW_RENDER_TIMER_PRIORITY)",
		"the preview's tooltip request must keep the preview priority across the renderer's own timer")
	Show := _DriverFuncBody("TooltipShow")
	AssertContains(Show, "SetTimer(Request.TimerFn, -TOOLTIP_RENDER_DEBOUNCE_MS, TimerPriority)",
		"the renderer arms its deferred render at the caller's priority")
	; A queued preview request is dropped by the next keystroke without hiding.
	TooltipShow(_TPWR_Rows("ab"), 0, true, 0, PREVIEW_RENDER_TIMER_PRIORITY)
	AssertTrue(IsObject(_TooltipPendingRequest), "sanity: the request is queued")
	AssertTrue(TooltipCancelPendingRequest(), "the keystroke drops the queued preview request")
	AssertEqual(0, _TooltipPendingRequest, "no request is left queued")
}
Test("prefix preview: the preview render runs below the keyboard and is dropped by the next key (preview-render-throttle)",
	_TPWR_PreviewRequestRunsBelowTheKeyboard)

