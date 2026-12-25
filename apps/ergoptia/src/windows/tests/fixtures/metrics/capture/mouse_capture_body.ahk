; tests/fixtures/metrics/capture/mouse_capture_body.ahk

; ==============================================================================
; MODULE: Mouse Capture Child
; DESCRIPTION:
; What the metrics keep of the mouse: clicks, drags, turns of the wheel, the way
; travelled and the rests. The pointer, the timers and the journal are recorded
; doubles, so nothing moves.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include capture_doubles.ahk
#Include ../../../../metrics/engine/capture/mouse.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class MetricsFocusCache {
	static generation := 4
}

class HookDispatcherConst {
	static EVT_MS_LDOWN := "ldown"
	static EVT_MS_LUP := "lup"
	static EVT_MS_RDOWN := "rdown"
	static EVT_MS_RUP := "rup"
	static EVT_MS_MDOWN := "mdown"
	static EVT_MS_MUP := "mup"
	static EVT_MS_WUP := "wup"
	static EVT_MS_WDN := "wdn"
	static EVT_MS_WRIGHT := "wright"
	static EVT_MS_WLEFT := "wleft"
}

class HookDispatcher {
	static Register(Event, Callback) => (Heard[Event] := Callback, Called("register", Event))
	static Unregister(Event, Callback) => Called("unregister", Event, Heard[Event] == Callback)
}

global Heard := Map(), Pointer := {x: 100, y: 200, hwnd: 80}

CoordMode(Target, Mode) => Called("coordinates", Target, Mode)
MouseGetPos(&X := 0, &Y := 0, &Hwnd := 0, *) => (Called("pointer"), X := Pointer.x, Y := Pointer.y, Hwnd := Pointer.hwnd)
SetTimer(Callback, Period) => Called("timer", Callback, Period)
KL_Roi_DiscardWord() => Called("word")
KL_InvalidatePasswordFocus() => Called("focus")
KL_BumpMouseClick() => Called("click")
KL_BumpMouseScroll() => Called("scroll")
KL_BumpMouseDistance(Distance) => Called("distance", Distance)
KL_Watchers_OnPointer(Args*) => Called("seen", Args*)
KL_Hook_RefreshContext() => Called("context")

global Buttons := Map("left", ["lbtn_", KL_Mouse_OnLDown, KL_Mouse_OnLUp], "right", ["rbtn_", KL_Mouse_OnRDown, KL_Mouse_OnRUp],
	"middle", ["mbtn_", KL_Mouse_OnMDown, KL_Mouse_OnMUp])

Reset() {
	Collecting()
	Pointer.x := 100, Pointer.y := 200, Pointer.hwnd := 80, MetricsFocusCache.generation := 4
	for Name, Parts in Buttons
		for Field in ["down_x", "down_y", "down_tick", "held", "authorized", "hwnd", "focus_gen"]
			KLMouse.%(Parts[1] . Field)% := 0
	for Field in ["scroll_ticks", "scroll_h_ticks", "scroll_start", "scroll_last", "park_initialized", "park_last_x", "park_last_y",
		"park_still_since", "park_fired", "park_fired_x", "park_fired_y", "park_fired_at", "prev_initialized", "prev_x", "prev_y"]
		KLMouse.%Field% := 0
	KLMouse.scroll_flush_fn := KL_Mouse_FlushScroll
}

; What a button holds: "held authorized x y window focus".
Held(Button) {
	P := Buttons[Button][1]
	return KLMouse.%(P . "held")% . " " . KLMouse.%(P . "authorized")% . " " . KLMouse.%(P . "down_x")% . " " . KLMouse.%(P . "down_y")%
		. " " . KLMouse.%(P . "hwnd")% . " " . KLMouse.%(P . "focus_gen")%
}





; ==========================
; ==========================
; ======= 2/ Buttons =======
; ==========================
; ==========================

Case_Untouched() {
	Same("0 0 0 0 0 0, 0 0 0 0 0 0, 0 0 0 0 0 0, 0 0 0, 0 0 0 0, 0 0 0 0 0 0 0 0, 0 0 0", Untouched)
}

