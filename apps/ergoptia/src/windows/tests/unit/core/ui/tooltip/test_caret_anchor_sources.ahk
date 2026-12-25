; tests/unit/core/ui/tooltip/test_caret_anchor_sources.ahk

; ==============================================================================
; MODULE: Tooltip Caret Anchor Source Tests
; DESCRIPTION:
; Where the tooltip anchors when Windows gives no caret: the worker's rectangle
; read strictly, a caret told from a field by its height, a process that does
; not answer left alone for a while, one probe at a time, and a coarse anchor
; never cached in place of a probe still to come.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs a body over empty anchor state.
_TUBC_With(Body, More := Map()) {
	return () => _TUBC_Run(Body, More)
}

_TUBC_Run(Body, More) {
	Values := Map("_TooltipUiaHostileCache", Map(), "_TooltipResolveExits", Map(), "_TooltipUiaProbePending", false,
		"_TooltipPositionCache", false, "_TOOLTIP_MAX_CARET_HEIGHT_PX", 80)
	for Name, Value in More
		Values[Name] := Value
	return _TTK_WithGlobals(Values, Body)
}

_TUBC_Parse(Text, Status := "ok") {
	Rect := _TooltipParseUiaBounds(Status, Map("Text", Text))
	return IsObject(Rect) ? _TTK_Join([Rect.l, Rect.t, Rect.r, Rect.b, Rect.Source]) : Rect
}





; =========================================
; =========================================
; ======= 1/ The worker's rectangle =======
; =========================================
; =========================================

_TUBC_PayloadIsReadStrictly() {
	AssertEqual("1,2,3,4,element", _TUBC_Parse("1`r`n2`r`n3`r`n4"), "without a source it is an element")
	for Source in ["element", "msaa_caret", "uia_caret", "uia_selection", "gui_caret"]
		AssertEqual("-5,-6,7,8," . Source, _TUBC_Parse("-5`n-6`n7`n8`n" . Source))
	AssertEqual("-10000000,-10000000,10000000,10000000,element",
		_TUBC_Parse("-10000000`n-10000000`n10000000`n10000000"), "the bound itself is accepted")
	Dotted := _TooltipParseUiaBounds("ok", Map("Text", "-.5`n1.`n2.25`n3"))
	Assert(Dotted.l = -0.5 && Dotted.t = 1 && Dotted.r = 2.25 && Dotted.b = 3)
	for Refused in ["1`n2`n3`n4`nother", "1`n2`n3`n4`n", "1`n2`n3`nelement", "1`n2`n3`n4`n5`nelement", "",
			"1`n2`n1`n4", "1`n2`n3`n2", "3`n2`n1`n4", "1`n4`n3`n2", "+1`n2`n3`n4", "1`n2`n3`n4 ", "1e2`n2`n300`n4",
			"-10000001`n2`n3`n4", "1`n2`n3`n10000001", ".`n2`n3`n4"]
		AssertEqual(0, _TUBC_Parse(Refused), "« " . StrReplace(Refused, "`n", "/") . " »")
	AssertEqual(0, _TUBC_Parse("1`n2`n3`n4", "timeout"))
	AssertEqual(0, _TooltipParseUiaBounds("ok", 0))
	AssertEqual(0, _TooltipParseUiaBounds("ok", Map()))
}
Test("tooltip caret anchor: the worker's rectangle is read strictly", _TUBC_PayloadIsReadStrictly)

