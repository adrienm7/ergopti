; tests/unit/core/ui/windows/test_spotlight_silent_natives.ahk

; ==============================================================================
; MODULE: Spotlight Silent Native Tests
; DESCRIPTION:
; A drawing library that answers without handing anything over: nothing is drawn
; with, deleted or lost in its place. Then what a session says it holds, before
; it holds anything and once it has ended.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\fixtures\spotlight_recorded_natives.ahk

; A paint boundary that writes nothing to the variable of the named tool.
class _SPSN_SilentPaint extends _SPSS_Paint {
	__New(Silent) {
		super.__New()
		this.Silent := Silent
	}
	CreateBrush(Color, &Brush) {
		if (this.Silent == "brush")
			return this.Do("brush")
		return super.CreateBrush(Color, &Brush)
	}
	CreatePen(Color, Width, &Pen) {
		if (this.Silent == "pen")
			return this.Do("pen")
		return super.CreatePen(Color, Width, &Pen)
	}
}

_SPSN_SilentTools() {
	for Shape, Draw in Map("circle", _SpotlightDrawCircleResources.Bind(9, 12, 60, 6, 1, 2),
			"cross", _SpotlightDrawCrossResources.Bind(9, 12, 60, 14, 6, 1, 2)) {
		Native := _SPSN_SilentPaint("brush")
		AssertEqual("GdipCreateSolidFill for the Spotlight " . Shape . " failed with status 0", _SPSS_Refusal(Draw.Bind(Native)))
		AssertEqual("brush", ArrayJoin(Native.Events, "|"), "no brush came, so none is used nor deleted")
		Native := _SPSN_SilentPaint("pen")
		AssertEqual("GdipCreatePen1 for the Spotlight " . Shape . " failed with status 0", _SPSS_Refusal(Draw.Bind(Native)))
		AssertEqual("pen|delete brush", Native.Events[Native.Events.Length - 1] . "|" . Native.Events[Native.Events.Length],
			"no pen came, and the brush that did is deleted")
	}
}
Test("spotlight: a tool that never came is neither used nor deleted (spotlight-silent-natives)",
	(*) => _SPSS_NoDebt(_SPSN_SilentTools))

_SPSN_SilentGraphics() {
	Events := []
	Native := { CreateGraphics: (This, MemDC, &Graphics) => (Events.Push("create"), 0),
		DeleteGraphics: (This, Graphics) => Events.Push("delete " . Graphics) }
	AssertEqual("Spotlight could not create its GDI+ Graphics context",
		_SPSS_Refusal(_SpotlightDrawWithGdiPlus.Bind((*) => Events.Push("paint"), 4, 5, 6, Native)))
	AssertEqual("create", ArrayJoin(Events, ","), "nothing is painted on it")
}
Test("spotlight: a drawing context that never came is not painted on (spotlight-silent-natives)", _SPSN_SilentGraphics)

_SPSN_SessionHoldings() {
	Receipt := _SpotlightSessionNewReceipt()
	AssertEqual("0,0,0", Receipt["module"] . "," . Receipt["token"] . "," . Receipt["windows"].Length, "a new session holds nothing")
	AssertEqual(71, _SpotlightSessionOwnWindow(Receipt, 71), "a window owned is handed back")
	AssertEqual(5, _SpotlightPaintOwn(_SpotlightPaintNewReceipt(), "pen", 5), "and so is a tool")
	_SpotlightSessionAcquireGdi(Receipt, _SPSS_Native())
	AssertEqual("GdiplusStartup failed with status 0", _SPSS_Refusal(_SpotlightSessionAcquireGdi.Bind(Receipt, _SPSS_Native("no token"))))
	AssertEqual(62, Receipt["token"], "a second start that gives nothing leaves the first one to be ended")
}
Test("spotlight: a session says what it holds (spotlight-silent-natives)", _SPSN_SessionHoldings)

_SPSN_EndedSession() {
	State := _SpotlightNewState(), Timer := _SPSS_Native()
	Data := Map("StartX", 1, "StartY", 2, "StartedTick", 3, "DurationMs", 4)
	_SpotlightClaimStart(State, Timer)
	_SpotlightPublishStart(State, 1, _SpotlightSessionNewReceipt(), Data, Timer)
	AssertTrue(IsObject(State["Session"]), "a shown highlight holds its session")
	_SpotlightClaimDismiss(State, 1, Timer)
	AssertEqual(0, State["Session"], "a dismissed one has handed it over")
}
Test("spotlight: a dismissed highlight holds no session (spotlight-silent-natives)", _SPSN_EndedSession)

_SPSN_LaterDismissal() {
	global _Spotlight_State
	Saved := _Spotlight_State, Timer := _SPSS_Native()
	_Spotlight_State := State := _SpotlightNewState()
	try {
		_SpotlightClaimStart(State, Timer), _SpotlightAbandonStart(State, 1), _SpotlightClaimStart(State, Timer)
		_SpotlightPublishStart(State, 2, _SpotlightSessionNewReceipt(),
			Map("StartX", 1, "StartY", 2, "StartedTick", 3, "DurationMs", 4), Timer)
		AssertTrue(_SpotlightDismiss() == true, "a caller that names no highlight ends the one shown")
		AssertEqual("idle", State["Phase"])
	} finally _Spotlight_State := Saved
}
Test("spotlight: the second highlight is dismissed like the first (spotlight-silent-natives)",
	(*) => _SPSS_NoDebt(_SPSN_LaterDismissal))
