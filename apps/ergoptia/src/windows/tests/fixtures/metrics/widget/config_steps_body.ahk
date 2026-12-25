; tests/fixtures/metrics/widget/config_steps_body.ahk

; ==============================================================================
; MODULE: Widget Configuration Steps Child
; DESCRIPTION:
; What the widget reads at the start and writes on a click, in a process where no
; canon was read before: the files, the store, the monitors and the configuration
; gateway are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../_generated/config_keys.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/ui/wpm/init.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global _SharedDir := "shared", ConfigurationFile := "config.toml", STORAGE_REG_BASE := "base"

; Every value of the canon by "section key"; a colour is a text.
class Canon {
	static without := "", bursts := true
}

IniCacheGet(Cache, Section, Key) {
	if Cache is Canon && (Key == "min_scale" || Key == "max_scale")
		return Key == "min_scale" ? 0.5 : 3
	if Cache is Canon
		return Section . " " . Key == Canon.without ? "_" : Key ~= "(_color|accent|background|border|^bg_\w+|^text_[ai]\w+)$" ? "#123456" : 90
	return Cache.Get(Section . " " . Key, "_")
}
ParseTomlFile(Path) => Child.answers["canon"]
TimingsGet(Section, Key) {
	if Key == "absent"
		throw Error("no such timing")
	return Child.answers.Get(Section . " " . Key, 60)
}
ManifestDefaultFor(Key) => Child.answers.Get("default", 1)
ST_Get(Key, Default) => Child.answers.Get("store " . Key, Default)
ST_Set(Key, Value) => Called("store", Key, Value[1] . "," . Value[2])
ST_Delete(Key) => Called("delete", Key)
FSReadStrict(Path) => ""
JsonParseShared(Path, Text) => Map("keys", Map("K", Map("ahk", "sc001", "group", "g")))
MonitorGetCount() => Child.answers.Get("monitors", 1)
MonitorGetWorkArea(Index := 1, &Left := 0, &Top := 0, &Right := 0, &Bottom := 0) => (Left := 0, Top := 0, Right := 1000, Bottom := 800, Index)
ConfigReportPersistenceFailure(What, NotifyFn, Why) => (Called("refused", What, Why), false)

; The gateway: writes down what is saved, then publishes it when it accepts.
ConfigCommitBuilt(Path, Operation, BuildFn, WriterFn, NotifyFn) {
	Built := BuildFn.Call(), Text := ""
	for Update in Built.updates
		Text .= " " . Update.Section . "." . Update.Key . "=" . Update.Value
	Answer := Called("save", Path, Operation . Text)
	if Answer == 1
		Built.publish.Call()
	return Answer
}

Reset() {
	global STORAGE_REG_BASE := "base"
	WPMWidget.visible := false, WPMWidget.use_colors := false, WPMWidget.show_graph := false
	WPMWidget.pos_x := -1, WPMWidget.pos_y := -1, WPMWidget.user_scale := 0
	Canon.without := "", Canon.bursts := true
	Child.answers["canon"] := FullCanon()
	_WPMWidget_PositionAuthority({active: 0, published: 0})
}

; Two sections are read as maps.
FullCanon() {
	Whole := Canon()
	Whole.DefineProp("Count", {Value: 1})
	Whole.DefineProp("Has", {Call: (This, Name) => Name == "neutral_sources" || Canon.bursts})
	Whole.DefineProp("__Item", {Get: (This, Name) => Name == "neutral_sources" ? Map("manual", true, "rolls", false)
		: Map("ending_groups", ["g"], "modifier_codes", ["K"], "neutral_codes", ["K"], "level_codes", ["K"])})
	return Whole
}

Failure(Body) {
	try Body.Call()
	catch Error as Thrown
		return Type(Thrown) . " " . Thrown.Message . " " . Thrown.Extra
	return "nothing thrown"
}





; ==========================
; ==========================
; ======= 2/ Reading =======
; ==========================
; ==========================

; No size, colour or delay is guessed before the shared file is read.
Case_NothingRead() {
	Fixed := " MOUSE_WATCH_MS BOOT_SHOW_DELAY_MS PREWARM_DELAY_MS RING_CAP ", Found := 0
	for Name in WPMWidgetConst.OwnProps() {
		if InStr(Fixed, " " . Name . " ") || !(WPMWidgetConst.%Name% is Number)
			continue
		Same(true, WPMWidgetConst.%Name% == 0, Name)
		Found += 1
	}
	Same(true, Found > 40, "the values were looked at: " . Found)
	for Name in ["_gdip_module", "_gdip_token", "_gdip_family", "_gdip_font", "_gdip_fmt", "_last_tick", "_last_hs", "_last_ai", "_last_ac",
		"_drag_start_x", "_drag_start_y", "_drag_win_x", "_drag_win_y", "_last_mouse_x", "_last_mouse_y"]
		Same(0, WPMWidget.%Name%, Name)
}