_TUBC_HeightTellsACaretFromAField() {
	global _TooltipResolveExits
	; One monitor at one scale here: the driver's space is the physical one.
	Tall := Round(80 * A_ScreenDPI / 96)
	Shown := (A) => A.Type . " " . Round(A.X, 1) . "," . Round(A.Y, 1) . " h" . Round(A.H) . " " . A.Source
	Rect := (H, Source := "uia_caret") => { l: 100, t: 200, r: 103, b: 200 + H, Source: Source }
	AssertEqual("caret 100.0,200.0 h" . (Tall - 1) . " uia_caret", Shown(_TooltipAnchorFromUiaBounds(Rect(Tall - 1))))
	AssertEqual("input_box 101.5," . Round(200 + Tall, 1) . " h0 uia_caret", Shown(_TooltipAnchorFromUiaBounds(Rect(Tall))),
		"as tall as the limit it is the field: centred under it")
	AssertEqual("caret 100.0,200.0 h18 element", Shown(_TooltipAnchorFromUiaBounds({ l: 100, t: 200, r: 103, b: 218 })))

	_TTK_WithHooks(Map(_TooltipDpiScale, () => 2), () => AssertEqual("caret,input_box",
		_TooltipAnchorFromUiaBounds(Rect(159)).Type . "," . _TooltipAnchorFromUiaBounds(Rect(160)).Type,
		"the limit is a layout size"))
	for Source in ["msaa_caret", "uia_caret", "uia_caret", "uia_selection", "gui_caret", "element"]
		AssertEqual("caret", _TooltipPositionFromUiaBounds(Rect(18, Source)).Type)
	AssertEqual("input_box", _TooltipPositionFromUiaBounds(Rect(400, "msaa_caret")).Type)
	Counted := []
	for Stage, Count in _TooltipResolveExits
		Counted.Push(Stage . "=" . Count)
	AssertEqual("caret=1 msaa_caret=1 uia_box=1 uia_caret=1 uia_caret_range=2 uia_selection=1", _TTK_Join(Counted, " "),
		"each answer is counted under the exit of its source")
}
Test("tooltip caret anchor: the height tells a caret from a field", _TUBC_With(_TUBC_HeightTellsACaretFromAField))





; ===============================================
; ===============================================
; ======= 2/ Processes that do not answer =======
; ===============================================
; ===============================================

_TUBC_AHostileProcessIsLeftAloneForAWhile() {
	global _TooltipUiaHostileCache
	AssertTrue(_TooltipUiaProcessIsHostile("a.exe") == false)
	_TooltipMarkUiaHostile("")
	AssertEqual(0, _TooltipUiaHostileCache.Count, "an unnamed process is not remembered")
	_TooltipMarkUiaHostile("a.exe")
	AssertEqual(45678, _TooltipUiaHostileCache["a.exe"].DurationMs)
	AssertTrue(_TooltipUiaProcessIsHostile("a.exe") == true)
	AssertTrue(_TooltipUiaProcessIsHostile("b.exe") == false)
	_TooltipUiaHostileCache["a.exe"] := { Tick: A_TickCount - 100, DurationMs: 100 }
	AssertTrue(_TooltipUiaProcessIsHostile("a.exe") == false, "asked again once the time is over")
	AssertEqual(0, _TooltipUiaHostileCache.Count, "and forgotten")
	_TooltipUiaHostileCache[""] := { Tick: A_TickCount, DurationMs: 9999 }
	AssertTrue(_TooltipUiaProcessIsHostile("") == false)
}
Test("tooltip caret anchor: a process that does not answer is left alone for a while",
	_TUBC_With(_TUBC_AHostileProcessIsLeftAloneForAWhile, Map("TOOLTIP_UIA_HOSTILE_TTL_MS", 45678)))

; Runs Body(Lines) with the INFO and ERROR lines captured.
_TUBC_WithLog(Body) {
	global _LOGGER_TEST_SINK
	Sink := _LOGGER_TEST_SINK
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_TTK_WithGlobals(Map("_LOGGER_INFO_ENABLED", true, "_LOGGER_ERROR_ENABLED", true, "_LOGGER_DEDUP_KEY", ""),
			() => Body.Call(Lines))
	} finally _LOGGER_TEST_SINK := Sink
}

_TUBC_CountLines(Lines, Needle) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Needle, true) ? 1 : 0
	return Count
}

