; tests/fixtures/metrics/capture/window_topology_body.ahk

; ==============================================================================
; MODULE: Window Topology Child
; DESCRIPTION:
; One look at the window in front: which desktop, which screen, which state. The
; windows, the screens and the registry are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include capture_doubles.ahk
#Include ../../../../metrics/engine/system/window_topology.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; The window in front and the screens: [left, top, right, bottom, name].
global Window := {hwnd: 80, x: 100, y: 100, w: 800, h: 600, state: 0}, Screens := []

KL_NowTimestamp() => "now"
WinExist(Title) => Called("exists", Title)
WinGetMinMax(Title) => (Called("state", Title), Window.state)
WinGetPos(&X, &Y, &W, &H, Title) => (Called("place", Title), X := Window.x, Y := Window.y, W := Window.w, H := Window.h)
MonitorGetCount() => Screens.Length
MonitorGetName(N) => Called("name " . N) == "none" ? "" : Screens[N][5]
MonitorGetWorkArea(N, &Left, &Top, &Right, &Bottom) => (Called("area " . N), Left := Screens[N][1], Top := Screens[N][2],
	Right := Screens[N][3], Bottom := Screens[N][4])
RegRead(Key, Name) => Called("read", Key, Name)

class SystemControl {
	SessionId() => Called("session")
}

Reset() {
	global Screens := [[0, 0, 1920, 1040, "A"], [1920, 0, 3200, 984, "B"]]
	Collecting()
	Window.hwnd := 80, Window.x := 100, Window.y := 100, Window.w := 800, Window.h := 600, Window.state := 0
	Child.answers["exists"] := (Title) => Title == "A" ? Window.hwnd : Child.answers.Get("alive", 1)
	Child.answers["read"] := "desk1"
	KL_Topo_ResetObservation()
	KLTopo.seen_hwnds := Map(), KLTopo.prev_hwnd := 0
	KLDesktop.current := ""
}





; ===========================
; ===========================
; ======= 2/ Desktops =======
; ===========================
; ===========================

Case_Untouched() {
	Same("0 -99999 -99999 0 0  0 ,  0   0 0, 0 0 ", Untouched)
}

Case_ReadDesktop() {
	Own := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\"
	Same("desk1", KL_Desktop_ReadCurrent())
	Same("read " . Own . "VirtualDesktops CurrentVirtualDesktop", Calls())
	Child.answers["read"] := (Key, Name) => InStr(Key, "SessionInfo") ? "desk2" : Refuse(), Child.answers["session"] := 3
	Same("desk2", KL_Desktop_ReadCurrent())
	Same("read " . Own . "VirtualDesktops CurrentVirtualDesktop, session, read " . Own . "SessionInfo\3\VirtualDesktops CurrentVirtualDesktop", Calls())
	Child.answers["read"] := Refuse
	Same("", KL_Desktop_ReadCurrent())
	Child.answers["session"] := Refuse
	Calls()
	Same("", KL_Desktop_ReadCurrent())
	Same("session", SubStr(Calls(), -7), "a session that is not known has no key")
}

Case_Desktop() {
	See(Id) => KL_Desktop_Observe(Id, KL_AppendLog, KL_NowTimestamp) . " " . Calls() . " " . KLDesktop.current
	Same("0  a", See("a"))
	Same("0  a", See("a"))
	Same("1 row action=space_change space_id=b timestamp=now type=system_event b", See("b"))
	Same("1 row action=space_change space_id=B timestamp=now type=system_event B", See("B"))
	Same("0  ", See(""))
	Same("0  c", See("c"), "a change that was not seen is not counted")
	KL_Desktop_Reset()
	Same("", KLDesktop.current)
}

Case_Likely() {
	Same(false, KL_Topo_IsLikelyDesktopSwitch(false, 0, 9000))
	Same(true, KL_Topo_IsLikelyDesktopSwitch(true, 0, 9000))
	Same(false, KL_Topo_IsLikelyDesktopSwitch(true, 1, 3001))
	Same(false, KL_Topo_IsLikelyDesktopSwitch(true, 6000, 9000))
	Same(true, KL_Topo_IsLikelyDesktopSwitch(true, 5999, 9000))
	KL_Topo_CheckVirtualDesktop(70, 0)
	Same("exists ahk_id 70, row app=app.exe type=virtual_desktop_switch", Calls())
	KL_Topo_CheckVirtualDesktop(70, A_TickCount)
	Same("exists ahk_id 70", Calls())
	Child.answers["alive"] := 0
	KL_Topo_CheckVirtualDesktop(70, 0)
	Same("exists ahk_id 70", Calls(), "the window left was closed")
	Child.answers["exists"] := Refuse
	KL_Topo_CheckVirtualDesktop(70, 0)
	Same("exists ahk_id 70", Calls())
}





