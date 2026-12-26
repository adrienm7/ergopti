; tests/unit/metrics/ui/test_metrics_commands.ahk

; ==============================================================================
; MODULE: Metrics Menu Commands Tests
; DESCRIPTION:
; What a click of the Metrics submenu does once its preference is saved, and that
; it does nothing when it is not: each command through recorded ports.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk





; =================================
; =================================
; ======= 1/ After a commit =======
; =================================
; =================================

_KLMC_Effect(Home) {
	Calls := 0
	Effect(Answer) => () => (Calls += 1, AssertEqual(0, A_IsCritical), Answer)
	for Committed in [0, 2, "1", "", false, Map()]
		AssertEqual(false, _MetricsEffectAfterCommit(Committed, Effect(1), "test"), "commit " . A_Index)
	AssertEqual(0, Calls, "nothing follows a refused commit")
	for Row in [[1, true], [0, false], [2, false], ["1", false], ["", false]]
		AssertEqual(Row[2], _MetricsEffectAfterCommit(1, Effect(Row[1]), "test") ? true : false, "effect " . A_Index)
	WidgetHome_KeepsCritical(() => _MetricsEffectAfterCommit(1, Effect(1), "test"))
	AssertEqual(7, Calls)
	Fail(*) {
		throw Error("it broke")
	}
	WidgetHome_KeepsCritical(() => AssertEqual(false, _MetricsEffectAfterCommit(1, Fail, "do it")))
	AssertEqual(1, JournalHome_Logged(Home,
		"[ERROR] [MetricsMenu] Could not do it after the durable metrics preference commit: it broke."))
	AssertEqual(true, _MetricsReloadAfterCommit(1, Effect(1)) ? true : false)
	AssertEqual(false, _MetricsReloadAfterCommit(0, Effect(1)))
	AssertEqual(8, Calls)
}
Test("Metrics commands: an effect follows a saved preference only (metrics-commands)", WidgetHome_Run.Bind(_KLMC_Effect))

_KLMC_Follow(Home) {
	AssertEqual(true, _MetricsFollowAfterCommit(1, Home.Rebuild) ? true : false)
	AssertEqual(false, _MetricsFollowAfterCommit(0, Home.Rebuild))
	AssertEqual(1, Home.Rebuilds)
	for Row in [[1, true], [0, false], [2, false], ["1", false]] {
		Answer := Row[1]
		AssertEqual(Row[2], _MET_RebuildWidgetMenu(_KLMC_Answer.Bind(Answer)) ? true : false, "rebuild " . A_Index)
	}
	Fail(*) {
		throw Error("it broke")
	}
	AssertEqual(false, _MET_RebuildWidgetMenu(Fail))
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [MetricsMenu] WPM menu rebuild failed: it broke."))
}

_KLMC_Answer(Value, *) => Value
Test("Metrics commands: the menu is drawn again after a change (metrics-commands)", WidgetHome_Run.Bind(_KLMC_Follow))





; ==============================
; ==============================
; ======= 2/ Preferences =======
; ==============================
; ==============================

_KLMC_Filters(Home) {
	for Prop, Key in Map("private_browsing", "private_filter_enabled", "secure_field", "secure_filter_enabled",
		"system_auth", "system_auth_filter_enabled") {
		MetricsFilters.%Prop% := true, Home.Rebuilds := 0, Home.Writes := [], Home.Accept := 1
		AssertEqual(true, _KLMC_Flip(Home, Prop))
		AssertEqual(Key . "=0 0 1", Home.Writes[1] . " " . MetricsFilters.%Prop% . " " . Home.Rebuilds)
		AssertEqual(true, _KLMC_Flip(Home, Prop))
		AssertEqual(Key . "=1 1 2", Home.Writes[2] . " " . MetricsFilters.%Prop% . " " . Home.Rebuilds)
		for State in ["on", "off"]
			AssertEqual(1, JournalHome_Logged(Home, "[INFO] [MetricsMenu] Metrics filter '" . Prop . "' switched " . State . " live"))
		JournalHome_ForgetLines(Home)
		Home.Accept := 0
		AssertEqual(false, _KLMC_Flip(Home, Prop))
		AssertEqual("1 2", MetricsFilters.%Prop% . " " . Home.Rebuilds, "a filter that was not saved goes on filtering")
		AssertEqual(0, JournalHome_Logged(Home, "switched"))
	}
}

_KLMC_Flip(Home, Prop) {
	return _MetricsToggleFilterLive(Prop, Home.Writer, Home.Notify, Home.Rebuild) ? true : false
}
Test("Metrics commands: a privacy filter is live once saved (metrics-commands)", WidgetHome_Run.Bind(_KLMC_Filters))