_TUBC_AMissingCaretIsSaidOnce() {
	Said := []
	Context := Map("ProcName", "ttk-once-" . A_TickCount . ".exe")
	_TTK_WithHooks(Map(LoggerInfo, (Tag, Text, Name) => Said.Push(Name)), () => (
		_TooltipNoteCaretSource(Context, { Source: "element" }), _TooltipNoteCaretSource(Context, { Source: "element" })))
	AssertEqual(Context["ProcName"], _TTK_Join(Said))
}
Test("tooltip caret anchor: the missing caret of a process is said once", _TUBC_AMissingCaretIsSaidOnce)

_TUBC_AMissingCaretIsLoggedOnce(Lines) {
	Name := "ttk-" . A_TickCount . ".exe"
	Memory := _TooltipCaretSourceMemory()
	Context := Map("ProcName", Name)
	_TooltipNoteCaretSource(Context, { Source: "msaa_caret" })
	AssertEqual("msaa_caret", Memory.Learned(Name))
	AssertEqual(0, _TUBC_CountLines(Lines, "No caret source answered for "), "a caret found is not news")
	_TooltipNoteCaretSource(Context, { Source: "element" })
	AssertEqual("", Memory.Learned(Name), "the source that stopped answering is asked last again")
	_TooltipNoteCaretSource(Context, { Source: "element" })
	AssertEqual(1, _TUBC_CountLines(Lines, "No caret source answered for " . Name), "one line for each process")
	_TooltipNoteCaretSource(Map(), { Source: "element" })
	AssertEqual(1, _TUBC_CountLines(Lines, "No caret source answered for "), "an unnamed process is not logged")
}
Test("tooltip caret anchor: a process without a caret is logged once", () => _TUBC_WithLog(_TUBC_AMissingCaretIsLoggedOnce))





; ======================================
; ======================================
; ======= 3/ One probe at a time =======
; ======================================
; ======================================

_TUBC_OneProbeIsOwned() {
	global _TooltipUiaProbePending
	Calls := []
	Request := (Answer) => (Context, Fn) => (Calls.Push(Fn == _TooltipOnUiaBoundsTerminal ? "request" : "?"),
		_TooltipUiaProbePending == Context ? Answer : "owner missing")
	Start := (Answer) => () => (Calls.Push("start"), Answer)
	Context := Map("Hwnd", 1)
	AssertTrue(_TooltipScheduleUiaBounds(0, Request(1), Start(1)) == false, "no context, no probe")
	AssertEqual(0, Calls.Length)
	AssertTrue(_TooltipScheduleUiaBounds(Context, Request(1), Start(1)) == true)
	Assert(_TooltipUiaProbePending == Context, "an accepted request is owned until its answer")
	AssertEqual("request", _TTK_Join(Calls), "a ready worker is not started")
	AssertTrue(_TooltipScheduleUiaBounds(Map("Hwnd", 2), Request(1), Start(1)) == true)
	AssertEqual(1, Calls.Length, "a second probe waits for the first")
	Assert(_TooltipUiaProbePending == Context)

	_TooltipUiaProbePending := false
	AssertTrue(_TooltipScheduleUiaBounds(Context, Request(0), Start(1)) == true, "a starting worker is worth waiting for")
	AssertFalse(IsObject(_TooltipUiaProbePending), "but owns no request yet")
	AssertTrue(_TooltipScheduleUiaBounds(Context, Request(0), Start(0)) == false)
	AssertFalse(IsObject(_TooltipUiaProbePending))
	AssertEqual("request,request,start,request,start", _TTK_Join(Calls))
}
Test("tooltip caret anchor: one probe is owned at a time", _TUBC_With(_TUBC_OneProbeIsOwned))

