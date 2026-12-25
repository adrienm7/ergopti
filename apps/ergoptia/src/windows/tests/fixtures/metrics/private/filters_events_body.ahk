; tests/fixtures/metrics/private/filters_events_body.ahk

; ==============================================================================
; MODULE: Front Window Events Child
; DESCRIPTION:
; Starting and stopping the watch of the front window: the system's events, the
; timer behind them, and what is kept when the system does not take one back.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include filters_doubles.ahk

; What is watched: "running timer events pending hooks callback, epochs".
Held() {
	C := MetricsFocusCache
	return C.running . " " . (IsObject(C.timer_fn) ? "timer" : C.timer_fn) . " " . C.event_mode . " " . C.event_refresh_pending . " "
		. Joined(C.hooks) . " " . C.event_callback . ", " . Epochs()
}





; =========================
; =========================
; ======= 1/ Events =======
; =========================
; =========================

Case_Install() {
	Child.answers["callback"] := 500, Child.answers["hook"] := 600
	Same(true, _MF_StartFocusWinEvents())
	Same("callback _MF_FocusWinEvent F 7, hook 3 500", Calls())
	Same("0 0 1 0 [600] 500, 10 20 30", Held())
	Same(true, _MF_StartFocusWinEvents())
	Same("", Calls() . Logs())
	KeepsCritical(() => (MetricsFocusCache.event_mode := false, MetricsFocusCache.hooks := [], _MF_StartFocusWinEvents()))
}

Case_InstallRefused() {
	Child.answers["callback"] := Refuse
	Same(false, _MF_StartFocusWinEvents())
	Same("callback _MF_FocusWinEvent F 7 error MetricsFilters Focus event callback could not be created: it broke; polling instead.",
		Calls() . " " . Logs())
	Child.answers["callback"] := 500, Child.answers["hook"] := 0
	Same(false, _MF_StartFocusWinEvents())
	Same("callback _MF_FocusWinEvent F 7, hook 3 500, free 500", Calls())
	Same("error MetricsFilters Focus event 0x3 could not be hooked; polling instead.", Logs())
	Child.answers["hook"] := Refuse
	Same(false, _MF_StartFocusWinEvents())
	Same("error MetricsFilters SetWinEventHook raised for event 0x3: it broke., "
		. "error MetricsFilters Focus event 0x3 could not be hooked; polling instead.", Logs())
	Same("0 0 0 0 [] 0, 10 20 30", Held())
}

Case_InstallAfterDebt() {
	Child.answers["callback"] := 500, Child.answers["hook"] := 600, Child.answers["unhook"] := false
	MetricsFocusCache.hooks := [590], MetricsFocusCache.event_callback := 490
	Same(false, _MF_StartFocusWinEvents())
	Same("unhook 590 0 0 0 0 [590] 490, 10 20 30", Calls() . " " . Held())
	Child.answers["unhook"] := true
	Same(true, _MF_StartFocusWinEvents())
	Same("unhook 590, free 490, callback _MF_FocusWinEvent F 7, hook 3 500", Calls())
}

Case_Release() {
	Remaining := 0
	Same(true, _MF_ReleaseFocusHooks([600, 601], 500, , , &Remaining))
	Same("unhook 600, unhook 601, free 500 []", Calls() . " " . Joined(Remaining))
	Same(true, _MF_ReleaseFocusHooks([], 0))
	Same("", Calls() . Logs())
	Child.answers["unhook"] := (Hook) => Hook != 601
	Same(false, _MF_ReleaseFocusHooks([600, 601, 602], 500, , , &Remaining))
	Same("unhook 600, unhook 601, unhook 602 [601]", Calls() . " " . Joined(Remaining), "the system may still call it")
	Same("warn MetricsFilters A focus event hook remains active; retaining its callback.", Logs())
	Same(false, _MF_ReleaseFocusHooks([600], 500, Refuse, , &Remaining))
	Same("[600] warn MetricsFilters Focus event hook teardown failed: it broke., "
		. "warn MetricsFilters A focus event hook remains active; retaining its callback.", Joined(Remaining) . " " . Logs())
	Same(true, _MF_ReleaseFocusHooks([600], 500, (Hook) => Called("own", Hook), (Pointer) => Called("release", Pointer)))
	Same("own 600, release 500", Calls())
}

Case_Remove() {
	MetricsFocusCache.hooks := [600], MetricsFocusCache.event_callback := 500
	MetricsFocusCache.event_mode := true, MetricsFocusCache.event_refresh_pending := true
	Same(false, _MF_StopFocusWinEvents((Hook) => false, (Pointer) => Called("release", Pointer)))
	Same("0 0 0 0 [600] 500, 10 20 30", Held() . Calls())
	Same(true, _MF_StopFocusWinEvents((Hook) => true, (Pointer) => Called("release", Pointer)))
	Same("0 0 0 0 [] 0, 10 20 30 release 500", Held() . " " . Calls())
	KeepsCritical(() => _MF_StopFocusWinEvents())
	Same(true, InOneStep(MetricsFocusCache, "event_mode", () => _MF_StopFocusWinEvents()))
}

