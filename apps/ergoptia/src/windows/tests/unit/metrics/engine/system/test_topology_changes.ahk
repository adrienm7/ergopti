; tests/unit/metrics/engine/system/test_topology_changes.ahk

; ==============================================================================
; MODULE: Window Topology Change Tests
; DESCRIPTION:
; Which moves, resizes, state and monitor changes of a window are counted: on both
; sides of each limit, once per settled change, with what the window was before.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body over a fresh observer; Seen receives each event.
_KTC_Run(Body) {
	Names := ["hwnd", "x", "y", "w", "h", "state", "monitor_idx", "monitor_id", "pending_type", "pending_ticks",
		"monitor_pending_from", "monitor_pending_to", "monitor_pending_idx", "monitor_pending_ticks"]
	Saved := Map()
	for Name in Names
		Saved[Name] := KLTopo.%Name%
	Seen := []
	Look := (Changes := "", Times := 1) => _KTC_Look(Seen, Changes, Times)
	try {
		KL_Topo_ResetObservation()
		Body.Call(Seen, Look)
	} finally {
		KL_Topo_ResetObservation()
		for Name, Value in Saved
			KLTopo.%Name% := Value
	}
}

; Observes the window at 100,100 sized 800x600, with the changes given, some times.
_KTC_Look(Seen, Changes, Times) {
	At := Map("hwnd", 5, "x", 100, "y", 100, "w", 800, "h", 600, "state", "normal", "id", "A", "index", 1)
	if Changes is Map
		for Name, Value in Changes
			At[Name] := Value
	loop Times
		KL_Topo_ProcessObservation(At["hwnd"], At["x"], At["y"], At["w"], At["h"], At["state"],
			Map("id", At["id"], "index", At["index"], "width", 1920), "app.exe",
			(Kind, Data) => Seen.Push(Map("kind", Kind, "data", Data)))
	return Seen.Length
}

_KTC_Holds(Event, Kind, Expected) {
	AssertEqual(Kind, Event["kind"])
	AssertEqual("app.exe", Event["data"]["app"])
	AssertEqual(Expected.Count + 1, Event["data"].Count, Kind . " says no more")
	for Name, Value in Expected
		AssertEqual(Value, Event["data"][Name], Kind . " " . Name)
}

_KTC_Limits(Seen, Look) {
	Look.Call()
	for Name, Limit in Map("x", 10, "y", 10, "w", 8, "h", 8) {
		for Sign in [1, -1] {
			Base := Name = "w" ? 800 : Name = "h" ? 600 : 100
			AssertEqual(0, Look.Call(Map(Name, Base + Sign * Limit), 3), Name . " at the limit is a tremor")
			Look.Call()
			AssertEqual(1, Look.Call(Map(Name, Base + Sign * (Limit + 1)), 2), Name . " past the limit is a change")
			AssertEqual(1, Look.Call(Map(Name, Base + Sign * (Limit + 1)), 3), "a settled change is counted once")
			KL_Topo_ResetObservation(), Seen.Length := 0
			Look.Call()
		}
	}
}
Test("Window topology: a change counts from its limit on, once (topology-changes)", _KTC_Run.Bind(_KTC_Limits))

_KTC_Contents(Seen, Look) {
	Look.Call()
	Look.Call(Map("x", 300, "y", 150), 2)
	_KTC_Holds(Seen[1], "window_move", Map("from_x", 100, "from_y", 100, "to_x", 300, "to_y", 150))
	Look.Call(Map("x", 300, "y", 150, "w", 900, "h", 700), 2)
	_KTC_Holds(Seen[2], "window_resize", Map("old_w", 800, "old_h", 600, "new_w", 900, "new_h", 700))
	Look.Call(Map("x", 0, "y", 1, "w", 1920, "h", 1080, "state", "maximized"), 2)
	_KTC_Holds(Seen[3], "window_state_change",
		Map("from_state", "normal", "to_state", "maximized", "x", 0, "y", 1, "w", 1920, "h", 1080))
	AssertEqual(3, Look.Call(Map("x", 0, "y", 1, "w", 1920, "h", 1080, "state", "maximized"), 2))
	Look.Call(Map("x", 0, "y", 1, "w", 1920, "h", 1080, "state", "maximized", "id", "B", "index", 2), 2)
	_KTC_Holds(Seen[4], "monitor_focus_change", Map("from_monitor", "A", "to_monitor", "B"))
	AssertEqual("B", KLTopo.monitor_id)
	AssertEqual(2, KLTopo.monitor_idx)
	AssertEqual(4, Look.Call(Map("x", 0, "y", 1, "w", 1920, "h", 1080, "state", "maximized", "id", "B", "index", 3), 3))
	AssertEqual(3, KLTopo.monitor_idx, "the same monitor under another number")
}
Test("Window topology: a change says what the window was and is (topology-changes)", _KTC_Run.Bind(_KTC_Contents))