_TUBC_AFailedDispatchIsReleased(Lines) {
	global _TooltipUiaProbePending
	Fail := (*) => _TPRB_Throw()
	AssertTrue(_TooltipScheduleUiaBounds(Map("Hwnd", 1), Fail, () => true) == false)
	AssertFalse(IsObject(_TooltipUiaProbePending))
	AssertEqual(1, _TUBC_CountLines(Lines, "UIA bounds worker dispatch failed: injected native failure."))
}
Test("tooltip caret anchor: a probe that could not be sent is released and logged",
	_TUBC_With(() => _TUBC_WithLog(_TUBC_AFailedDispatchIsReleased)))

_TUBC_Context() {
	return Map("Hwnd", 11, "Control", 22, "InputEpoch", 33, "ProcName", "ttk-answer.exe", "Environment", _TPRB_Receipt())
}

_TUBC_AnswerIsTakenOnlyWhileCurrent() {
	global _TooltipUiaProbePending, _TooltipPositionCache, _TooltipUiaHostileCache
	Text := "400`n300`n402`n318`nmsaa_caret"
	Answer := (Context, Live, Status := "ok", Payload := Text, Hwnd := 11) => (_TooltipUiaProbePending := Context,
		_TooltipOnUiaBoundsTerminal(Status, Context, Map("Hwnd", Hwnd, "Control", 22, "Text", Payload), () => Live))
	Context := _TUBC_Context()
	_TooltipUiaProbePending := _TUBC_Context()
	Pending := _TooltipUiaProbePending
	AssertTrue(_TooltipOnUiaBoundsTerminal("ok", Context, Map(), () => Context) == false)
	Assert(_TooltipUiaProbePending == Pending, "an answer to another request releases nothing")

	for Refused in [[0, "ok", Text, 11], [_TUBC_Context(), "ok", Text, 12]] {
		AssertTrue(Answer(Context, Refused*) == false)
		AssertFalse(IsObject(_TooltipUiaProbePending), "the answered request is over")
	}
	NoEnvironment := _TUBC_Context()
	NoEnvironment.Delete("Environment")
	AssertTrue(Answer(Context, NoEnvironment) == false)
	AssertTrue(Answer(NoEnvironment, _TUBC_Context()) == false)
	AssertFalse(IsObject(_TooltipPositionCache))
	AssertEqual(0, _TooltipUiaHostileCache.Count, "a late answer is an answer all the same")

	AssertTrue(_TTK_WhileSuspended(() => Answer(Context, _TUBC_Context())) == false)
	AssertFalse(IsObject(_TooltipPositionCache), "nothing is learned while paused")
	_TooltipCaretSourceMemory().Forget("ttk-answer.exe")
	AssertTrue(Answer(Context, _TUBC_Context()) == true)
	AssertEqual("msaa_caret", _TooltipCaretSourceMemory().Learned("ttk-answer.exe"))
	AssertEqual("11,caret,400,300,18", _TTK_Join([_TooltipPositionCache["hwnd"], _TooltipPositionCache["type"],
		Round(_TooltipPositionCache["x"]), Round(_TooltipPositionCache["y"]), Round(_TooltipPositionCache["h"])]))

	AssertTrue(Answer(Context, Context, "cancelled", "") == false)
	AssertEqual(0, _TooltipUiaHostileCache.Count, "a cancelled probe says nothing of the process")
	for Status in ["timeout", "failed", "ok"] {
		_TooltipUiaHostileCache := Map()
		AssertTrue(Answer(Context, Context, Status, "") == false)
		AssertTrue(_TooltipUiaHostileCache.Has("ttk-answer.exe"), Status . " without a rectangle marks the process")
	}
}
Test("tooltip caret anchor: an answer is taken only while its field is current",
	_TUBC_With(_TUBC_AnswerIsTakenOnlyWhileCurrent))





; ======================================
; ======================================
; ======= 4/ The cached position =======
; ======================================
; ======================================

