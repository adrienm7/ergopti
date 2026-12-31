; tests/unit/metrics/ui/test_widget_config_store.ahk

; ==============================================================================
; MODULE: Widget Configuration Store Tests
; DESCRIPTION:
; How the widget's preferences and place are read, saved and put back: a refused
; write changes nothing on screen or in memory, and the place is one pair that
; only its last owner may put back.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

_KLCW_Boolean() {
	for Key in ["wpm_widget_visible", "wpm_widget_colors", "wpm_widget_graph"]
		AssertEqual(ManifestDefaultFor("metrics." . Key), _WPMWidget_ConfigBoolean("_", Key), Key)
	AssertEqual(true, _WPMWidget_ConfigBoolean(1, "k"))
	AssertEqual(false, _WPMWidget_ConfigBoolean(0, "k"))
	for Refused in [2, -1, "1", "", 1.0, Map()] {
		Threw := false
		try _WPMWidget_ConfigBoolean(Refused, "k")
		catch TypeError
			Threw := true
		AssertTrue(Threw, "value " . A_Index . " is no boolean")
	}
}
Test("Widget preferences: only a true or a false is one (widget-config-read)", _KLCW_Boolean)

_KLCW_OnScreen() {
	Areas := [{Left: 0, Top: 0, Right: 100, Bottom: 100}, {Left: -100, Top: 50, Right: 0, Bottom: 150}]
	; The center of a surface of 20 by 10
	for Row in [[-10, -5, true], [89, 94, true], [90, 0, false], [0, 95, true], [0, 96, true], [-11, -5, false], [-10, -6, false],
		[-110, 45, true], [-111, 45, false], [-110, 44, false], [-20, 145, false], [-20, 144, true]] {
		Expected := Row[3]
		if A_Index == 4 || A_Index == 5
			Expected := false
		AssertEqual(Expected, _WPMWidget_RectCenterIsOnScreen(Row[1], Row[2], 20, 10, Areas), Row[1] . "," . Row[2])
	}
	AssertEqual(false, _WPMWidget_RectCenterIsOnScreen(0, 0, 20, 10, []))
	Current := _WPMWidget_CurrentWorkAreas()
	AssertEqual(MonitorGetCount(), Current.Length)
	MonitorGetWorkArea(1, &Left, &Top, &Right, &Bottom)
	AssertEqual(Left . " " . Top . " " . Right . " " . Bottom,
		Current[1].Left . " " . Current[1].Top . " " . Current[1].Right . " " . Current[1].Bottom)
}
Test("Widget place: a surface is reachable while its center is on a screen (widget-config-read)", _KLCW_OnScreen)

; Loads a saved pair and size over the place 10,20; answers "x,y size".
_KLCW_Load(Home, Pair, Scale := "_", Graph := false, Areas := unset) {
	WPMWidget.pos_x := 10, WPMWidget.pos_y := 20
	Home.Store := Map("wpm_widget.pos", Pair, "wpm_widget.scale", Scale)
	WPMWidget_LoadConfig(Map("metrics", Map("wpm_widget_graph", Graph)),
		IsSet(Areas) ? Areas : [{Left: 0, Top: 0, Right: 1000, Bottom: 1000}], Home.Get)
	return WPMWidget.pos_x . "," . WPMWidget.pos_y . " " . WPMWidget.user_scale
}

_KLCW_LoadPlace(Home) {
	AssertEqual("300,400 0", _KLCW_Load(Home, [300, 400]))
	AssertEqual("300,400 0", _KLCW_Load(Home, ["300", "400"]))
	for Pair in ["_", "300,400", [300], [300, 400, 5], [], ["", 400], [300, ""], ["_", 400], [300, "_"], ["a", 400], [300, "a"],
		[300.5, 400], [300, 400.5], [5000, 400], [300, 5000]]
		AssertEqual("10,20 0", _KLCW_Load(Home, Pair), "pair " . A_Index . " leaves the place whole")
	for Scale, Expected in Map(2, "2.0", 0.5, "0.5", 9, "3.0", 0.1, "0.5", 0, "0.5", "big", "0", "", "0")
		AssertEqual("300,400 " . Expected, _KLCW_Load(Home, [300, 400], Scale), "size " . Scale)
}
Test("Widget place: a saved pair is used whole or not at all (widget-config-read)", WidgetHome_Run.Bind(_KLCW_LoadPlace))

