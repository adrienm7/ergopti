; tests/fixtures/metrics/metrics_menu_body.ahk

; ==============================================================================
; MODULE: Metrics Menu Child
; DESCRIPTION:
; Runs the click handlers of the Metrics submenu with no port given, so that each
; one reaches the function production calls, in a process where that function is a
; recorded double: no menu, dialog or window opens. Writes one line per case to
; the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../platform/focus/window_manager.ahk
#Include ../../../metrics/ui/menu/actions.ahk
#Include ../../../metrics/ui/menu/metrics.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	static calls := []
	static answers := Map()
	static logs := []
}

; Records a call as "name arguments" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (!IsSet(Value) ? "unset" : IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

class MetricsShortcuts {
	static enabled := true
}
class MetricsFilters {
	static private_browsing := true
	static secure_field := true
	static system_auth := true
}
class WPMWidget {
	static visible := false
	static use_colors := false
	static show_graph := false
	static editing := false
	static _visibility_revision := 5
	static _gui := false
	static _graph_gui := false
	static _lbl_wpm := false
	static _lbl_unit := false
	static _lbl_strip := false
}
class DeskShown {
	static is_visible := false
}
class WPMTrayReadout {
	static running := false
	static use_colors := false
}
class KLWV {
	static WARM_START_DELAY_MS := 4321
}

global _ConfigDir := "C:\config\"

LoggerInfo(Tag, Message, Values*) => Child.logs.Push("info " . Format(Message, Values*))
LoggerError(Tag, Message, Values*) => Child.logs.Push("error " . Tag . " " . Format(Message, Values*))
t(Key) => Key == "menu.metrics.disabled_in_label" ? "off in %d app%s" : Key == "dialog.metrics.enable_warning" ? "folder {1}" : Key

RebuildTrayMenu() => Called("rebuild")
ReloadPreservingSuspend() => Called("reload")
MenuFollowLiveChange(Source, RebuildFn := 0) => Called("follow", Source, RebuildFn)
MF_CommitFilterToggle(Prop, WriterFn := 0, NotifyFn := 0) => Called("filter", Prop)
MF_CommitDisabledApps(Selected, WriterFn := 0, NotifyFn := 0, Receipt := 0) => Called("apps", Selected, Receipt)
MS_CommitPreference(Prop, Target, WriterFn := 0, NotifyFn := 0) => Called("preference", Prop, Target)
MF_DisabledList() => ["a.exe"]
MF_DisabledCount() => Child.answers.Get("count", 0)
AppPicker_DurableResult(Receipt) => Receipt["durable_result"]
AppPicker_Show(Options) => Called("picker", Options)
Ui_MsgBox(Text, Title, Options) => Called("ask", Text, Title, Options)
WPMWidget_Toggle() => Called("widget")
WPMWidget_SetEditing(On) => Called("edit", On)
WPMWidget_ToggleColorsConfig(WriterFn := 0, NotifyFn := 0) => Called("colors")
WPMWidget_ToggleGraphConfig(WriterFn := 0, NotifyFn := 0, StoreFn := 0) => Called("graph")
WPMWidget_ResetPosition() => Called("reset")
WPMWidget_Show(Revision) => Called("show", Revision)
WPMWidget_Hide() => Called("hide")
WPMWidget_BootShow() => Called("boot-show")
WPMWidget_StandDown() => Called("stand-down")
WidgetWindow_Open() => Called("widgets-page")
WidgetDesk_Toggle() => Called("widgets-shown")
WidgetDesk_IsVisible() => DeskShown.is_visible
WPMTrayReadout_Toggle() => Called("readout")
WPMTrayReadout_ToggleColors() => Called("readout-colors")
KL_LiveStop() => Called("stop")
KL_Init(Folder) => Called("init", Folder)
KL_CaptureStart() => Called("capture")
KL_MetricsDirFor(Folder) => Folder . "metrics"
KLWV_WarmSchedule(Folder, DelayMs) => Called("warm", Folder, DelayMs)
KLUI_ToggleTyping(*) => Called("typing")
KLUI_ToggleApps(*) => Called("apps-view")
MF_StartFocusRefresh() => Called("focus-on")
MF_StopFocusRefresh() => Called("focus-off")
KL_VaultMenu_ShowNewCode(*) => Called("code")
KL_VaultMenu_Transfer(*) => Called("transfer")
KL_VaultMenu_Import(*) => Called("import")
KL_VaultMenu_Backup(*) => Called("backup")
KL_VaultMenu_NoticeRows() => Called("notice")
ConfigScopeMenuCommands(Scope, Providers, Options) => (Called("scope", Scope, Providers, Options),
	Map(MenuCommand.SCOPE_RESTORE, (*) => Called("restore"), MenuCommand.SCOPE_CLEAR, (*) => Called("clear")))
MenuRenderer_ResolveDisabledWhen(Menu, Item, Getters) => Called("disabled", Menu, Item, Getters)
MenuRenderer_Build(Menu, Category, Handlers, Groups, Providers, Commands, Getters) => Called("build", Menu, Category, Handlers, Groups,
	Providers, Commands, Getters)





; ==========================
; ==========================
; ======= 2/ Helpers =======
; ==========================
; ==========================

Child_Reset() {
	Child.calls := [], Child.logs := [], Child.answers := Map("capture", (*) => [])
	MetricsShortcuts.enabled := true
	WPMWidget.visible := false, WPMWidget.editing := false, WPMWidget._visibility_revision := 5
	WPMWidget._gui := false, WPMWidget._graph_gui := false
	_METWpmRetiredSurfaces.pending := []
}

Same(Expected, Actual, Message := "values differ") {
	if Expected !== Actual
		throw Error(Message . ": expected <" . Expected . ">, actual <" . Actual . ">")
}

; The calls since the last time, in order.
Calls() {
	return Child_Take(Child.calls)
}

Logs() {
	return Child_Take(Child.logs)
}

Child_Take(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? ", " : "") . Item
	List.Length := 0
	return Text
}