_TUBC_CacheCarriesItsOrigin() {
	global _TooltipPositionCache
	Pos := { Type: "window", X: 5, Y: 6, H: 7 }
	Assert(_TooltipCacheUnlessProbePending(9, Pos, true) == Pos)
	AssertFalse(IsObject(_TooltipPositionCache), "a stand-in for a probe still to come is not kept")
	Assert(_TooltipCacheUnlessProbePending(9, Pos, false) == Pos)
	Cache := _TooltipPositionCache
	AssertEqual("9,window,5,6,7,,", _TTK_Join([Cache["hwnd"], Cache["type"], Cache["x"], Cache["y"], Cache["h"],
		Cache["feed"], Cache["origin"]]))
	AssertEqual(WIGetFocusedControlToken(), Cache["control"], "without a context the focus is read now")
	Environment := _TPRB_Receipt()
	_TooltipCachePosition(9, Pos, Map("Control", 4, "Environment", Environment, "Feed", "7:3", "Origin", "1,2,3,4"))
	Cache := _TooltipPositionCache
	AssertEqual("4,7:3,1,2,3,4", _TTK_Join([Cache["control"], Cache["feed"], Cache["origin"]]))
	Assert(Cache["environment"] == Environment)
	_TooltipCachePosition(9, Pos, Map("Control", 4, "Environment", Environment))
	AssertEqual(",", _TooltipPositionCache["feed"] . "," . _TooltipPositionCache["origin"], "a sample names no feed")
}
Test("tooltip caret anchor: a cached position carries where it comes from", _TUBC_With(_TUBC_CacheCarriesItsOrigin))

; The whole cascade over a desktop of its own: window 4321, its caret, its place
; and the mouse are what this body sets.
_TUBC_CascadeStages() {
	global _TooltipPositionCache, _TooltipResolveExits, _TooltipUiaHostileCache, TOOLTIP_UIA_IDLE_REQUIRED_MS
	Desk := { Caret: 0, Place: [100, 200, 300, 401], Control: 8, Field: 0, Probe: false, Probes: [], Hwnds: [] }
	Modes := A_CoordModeCaret . A_CoordModeMouse
	CoordMode("Caret", "Client"), CoordMode("Mouse", "Client")
	_TTK_WithHooks(Map(CaretGetPos, { Direct: _TUBC_CaretAt.Bind(Desk) }, WinExist, (*) => 4321,
		WinGetPos, { Direct: _TUBC_WindowAt.Bind(Desk) }, MouseGetPos, { Direct: _TUBC_MouseAt },
		WinGetProcessName, (Title) => Title == "ahk_id 4321" ? "ttk-desk.exe" : "?",
		WIGetFocusedControlToken, () => Desk.Control, _TooltipReadPositionReceipt, (Hwnd, *) => _TPRB_Receipt(),
		_TooltipCaretHeightPx, () => 21, _TooltipDpiScale, () => 2, _TooltipCurrentUiaContext, () => Desk.Field,
		_TooltipScheduleUiaBounds, (Field) => (Desk.Probes.Push(Field), Desk.Probe)), () => _TUBC_WalkTheCascade(Desk))
	CoordMode("Caret", SubStr(Modes, 1, 6)), CoordMode("Mouse", SubStr(Modes, 7))
}

_TUBC_CaretAt(Desk, This, &X, &Y) {
	AssertEqual("Screen", A_CoordModeCaret)
	if !IsObject(Desk.Caret)
		return false
	X := Desk.Caret[1], Y := Desk.Caret[2]
	return true
}

_TUBC_WindowAt(Desk, This, &X, &Y, &W, &H, Title) {
	AssertEqual("ahk_id 4321", Title)
	X := Desk.Place[1], Y := Desk.Place[2], W := Desk.Place[3], H := Desk.Place[4]
}

_TUBC_MouseAt(This, &X, &Y) {
	AssertEqual("Screen", A_CoordModeMouse)
	X := 71, Y := 72
}