; ==========================
; ==========================
; ======= 3/ Screens =======
; ==========================
; ==========================

Case_Screens() {
	On(X, Y) {
		R := KL_Topo_MonitorReceipt(X, Y)
		return R["id"] . " " . R["index"] . " " . R["width"]
	}
	for Row in [[0, 0, "A 1 1920"], [1919, 1039, "A 1 1920"], [1920, 983, "B 2 1280"], [1920, 984, " 0 0"], [3199, 0, "B 2 1280"], [3200, 0, " 0 0"],
		[-1, 0, " 0 0"], [0, -1, " 0 0"], [0, 1040, " 0 0"]]
		Same(Row[3], On(Row[1], Row[2]), Row[1] . "," . Row[2])
	Child.answers["name 2"] := "none"
	Same("1920,0,3200,984 2 1280", On(1920, 0), "a screen without a name is known by its place")
	Child.answers["name 2"] := Refuse
	Same("1920,0,3200,984 2 1280", On(1920, 0))
	Child.answers["area 1"] := Refuse
	Same("1920,0,3200,984 2 1280", On(1920, 0))
	Same("1280 2", KL_Topo_MonitorWidth(1920, 0) . " " . KL_Topo_MonitorIdx(1920, 0))
	for Row in [[Map("id", "A", "index", 2, "width", 5), "A 2 5"], [Map(), " 0 0"], [3, "INDEX:3 3 0"], [1, "INDEX:1 1 0"], [0, " 0 0"], ["none", " 0 0"]] {
		R := KL_Topo_NormalizeMonitorReceipt(Row[1])
		Same(Row[2], R["id"] . " " . R["index"] . " " . R["width"])
	}
}





; =======================
; =======================
; ======= 4/ Look =======
; =======================
; =======================

; One look; answers the rows it wrote.
Look() {
	KL_Topo_Tick()
	Rows := ""
	for Text in StrSplit(Calls(), ", ")
		if SubStr(Text, 1, 3) == "row"
			Rows .= (Rows == "" ? "" : ", ") . SubStr(Text, 5)
	return Rows
}

; The state observed: "state screen place".
Seen() => KLTopo.state . " " . KLTopo.monitor_id . " " . KLTopo.x . " " . KLTopo.y . " " . KLTopo.w . " " . KLTopo.h . " " . KLTopo.hwnd

Case_Tick() {
	KL_Topo_Tick()
	Same("filter, read HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops CurrentVirtualDesktop, exists A, "
		. "place ahk_id 80, state ahk_id 80, area 1, name 1", Calls())
	Same("normal A 100 100 800 600 80 desk1", Seen() . " " . KLDesktop.current)
	Same("80 1", KLTopo.prev_hwnd . " " . (A_TickCount - KLTopo.seen_hwnds[80] < 2000))
	Window.x := 400
	Same("", Look())
	Same("app=app.exe from_x=100 from_y=100 to_x=400 to_y=100 type=window_move", Look())
	Child.answers["read"] := "desk2"
	Same("action=space_change space_id=desk2 timestamp=now type=system_event", Look())
}

Case_TickOff() {
	for Off in [(*) => Child.answers["filter"] := true, (*) => Keystats.initialized := false] {
		Reset()
		KLDesktop.current := "desk0"
		Off()
		KL_Topo_Tick()
		Same(A_Index == 1 ? "filter " : " desk0", Calls() . " " . KLDesktop.current)
	}
	Reset()
	KLDesktop.current := "desk0"
	Suspended(KL_Topo_Tick)
	Same(" ", Calls() . " " . KLDesktop.current, "what changed during a pause is not counted")
	Child.answers["filter"] := Refuse
	KL_Topo_Tick()
	Same("normal A 100 100 800 600 80", Seen())
}

Case_NoWindow() {
	Window.hwnd := 0
	Same("", Look())
	Same("0 0", KLTopo.prev_hwnd . " " . KLTopo.seen_hwnds.Count)
	Child.answers["exists"] := Refuse
	Same("", Look())
	Same("0 0", KLTopo.prev_hwnd . " " . KLTopo.seen_hwnds.Count)
	Reset()
	Window.w := 0
	Same("", Look())
	Same(0, KLTopo.hwnd)
	Window.w := 1
	Child.answers["place"] := Refuse
	Same("", Look())
	Same("80 0", KLTopo.prev_hwnd . " " . KLTopo.hwnd, "a window that closed while it was read")
}