; The graph is 216 by 72 and grows to the left of a pill of 80 by 68: its center is
; 28 to the left of the saved place and 32 below it.
_KLCW_LoadSurface(Home) {
	At(X, Y) => [{Left: X, Top: Y, Right: X + 1, Bottom: Y + 1}]
	AssertEqual("300,400 0", _KLCW_Load(Home, [300, 400], , false, At(340, 434)))
	AssertEqual("10,20 0", _KLCW_Load(Home, [300, 400], , false, At(341, 434)))
	AssertEqual("300,400 0", _KLCW_Load(Home, [300, 400], , true, At(272, 432)))
	AssertEqual("10,20 0", _KLCW_Load(Home, [300, 400], , true, At(340, 434)))
	AssertEqual("300,400 2.0", _KLCW_Load(Home, [300, 400], 2, false, At(380, 468)))
	AssertEqual("300,400 2.0", _KLCW_Load(Home, [300, 400], 2, true, At(244, 464)))
	AssertEqual("10,20 2.0", _KLCW_Load(Home, [300, 400], 2, true, At(272, 432)))
}
Test("Widget place: the surface that shows is the one that must be reachable (widget-config-read)",
	WidgetHome_Run.Bind(_KLCW_LoadSurface))

_KLCW_LoadAll(Home) {
	global _SharedDir
	WPMWidget_LoadConfig(Map("metrics", Map("wpm_widget_visible", true, "wpm_widget_colors", true, "wpm_widget_graph", false)), [],
		Home.Get)
	AssertEqual("1 1 0", WPMWidget.visible . " " . WPMWidget.use_colors . " " . WPMWidget.show_graph)
	AssertEqual(1, JournalHome_Logged(Home,
		"[DONE] [WPMWidget] Config loaded — raw_vis=[1] visible=1, x=10, y=20, colors=1, graph=0."))
	Real := _SharedDir
	try {
		_SharedDir := Home.Root . "\nowhere"
		WPMWidget_LoadConfig(Map("metrics", Map("wpm_widget_visible", true, "wpm_widget_colors", false)), [], Home.Get)
	} finally _SharedDir := Real
	AssertEqual("0 1", WPMWidget.visible . " " . WPMWidget.use_colors, "without its constants the widget stays off")
	AssertEqual("1 0 0 0", _WPMWidget_IsAutoPosition(-1, -1) . " " . _WPMWidget_IsAutoPosition(-1, 0) . " "
		. _WPMWidget_IsAutoPosition(0, -1) . " " . _WPMWidget_IsAutoPosition(0, 0))
}
Test("Widget preferences: they are published together, or the widget stays off (widget-config-read)",
	WidgetHome_Run.Bind(_KLCW_LoadAll))





; ==============================
; ==============================
; ======= 2/ Preferences =======
; ==============================
; ==============================

; The three preferences as "visible colors graph".
_KLCW_Live() {
	return WPMWidget.visible . " " . WPMWidget.use_colors . " " . WPMWidget.show_graph
}

; The last write, and forgets it.
_KLCW_Written(Home) {
	AssertTrue(Home.Writes.Length <= 1, "one write at most")
	return Home.Writes.Length ? Home.Writes.Pop() : ""
}