Case_Press() {
	for Button, Parts in Buttons {
		Same("0 0 0 0 0 0", Held(Button))
		Tick := AtOnce(Pressed.Bind(Parts[2]))
		Same("1 1 100 200 80 4", Held(Button), Button)
		Same("word, focus, coordinates Mouse Screen, pointer, filter", Calls())
		Same(Tick, KLMouse.%(Parts[1] . "down_tick")%)
		KeepsCritical(Parts[2])
		Same(true, InOneStep(KLMouse, Parts[1] . "down_x", Parts[2]))
	}
}

Pressed(Press, *) {
	Calls()
	Press.Call("any", "arguments")
}

Case_PressUnrecorded() {
	Change(Name, Value) => (*) => Child.answers[Name] := Value
	for Button, Parts in Buttons {
		for Apply in [Change("held", true), Change("filter", true), Change("filter", Refuse), (*) => Keystats.initialized := false,
			(*) => Pointer.hwnd := 0] {
			Reset()
			Child.answers["held"] := false
			Apply()
			Parts[2].Call()
			Same("1 0 ", SubStr(Held(Button), 1, 4), Button . " " . A_Index)
		}
		Same("warn Keystats Mouse privacy classification failed; activity withheld.", Logs())
		Reset()
		Parts[2].Call()
		Child.answers["pointer"] := Refuse
		Parts[2].Call()
		Same("0 0 ", SubStr(Held(Button), 1, 4), "a pointer that cannot be read holds nothing")
		Child.answers.Delete("pointer")
	}
}

; Presses, waits, moves and releases, all in one instant; answers what the release did.
Release(Button, Waited := 0, X := 100, Y := 200) {
	AtOnce(Once)
	Once(Now) {
		Reset()
		Buttons[Button][2].Call()
		KLMouse.%(Buttons[Button][1] . "down_tick")% := Now - Waited
		Pointer.x := X, Pointer.y := Y
		Calls()
		Buttons[Button][3].Call("any", "arguments")
	}
	return Calls()
}

Case_Release() {
	Before := "coordinates Mouse Screen, pointer, filter, click, seen, timer  -1, row app=app.exe button="
	for Button in Buttons {
		Same(Before . Button . " type=mouse_click x=100 y=200", Release(Button))
		Same("0 0 100 200 80 4", Held(Button))
		Buttons[Button][3].Call()
		Same("", Calls(), "a release without its press")
		Same(Before . Button . " type=mouse_click x=100 y=200", Release(Button, 0, 107, 200))
	}
	for Button in ["left", "right"] {
		Same(Before . Button . " dist_px=8 duration_ms=250 type=mouse_drag x1=100 x2=108 y1=200 y2=200", Release(Button, 250, 108, 200))
		Same(Before . Button . " dist_px=50 duration_ms=0 type=mouse_drag x1=100 x2=70 y1=200 y2=240", Release(Button, 0, 70, 240))
	}
	Same(Before . "middle type=mouse_click x=100 y=200", Release("middle", 250, 300, 300), "the middle button drags nothing")
}

Case_ReleaseUnrecorded() {
	Change(Name, Value) => (*) => Child.answers[Name] := Value
	for Button, Parts in Buttons {
		Asked := "coordinates Mouse Screen, pointer, filter"
		for Row in [[Change("filter", true), Asked], [Change("filter", Refuse), Asked], [(*) => Pointer.hwnd := 81, Asked],
			[(*) => MetricsFocusCache.generation := 5, Asked], [(*) => Keystats.initialized := false, Asked], [Change("held", true), ""],
			[Change("filter", (*) => (Child.answers["held"] := true, false)), Asked],
			[Change("pointer", Refuse), "coordinates Mouse Screen, pointer"]] {
			Reset()
			Child.answers["held"] := false
			Parts[2].Call()
			Calls()
			Row[1].Call()
			Parts[3].Call()
			Same(Row[2], Calls(), Button . " " . A_Index)
			Same("0 0 ", SubStr(Held(Button), 1, 4))
			Child.answers.Delete(Child.answers.Has("pointer") ? "pointer" : "held")
		}
		Reset()
		Child.answers["held"] := false, Child.answers["timer"] := Refuse
		Parts[2].Call()
		Calls()
		Parts[3].Call()
		Same("row app=app.exe button=" . Button . " type=mouse_click x=100 y=200", SubStr(Calls(), -(52 + StrLen(Button))),
			"a refresh that cannot be planned loses no click")
		Child.answers.Delete("timer")
	}
}