Case_States() {
	See(Changes*) {
		KL_Topo_ResetObservation()
		Window.x := 100, Window.w := 800, Window.state := 0
		loop Changes.Length // 2
			Window.%Changes[A_Index * 2 - 1]% := Changes[A_Index * 2]
		Look()
		return KLTopo.state . " " . KLTopo.monitor_id
	}
	Same("maximized A", See("state", 1, "w", 960))
	Same("minimized A", See("state", -1, "w", 960))
	Same("minimized ", See("state", -1, "x", -32000))
	Same("maximized B maximized A", See("state", 1, "x", 1520) . " " . See("state", 1, "x", 1519))
	Window.y := 740
	Same("maximized ", See("state", 1))
	Window.y := 739
	Same("maximized A", See("state", 1))
	Window.y := 100
	for W, State in Map(955, "normal", 956, "snapped", 960, "snapped", 964, "snapped", 965, "normal")
		Same(State . " A", See("w", W), "width " . W)
	Same("snapped B", See("x", 1920, "w", 640))
	Same("normal B", See("x", 1520, "w", 800), "the screen is that of the window's middle")
	Same("normal A", See("x", 1519, "w", 800))
	Same("normal ", See("x", 5000, "w", 4), "a window outside every screen is not half of one")
	Window.y := 740
	Same("normal ", See())
	Window.y := 739
	Same("normal A", See())
	Child.answers["state"] := Refuse
	Same("normal A", See("state", 1))
}

Case_TickDesktops() {
	Look()
	Window.hwnd := 81
	Same("app=app.exe type=virtual_desktop_switch", Look(), "a window never seen in front")
	Window.hwnd := 80
	Same("", Look(), "back at once: a quick switch")
	Same("", Look())
	KLTopo.seen_hwnds[81] := 1, Window.hwnd := 81
	Same("app=app.exe type=virtual_desktop_switch", Look())
	KLTopo.seen_hwnds := Map()
	loop 510
		KLTopo.seen_hwnds[A_Index + 1000] := 1
	Look()
	Same(511, KLTopo.seen_hwnds.Count)
	Window.hwnd := 80
	Look()
	Same(512, KLTopo.seen_hwnds.Count)
	Window.hwnd := 82
	Look()
	Same(1, KLTopo.seen_hwnds.Count, "a full list starts again")
}





; ==========================
; ==========================
; ======= 5/ Changes =======
; ==========================
; ==========================