_KLMC_Apps(Home) {
	MetricsFilters.disabled_apps := Map("old.exe", true)
	Save(Receipt := 0) => _MetricsSaveAppPickerLive(["New.exe"], Home.Writer, Home.Notify, Home.Rebuild, Receipt) ? true : false
	AssertEqual(true, Save())
	AssertEqual('disabled_apps=["new.exe"] 1 1', Home.Writes[1] . " " . MetricsFilters.disabled_apps.Has("new.exe") . " " . Home.Rebuilds)
	Home.Accept := 0
	AssertEqual(false, Save())
	Home.Accept := 1
	; A picker that keeps its window until the save is durable reads the outcome from its receipt
	Receipt := AppPicker_IssueReceipt("test:widget_home", Map("new.exe", true))
	Receipt["durable_mode"] := true
	Saved := Save(Receipt)
	AssertEqual(Saved, Receipt["durable_result"]["applied"] ? true : false)
	Receipt := Map("durable_mode", false, "durable_result", Map("applied", "untouched"))
	Save(Receipt)
	AssertEqual("untouched", Receipt["durable_result"]["applied"])
}
Test("Metrics commands: the excluded applications are live once saved (metrics-commands)",
	WidgetHome_Run.Bind(_KLMC_Apps))

_KLMC_Master(Home) {
	Followed := [], Reloads := 0, Answer := true
	Follow(Enabled) => (Followed.Push(Enabled), Answer)
	Switch_(Target) => _MetricsSetEnabledLive(Target, Home.Writer, Home.Notify, Follow, () => (Reloads += 1, 1), Home.Rebuild) ? true : false
	MetricsShortcuts.enabled := false
	AssertEqual(true, Switch_(true))
	AssertEqual("enabled=1 1 1 1 0", Home.Writes.Pop() . " " . MetricsShortcuts.enabled . " " . Followed[1] . " " . Home.Rebuilds . " "
		. Reloads)
	AssertEqual(1, JournalHome_Logged(Home, "[INFO] [MetricsMenu] Metrics switched on live, without a reload."))
	AssertEqual(true, Switch_(false))
	AssertEqual(1, JournalHome_Logged(Home, "Metrics switched off live"))
	Answer := false
	AssertEqual(true, Switch_(true), "the reload applies what could not follow")
	AssertEqual("1 2", Reloads . " " . Home.Rebuilds)
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [MetricsMenu] Metrics could not switch on in place; reloading."))
	AssertEqual(true, Switch_(false))
	AssertEqual(1, JournalHome_Logged(Home, "Metrics could not switch off in place; reloading."))
	Home.Accept := 0
	AssertEqual(false, Switch_(true))
	AssertEqual("0 4 2", MetricsShortcuts.enabled . " " . Followed.Length . " " . Reloads, "a refused switch starts and reloads nothing")
}
Test("Metrics commands: the master switch follows, or reloads (metrics-commands)", WidgetHome_Run.Bind(_KLMC_Master))





; =============================
; =============================
; ======= 3/ The widget =======
; =============================
; =============================

_KLMC_Toggles(Home) {
	for Toggle in [_ToggleWpmWidget, _ToggleWpmTrayReadout, _ToggleWpmTrayReadoutColors] {
		Home.Rebuilds := 0
		Action(Answer) => () => (AssertEqual(0, A_IsCritical), Answer)
		for Row in [[1, true], [0, false], ["1", false], [2, false]]
			AssertEqual(Row[2], _KLMC_Toggle(Toggle, Action(Row[1]), Home), Toggle.Name . " " . A_Index)
		AssertEqual(1, Home.Rebuilds, Toggle.Name)
		WidgetHome_KeepsCritical(_KLMC_Toggle.Bind(Toggle, Action(1), Home))
		WidgetHome_KeepsCritical(_KLMC_Toggle.Bind(Toggle, Action(0), Home))
		AssertEqual(false, Toggle.Call(Action(1), () => 0) ? true : false, "a menu that was not drawn is told")
	}
	Asked := []
	Edit(Answer) => (On) => (Asked.Push(On), Answer)
	AssertEqual(true, _KLMC_Toggle(_ToggleWpmWidgetEdit, Edit(true), Home))
	WPMWidget.editing := true
	AssertEqual(false, _KLMC_Toggle(_ToggleWpmWidgetEdit, Edit(false), Home))
	AssertEqual("1 0", Asked[1] . " " . Asked[2])
	Colors := () => _ToggleWpmWidgetColors(Home.Writer, Home.Notify, Home.Rebuild) ? true : false
	Home.Rebuilds := 0
	WidgetHome_KeepsCritical(() => AssertEqual(true, Colors()))
	AssertEqual("2 0", Home.Rebuilds . " " . WPMWidget.use_colors)
	Home.Accept := 0
	WidgetHome_KeepsCritical(() => AssertEqual(false, Colors()))
	AssertEqual(2, Home.Rebuilds)
}