Case_Privacy() {
	Same("0 1", _KL_Mouse_ShouldFilter() . " " . _KL_Mouse_ShouldFilter((*) => true))
	Child.answers["filter"] := Refuse
	Same(true, _KL_Mouse_ShouldFilter())
	Pointer.hwnd := 1, Child.answers["filter"] := false
	for Button, Parts in Buttons {
		Parts[2].Call()
		Same("1 1 100 200 1 4", Held(Button), "any window but none")
	}
}

Case_Claim() {
	Same(false, _KL_Mouse_ClaimGesture("other"))
	for Button, Parts in Buttons {
		Parts[2].Call()
		G := _KL_Mouse_ClaimGesture(Button)
		Same("100 200 1 80 4", G.x . " " . G.y . " " . G.authorized . " " . G.hwnd . " " . G.focus_generation)
		Same(KLMouse.%(Parts[1] . "down_tick")%, G.tick)
		Same(false, _KL_Mouse_ClaimGesture(Button))
		KeepsCritical(_KL_Mouse_ClaimGesture.Bind(Button))
		Same(true, InOneStep(KLMouse, Parts[1] . "held", _KL_Mouse_ClaimGesture.Bind(Button)))
	}
	Calls()
}

Case_Authorized() {
	Good := [true, 80, 4, 80, 4, false, false]
	Same(true, _KL_Mouse_GestureAuthorized(Good*))
	for Row in [[1, "1"], [1, 2], [1, false], [2, 0], [2, "x"], [2, 81], [3, "x"], [3, 5], [4, 81], [5, 5], [6, true], [7, true]] {
		Args := Good.Clone()
		Args[Row[1]] := Row[2]
		Same(false, _KL_Mouse_GestureAuthorized(Args*), "answer " . A_Index)
	}
	Same(false, _KL_Mouse_GestureAuthorized(true, 0, 4, 0, 4, false, false), "no window")
	Same(true, _KL_Mouse_GestureAuthorized(true, 1, 4, 1, 4, false, false))
	Same(false, _KL_Mouse_GestureAuthorized(true, 80, "x", 80, "x", false, false))
}

Case_Measure() {
	M := _KL_Mouse_MeasureGesture({x: 10, y: 20, tick: 1000}, 13, 16, 1250)
	Same("5.0 250", M.distance . " " . M.duration)
	Tick := AtOnce((Now) => Child.answers["last"] := _KL_Mouse_MeasureGesture({x: 10, y: 20, tick: Now - 7}, 10, 20).duration)
	Same(7, Child.answers["last"])
}





; ========================
; ========================
; ======= 3/ Wheel =======
; ========================
; ========================

; The burst under way: "vertical horizontal start last".
Burst() => KLMouse.scroll_ticks . " " . KLMouse.scroll_h_ticks . " " . KLMouse.scroll_start . " " . KLMouse.scroll_last

Case_Turn() {
	for Row in [[KL_Mouse_AccumScroll, "3 0 "], [KL_Mouse_AccumScrollH, "0 3 "]] {
		Reset()
		Row[1].Call(1, 1000)
		Same("filter, seen 0 1000, scroll, timer KL_Mouse_FlushScroll -400", Calls())
		Row[1].Call(2, 1400)
		Same("filter, seen 0 1400, scroll, timer KL_Mouse_FlushScroll -400", Calls())
		Same(Row[2] . "1000 1400", Burst())
		Row[1].Call(-1, 1801)
		Same("filter, seen 0 1801, filter, timer  -1, coordinates Mouse Screen, pointer, ", SubStr(Calls(), 1, 75), "a longer rest ends the burst")
		Same(StrReplace(Row[2], "3", "-1") . "1801 1801", Burst())
		Reset()
		Row[1].Call(1, 1000, (*) => Called("own filter") ? 0 : 0, (*) => Called("own flush"), (*) => Called("own count"), (Ms) => Called("own timer", Ms))
		Same("own filter, seen 0 1000, own count, own timer -400", Calls())
		Row[1].Call(1, 1401, (*) => false, (*) => Called("own flush"), (*) => Called("own count"), Refuse)
		Same("seen 0 1401, own flush, own count", Calls())
		KLMouse.scroll_last := 1
		Row[1].Call(1, 402, , (*) => Called("own flush"))
		Same("filter, seen 0 402, own flush", SubStr(Calls(), 1, 29))
		Child.answers["timer"] := Refuse
		Tick := AtOnce(Turned.Bind(Row[1]))
		Same(Row[1] == KL_Mouse_AccumScroll ? "1 0 " . Tick . " " . Tick : "0 1 " . Tick . " " . Tick, Burst())
		Child.answers.Delete("timer")
		Reset()
		Child.answers["held"] := true
		Calls()
		Row[1].Call(1, 1000)
		Child.answers["held"] := false, Child.answers["filter"] := true
		Row[1].Call(1, 1000)
		Same("filter 0 0 0 0", Calls() . " " . Burst())
		Child.answers["filter"] := false
	}
}