; Observes the window with these changes, some times; answers the rows.
Observe(Times := 1, Changes*) {
	At := Map("hwnd", 5, "x", 100, "y", 100, "w", 800, "h", 600, "state", "normal", "id", "A", "index", 1)
	loop Changes.Length // 2
		At[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	loop Times
		KL_Topo_ProcessObservation(At["hwnd"], At["x"], At["y"], At["w"], At["h"], At["state"], Map("id", At["id"], "index", At["index"]), "app.exe")
	return Calls()
}

Pending() => KLTopo.pending_type . " " . KLTopo.pending_ticks . ", " . KLTopo.monitor_pending_from . " " . KLTopo.monitor_pending_to . " "
	. KLTopo.monitor_pending_idx . " " . KLTopo.monitor_pending_ticks . ", " . KLTopo.monitor_id . " " . KLTopo.monitor_idx

Case_Changes() {
	Same("", Observe())
	Same("normal A 100 100 800 600 5", Seen())
	for Row in [["x", 110, 111, "from_x=100 from_y=100 to_x=111 to_y=100 type=window_move"],
		["y", 90, 89, "from_x=100 from_y=100 to_x=100 to_y=89 type=window_move"],
		["w", 808, 809, "new_h=600 new_w=809 old_h=600 old_w=800 type=window_resize"],
		["h", 592, 591, "new_h=591 new_w=800 old_h=600 old_w=800 type=window_resize"]] {
		KL_Topo_ResetObservation(), Observe()
		Same("", Observe(3, Row[1], Row[2]), Row[1])
		Observe()
		Same("", Observe(1, Row[1], Row[3]))
		Same("row app=app.exe " . Row[4], Observe(1, Row[1], Row[3]))
		Same("", Observe(3, Row[1], Row[3]), "a settled change is told once")
	}
	KL_Topo_ResetObservation(), Observe(1, "w", 1)
	Same("row app=app.exe from_x=100 from_y=100 to_x=200 to_y=100 type=window_move", Observe(2, "w", 1, "x", 200), "the thinnest window")
	KL_Topo_ResetObservation(), Observe()
	Same("row app=app.exe from_state=normal h=700 to_state=maximized type=window_state_change w=900 x=1 y=2",
		Observe(2, "state", "maximized", "x", 1, "y", 2, "w", 900, "h", 700))
	Same("maximized A 1 2 900 700 5", Seen())
	Same("", Observe(1, "state", "maximized", "x", 5, "y", 6, "w", 904, "h", 704))
	Same("maximized A 5 6 904 704 5 0", Seen() . " " . KLTopo.pending_ticks, "a tremor moves the starting point")
}

Case_Unsettled() {
	Observe()
	Observe(1, "x", 300)
	Same("window_move 1,   0 0, A 1", Pending())
	Observe()
	Same("window_move 0,   0 0, A 1", Pending())
	Observe(1, "x", 300)
	Same("window_move 1,   0 0, A 1", Pending())
	Same("", Observe(1, "x", 300, "w", 900))
	Same("window_resize 1,   0 0, A 1", Pending())
	Same("row app=app.exe new_h=600 new_w=950 old_h=600 old_w=800 type=window_resize", Observe(1, "x", 300, "w", 950))
	Same(" 0,   0 0, A 1 normal A 300 100 950 600 5", Pending() . " " . Seen())
	Observe(1, "x", 600, "w", 950)
	Same("", Observe(1, "hwnd", 6, "x", 700, "id", "B", "index", 2))
	Same(" 0,   0 0, B 2 normal B 700 100 800 600 6", Pending() . " " . Seen(), "another window starts afresh")
	Same(false, KLTopo.HasOwnProp("pending_data"))
}

Case_ScreenChange() {
	Observe()
	Same("", Observe(1, "id", "B", "index", 2))
	Same(" 0, A B 2 1, A 1", Pending())
	Observe()
	Same(" 0,   0 0, A 1", Pending())
	Observe(1, "id", "B", "index", 2)
	Same("", Observe(1, "id", "C", "index", 3), "a third screen starts its own count")
	Same(" 0, A C 3 1, A 1", Pending())
	Observe(1, "id", "", "index", 9)
	Same(" 0,   0 0, A 1", Pending(), "between two screens it is on none")
	Observe(1, "index", 4)
	Same(" 0,   0 0, A 4", Pending(), "the same screen under another number")
	Observe(1, "id", "C", "index", 3)
	Same("row app=app.exe from_monitor=A to_monitor=C type=monitor_focus_change", Observe(1, "id", "C", "index", 5))
	Same(" 0,   0 0, C 5", Pending())
	KLTopo.monitor_pending_from := "Z", KLTopo.monitor_pending_to := "D", KLTopo.monitor_pending_ticks := 1
	Same("", Observe(1, "id", "D", "index", 6))
	Same(" 0, C D 6 1, C 5", Pending())
}

Case_Life() {
	KL_Topo_Start("own")
	Same("span KL.Topology, timers window topology tick_fn:1500 KLTopo own", Calls())
	Timer("tick_fn").Call()
	Same("filter", SubStr(Calls(), 1, 6))
	Child.answers["stop window topology tick_fn"] := "stopped"
	Same("stopped", KL_Topo_Stop("own"))
	Same("stop window topology tick_fn KLTopo own", Calls())
	Same("0 0 ", KLTopo.seen_hwnds.Count . " " . KLTopo.prev_hwnd . " " . KLDesktop.current)
	Same("  -99999 -99999 0 0 0", Seen())
	Same(" 0,   0 0,  0", Pending())
}

Before() => KLTopo.hwnd . " " . KLTopo.x . " " . KLTopo.y . " " . KLTopo.w . " " . KLTopo.h . " " . KLTopo.state . " " . KLTopo.monitor_idx . " "
	. KLTopo.monitor_id . ", " . KLTopo.pending_type . " " . KLTopo.pending_ticks . " " . KLTopo.monitor_pending_from . " "
	. KLTopo.monitor_pending_to . " " . KLTopo.monitor_pending_idx . " " . KLTopo.monitor_pending_ticks . ", " . KLTopo.seen_hwnds.Count . " "
	. KLTopo.prev_hwnd . " " . KLDesktop.current
global Untouched := Before()

Child_RunCases(Reset, Case_Untouched, Case_ReadDesktop, Case_Desktop, Case_Likely, Case_Screens, Case_Tick, Case_TickOff, Case_NoWindow,
	Case_States, Case_TickDesktops, Case_Changes, Case_Unsettled, Case_ScreenChange, Case_Life)
