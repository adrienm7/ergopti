; tests/unit/metrics/engine/capture/test_mouse_buttons.ahk

; ==============================================================================
; MODULE: Mouse Button Tests
; DESCRIPTION:
; The real press and release handlers of the three buttons: a click or a drag is
; counted once, in the window it began in, and not at all in a private window, a
; paused driver or another window than the one pressed. The pointer never moves:
; the place of the press is changed instead.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/privacy_home.ahk

global _KMBT_Buttons := Map("left", ["lbtn", KL_Mouse_OnLDown, KL_Mouse_OnLUp],
	"right", ["rbtn", KL_Mouse_OnRDown, KL_Mouse_OnRUp], "middle", ["mbtn", KL_Mouse_OnMDown, KL_Mouse_OnMUp])

; Runs Body over a public focused window, with the recording journal.
_KMBT_Run(Body, Home) {
	global _Stub_AppendLogRows
	SavedRows := _Stub_AppendLogRows, Saved := Map()
	for Name in KLMouse.OwnProps()
		if KLMouse.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Saved[Name] := KLMouse.%Name%
	_Stub_AppendLogRows := []
	Keystats.session_app := "editor.exe", Keystats.session_clicks := 0, Keystats.session_scrolls := 0
	Keystats.mouse_distance := 0
	try PrivacyHome_Run((*) => (PrivacyHome_Focus("editor.exe"), Body.Call()))
	finally {
		_Stub_AppendLogRows := SavedRows
		for Name, Value in Saved
			KLMouse.%Name% := Value
	}
}

; Presses a button, changes what the press recorded, and releases it.
; @returns {Array} The rows the release wrote.
_KMBT_Press(Button, Changes := unset) {
	global _KMBT_Buttons, _Stub_AppendLogRows
	Prefix := _KMBT_Buttons[Button][1] . "_"
	_KMBT_Buttons[Button][2].Call()
	AssertTrue(KLMouse.%(Prefix . "held")%, Button . " is held")
	if IsSet(Changes)
		for Name, Value in Changes
			KLMouse.%(Prefix . Name)% := Value
	_Stub_AppendLogRows := []
	_KMBT_Buttons[Button][3].Call()
	AssertFalse(KLMouse.%(Prefix . "held")%, Button . " is released")
	AssertFalse(KLMouse.%(Prefix . "authorized")%)
	return _Stub_AppendLogRows
}

_KMBT_Clicks() {
	CoordMode("Mouse", "Screen")
	MouseGetPos(&X, &Y)
	Count := 0
	for Button in _KMBT_Buttons {
		Rows := _KMBT_Press(Button)
		AssertEqual(1, Rows.Length, Button . " writes one row")
		for Name, Value in Map("type", "mouse_click", "app", "editor.exe", "button", Button, "x", X, "y", Y)
			AssertEqual(Value, Rows[1][Name], Button . " " . Name)
		AssertEqual(5, Rows[1].Count)
		AssertEqual(++Count, Keystats.session_clicks, "one click is counted once")
		_KMBT_Buttons[Button][3].Call()
		AssertEqual(1, Rows.Length, "a release without a press is none")
		AssertEqual(Count, Keystats.session_clicks)
	}
}
; A release asks for a look at the window in front, which can close the session.
_KMBT_Uninterrupted(Body) {
	try {
		Critical("On")
		Body.Call()
	} finally Critical("Off")
}
Test("Mouse buttons: a press and its release are one click (mouse-buttons)",
	JournalHome_Run.Bind(_KMBT_Run.Bind(_KMBT_Uninterrupted.Bind(_KMBT_Clicks))))

_KMBT_Drags() {
	CoordMode("Mouse", "Screen")
	MouseGetPos(&X, &Y)
	Limit := KLMouseConst.DRAG_MIN_PX
	for Button in ["left", "right"] {
		Rows := _KMBT_Press(Button, Map("down_x", X - Limit + 1))
		AssertEqual("mouse_click", Rows[1]["type"], "a tremor of the hand is a click")
		AssertEqual(X - Limit + 1, Rows[1]["x"], "where the button was pressed")
		Rows := _KMBT_Press(Button, Map("down_x", X - Limit, "down_tick", A_TickCount - 500))
		AssertEqual(1, Rows.Length)
		for Name, Value in Map("type", "mouse_drag", "app", "editor.exe", "button", Button, "x1", X - Limit, "y1", Y,
			"x2", X, "y2", Y, "dist_px", Limit)
			AssertEqual(Value, Rows[1][Name], Button . " " . Name)
		AssertTrue(Rows[1]["duration_ms"] >= 500 && Rows[1]["duration_ms"] < 60000)
		Rows := _KMBT_Press(Button, Map("down_x", X - 30, "down_y", Y + 40))
		AssertEqual(50, Rows[1]["dist_px"])
	}
	Rows := _KMBT_Press("middle", Map("down_x", X - 300))
	AssertEqual("mouse_click", Rows[1]["type"], "the middle button drags nothing")
}
Test("Mouse buttons: a press moved far enough is a drag (mouse-buttons)",
	JournalHome_Run.Bind(_KMBT_Run.Bind(_KMBT_Uninterrupted.Bind(_KMBT_Drags))))