_TUBC_WalkTheCascade(Desk) {
	global _TooltipPositionCache, _TooltipResolveExits, _TooltipUiaHostileCache, TOOLTIP_UIA_IDLE_REQUIRED_MS
	Shown := (Defer := false) => (P := _TooltipResolvePosition(Defer), _TTK_Join([P.Type, P.X, P.Y, P.H]))
	for Point in [[5, 0], [0, 5], [1, 0], [0, 1], [40, 50]] {
		Desk.Caret := Point
		AssertEqual("caret," . Point[1] . "," . Point[2] . ",21", Shown())
	}
	AssertTrue(_TooltipResolvePosition().NativeCaret == true)
	AssertEqual("4321,40,6", _TTK_Join([_TooltipPositionCache["hwnd"], _TooltipPositionCache["x"], _TooltipResolveExits["caret"]]))
	Desk.Caret := [0, 0]
	AssertEqual("caret,40,50,21", Shown(), "a caret at the screen's corner is none: the known place is used")
	Desk.Caret := 0
	AssertEqual("caret,40,50,21", Shown())
	AssertEqual(2, _TooltipResolveExits["cache"])

	Window := "window,250,481,0"
	Uncached := (Why, Defer := false) => (_TooltipPositionCache := false, AssertEqual(Window, Shown(Defer), Why),
		AssertFalse(IsObject(_TooltipPositionCache), Why))
	Cached := (Why) => (_TooltipPositionCache := false, AssertEqual(Window, Shown(), Why),
		AssertEqual("window", _TooltipPositionCache["type"], Why))
	Uncached("a preview only borrows the window's bottom centre", true)
	TOOLTIP_UIA_IDLE_REQUIRED_MS := 0x7FFFFFFF
	Uncached("so does a user still typing")
	TOOLTIP_UIA_IDLE_REQUIRED_MS := 0
	AssertEqual(0, Desk.Probes.Length)
	Cached("no field to ask about: the window is the answer")
	Desk.Field := Map("Hwnd", 4321), Desk.Probe := true
	Uncached("a probe under way will answer")
	Desk.Probe := false
	Cached("a probe that could not leave will not")
	AssertEqual(2, Desk.Probes.Length)
	Desk.Field := Map("Hwnd", 1)
	Uncached("the focus moved meanwhile")
	Desk.Field := Map("Hwnd", 4321)
	_TooltipMarkUiaHostile("ttk-desk.exe")
	Cached("a process that does not answer is not asked")
	AssertEqual("2,7", Desk.Probes.Length . "," . _TooltipResolveExits["window"])

	for Size in [[0, 400], [400, 0], [-1, -1]] {
		_TooltipPositionCache := false
		Desk.Place := [100, 200, Size[1], Size[2]]
		AssertEqual("caret,71,72,0", Shown(), "a window without a size leaves the mouse")
	}
	AssertEqual("caret,3", _TooltipPositionCache["type"] . "," . _TooltipResolveExits["mouse"])
	Desk.Place := [100, 200, 1, 1]
	_TooltipPositionCache := false
	AssertEqual("window,100,81,0", Shown())
}
Test("tooltip caret anchor: the caret, the known place, the window, then the mouse",
	_TUBC_With(_TUBC_CascadeStages, Map("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200, "TOOLTIP_POSITION_CACHE_MS", 60000,
		"_TOOLTIP_WINDOW_BOTTOM_INSET_PX", 60, "_TOOLTIP_OFFSET_BELOW", 0)))

