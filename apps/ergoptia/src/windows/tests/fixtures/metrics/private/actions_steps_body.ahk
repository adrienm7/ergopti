; tests/fixtures/metrics/private/actions_steps_body.ahk

; ==============================================================================
; MODULE: Metrics Actions Steps Child
; DESCRIPTION:
; What a click of the Metrics submenu does when a step after the saved preference
; fails, and who owns a widget surface while its window goes: windows are doubles
; here, so that Windows can give a handle away between two steps.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/ui/menu/actions.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class MetricsShortcuts {
	static enabled := true
}

class WPMWidget {
	static visible := true
	static _visibility_revision := 5
	static _gui := false
	static _graph_gui := false
	static _lbl_wpm := false
	static _lbl_unit := false
	static _lbl_strip := false
}

; A window of this process that refuses to go.
class StuckGui extends Gui {
	Destroy() => Called("destroy")
}

; A surface's record that writes down how it is read and claimed.
class WatchedRecord {
	window := 0
	hwnd := 0
	claimed := false

	__New(Window, Hwnd := 0) => (this.window := Window, this.hwnd := Hwnd)

	closing {
		get => (Called("read", Thread()), this.claimed)
		set => (Called("closing", Thread(), Value), this.claimed := Value)
	}
}

RebuildTrayMenu() => Called("rebuild")
ReloadPreservingSuspend() => Called("reload")
MenuFollowLiveChange(Source, RebuildFn := 0) => Called("follow", Source)
MF_CommitDisabledApps(Selected, WriterFn := 0, NotifyFn := 0, Receipt := 0) => 1
MS_CommitPreference(Prop, Target, WriterFn := 0, NotifyFn := 0) => Called("preference", Prop, Target)
AppPicker_DurableResult(Receipt) => Receipt["durable_result"]
WPMWidget_ToggleGraphConfig(WriterFn := 0, NotifyFn := 0, StoreFn := 0) => 1
WPMWidget_Show(Revision) => Called("show", Revision)
WPMWidget_Hide() => Called("hide")
KL_LiveStop() => Called("stop")
MF_StopFocusRefresh() => Called("focus-off")
WPMWidget_StandDown() => Called("stand-down")
WMHandleExists(Hwnd) => Called("exists", Hwnd)
GuiFromHwnd(Hwnd) => Called("owner", Hwnd)

; Whether another thread may come in between two lines.
Thread() => A_IsCritical ? "alone" : "shared"

Broken(*) {
	throw Error("it broke")
}

Reset() {
	MetricsShortcuts.enabled := false
	WPMWidget.visible := true, WPMWidget._visibility_revision := 5
	WPMWidget._gui := false, WPMWidget._graph_gui := false
	_METWpmRetiredSurfaces.pending := []
}





; ===============================
; ===============================
; ======= 2/ Failed steps =======
; ===============================
; ===============================

Case_BrokenSteps() {
	Failed(What) => "error MetricsMenu Could not " . What . " after the durable metrics preference commit: it broke."
	Child.answers["reload"] := Broken, Child.answers["follow"] := Broken, Child.answers["stop"] := Broken
	Same(false, _MetricsReloadAfterCommit(1))
	Same(Failed("reload"), Logs())
	Same(false, _MetricsFollowAfterCommit(1))
	Same(Failed("rebuild the tray"), Logs())
	Same(false, _MetricsSetEnabledLive(false))
	Same(Failed("follow the metrics master switch") . ", error MetricsMenu Metrics could not switch off in place; reloading., "
		. Failed("reload"), Logs())
	Child.answers["follow"] := 0
	Same(false, _MetricsFollowAfterCommit(1), "a menu that does not follow is told")
}

Case_RefusedSwitch() {
	for Answer in [0, 2, "", "1"] {
		Child.answers["preference"] := Answer
		Same(false, _MetricsSetEnabledLive(true))
		Same("preference enabled 1", Calls(), "nothing starts, stops or reloads")
		Same("", Logs(), "and nothing is said to have failed in place")
	}
}