Case_Timings() {
	for Name in ["wpm_widget_idle_hide_ms", "wpm_color_hold_ms", "wpm_widget_update_ms", "wpm_menubar_update_ms"]
		Child.answers["ui " . Name] := 10 + A_Index
	for Name in ["wpm_window_ms", "wpm_min_duration_ms", "wpm_idle_reset_ms"]
		Child.answers["keystats " . Name] := 20 + A_Index
	Canon.bursts := false
	Same(false, WPMWidget_LoadSharedConst())
	Same("11 12 13 14 21 22 23", WPMWidgetConst.IDLE_HIDE_MS . " " . WPMWidgetConst.COLOR_HOLD_MS . " " . WPMWidgetConst.TICK_MS . " "
		. WPMWidgetConst.MENUBAR_TICK_MS . " " . WPMWidgetConst.WINDOW_MS . " " . WPMWidgetConst.WPM_MIN_DURATION_MS . " "
		. WPMWidgetConst.IDLE_RESET_MS)
	Same("1 0", WPMWidgetConst.NEUTRAL.Has("manual") . " " . WPMWidgetConst.NEUTRAL.Has("rolls"))
	Same("error WPMWidget The WPM canon is missing [typing_burst] ([typing_burst] is missing) — the widget stays off.", Logs())
}

Case_MissingTiming() {
	Missing := []
	Child.answers["ui x"] := 7
	Same(7, _WPMWidget_NeedTiming("ui", "x", Missing))
	Same(0, _WPMWidget_NeedTiming("ui", "absent", Missing))
	Same("timings [ui] absent (no such timing)", Missing[1])
}

Case_NoCanon() {
	Child.answers["canon"] := Map()
	Same(false, WPMWidget_LoadSharedConst())
	Same("error WPMWidget _shared/metrics/data/wpm_widget/constants.toml not found — the widget stays off.", Logs())
	WPMWidget.visible := true
	WPMWidget_LoadConfig(Map("metrics wpm_widget_visible", true))
	Same(false, WPMWidget.visible, "a widget without its canon stays off")
	Whole := FullCanon()
	Whole.DefineProp("Has", {Call: (*) => false})
	Child.answers["canon"] := Whole
	Logs()
	Same(false, WPMWidget_LoadSharedConst())
	Same(true, InStr(Logs(), "is missing [neutral_sources], [typing_burst]") > 0, "an absent section is named, not read")
}

; A widget made smaller than its default keeps its size, and its place at the screen's edge.
Case_SmallWidget() {
	Child.answers["default"] := 0
	WPMWidget_LoadConfig(Map("metrics wpm_widget_visible", true, "metrics wpm_widget_colors", true))
	Same("1 1 0", WPMWidget.visible . " " . WPMWidget.use_colors . " " . WPMWidget.show_graph, Logs())
	; The canon gives one name to both values here: the store answers by turns
	Turn := 0
	WPMWidget_LoadConfig(Map(), , (*) => Mod(++Turn, 2) ? [970, 10] : 0.5)
	Same("970 10 0.5", WPMWidget.pos_x . " " . WPMWidget.pos_y . " " . Format("{:g}", WPMWidget.user_scale))
	Calls()
	Same(0.5, WPMWidget_EffectiveScale())
	Same(true, WPMWidget_ResetPosition())
	Same("delete 90, store 90 820,620", Calls(), "the default size, then its place")
	Same(0, WPMWidget.user_scale)
}

Case_Booleans() {
	Same(true, _WPMWidget_ConfigBoolean("_", "x"))
	for Default in [2, "1", 1.0, -1] {
		Child.answers["default"] := Default
		Same("TypeError WPM manifest default must be a boolean x", Failure(() => _WPMWidget_ConfigBoolean("_", "x")))
	}
	for Raw in [2, "true", "", 0.0]
		Same("TypeError WPM config value must be a TOML boolean x", Failure(_WPMWidget_ConfigBoolean.Bind(Raw, "x")))
}

Case_Shows() {
	WPMWidgetConst.IDLE_HIDE_MS := 100
	Same(true, WPMWidget_ShouldShow(true, 5, 0, 0, true), "a preview always shows it")
	Same(true, WPMWidget_ShouldShow(false, 2, 1, 0, false))
	Same(false, WPMWidget_ShouldShow(false, 2, 0, 0, false))
	State := {_lone_modifier: 0, _last_break_ms: 0, _last_input_ms: 1}
	WPMWidget_BurstObserveKey(State, "neutral", 0x0F, false, 5)
	Same(5, State._last_input_ms, "a correction keeps the burst alive")
}

Case_Monitors() {
	Same(1, _WPMWidget_CurrentWorkAreas().Length)
	Child.answers["monitors"] := 0
	Same("Error Windows reported no monitor work area for the WPM widget ", Failure(_WPMWidget_CurrentWorkAreas))
}





; ==========================
; ==========================
; ======= 3/ Writing =======
; ==========================
; ==========================