_KLCW_SaveVisible(Home) {
	for Row in [[() => WPMWidget_SaveVisible(true, Home.Writer, Home.Notify), "wpm_widget_visible=1", "1 0 0"],
		[() => WPMWidget_SaveVisible(, Home.Writer, Home.Notify), "wpm_widget_visible=1", "1 0 0"],
		[() => WPMWidget_SaveVisible(0, Home.Writer, Home.Notify), "wpm_widget_visible=0", "0 0 0"],
		[() => WPMWidget_SaveVisible(5, Home.Writer, Home.Notify), "wpm_widget_visible=1", "1 0 0"],
		[() => WPMWidget_ToggleVisibleConfig(Home.Writer, Home.Notify), "wpm_widget_visible=0", "0 0 0"],
		[() => WPMWidget_ToggleColorsConfig(Home.Writer, Home.Notify), "wpm_widget_colors=1 wpm_widget_graph=0", "0 1 0"],
		[() => WPMWidget_SaveConfig(, true, , , Home.Writer, Home.Notify, Home.Keep), "wpm_widget_colors=1 wpm_widget_graph=1", "0 1 1"],
		[() => WPMWidget_SaveConfig(false, , , , Home.Writer, Home.Notify, Home.Keep), "wpm_widget_colors=0 wpm_widget_graph=1", "0 0 1"]] {
		AssertEqual(true, Row[1].Call(), "save " . A_Index)
		AssertEqual(Row[2], _KLCW_Written(Home))
		AssertEqual(Row[3], _KLCW_Live())
	}
	AssertEqual("none 0", WidgetHome_Stored(Home) . " " . Home.Notices.Length, "no place was asked for")
	Home.Accept := 0
	for Save in [() => WPMWidget_SaveVisible(true, Home.Writer, Home.Notify), () => WPMWidget_ToggleVisibleConfig(Home.Writer, Home.Notify),
		() => WPMWidget_ToggleColorsConfig(Home.Writer, Home.Notify),
		() => WPMWidget_SaveConfig(true, false, , , Home.Writer, Home.Notify, Home.Keep)] {
		JournalHome_ForgetLines(Home)
		AssertEqual(false, Save.Call())
		AssertEqual("0 0 1", _KLCW_Live(), "a refused save changes nothing, case " . A_Index)
		AssertEqual(A_Index, Home.Notices.Length, "and is told once")
		AssertEqual(1, JournalHome_Logged(Home, "Could not persist widget "), "with its log line")
	}
	AssertThrows(() => _WPMWidget_BuildDisplayToggleCandidate("size"))
}
Test("Widget preferences: each one is saved, then live, or neither (widget-config-save)",
	WidgetHome_Run.Bind(_KLCW_SaveVisible))

_KLCW_Toggle(Home) {
	Order := ""
	Flip := () => WPMWidget_Toggle(Home.Writer, Home.Notify, () => Order .= "show" . WPMWidget.visible . A_IsCritical . " ",
		() => Order .= "hide" . WPMWidget.visible . A_IsCritical . " ")
	AssertEqual(true, Flip())
	AssertEqual(true, Flip())
	AssertEqual("show10 hide00 ", Order, "the surface follows the saved choice, outside Critical")
	WidgetHome_KeepsCritical(Flip)
	AssertEqual("show10 hide00 show10 hide00 ", Order)
	Home.Accept := 0
	AssertEqual(false, Flip())
	AssertEqual("show10 hide00 show10 hide00 ", Order, "a refused choice moves no surface")
}
Test("Widget preferences: the surface follows a saved choice only (widget-config-save)", WidgetHome_Run.Bind(_KLCW_Toggle))





; ========================
; ========================
; ======= 3/ Place =======
; ========================
; ========================

_KLCW_Place() {
	return WPMWidget.pos_x . "," . WPMWidget.pos_y
}