Case_PickerReceipt() {
	Outcome := Map("applied", "untouched")
	Same(true, _MetricsSaveAppPickerLive(["a.exe"], 0, 0, 0, Map("durable_result", Outcome)))
	Same("untouched", Outcome["applied"], "a picker that did not ask for the outcome gets none")
}





; ===========================
; ===========================
; ======= 3/ Surfaces =======
; ===========================
; ===========================

Case_Claimed() {
	Record := 0
	Window := {Destroy: (*) => (Called("destroy", Thread()), Record.claimed ? _MET_WpmRetirePending() : 0)}
	Record := WatchedRecord(Window)
	_METWpmRetiredSurfaces.pending := [Record]
	_MET_WpmRetirePending()
	; The second pass runs while the first one is inside the destruction
	Same("read alone, closing alone 1, destroy shared, read alone, closing alone 0", Calls())
	Same(0, _METWpmRetiredSurfaces.pending.Length)
}

Case_HandleGivenAway() {
	Mine := Gui(), Other := Gui(), Owners := [Mine, Other]
	Child.answers["owner"] := (*) => Owners.RemoveAt(1)
	Window := Mine
	_METWpmRetiredSurfaces.pending := [{window: Window, hwnd: 7, closing: false}]
	_MET_WpmRetirePending()
	Same("exists 7, owner 7, exists 7, owner 7", Calls(), "the destruction gave the handle to another window")
	Same(0, _METWpmRetiredSurfaces.pending.Length)
	Other.Destroy()

	; The handle still names the window that was asked to go
	Stuck := StuckGui()
	Child.answers["owner"] := (*) => Stuck
	_METWpmRetiredSurfaces.pending := [{window: Stuck, hwnd: 7, closing: false}]
	_MET_WpmRetirePending()
	Same("exists 7, owner 7, destroy, exists 7, owner 7", Calls())
	Same(1, _METWpmRetiredSurfaces.pending.Length, "it stays owned until it is gone")
}

Case_GraphRecords() {
	Stuck := StuckGui()
	Child.answers["owner"] := (*) => Stuck
	WPMWidget._gui := Stuck
	; The step that hides is given, and someone shows the widget again meanwhile
	_ToggleWpmWidgetGraph(0, 0, () => WPMWidget._visibility_revision += 3, () => Called("shown"))
	Same("exists H, owner H, destroy, exists H, owner H, shown, rebuild", StrReplace(Calls(), Stuck.Hwnd, "H"))
	Same(Stuck.Hwnd, _METWpmRetiredSurfaces.pending[1].hwnd, "a surface is known by its window")
	Same(false, WPMWidget._gui)
}

; No show may come in between reading a surface and letting go of it.
Case_GraphAlone() {
	Kept := false
	WPMWidget.DefineProp("_graph_gui", {Get: (*) => (Called("graph", Thread()), Kept), Set: (This, Value) => (Called("graph :=", Thread()), Kept := Value)})
	try _ToggleWpmWidgetGraph(0, 0, () => 0, () => 0)
	finally WPMWidget.DefineProp("_graph_gui", {Value: false})
	Same("graph alone, graph alone, graph := alone, rebuild", Calls())
}

; Someone shows the widget again while the graph's change hides it.
Case_GraphOvertaken() {
	Child.answers["hide"] := (*) => (WPMWidget._visibility_revision += 1, WPMWidget._visibility_revision - 1)
	Earlier := {window: Surface("earlier"), hwnd: 0, closing: false}
	_METWpmRetiredSurfaces.pending := [Earlier]
	WPMWidget._gui := Pill := Surface("pill")
	Same(true, _ToggleWpmWidgetGraph())
	Same("hide, rebuild", Calls(), "the newer showing owns every surface, and what waited to go still waits")
	Same(true, WPMWidget._gui == Pill)
	Same(1, _METWpmRetiredSurfaces.pending.Length)
}

Child_RunCases(Reset, Case_BrokenSteps, Case_RefusedSwitch, Case_PickerReceipt, Case_Claimed, Case_HandleGivenAway, Case_GraphRecords,
	Case_GraphAlone, Case_GraphOvertaken)