; =========================
; =========================
; ======= 3/ Clicks =======
; =========================
; =========================

Case_Filters() {
	for Prop, Handler in Map("private_browsing", ToggleFilterPrivate, "secure_field", ToggleFilterSecureField,
		"system_auth", ToggleFilterSystemAuth) {
		Same(true, Handler.Call() ? true : false)
		Same("filter " . Prop . ", follow MetricsMenu 0", Calls())
	}
	Child.answers["filter"] := false
	Same(false, ToggleFilterPrivate())
	Same("filter private_browsing", Calls())
}

Case_Widget() {
	for Expected, Handler in Map("widget", _ToggleWpmWidget, "readout", _ToggleWpmTrayReadout, "readout-colors",
		_ToggleWpmTrayReadoutColors, "colors", _ToggleWpmWidgetColors, "edit 1", _ToggleWpmWidgetEdit) {
		Same(true, Handler.Call() ? true : false, Expected)
		Same(Expected . ", rebuild", Calls())
	}
	WPMWidget.editing := true
	_ToggleWpmWidgetEdit()
	Same("edit 0, rebuild", Calls())
	Child.answers["rebuild"] := 0
	Same(false, _MET_RebuildWidgetMenu())
}

Case_Graph() {
	Destroyed := 0
	Surface() => {Destroy: (This) => Destroyed += 1}
	WPMWidget.visible := true, WPMWidget._gui := Surface(), WPMWidget._graph_gui := Surface()
	Child.answers["hide"] := () => ++WPMWidget._visibility_revision
	Same(true, _ToggleWpmWidgetGraph() ? true : false)
	Same("graph, hide, show 6, rebuild", Calls())
	Same("2 0 0", Destroyed . " " . WPMWidget._gui . " " . WPMWidget._graph_gui)
	; The user showed it again while it was being hidden: that surface is theirs
	Kept := Surface(), WPMWidget._gui := Kept
	Child.answers["hide"] := () => (WPMWidget._visibility_revision += 2, WPMWidget._visibility_revision - 1)
	Same(true, _ToggleWpmWidgetGraph() ? true : false)
	Same("graph, hide, rebuild", Calls())
	Same(true, WPMWidget._gui == Kept && Destroyed == 2)
	; A new surface built meanwhile stays, the old one goes
	Fresh := Surface()
	Child.answers["hide"] := () => (WPMWidget._gui := Fresh, WPMWidget._graph_gui := Fresh, WPMWidget._visibility_revision)
	_ToggleWpmWidgetGraph()
	Same(true, WPMWidget._gui == Fresh && WPMWidget._graph_gui == Fresh)
	Same(3, Destroyed)
	Calls()
	Child.answers["graph"] := false
	Same(false, _ToggleWpmWidgetGraph())
	Same("graph", Calls())
}