_KTC_Unsettled(Seen, Look) {
	Look.Call()
	AssertEqual(0, Look.Call(Map("x", 300)), "one look is not enough")
	AssertEqual(0, Look.Call(), "the window came back")
	AssertEqual(0, Look.Call(Map("x", 300)))
	AssertEqual(0, Look.Call(Map("x", 300, "w", 900)), "another change starts its own count")
	AssertEqual(1, Look.Call(Map("x", 400, "w", 950)))
	AssertEqual("window_resize", Seen[1]["kind"])
	AssertEqual(950, Seen[1]["data"]["new_w"], "the size it settled on")
	AssertEqual(1, Look.Call(Map("x", 400, "w", 950), 3), "the move came with the resize")
	KL_Topo_ResetObservation(), Seen.Length := 0
	Look.Call()
	AssertEqual(0, Look.Call(Map("id", "B", "index", 2)))
	AssertEqual("B", KLTopo.monitor_pending_to)
	AssertEqual(0, Look.Call(), "back on the first monitor")
	AssertEqual("", KLTopo.monitor_pending_from . KLTopo.monitor_pending_to)
	AssertEqual(0, KLTopo.monitor_pending_idx + KLTopo.monitor_pending_ticks)
	AssertEqual(0, Look.Call(Map("id", "B", "index", 2)))
	AssertEqual(0, Look.Call(Map("id", "C", "index", 3)), "a third monitor starts again")
	AssertEqual(0, Look.Call(Map("id", "", "index", 0)), "a window between monitors is on none")
	AssertEqual(1, KLTopo.monitor_idx)
	AssertEqual(0, Look.Call(Map("id", "C", "index", 3)))
	AssertEqual(1, Look.Call(Map("id", "C", "index", 4)))
	AssertEqual("A", Seen[1]["data"]["from_monitor"])
	AssertEqual("C", Seen[1]["data"]["to_monitor"])
	AssertEqual(4, KLTopo.monitor_idx)
	AssertEqual("", KLTopo.monitor_pending_from . KLTopo.monitor_pending_to)
	AssertEqual(0, KLTopo.monitor_pending_idx + KLTopo.monitor_pending_ticks)
}
Test("Window topology: a change that did not settle is not counted (topology-changes)", _KTC_Run.Bind(_KTC_Unsettled))

_KTC_Baseline(Seen, Look) {
	Look.Call(Map("state", "maximized"))
	for Name, Value in Map("hwnd", 5, "x", 100, "y", 100, "w", 800, "h", 600, "state", "maximized",
		"monitor_id", "A", "monitor_idx", 1)
		AssertEqual(Value, KLTopo.%Name%, Name)
	Look.Call(Map("x", 105, "y", 95, "w", 804, "h", 596, "state", "maximized"))
	for Name, Value in Map("x", 105, "y", 95, "w", 804, "h", 596)
		AssertEqual(Value, KLTopo.%Name%, "a tremor moves the starting point: " . Name)
	Look.Call(Map("x", 500, "state", "maximized"))
	AssertEqual(1, KLTopo.pending_ticks)
	Look.Call(Map("hwnd", 6, "x", 500))
	AssertEqual(6, KLTopo.hwnd)
	AssertEqual(0, KLTopo.pending_ticks, "another window starts afresh")
	AssertEqual("", KLTopo.pending_type)
	AssertEqual(0, Seen.Length)
	KL_Topo_ResetObservation()
	for Name, Value in Map("hwnd", 0, "x", -99999, "y", -99999, "w", 0, "h", 0, "state", "", "monitor_id", "",
		"monitor_idx", 0)
		AssertEqual(Value, KLTopo.%Name%, "nothing observed: " . Name)
}
Test("Window topology: each window starts from its own place (topology-changes)", _KTC_Run.Bind(_KTC_Baseline))