Case_Saves() {
	Same(true, WPMWidget_ToggleVisibleConfig())
	Same("save config.toml widget visibility metrics.wpm_widget_visible=1", Calls())
	Same(true, WPMWidget_SaveVisible(false))
	Same("save config.toml widget visibility metrics.wpm_widget_visible=0", Calls())
	Same(true, WPMWidget_ToggleColorsConfig())
	Same("save config.toml widget display settings metrics.wpm_widget_colors=1 metrics.wpm_widget_graph=0", Calls())
	Same(true, WPMWidget_ToggleGraphConfig())
	Same("store 90 -1,-1, save config.toml widget display settings metrics.wpm_widget_colors=1 metrics.wpm_widget_graph=1",
		StrReplace(Calls(), "store " . WPMWidgetConst.STORE_PAIR . " ", "store 90 "))
	Same("ValueError Unknown WPM display toggle field: size ", Failure(() => _WPMWidget_BuildDisplayToggleCandidate("size")))
}

Case_Position() {
	global STORAGE_REG_BASE
	Same(true, _WPMWidget_StorePosition(3, 4))
	Same("3 4", WPMWidget.pos_x . " " . WPMWidget.pos_y)
	; The settings move to another place while the pair is written
	Child.answers["store"] := (*) => (STORAGE_REG_BASE := "elsewhere", true)
	Same(false, _WPMWidget_StorePosition(5, 6))
	Same("3 4", WPMWidget.pos_x . " " . WPMWidget.pos_y, "a pair written elsewhere is not the widget's")
	Reset(), WPMWidget.pos_x := 3, WPMWidget.pos_y := 4
	; A port of the caller does not depend on that place
	Same(true, _WPMWidget_StorePosition(5, 6, (*) => (STORAGE_REG_BASE := "elsewhere", true)))
	Same(false, _WPMWidget_StorePosition(7, 8, , , &Receipt, 0), "a pair is only put back over its own writing")
	Same("5 6", WPMWidget.pos_x . " " . WPMWidget.pos_y)
}

; An authority whose owner changes at its Lost-th reading; Seen lists how it is accessed.
class Contested {
	published := 0, owner := 0, reads := 0, lost := 0, shared := 0

	active {
		get {
			this.shared += A_IsCritical ? 0 : 1
			return ++this.reads == this.lost ? this.owner := "another" : this.owner
		}
		set => (this.shared += A_IsCritical ? 0 : 1, this.owner := Value)
	}
}

Answered(Answer, *) => Answer

Case_Contested() {
	Accepted := (*) => true
	State := Contested()
	_WPMWidget_PositionAuthority(State)
	Same(true, _WPMWidget_StorePosition(1, 2, Accepted), "an uncontested place")
	; The first reading asks whether the place is free, the next two whether it is still ours
	for Lost in [2, 3] {
		State := Contested(), State.lost := Lost
		_WPMWidget_PositionAuthority(State)
		WPMWidget.pos_x := 8, WPMWidget.pos_y := 9
		Same(false, _WPMWidget_StorePosition(1, 2, Accepted, , &Receipt), "lost at reading " . Lost)
		Same("8 9 0 another", WPMWidget.pos_x . " " . WPMWidget.pos_y . " " . Receipt . " " . State.owner, "the new owner's place stays")
		Same(0, State.shared)
	}
	for Answer in [true, false] {
		State := Contested()
		_WPMWidget_PositionAuthority(State)
		Same(Answer, _WPMWidget_StorePosition(1, 2, Answered.Bind(Answer)), "answer " . Answer)
		Same("0 0", State.owner . " " . State.shared, "the place is free again, and was never read half way")
	}
	Reset()
	Same(false, _WPMWidget_StorePosition(1, 2, Accepted, , &Receipt, 0), "there is nothing to put back yet")
}

; What the position's owner reads and publishes is never cut in half.
Case_Alone() {
	Same("alone alone", Watched("pos_x", () => _WPMWidget_StorePosition(1, 2, (*) => true)))
	State := _WPMWidget_PositionAuthority(), State.active := {key: WPMWidgetConst.STORE_PAIR, native: false}
	Same("alone", Watched("STORE_PAIR", () => _WPMWidget_PositionOwnerIsCurrent(State, State.active), WPMWidgetConst))
}

; How each access of a field is made while Body runs.
Watched(Name, Body, Owner := WPMWidget) {
	Before := Owner.%Name%, Seen := ""
	Watch() => Seen .= (Seen == "" ? "" : " ") . (A_IsCritical ? "alone" : "shared")
	Owner.DefineProp(Name, {Get: (*) => (Watch(), Before), Set: (This, Value) => (Watch(), Before := Value)})
	try Body.Call()
	finally Owner.DefineProp(Name, {Value: Before})
	return Seen
}

Child_RunCases(Reset, Case_NothingRead, Case_Timings, Case_MissingTiming, Case_NoCanon, Case_SmallWidget, Case_Booleans, Case_Shows, Case_Monitors, Case_Saves, Case_Position, Case_Contested,
	Case_Alone)