_KLCW_SavePlace(Home) {
	AssertEqual(true, WPMWidget_SavePosition(30, 40, Home.Keep, Home.Notify))
	AssertEqual("30,40 30,40", _KLCW_Place() . " " . WidgetHome_Stored(Home))
	AssertEqual(true, WPMWidget_SavePosition(50, , Home.Keep, Home.Notify))
	AssertEqual(true, WPMWidget_SavePosition(, 60, Home.Keep, Home.Notify))
	AssertEqual("50,60 50,60", _KLCW_Place() . " " . WidgetHome_Stored(Home), "an omitted side stays")
	WidgetHome_KeepsCritical(() => WPMWidget_SavePosition(30, 40, Home.Keep, Home.Notify))
	for Mode in Home.Criticals
		AssertEqual(0, Mode, "the store is never written inside Critical")
	Home.StoreAccept := false
	WidgetHome_KeepsCritical(() => AssertEqual(false, WPMWidget_SavePosition(1, 2, Home.Keep, Home.Notify)))
	AssertEqual("30,40 30,40 2", _KLCW_Place() . " " . WidgetHome_Stored(Home) . " " . Home.Notices.Length)
	JournalHome_ForgetLines(Home)
	AssertEqual(false, WPMWidget_SavePosition(1, 2, Home.Keep, Home.Notify))
	AssertEqual(1, JournalHome_Logged(Home, "Could not persist widget position: the position store refused the write."))
	Fail(*) {
		throw Error("the registry is gone")
	}
	AssertEqual(false, WPMWidget_SavePosition(1, 2, Fail, Home.Notify))
	AssertEqual("30,40", _KLCW_Place())
	Home.StoreAccept := true
	AssertEqual(true, WPMWidget_SavePosition(1, 2, Home.Keep, Home.Notify), "a refusal blocks nothing afterwards")
}
Test("Widget place: it is live once it is stored (widget-config-place)", WidgetHome_Run.Bind(_KLCW_SavePlace))

_KLCW_PlaceOwner(Home) {
	Receipt := 0
	Again(Expected) => _WPMWidget_StorePosition(7, 8, Home.Keep, Home.Notify, , Expected)
	AssertEqual(true, _WPMWidget_StorePosition(30, 40, Home.Keep, Home.Notify, &Receipt))
	AssertEqual("30,40 10,20 pair 0", Receipt.x . "," . Receipt.y . " " . Receipt.previousX . "," . Receipt.previousY . " " . Receipt.key
		. " " . Receipt.native)
	AssertEqual(false, Again(0), "no receipt gives no right")
	AssertEqual(false, Again({x: 30, y: 40, key: "pair", native: false}), "nor does a look-alike")
	for Name in ["pos_x", "pos_y"] {
		Value := WPMWidget.%Name%
		WPMWidget.%Name% := 99
		AssertEqual(false, Again(Receipt), "the widget moved since")
		WPMWidget.%Name% := Value
	}
	WPMWidgetConst.STORE_PAIR := "other"
	AssertEqual(false, Again(Receipt), "another store")
	WPMWidgetConst.STORE_PAIR := "pair"
	State := _WPMWidget_PositionAuthority()
	State.active := {}
	AssertEqual(false, WPMWidget_SavePosition(7, 8, Home.Keep, Home.Notify), "a write is in flight")
	State.active := 0
	AssertEqual("30,40 0", _KLCW_Place() . " " . Home.Notices.Length, "a write that lost its turn is no failure to tell")
	AssertEqual(true, Again(Receipt))
	AssertEqual("7,8", WidgetHome_Stored(Home))
	AssertEqual(false, Again(Receipt), "a receipt serves once")
	AssertEqual(0, State.active)
	; The store changes hands while it is written: what was written is not published
	Steal(Key, Value) => (WPMWidgetConst.STORE_PAIR := "other", true)
	Receipt := "stale"
	AssertEqual(false, _WPMWidget_StorePosition(1, 2, Steal, Home.Notify, &Receipt))
	AssertEqual("7,8 0 0", _KLCW_Place() . " " . Receipt . " " . State.active)
}
Test("Widget place: only its last writer may put it back (widget-config-place)", WidgetHome_Run.Bind(_KLCW_PlaceOwner))