; GUITHREADINFO: the caret's window, then its rectangle after six handles.
_TUBC_CaretHeight() {
	static CARET_WINDOW := 8 + 5 * A_PtrSize, CARET_RECT := 8 + 6 * A_PtrSize
	Known := 1, Window := 9, Bottom := 37
	Read := (Function, KindA, Thread, KindB, Info, *) => (
		AssertEqual("0," . (CARET_RECT + 16), Thread . "," . NumGet(Info, 0, "UInt")),
		NumPut("Ptr", Window, Info, CARET_WINDOW), NumPut("Int", 5, "Int", 10, "Int", 6, "Int", Bottom, Info, CARET_RECT),
		Known)
	_TTK_WithHooks(Map(DllCall, Read, _TooltipMeasureText, (Text) => { W: 1, H: 16 }, _TooltipDpiScale, () => 1.5), Body)
	Body() {
		AssertEqual(27, _TooltipCaretHeightPx())
		Bottom := 11
		AssertEqual(1, _TooltipCaretHeightPx())
		for Hidden in [10, 9] {
			Bottom := Hidden
			AssertEqual(24, _TooltipCaretHeightPx(), "a caret without a height is as high as a line of text")
		}
		Bottom := 37, Window := 0
		AssertEqual(24, _TooltipCaretHeightPx(), "an application that draws its own caret has none")
		Window := 9, Known := 0
		AssertEqual(24, _TooltipCaretHeightPx())
	}
}
Test("tooltip caret anchor: the caret's height is Windows' own, or a line's", _TUBC_CaretHeight)

_TUBC_NoFieldNoContext() {
	Hwnd := 1, Control := 0
	_TTK_WithHooks(Map(WIGetForegroundHwnd, () => Hwnd, WIGetFocusedControlToken, () => Control,
		_TooltipReadPositionReceipt, (*) => "receipt"), Body)
	Body() {
		AssertEqual(0, _TooltipCurrentUiaContext())
		Hwnd := 0, Control := 1
		AssertEqual(0, _TooltipCurrentUiaContext())
		Hwnd := 0x7FFFFFF1
		Context := _TooltipCurrentUiaContext()
		AssertEqual(",receipt", Context["ProcName"] . "," . Context["Environment"], "a window already gone has no process")
	}
}
Test("tooltip caret anchor: a window or control alone is no field", _TUBC_NoFieldNoContext)

_TUBC_CurrentContextNamesTheField() {
	Context := _TooltipCurrentUiaContext()
	if !WIGetForegroundHwnd() || !WIGetFocusedControlToken() {
		AssertEqual(0, Context, "no focused field, no context")
		return
	}
	AssertEqual(WIGetForegroundHwnd(), Context["Hwnd"])
	AssertEqual(WIGetFocusedControlToken(), Context["Control"])
	AssertEqual(KS_GetPhysicalInputEpoch(), Context["InputEpoch"])
	AssertEqual(WinGetProcessName("ahk_id " . Context["Hwnd"]), Context["ProcName"])
	AssertEqual(_TooltipCaretSourceMemory().Learned(Context["ProcName"]), Context["CaretHint"])
	AssertTrue(_TooltipPositionReceiptsEqual(_TooltipReadPositionReceipt(Context["Hwnd"]), Context["Environment"]))
	Focus := _TooltipFocusNow()
	AssertEqual(Context["Hwnd"] . "," . Context["Control"], Focus.Hwnd . "," . Focus.Control)
}
Test("tooltip caret anchor: the context names the focused field", _TUBC_CurrentContextNamesTheField)





; ====================================
; ====================================
; ======= 5/ Render accounting =======
; ====================================
; ====================================

_TUBC_EveryThirdRenderIsAccounted(Lines) {
	global _TooltipResolveExits
	loop 2
		_TooltipNoteRenderPresented()
	AssertEqual(0, Lines.Length)
	_TooltipNoteRenderPresented()
	AssertEqual(1, _TUBC_CountLines(Lines,
		"3 render(s) presented; position cascade exits: none; snapshot=periodic."))
	_TooltipCountResolveExit("window"), _TooltipCountResolveExit("cache"), _TooltipCountResolveExit("cache")
	_TooltipLogRenderAccounting("shutdown")
	AssertEqual(1, _TUBC_CountLines(Lines,
		"3 render(s) presented; position cascade exits: cache=2, window=1; snapshot=shutdown."))
}
Test("tooltip caret anchor: the renders and exits are accounted together", _TUBC_With(
	() => _TUBC_WithLog(_TUBC_EveryThirdRenderIsAccounted), Map("_TooltipRenderCount", 0, "_TOOLTIP_STATS_LOG_EVERY", 3)))