Turned(Turn, *) {
	Reset()
	Turn.Call(1)
}

Case_Directions() {
	KL_Mouse_OnWheelUp("any"), KL_Mouse_OnWheelUp(), KL_Mouse_OnWheelUp(), KL_Mouse_OnWheelDown("any")
	Same("2 0 ", SubStr(Burst(), 1, 4))
	KL_Mouse_OnWheelRight("any"), KL_Mouse_OnWheelRight(), KL_Mouse_OnWheelRight(), KL_Mouse_OnWheelLeft("any")
	Same("2 2 ", SubStr(Burst(), 1, 4))
}

Case_Flush() {
	Flush(Vertical, Horizontal, Start, Now) {
		KLMouse.scroll_ticks := Vertical, KLMouse.scroll_h_ticks := Horizontal, KLMouse.scroll_start := Start, KLMouse.scroll_last := 5
		Calls()
		KL_Mouse_FlushScroll(Now)
		Same("0 0 0 0", Burst())
		return Calls()
	}
	Before := "filter, timer  -1, coordinates Mouse Screen, pointer, row app=app.exe direction="
	Same(Before . "up duration_ms=500 ticks=3 type=mouse_scroll velocity=6.00 x=100 y=200", Flush(3, 0, 1000, 1500))
	Same(Before . "up duration_ms=1000 ticks=1 type=mouse_scroll velocity=1.00 x=100 y=200", Flush(1, 0, 1000, 2000))
	Same(Before . "down duration_ms=700 ticks=1 type=mouse_scroll velocity=1.43 x=100 y=200", Flush(-1, 0, 1000, 1700))
	Same(Before . "horizontal duration_ms=1 ticks=2 type=mouse_scroll velocity=2000.00 x=100 y=200", Flush(5, -2, 1000, 1001))
	Same(Before . "horizontal duration_ms=0 ticks=1 type=mouse_scroll velocity=0 x=100 y=200", Flush(0, 1, 1000, 1000))
	Same("", Flush(0, 0, 1000, 1500), "up and down again is no scroll")
	Child.answers["timer"] := Refuse
	Same(Before . "up duration_ms=500 ticks=3 type=mouse_scroll velocity=6.00 x=100 y=200", Flush(3, 0, 1000, 1500))
	Child.answers["held"] := true
	Same("", Flush(3, 1, 1000, 1500))
	Child.answers["held"] := false, Child.answers["filter"] := true
	Same("filter", Flush(3, 1, 1000, 1500))
	Child.answers["filter"] := false, Keystats.initialized := false
	Same("filter", Flush(3, 1, 1000, 1500))
}

Case_FlushPorts() {
	KLMouse.scroll_ticks := 3, KLMouse.scroll_start := 1000
	KL_Mouse_FlushScroll(1500, (*) => false, (*) => Called("own context"), (*) => {x: 7, y: 8}, KL_AppendLog)
	Same("own context, row app=app.exe direction=up duration_ms=500 ticks=3 type=mouse_scroll velocity=6.00 x=7 y=8", Calls())
	KLMouse.scroll_ticks := 3, KLMouse.scroll_start := 1000
	KL_Mouse_FlushScroll(1500, , Refuse, (*) => {x: 7, y: 8}, (Event) => Called("own", Event["type"]))
	Same("filter, own mouse_scroll", Calls())
	AtOnce((Now) => (Calls(), KLMouse.scroll_ticks := 3, KLMouse.scroll_start := Now - 1000, KL_Mouse_FlushScroll()))
	Same(true, InStr(Calls(), "duration_ms=1000 ticks=3 type=mouse_scroll velocity=3.00") > 0)
	Turns() => (KLMouse.scroll_ticks := 3, KLMouse.scroll_start := 1000, KL_Mouse_FlushScroll())
	KeepsCritical(Turns)
	Same(true, InOneStep(KLMouse, "scroll_h_ticks", Turns))
}