Case_Event() {
	Tell() => _MF_FocusWinEvent(1, 3, 80, 0, 0, 5, 6)
	Tell()
	Same("event", Calls())
	MetricsFocusCache.running := true
	Suspended(Tell)
	Same("event", Calls())
	Tell()
	Same("event, count metrics.focus_event, once _MF_FocusEventRefresh 5 1", Calls() . " " . MetricsFocusCache.event_refresh_pending)
	Tell()
	Same("event, count metrics.focus_event", Calls(), "one read serves a burst")
	Child.answers["capture"] := Front("new.exe")
	_MF_FocusEventRefresh()
	Same("0 count metrics.focus_event_refresh, capture 3, timed Metrics.FocusRefresh 44 new.exe", MetricsFocusCache.event_refresh_pending . " " . Calls())
	MetricsFocusCache.event_refresh_pending := true
	Suspended(_MF_FocusEventRefresh)
	Same("0", MetricsFocusCache.event_refresh_pending . Calls())
	MetricsFocusCache.running := false
	_MF_FocusEventRefresh()
	Same("", Calls() . Logs())
	MetricsFocusCache.running := true, Child.answers["timed"] := Refuse
	_MF_FocusEventRefresh()
	Same("error MetricsFilters Event-driven focus refresh failed: it broke.", Logs())
}





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================

Case_Start() {
	Child.answers["callback"] := 500, Child.answers["hook"] := 600
	Seen := ""
	Child.answers["timer"] := (*) => Seen := Shown()
	Child.answers["capture"] := Front("new.exe")
	Same(true, MF_StartFocusRefresh())
	Same("callback _MF_FocusWinEvent F 7, hook 3 500, timer 2000, capture 3, timed Metrics.FocusRefresh 44 new.exe", Calls())
	Same("1 timer 1 0 [600] 500, 12 21 31 new.exe", Held() . " " . MetricsFocusCache.state.process_name)
	Same("0 refresh_pending 0", SubStr(Seen, 1, 2) . SubStr(Seen, -17), "until the first read, nothing is recorded")
	Same("info MetricsFilters Bounded focus snapshot recovered (new.exe)., "
		. "trace MetricsFilters Bounded focus-cache refresh started (2000 ms, driven by system focus events).", Logs())
	Same(true, MF_StartFocusRefresh())
	Same("", Calls() . Logs())
}

Case_StartPolling() {
	Child.answers["hook"] := 0, Child.answers["capture"] := Refuse
	Same(true, MF_StartFocusRefresh())
	Same("timer 50, capture 3, timed Metrics.FocusRefresh 44 failed:probe_exception", SubStr(Calls(), -73))
	Same("trace MetricsFilters Bounded focus-cache refresh started (50 ms, polling).", SubStr(Logs(), -74))
	Reset()
	Child.answers["timed"] := Refuse
	Same(true, MF_StartFocusRefresh())
	Same(true, InStr(Logs(), "error MetricsFilters Initial bounded focus refresh failed: it broke.") > 0)
}

Case_StartGuards() {
	Same(false, Suspended(MF_StartFocusRefresh))
	MetricsFocusCache.timer_fn := Refuse
	Same(false, MF_StartFocusRefresh(), "a timer that was not cancelled is not forgotten")
	Same("0 timer 0 0 [] 0, 10 20 30", Held() . Calls() . Logs())
	MetricsFocusCache.timer_fn := 0
	KeepsCritical(() => (MetricsFocusCache.running := false, MetricsFocusCache.timer_fn := 0, MF_StartFocusRefresh()))
}

Case_StartRefused() {
	Child.answers["callback"] := 500, Child.answers["hook"] := 600, Child.answers["timer"] := Refuse
	Same(false, MF_StartFocusRefresh())
	Same("callback _MF_FocusWinEvent F 7, hook 3 500, timer 2000, unhook 600, free 500", Calls())
	Same("0 0 0 0 [] 0, 11 21 32 error MetricsFilters Could not arm bounded focus refresh: it broke.", Held() . " " . Logs())
	Newer := (*) => 0
	Child.answers["timer"] := (*) => (MetricsFocusCache.timer_fn := Newer, Refuse())
	Same(false, MF_StartFocusRefresh())
	Same("1 timer 0 0 [] 0, 11 21 33", Held(), "a newer owner's timer is left alone")
	Reset()
	Child.answers["timer"] := (*) => (MetricsFocusCache.lifecycle_generation := 90, Refuse())
	Same(false, MF_StartFocusRefresh())
	Same("1 timer 0 0 [] 0, 11 20 90", Held())
}