Case_Picker() {
	Options := 0
	Child.answers["picker"] := (Given) => Options := Given
	OpenMetricsAppPicker()
	Same("metrics:disabled_apps 1 dialog.metrics.exclude_title dialog.metrics.exclude_prompt dialog.metrics.exclude_ok a.exe",
		Options["owner"] . " " . Options["durable"] . " " . Options["title"] . " " . Options["prompt"] . " " . Options["ok_label"] . " "
		. Options["initial"][1])
	Calls()
	Outcome := Map(), Receipt := Map("durable_mode", true, "durable_result", Outcome)
	Same(true, Options["on_save"].Call(["b.exe"], Receipt) ? true : false)
	Same("apps Array Map, follow MetricsMenu 0", Calls())
	Same(true, Outcome["applied"] ? true : false)
	Child.answers["apps"] := 0
	Same(false, Options["on_save"].Call(["b.exe"], Receipt))
	Same(false, Outcome["applied"])
}





; ====================================
; ====================================
; ======= 4/ The master switch =======
; ====================================
; ====================================

Case_Ask() {
	Child.answers["ask"] := "Cancel"
	Same("", ToggleMetricsEnabled())
	Same("ask dialog.metrics.disable_confirm dialog.metrics.title OKCancel Icon?", Calls())
	MetricsShortcuts.enabled := false
	Same("", ToggleMetricsEnabled())
	Same("ask folder C:\config\metrics dialog.metrics.security_warning_title OKCancel Icon!", Calls(), "the warning names the folder")
	Child.answers["ask"] := "OK"
	Child.answers["preference"] := (Prop, Target) => (MetricsShortcuts.enabled := Target, 1)
	Same(true, ToggleMetricsEnabled() ? true : false)
	Same("preference enabled 1, focus-on, init C:\config\metrics, capture, warm C:\config\metrics 4321, follow MetricsMenu 0",
		StrReplace(Calls(), "ask folder C:\config\metrics dialog.metrics.security_warning_title OKCancel Icon!, "))
	Same(true, ToggleMetricsEnabled() ? true : false)
	Same("preference enabled 0, stop, focus-off, stand-down, follow MetricsMenu 0",
		StrReplace(Calls(), "ask dialog.metrics.disable_confirm dialog.metrics.title OKCancel Icon?, "))
	Child.answers["stop"] := false
	MetricsShortcuts.enabled := true
	Same(true, ToggleMetricsEnabled() ? true : false)
	Same("stop, reload", SubStr(Calls(), -12), "a drain that is refused reloads")
}

Case_Follow() {
	WPMWidget.visible := true
	Same(true, MetricsMasterFollow(true))
	Same("focus-on, init C:\config\metrics, capture, boot-show, warm C:\config\metrics 4321", Calls())
	Child.answers["capture"] := (*) => ["mouse", "keyboard"]
	Same(false, MetricsMasterFollow(true))
	Same("focus-on, init C:\config\metrics, capture", Calls(), "a part that did not start shows nothing")
	Same("error Keystats The mouse capture refused to start., error Keystats The keyboard capture refused to start.", Logs())
	Child.answers["init"] := false
	Same(false, MetricsMasterFollow(true))
	Same("focus-on, init C:\config\metrics", Calls())
	Same(true, MetricsMasterFollow(false))
	Same("stop, focus-off, stand-down", Calls())
	Child.answers["stop"] := false
	Same(false, MetricsMasterFollow(false))
	Same("stop", Calls(), "what still runs keeps its focus and its widget")
}





; ===========================
; ===========================
; ======= 5/ The menu =======
; ===========================
; ===========================