; =======================
; =======================
; ======= 4/ Rest =======
; =======================
; =======================

; One look at the pointer; answers what it wrote.
Look(X, Y, Now, Held := false, Filtered := false, Ready := true) {
	_KL_Mouse_ProcessParkSample(KLMouse, X, Y, Now, Held, Filtered, Ready, KL_AppendLog, KL_BumpMouseDistance, "app.exe")
	return Calls()
}

Case_Distance() {
	Same("", Look(100, 200, 1000), "the first look has nothing to measure from")
	Same("distance 5", Look(103, 204, 1100))
	Same("", Look(103, 204, 1200))
	Same("distance 1", Look(102, 204, 1300))
	for Row in [[true, false, true], [false, true, true], [false, false, false]] {
		Same("", Look(500, 204, 1400, Row*), "row " . A_Index)
		Same("distance 100", Look(600, 204, 1500), "what was travelled meanwhile is not counted")
	}
	Reset()
	Same("", Look(500, 204, 1400, true))
	Same("500 204 1 0", KLMouse.prev_x . " " . KLMouse.prev_y . " " . KLMouse.prev_initialized . " " . KLMouse.park_initialized)
}

Case_Rest() {
	Rested(X, Y, Ms) => "row app=app.exe still_ms=" . Ms . " type=mouse_idle_park x=" . X . " y=" . Y
	Look(100, 200, 1000)
	Same("distance 8", Look(108, 200, 1500), "a tremor")
	Same("", Look(108, 200, 3999))
	Same(Rested(108, 200, 3000), Look(108, 200, 4000))
	Same("1 108 200 4000 4000", KLMouse.park_fired . " " . KLMouse.park_fired_x . " " . KLMouse.park_fired_y . " " . KLMouse.park_fired_at . " "
		. KLMouse.park_still_since)
	Same("", Look(108, 200, 6999))
	Same("", Look(108, 200, 7000), "the same place is not told again at once")
	Same("", Look(108, 200, 33999))
	Same(Rested(108, 200, 30000), Look(108, 200, 34000))
	Same("distance 31", Look(108, 231, 35000))
	Same("", Look(108, 231, 38000), "too near the last rest")
	Same("distance 1, " . Rested(108, 232, 3100), Look(108, 232, 38100))
	Same("distance 7", Look(108, 239, 38150))
	Same("108 231 38100", KLMouse.park_last_x . " " . KLMouse.park_last_y . " " . KLMouse.park_still_since)
	Same("distance 1", Look(108, 240, 38200))
	Same("108 240 38200", KLMouse.park_last_x . " " . KLMouse.park_last_y . " " . KLMouse.park_still_since)
	Look(108, 240, 40000, true)
	Same("", Look(108, 240, 50000), "a pause starts the rest again")
	Same("", Look(108, 240, 52999))
	Reset()
	Look(100, 200, 1000), Look(130, 200, 4000)
	Same("", Look(130, 200, 6999))
	Same(Rested(130, 200, 3000), Look(130, 200, 7000))
	Same("distance 45", Look(162, 232, 7100))
	Same(Rested(162, 232, 3000), Look(162, 232, 10100))
	Same("distance 23", Look(178, 216, 10200))
	Same("", Look(178, 216, 13200))
}

Case_ParkTick() {
	Tick := AtOnce((*) => (Reset(), Calls(), KL_Mouse_ParkTick()))
	Same("coordinates Mouse Screen, pointer, filter", Calls())
	Same("1 100 200 " . Tick, KLMouse.park_initialized . " " . KLMouse.park_last_x . " " . KLMouse.park_last_y . " " . KLMouse.park_still_since)
	Pointer.x := 103, Pointer.y := 204, KLMouse.park_still_since := A_TickCount - 4000
	KL_Mouse_ParkTick()
	Same("coordinates Mouse Screen, pointer, filter, distance 5, row app=app.exe still_ms=", SubStr(Calls(), 1, 80))
	KL_Mouse_ParkTick((*) => false, (*) => {x: 104, y: 204}, (Distance) => Called("own", Distance))
	Same("own 1", Calls())
	Child.answers["held"] := true
	KL_Mouse_ParkTick()
	Same("coordinates Mouse Screen, pointer 0", Calls() . " " . KLMouse.park_initialized)
	Child.answers["held"] := false, Keystats.initialized := false
	KL_Mouse_ParkTick()
	Same("coordinates Mouse Screen, pointer 0", Calls() . " " . KLMouse.park_initialized)
	Keystats.initialized := true, Child.answers["filter"] := true
	KL_Mouse_ParkTick()
	Same("coordinates Mouse Screen, pointer, filter 0", Calls() . " " . KLMouse.park_initialized)
}