; A stop, or another start, that comes between two steps of this one.
Case_StartOvertaken() {
	Overtake := [(*) => MetricsFocusCache.running := false, (*) => MetricsFocusCache.lifecycle_generation += 1,
		(*) => MetricsFocusCache.timer_fn := 0, (*) => MetricsFocusCache.timer_fn := Refuse]
	for Change in Overtake {
		Reset()
		Child.answers["hook"] := 0, Child.answers["callback"] := 500
		Child.answers["timer"] := Overtaken.Bind(Change)
		Same(false, MF_StartFocusRefresh(), "change " . A_Index)
		Same("callback _MF_FocusWinEvent F 7, hook 3 500, free 500, timer 50, timer 0", Calls(), "change " . A_Index)
		Reset()
		Child.answers["timer"] := 1, Child.answers["capture"] := Answered.Bind(Change)
		Same(false, MF_StartFocusRefresh(), "read " . A_Index)
		Same(0, InStr(Logs(), "started"))
		Calls()
	}
	Overtaken(Change, Period) => Period ? Change.Call() : 1
	Answered(Change, *) {
		Change.Call()
		return Front()
	}
}

Case_Stop() {
	Same(1, MF_StopFocusRefresh())
	Same("forget 0 0 0 0 [] 0, 11 21 31", Calls() . " " . Held())
	Same("0 refresh_stopped 0", MetricsFocusCache.state.valid . " " . MetricsFocusCache.state.failure_reason . " " . MetricsFocusCache.state.timed_out)
	Watch() => (MetricsFocusCache.running := true, MetricsFocusCache.timer_fn := Refuse)
	Watch()
	MetricsFocusCache.hooks := [600], MetricsFocusCache.event_callback := 500
	Same(true, MF_StopFocusRefresh())
	Same("unhook 600, free 500, forget, timer 0 0 0 0 0 [] 0, 11 22 32", Calls() . " " . Held())
	Same("done MetricsFilters Bounded focus-cache refresh stopped.", Logs())
	MetricsFocusCache.timer_fn := Refuse
	Same(true, MF_StopFocusRefresh((Timer) => Called("cancel", Timer)))
	Same("forget, cancel Refuse", Calls() . Logs(), "it was stopped already")
	KeepsCritical(() => (Watch(), MF_StopFocusRefresh()))
}

Case_StopRefused() {
	Watch() => (MetricsFocusCache.running := true, MetricsFocusCache.timer_fn := Refuse)
	Watch()
	MetricsFocusCache.hooks := [600]
	Child.answers["unhook"] := false, Child.answers["forget"] := false
	Same(false, MF_StopFocusRefresh())
	Same("0 0 0 0 [600] 0, 11 21 31", Held())
	Same("warn MetricsFilters A focus event hook remains active; retaining its callback., "
		. "error MetricsFilters Focus event hooks could not be removed., done MetricsFilters Bounded focus-cache refresh stopped., "
		. "error MetricsFilters Could not close the retained focus-process identity handle.", Logs())
	MetricsFocusCache.hooks := []
	Same(false, MF_StopFocusRefresh())
	; The hook alone is kept, with a timer or without one
	Child.answers["forget"] := true
	Watch()
	MetricsFocusCache.hooks := [600]
	Same(false, MF_StopFocusRefresh(), "the system kept the hook")
	Same(false, MF_StopFocusRefresh(), "and keeps it still")
	Child.answers["unhook"] := true
	Same(true, MF_StopFocusRefresh())
	Logs()
	Watch()
	Same(false, MF_StopFocusRefresh(Refuse))
	Same("0 timer error MetricsFilters Could not stop bounded focus refresh: it broke.", SubStr(Held(), 1, 7) . " " . Logs())
	Watch()
	Newer := (*) => 0
	Same(false, MF_StopFocusRefresh((*) => MetricsFocusCache.timer_fn := Newer))
	Same("error MetricsFilters Focus refresh ownership changed during native cancellation.", Logs())
	Same(true, MetricsFocusCache.timer_fn == Newer)
	Watch()
	Same(true, MF_StopFocusRefresh((*) => MetricsFocusCache.timer_fn := 0))
}

Child_RunCases(Reset, Case_Install, Case_InstallRefused, Case_InstallAfterDebt, Case_Release, Case_Remove, Case_Event, Case_Start,
	Case_StartPolling, Case_StartGuards, Case_StartRefused, Case_StartOvertaken, Case_Stop, Case_StopRefused)