_KMBT_Refused() {
	global _Stub_AppendLogRows
	for Button, Parts in _KMBT_Buttons {
		Prefix := Parts[1] . "_"
		AssertEqual(0, _KMBT_Press(Button, Map("hwnd", 1)).Length, "released over another window")
		AssertEqual(0, _KMBT_Press(Button, Map("focus_gen", MetricsFocusCache.generation - 1)).Length, "another focus")
		AssertEqual(0, _KMBT_Press(Button, Map("authorized", false)).Length, "pressed where nothing is recorded")
		MetricsFilters.disabled_apps := Map("editor.exe", true)
		Parts[2].Call()
		AssertFalse(KLMouse.%(Prefix . "authorized")%, "a press in an excluded application")
		MetricsFilters.disabled_apps := Map()
		_Stub_AppendLogRows := []
		Parts[3].Call()
		AssertEqual(0, _Stub_AppendLogRows.Length)
		Parts[2].Call()
		MetricsFilters.disabled_apps := Map("editor.exe", true)
		Parts[3].Call()
		AssertEqual(0, _Stub_AppendLogRows.Length, "a release in one")
		MetricsFilters.disabled_apps := Map()
		Parts[2].Call()
		Keystats.initialized := false
		Parts[3].Call()
		AssertEqual(0, _Stub_AppendLogRows.Length, "statistics are off")
		Parts[2].Call()
		AssertFalse(KLMouse.%(Prefix . "authorized")%)
		Keystats.initialized := true
		Parts[2].Call()
		Suspend(true)
		try {
			Parts[3].Call()
			AssertFalse(KLMouse.%(Prefix . "held")% || KLMouse.%(Prefix . "authorized")%, "a pause forgets the press")
			Parts[2].Call()
			AssertFalse(KLMouse.%(Prefix . "authorized")%)
		} finally Suspend(false)
		Parts[3].Call()
		AssertEqual(0, _Stub_AppendLogRows.Length, "a press during the pause")
	}
	AssertEqual(0, Keystats.session_clicks, "nothing refused is counted")
}
Test("Mouse buttons: a press nothing may record is neither written nor counted (mouse-buttons)",
	JournalHome_Run.Bind(_KMBT_Run.Bind(_KMBT_Refused)))

_KMBT_Wheel() {
	global _Stub_AppendLogRows
	KLMouse.scroll_ticks := 0, KLMouse.scroll_h_ticks := 0, KLMouse.scroll_start := 0, KLMouse.scroll_last := 0
	KLMouse.scroll_flush_fn := (*) => 0
	try {
		KL_Mouse_OnWheelUp(), KL_Mouse_OnWheelUp(), KL_Mouse_OnWheelDown()
		AssertEqual(1, KLMouse.scroll_ticks)
		KL_Mouse_OnWheelRight(), KL_Mouse_OnWheelRight(), KL_Mouse_OnWheelLeft()
		AssertEqual(1, KLMouse.scroll_h_ticks)
		AssertEqual(6, Keystats.session_scrolls)
		AssertTrue(KLMouse.scroll_start > 0 && KLMouse.scroll_last >= KLMouse.scroll_start)
	} finally {
		SetTimer(KLMouse.scroll_flush_fn, 0)
		KLMouse.scroll_flush_fn := unset
	}
	KL_Mouse_FlushScroll()
	AssertEqual(1, _Stub_AppendLogRows.Length)
	AssertEqual("horizontal", _Stub_AppendLogRows[1]["direction"])
	AssertEqual("editor.exe", _Stub_AppendLogRows[1]["app"])
	AssertEqual(0, KLMouse.scroll_ticks + KLMouse.scroll_h_ticks + KLMouse.scroll_start + KLMouse.scroll_last)
}
Test("Mouse buttons: each turn of the wheel is counted, up from down (mouse-buttons)",
	JournalHome_Run.Bind(_KMBT_Run.Bind(_KMBT_Wheel)))

; The names of the subscriber lists the module joins.
_KMBT_Life() {
	Events := ["LDOWN", "LUP", "RDOWN", "RUP", "MDOWN", "MUP", "WUP", "WDN", "WRIGHT", "WLEFT"]
	Counts := () => _KMBT_Subscribers(Events)
	Before := Counts.Call()
	for Name in ["lbtn", "rbtn", "mbtn"]
		KLMouse.%Name . "_held"% := true, KLMouse.%Name . "_authorized"% := true
	KL_Mouse_Start()
	Flush := KLMouse.scroll_flush_fn
	KL_Mouse_Start()
	AssertTrue(KLMouse.scroll_flush_fn == Flush, "a second start changes nothing")
	for Index, Count in Counts.Call()
		AssertEqual(Before[Index] + 1, Count, Events[Index] . " has its handler")
	KLMouse.scroll_ticks := 2, KLMouse.scroll_start := A_TickCount, KLMouse.scroll_last := A_TickCount
	KL_Mouse_Stop()
	AssertEqual(1, _Stub_AppendLogRows.Length, "the turns under way are written at the exit")
	for Index, Count in Counts.Call()
		AssertEqual(Before[Index], Count, Events[Index] . " is given back")
	AssertFalse(KLMouse.HasOwnProp("park_timer_fn") || KLMouse.HasOwnProp("scroll_flush_fn"))
	for Name in ["lbtn", "rbtn", "mbtn"]
		AssertFalse(KLMouse.%Name . "_held"% || KLMouse.%Name . "_authorized"%, Name)
}
_KMBT_Subscribers(Events) {
	Counts := []
	for Name in Events
		Counts.Push(HookDispatcher._subscribers.Get(HookDispatcherConst.%"EVT_MS_" . Name%, []).Length)
	return Counts
}
Test("Mouse buttons: the module joins the shared hook once and leaves it (mouse-buttons)",
	JournalHome_Run.Bind(_KMBT_Run.Bind(_KMBT_Life)))