_KLCW_Compensate(Home) {
	Graph := () => WPMWidget_ToggleGraphConfig(Home.Writer, Home.Notify, Home.Keep)
	AssertEqual(true, Graph())
	AssertEqual("0 0 1 -1,-1 -1,-1", _KLCW_Live() . " " . _KLCW_Place() . " " . WidgetHome_Stored(Home), "another footprint, the default place")
	AssertEqual("wpm_widget_colors=0 wpm_widget_graph=1", _KLCW_Written(Home))
	AssertEqual(true, WPMWidget_SaveConfig(true, false, 30, , Home.Writer, Home.Notify, Home.Keep))
	AssertEqual("0 1 0 30,-1", _KLCW_Live() . " " . _KLCW_Place())
	AssertEqual(true, WPMWidget_SaveConfig(, , , 40, Home.Writer, Home.Notify, Home.Keep))
	AssertEqual("0 1 0 30,40", _KLCW_Live() . " " . _KLCW_Place())
	Home.Accept := 0
	for Save in [Graph, () => WPMWidget_SaveConfig(false, true, 1, 2, Home.Writer, Home.Notify, Home.Keep)] {
		AssertEqual(false, Save.Call())
		AssertEqual("0 1 0 30,40 30,40", _KLCW_Live() . " " . _KLCW_Place() . " " . WidgetHome_Stored(Home), "the place is put back")
		AssertEqual(A_Index, Home.Notices.Length, "one failure is told once")
	}
	Home.Writes := [], Home.StoreAccept := false
	AssertEqual(false, Graph())
	AssertEqual(false, WPMWidget_SaveConfig(false, true, 1, 2, Home.Writer, Home.Notify, Home.Keep))
	AssertEqual("0 0 1 0", Home.Writes.Length . " " . _KLCW_Live(), "a place that was refused writes no preference")
}
Test("Widget place: a refused preference puts the place back (widget-config-place)", WidgetHome_Run.Bind(_KLCW_Compensate))

; The preference is refused, then the place that should go back is too.
_KLCW_PlaceStays(Home) {
	Home.Accept := 0, Keep := Home.Keep, Asked := 0
	Once(Key, Value) => ++Asked == 1 && Keep(Key, Value)
	for Save in [() => WPMWidget_ToggleGraphConfig(Home.Writer, Home.Notify, Once),
		() => WPMWidget_SaveConfig(false, true, 1, 2, Home.Writer, Home.Notify, Once)] {
		Asked := 0, Home.Notices.Length := 0, JournalHome_ForgetLines(Home)
		AssertEqual(false, Save.Call())
		AssertEqual(2, Asked, "setup: the place was to go back")
		AssertEqual(1, Home.Notices.Length, "the user hears of the preference, once")
		AssertEqual(_KLCW_Place(), WidgetHome_Stored(Home), "what shows is what is stored")
	}
}
Test("Widget place: a place that cannot go back is not told as a second failure (widget-config-place)",
	WidgetHome_Run.Bind(_KLCW_PlaceStays))

_KLCW_Reset(Home) {
	Moved := ""
	Reset := () => WPMWidget_ResetPosition(Home.Keep, Home.Notify, () => {x: 70, y: 80}, () => {x: 71, y: 81},
		(Surface, X, Y) => Moved .= Surface . ":" . X . "," . Y . ":" . A_IsCritical . " ")
	AssertEqual(true, Reset())
	AssertEqual("70,80 70,80|", _KLCW_Place() . " " . WidgetHome_Stored(Home) . "|" . Moved, "a hidden widget is not moved")
	WPMWidget.visible := true
	AssertEqual(true, Reset())
	AssertEqual("", Moved, "nor is one without a surface")
	WPMWidget._gui := "pill", WPMWidget._graph_gui := "graph"
	WidgetHome_KeepsCritical(Reset)
	AssertEqual("pill:71,81:0 pill:71,81:0 ", Moved)
	WPMWidget.show_graph := true
	Reset()
	AssertEqual("pill:71,81:0 pill:71,81:0 graph:71,81:0 ", Moved, "the surface that shows is the one that moves")
	Home.StoreAccept := false, Moved := ""
	AssertEqual(false, Reset())
	AssertEqual("", Moved)
	Home.StoreAccept := true
	Fail(*) {
		throw Error("the window is gone")
	}
	AssertEqual(true, WPMWidget_ResetPosition(Home.Keep, Home.Notify, () => {x: 1, y: 2}, () => {x: 1, y: 2}, Fail),
		"the stored place serves the next surface")
}
Test("Widget place: a reset stores the default place, then moves what shows (widget-config-place)",
	WidgetHome_Run.Bind(_KLCW_Reset))