Case_Build() {
	Given := 0
	Child.answers["build"] := (Args*) => (Given := Args, "the menu")
	Same("the menu", BuildMetricsMenu())
	Same("scope metrics Map Map, build metrics_menu Metrics Map  Map Map Map", Calls())
	Commands := Given[6], Expected := Map(MenuCommand.WPM_MENUBAR, "readout, rebuild", MenuCommand.MENUBAR_COLORS, "readout-colors, rebuild",
		MenuCommand.WPM_WIDGET, "widget, rebuild", MenuCommand.WIDGET_COLORS, "colors, rebuild", MenuCommand.INCLUDE_REALTIME, "graph, rebuild",
		MenuCommand.FILTER_PRIVATE, "filter private_browsing, follow MetricsMenu 0",
		MenuCommand.FILTER_SECURE, "filter secure_field, follow MetricsMenu 0",
		MenuCommand.FILTER_SYSAUTH, "filter system_auth, follow MetricsMenu 0", MenuCommand.VAULT_SHOW_CODE, "code",
		MenuCommand.VAULT_TRANSFER, "transfer", MenuCommand.VAULT_IMPORT, "import", MenuCommand.METRICS_BACKUP, "backup",
		MenuCommand.EDIT_WPM_WIDGET, "edit 1, rebuild", MenuCommand.RESET_WPM_POSITION, "reset", MenuCommand.SHOW_TYPING, "typing",
		MenuCommand.DESKTOP_WIDGETS_OPEN, "widgets-page", MenuCommand.DESKTOP_WIDGETS_SHOWN, "widgets-shown",
		MenuCommand.SHOW_APPS, "apps-view", MenuCommand.SCOPE_RESTORE, "restore",
		MenuCommand.METRICS_TOGGLE, "ask dialog.metrics.disable_confirm dialog.metrics.title OKCancel Icon?")
	Same(Expected.Count, Commands.Count, "the menu has no other command: no clear")
	for Id, Text in Expected {
		Commands[Id].Call("item", 1, "menu")
		Same(Text, Calls(), Id)
	}
	Given[5][MenuCommand.VAULT_NOTICE].Call()
	Same("notice", Calls())
	Same("menu.metrics.exclude_apps", Given[5]["exclude_apps"].Call()[1]["label"])
	Options := Map("key", 1), Passed := 0
	Child.answers["scope"] := (Scope, Providers, Given) => Passed := Given
	_MET_ScopeCommands(Options)
	Same(true, Passed == Options, "the caller's options reach the scope")
}

Case_ExcludeRow() {
	for Count, Label in Map(0, "menu.metrics.exclude_apps", 1, "off in 1 app", 2, "off in 2 apps") {
		Child.answers["count"] := Count
		Child.answers["disabled"] := Count == 1
		Rows := _MET_ExcludeAppsRows(Map())
		Same("1 " . Label . " " . (Count == 1), Rows.Length . " " . Rows[1]["label"] . " " . Rows[1]["disabled"])
		Same("disabled metrics_menu exclude_apps Map", Calls())
		Same("OpenMetricsAppPicker", Rows[1]["action"].Name)
	}
}

Case_Getters() {
	Owners := Map("keystats_enabled", [MetricsShortcuts, "enabled"], "metrics_menubar_wpm", [WPMTrayReadout, "running"],
		"metrics_menubar_colors", [WPMTrayReadout, "use_colors"], ConfigLeaf.WPM_MENUBAR_VISIBLE, [WPMTrayReadout, "running"],
		ConfigLeaf.WPM_WIDGET_VISIBLE, [WPMWidget, "visible"], "metrics_widget_colors", [WPMWidget, "use_colors"],
		"metrics_widget_graph", [WPMWidget, "show_graph"], "wpm_widget_editing", [WPMWidget, "editing"],
		"metrics_filter_private", [MetricsFilters, "private_browsing"], "metrics_filter_secure", [MetricsFilters, "secure_field"],
		"metrics_filter_sysauth", [MetricsFilters, "system_auth"], "desktop_widgets_visible", [DeskShown, "is_visible"])
	Same(Owners.Count, _MET_STATE_GETTERS.Count)
	for Key, Owner in Owners {
		Before := Owner[1].%Owner[2]%
		for Value in ["one", "two"] {
			Owner[1].%Owner[2]% := Value
			Same(Value, _MET_STATE_GETTERS[Key].Call(), Key)
		}
		Owner[1].%Owner[2]% := Before
	}
}





; ======================
; ======================
; ======= 6/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_Filters, Case_Widget, Case_Graph, Case_Picker, Case_Ask, Case_Follow, Case_Build, Case_ExcludeRow, Case_Getters] {
		Child_Reset()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)
Child_Main()
ExitApp(0)