Case_Rows() {
	KL_Mouse_LogClick("left", 1, 2)
	KL_Mouse_LogDrag("left", 1, 2, 3, 4, 5, 6)
	KL_Mouse_LogDrag("right", 1, 2, 3, 4, 5, 6, (Event) => Called("own", Event.Count, Event["button"]))
	Same("row app=app.exe button=left type=mouse_click x=1 y=2, "
		. "row app=app.exe button=left dist_px=5 duration_ms=6 type=mouse_drag x1=1 x2=3 y1=2 y2=4, own 9 right", Calls())
}





; ============================
; ============================
; ======= 5/ Lifecycle =======
; ============================
; ============================

Case_Life() {
	KLMouse.DeleteProp("scroll_flush_fn")
	KL_Mouse_Start()
	Names := ["ldown", "lup", "rdown", "rup", "mdown", "mup", "wup", "wdn", "wright", "wleft"]
	Listen := "", Leave := ""
	for Name in Names
		Listen .= ", register " . Name, Leave .= ", unregister " . Name . " 1"
	Same("timer  250" . Listen, Calls())
	KL_Mouse_Start()
	Same("", Calls())
	Expected := Map("ldown", "word", "rdown", "word", "mdown", "word", "wup", "filter", "wright", "filter")
	for Name, First in Expected {
		Heard[Name].Call()
		Same(First, StrSplit(Calls(), ",")[1], Name)
	}
	Same("1 1 1 1 1", KLMouse.lbtn_held . " " . KLMouse.rbtn_held . " " . KLMouse.mbtn_held . " " . KLMouse.scroll_ticks . " " . KLMouse.scroll_h_ticks)
	Heard["wdn"].Call(), Heard["wleft"].Call()
	Same("0 0", KLMouse.scroll_ticks . " " . KLMouse.scroll_h_ticks)
	for Name in ["lup", "rup", "mup"]
		Heard[Name].Call()
	Same("0 0 0", KLMouse.lbtn_held . " " . KLMouse.rbtn_held . " " . KLMouse.mbtn_held)
	Heard["ldown"].Call(), Heard["rdown"].Call(), Heard["mdown"].Call()
	KLMouse.scroll_ticks := 2, KLMouse.scroll_start := A_TickCount
	Calls()
	KL_Mouse_Stop()
	Text := Calls()
	Same("timer  0, timer  0, filter, timer  -1, coordinates Mouse Screen, pointer, row app=app.exe direction=up", SubStr(Text, 1, 102))
	Same(Leave, SubStr(Text, -StrLen(Leave)), "the last turns are written, then the hook is left")
	for Button in Buttons
		Same("0 0 ", SubStr(Held(Button), 1, 4))
	KL_Mouse_Stop()
	Same("", StrReplace(Calls(), SubStr(Leave, 3)), "a second stop writes nothing")
}

Before() {
	Text := Held("left") . ", " . Held("right") . ", " . Held("middle") . ", " . KLMouse.lbtn_down_tick . " " . KLMouse.rbtn_down_tick . " "
		. KLMouse.mbtn_down_tick . ", " . Burst() . ","
	for Field in ["park_initialized", "park_last_x", "park_last_y", "park_still_since", "park_fired", "park_fired_x", "park_fired_y", "park_fired_at"]
		Text .= " " . KLMouse.%Field%
	return Text . ", " . KLMouse.prev_initialized . " " . KLMouse.prev_x . " " . KLMouse.prev_y
}
global Untouched := Before()

Child_RunCases(Reset, Case_Untouched, Case_Press, Case_PressUnrecorded, Case_Release, Case_ReleaseUnrecorded, Case_Privacy, Case_Claim, Case_Authorized,
	Case_Measure, Case_Turn, Case_Directions, Case_Flush, Case_FlushPorts, Case_Distance, Case_Rest, Case_ParkTick, Case_Rows, Case_Life)