_KLMC_Toggle(Toggle, Action, Home) {
	return Toggle.Call(Action, Home.Rebuild) ? true : false
}
Test("Metrics commands: a widget row is drawn again once its change is in (metrics-commands-widget)",
	WidgetHome_Run.Bind(_KLMC_Toggles))

_KLMC_Graph(Home) {
	Order := "", Pill := {Destroy: (This) => Order .= "destroy" . A_IsCritical . " "}, Chart := {Destroy: (This) => Order .= "chart "}
	Graph := () => _ToggleWpmWidgetGraph(Home.Writer, Home.Notify, () => Order .= "hide" . A_IsCritical . " ",
		() => Order .= "show" . A_IsCritical . " ", Home.Rebuild, Home.Keep) ? true : false
	WPMWidget._gui := Pill, WPMWidget._graph_gui := Chart
	WPMWidget._lbl_wpm := 1, WPMWidget._lbl_unit := 1, WPMWidget._lbl_strip := 1
	Home.Accept := 0
	AssertEqual(false, Graph())
	AssertEqual("", Order)
	AssertEqual(true, WPMWidget._gui == Pill, "a refused change keeps its surfaces")
	Home.Accept := 1
	AssertEqual(true, Graph())
	AssertEqual("destroy0 chart ", Order, "a hidden widget stays hidden")
	AssertEqual("0 0 0 0 0", WPMWidget._gui . " " . WPMWidget._graph_gui . " " . WPMWidget._lbl_wpm . " " . WPMWidget._lbl_unit . " "
		. WPMWidget._lbl_strip)
	AssertEqual("1 1 -1,-1 0", WPMWidget.show_graph . " " . Home.Rebuilds . " " . WidgetHome_Stored(Home) . " "
		. _METWpmRetiredSurfaces.pending.Length)
	WPMWidget.visible := true, WPMWidget._gui := Pill, Order := ""
	WidgetHome_KeepsCritical(() => AssertEqual(true, Graph()))
	AssertEqual("hide0 destroy0 show0 hide0 show0 ", Order, "one surface goes before the other shows")
}
Test("Metrics commands: the graph replaces the pill once it is saved (metrics-commands-widget)",
	WidgetHome_Run.Bind(_KLMC_Graph))

_KLMC_Retire(Home) {
	Destroyed := 0
	Window := {Destroy: (This) => Destroyed += 1}
	Refuse(*) {
		throw Error("still painting")
	}
	Stuck := {Destroy: Refuse}
	Record(Surface, Hwnd, Closing := false) => {window: Surface, hwnd: Hwnd, closing: Closing}
	Left(Records*) {
		_METWpmRetiredSurfaces.pending := Records
		WidgetHome_KeepsCritical(_MET_WpmRetirePending)
		for Entry in _METWpmRetiredSurfaces.pending
			AssertEqual(Entry.closing, Entry.window == "busy", "a record is free for the next try")
		return _METWpmRetiredSurfaces.pending.Length
	}
	AssertEqual(0, Left(Record(Window, 0)))
	AssertEqual(1, Destroyed)
	AssertEqual(1, Left(Record(Stuck, 0)), "a surface that is still there stays owned")
	AssertEqual(0, Left(Record(Stuck, 0x7FFFFFF0)), "a window that no longer exists is gone")
	AssertEqual(1, Destroyed, "and is not destroyed again")
	AssertEqual(1, Left(Record(Window, A_ScriptHwnd)), "a window that outlives its destruction stays owned")
	AssertEqual(1, Left(Record("busy", 0, true)), "another thread is closing it")
	Same := Record(Window, 0)
	AssertEqual(1, Left(Same, Record(Stuck, 0), Same), "one surface recorded twice goes once and for all")
	; Hidden windows of this process: never shown
	Own := Gui(), Other := Gui()
	try {
		AssertEqual(0, Left(Record(Own, Own.Hwnd)))
		AssertEqual(0, Left(Record(Window, Other.Hwnd)), "a handle that Windows gave to another window is not ours")
		AssertTrue(WMHandleExists(Other.Hwnd), "and that window is left alone")
	} finally Other.Destroy()
}
Test("Metrics commands: a surface is owned until its window is gone (metrics-commands-widget)",
	WidgetHome_Run.Bind(_KLMC_Retire))