_KTC_Receipts() {
	Receipt := KL_Topo_NormalizeMonitorReceipt(Map("id", "A", "index", 2, "width", 1920))
	AssertEqual("A", Receipt["id"])
	AssertEqual(2, Receipt["index"])
	AssertEqual(1920, Receipt["width"])
	for Case_ in [[Map(), "", 0], [3, "INDEX:3", 3], [1, "INDEX:1", 1], [0, "", 0], ["none", "", 0]] {
		Receipt := KL_Topo_NormalizeMonitorReceipt(Case_[1])
		AssertEqual(Case_[2], Receipt["id"])
		AssertEqual(Case_[3], Receipt["index"])
		AssertEqual(0, Receipt["width"])
	}
	MonitorGetWorkArea(1, &Left, &Top, &Right, &Bottom)
	for Point in [[Left, Top], [Right - 1, Bottom - 1]] {
		Receipt := KL_Topo_MonitorReceipt(Point*)
		AssertEqual(1, Receipt["index"])
		AssertEqual(Right - Left, Receipt["width"])
		AssertTrue(Receipt["id"] != "")
		AssertEqual(Right - Left, KL_Topo_MonitorWidth(Point*))
		AssertEqual(1, KL_Topo_MonitorIdx(Point*))
	}
	for Point in [[-900000, Top], [900000, Top], [Left, -900000], [Left, 900000]] {
		Receipt := KL_Topo_MonitorReceipt(Point*)
		AssertEqual("", Receipt["id"])
		AssertEqual(0, Receipt["index"] + Receipt["width"], "a point outside every screen")
	}
}
Test("Window topology: a point is on the screen that shows it (topology-changes)", _KTC_Receipts)

_KTC_Desktops() {
	Gap := KLTopoConst.DESKTOP_SWITCH_MIN_GAP_MS
	AssertFalse(KL_Topo_IsLikelyDesktopSwitch(false, 0, 9000), "the window left was closed")
	AssertTrue(KL_Topo_IsLikelyDesktopSwitch(true, 0, 9000), "a window never seen before")
	AssertTrue(KL_Topo_IsLikelyDesktopSwitch(true, 0, 1), "even when the computer has just started")
	AssertFalse(KL_Topo_IsLikelyDesktopSwitch(true, 9000 - Gap, 9000), "back within the limit: a quick switch")
	AssertTrue(KL_Topo_IsLikelyDesktopSwitch(true, 9000 - Gap - 1, 9000))
}
Test("Window topology: a window unseen for long is on another desktop (topology-changes)", _KTC_Desktops)

_KTC_Life() {
	global _Stub_AppendLogRows
	Armed := [], SavedRows := _Stub_AppendLogRows, SavedSeen := KLTopo.seen_hwnds, SavedPrev := KLTopo.prev_hwnd
	Timer := (Callback, Period) => Armed.Push(Period)
	try {
		KLTopo.seen_hwnds := Map(7, 1), KLTopo.prev_hwnd := 7
		AssertTrue(KL_Topo_Start(Timer))
		AssertTrue(KLTopo.HasOwnProp("tick_fn"))
		KLTopo.w := 5
		AssertTrue(KL_Topo_Stop(Timer))
		AssertFalse(KLTopo.HasOwnProp("tick_fn"))
		AssertEqual(2, Armed.Length)
		AssertEqual(1500, Armed[1])
		AssertEqual(0, Armed[2])
		AssertEqual(0, KLTopo.seen_hwnds.Count + KLTopo.prev_hwnd + KLTopo.w)
		_Stub_AppendLogRows := []
		KL_Topo_LogEvent("window_move", Map("app", "a.exe", "to_x", 4))
		AssertEqual(1, _Stub_AppendLogRows.Length)
		AssertEqual("window_move", _Stub_AppendLogRows[1]["type"])
		AssertEqual("a.exe", _Stub_AppendLogRows[1]["app"])
		AssertEqual(4, _Stub_AppendLogRows[1]["to_x"])
	} finally {
		_Stub_AppendLogRows := SavedRows, KLTopo.seen_hwnds := SavedSeen, KLTopo.prev_hwnd := SavedPrev
	}
}
Test("Window topology: the observer starts and stops clean (topology-changes)", _KTC_Life)
