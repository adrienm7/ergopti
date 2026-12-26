; tests/support/metrics/open_interval.ahk

; ==============================================================================
; MODULE: Open Interval Fixture
; DESCRIPTION:
; Runs a test body over a metrics folder whose own window has been in front for a
; second, everything in order: the time of that window may be counted. What the
; hook, the filters and the store hold is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include prefetch_home.ahk

; @param Body {Func} Called with a Home as PrefetchHome_Run gives it, plus Ledger,
;   the path of the store's own ledger.
OpenInterval_Run(Body) {
	PrefetchHome_Run(_OpenInterval_Body.Bind(Body))
}

_OpenInterval_Body(Body, Home) {
	Fields := [[Keystats, "initialized metrics_dir data_sql_path today_log_offset"], [KLHook, "capture_stopping context_transition context_stop context_observation_head context_observations prev_app prev_title app_entered_at last_tick capture_generation"],
		[KLWatch, "is_session_active last_authorized_tick"], [MetricsFocusCache, "state generation"], [MetricsFilters, "disabled_apps private_browsing secure_field system_auth"]]
	Saved := []
	for Entry in Fields
		for Name in StrSplit(Entry[2], " ")
			Saved.Push([Entry[1], Name, Entry[1].%Name%])
	try {
		Home.Ledger := ReaderHome_Ledger(Home, "pc")
		OpenInterval_Settle(Home)
		Body.Call(Home)
	} finally {
		for Entry in Saved
			Entry[1].DefineProp(Entry[2], {Value: Entry[3]})
	}
}

; Everything in order again.
OpenInterval_Settle(Home) {
	Now := A_TickCount
	Keystats.initialized := true, Keystats.metrics_dir := Home.Root, Keystats.data_sql_path := Home.Ledger, Keystats.today_log_offset := 5
	KLHook.capture_stopping := false, KLHook.context_transition := false, KLHook.context_stop := false, KLHook.context_observations := [], KLHook.context_observation_head := 1
	KLHook.prev_app := "a.exe", KLHook.prev_title := "Letter", KLHook.app_entered_at := Now - 1000, KLHook.last_tick := Now - 500, KLHook.capture_generation := 7
	KLWatch.is_session_active := false, KLWatch.last_authorized_tick := Now - 300
	MetricsFocusCache.state := {valid: true, last_at: Now, hwnd: 1, process_name: "a.exe", title: "Letter", class: "Edit", failure_reason: "", timed_out: false}
	MetricsFilters.disabled_apps := Map(), MetricsFilters.private_browsing := false, MetricsFilters.secure_field := false, MetricsFilters.system_auth := false
}
