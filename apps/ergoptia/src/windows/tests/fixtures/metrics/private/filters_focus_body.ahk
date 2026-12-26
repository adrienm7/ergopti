; tests/fixtures/metrics/private/filters_focus_body.ahk

; ==============================================================================
; MODULE: Front Window Child
; DESCRIPTION:
; The front window the metrics judge: read, published by its latest reader only,
; and withdrawn whenever it is not wholly known.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include filters_doubles.ahk

global Clock := [1000]
Now() => Clock.Length > 1 ? Clock.RemoveAt(1) : Clock[1]





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

Case_Untouched() {
	Same("0 0 0    not_started 0, 0 0 0, 0 0 0 0 0 0 0 0", Untouched)
	Same(true, Untold, "until a window is read, nothing is recorded")
}

Case_Normalize() {
	Same("1 5 1 app.exe Title Class  0", Shown(_MF_NormalizeFocusProbe(Front("app.exe", "Title", "Class", 1), 5)))
	Same("1 5 80 app.exe Title Class  0", Shown(_MF_NormalizeFocusProbe(Front(), 5)))
	Same("1 5 80 app.exe  Class  0", Shown(_MF_NormalizeFocusProbe(Front("app.exe", ""), 5)), "a window may have no title")
	for Probe in [0, {}, {ok: false}]
		Same("0 5 0    probe_failed 0", Shown(_MF_NormalizeFocusProbe(Probe, 5)), "answer " . A_Index)
	Same("0 5 0    late 1", Shown(_MF_NormalizeFocusProbe({ok: false, failure_reason: "late", timed_out: 3}, 5)))
	for Name in ["hwnd", "process_name", "title", "class"] {
		Probe := Front()
		Probe.DeleteProp(Name)
		Same("0 5 0    malformed_probe 0", Shown(_MF_NormalizeFocusProbe(Probe, 5)), Name)
	}
	for Row in [["hwnd", "x"], ["hwnd", 0], ["hwnd", -1], ["process_name", 7], ["process_name", ""], ["title", 7], ["class", 7], ["class", ""]] {
		Probe := Front()
		Probe.%Row[1]% := Row[2]
		Same("0 5 0    malformed_probe 0", Shown(_MF_NormalizeFocusProbe(Probe, 5)), Row[1] . A_Index)
	}
}

Case_Clock() {
	Same(12, _MF_FocusNow(() => 12.4))
	Same(true, Abs(A_TickCount - _MF_FocusNow()) < 1000)
	Message := ""
	try _MF_FocusNow(() => "late")
	catch TypeError as Err
		Message := Err.Message
	Same("Focus refresh clock must return a number", Message)
}

; What a publication says of itself: "published semantic diagnostic valid invalid, epochs".
Said(R) => R.published . " " . R.semantic_changed . " " . R.diagnostic_changed . " " . R.became_valid . " " . R.became_invalid . ", " . Epochs()

Case_Publish() {
	Same("1 0 0 0 0, 10 21 30", Said(_MF_PublishFocusState(_MF_NormalizeFocusProbe(Front(), 2000))))
	Same(2000, MetricsFocusCache.state.last_at)
	for Args in [["App.exe"], ["App.exe", "title"], ["App.exe", "title", "class"], ["App.exe", "title", "class", 81]]
		Same("1 1 0 0 0, " . (10 + A_Index) . " " . (21 + A_Index) . " 30",
			Said(_MF_PublishFocusState(_MF_NormalizeFocusProbe(Front(Args*), 2000))), "change " . A_Index)
	Lost(Reason, Late := false) => _MF_NormalizeFocusProbe({ok: false, failure_reason: Reason, timed_out: Late}, 2000)
	Same("1 1 1 0 1, 15 26 30", Said(_MF_PublishFocusState(Lost("why"))))
	Same("1 0 1 0 0, 15 27 30", Said(_MF_PublishFocusState(Lost("Why"))))
	Same("1 0 1 0 0, 15 28 30", Said(_MF_PublishFocusState(Lost("Why", true))))
	Same("1 0 0 0 0, 15 29 30", Said(_MF_PublishFocusState(Lost("Why", true))))
	Same("1 1 1 1 0, 16 30 30", Said(_MF_PublishFocusState(_MF_NormalizeFocusProbe(Front(), 2000))))
	KeepsCritical(() => _MF_PublishFocusState(Lost("why")))
	Same(true, InOneStep(MetricsFocusCache, "state", () => _MF_PublishFocusState(Lost("why"))))
}

Case_LatestReader() {
	First := _MF_BeginFocusRefresh(), Second := _MF_BeginFocusRefresh()
	Same("21 22", First . " " . Second)
	Same(false, _MF_CommitFocusRefresh(First, _MF_NormalizeFocusProbe(0, 5)).published)
	Same("1 1000 80 app.exe Title Class  0", Shown())
	Same("1 1 1 0 1, 11 22 30", Said(_MF_CommitFocusRefresh(Second, _MF_NormalizeFocusProbe(0, 5))))
	KeepsCritical(_MF_BeginFocusRefresh)
	KeepsCritical(() => _MF_CommitFocusRefresh(0, 0))
	Same(true, InOneStep(MetricsFocusCache, "refresh_generation", _MF_BeginFocusRefresh))
	Same(true, InOneStep(MetricsFocusCache, "refresh_generation", () => _MF_CommitFocusRefresh(0, 0)))
}

Case_Report() {
	Lost(Reason) => _MF_NormalizeFocusProbe({ok: false, failure_reason: Reason}, 5)
	Tell(Published, Changed, Valid, Candidate) =>
		_MF_ReportFocusProbeResult({published: Published, diagnostic_changed: Changed, became_valid: Valid}, Candidate)
	Known := _MF_NormalizeFocusProbe(Front(), 5)
	Tell(false, true, true, Known)
	_MF_ReportFocusProbeResult({published: false}, Lost("focus_changed"))
	Tell(true, false, false, Lost("focus_changed"))
	Tell(true, true, false, Known)
	Same("", Logs())
	for Reason in ["focus_changed", "no_foreground_window", "window_closed", "title_unavailable"] {
		Tell(true, true, false, Lost(Reason))
		Same((A_Index < 4 ? "info" : "warn") . " MetricsFilters Bounded focus snapshot unavailable (" . Reason
			. "); privacy filtering is fail-closed.", Logs())
	}
	Tell(true, true, true, Known)
	Same("info MetricsFilters Bounded focus snapshot recovered (app.exe).", Logs())
}

Case_Refresh() {
	Read(Answer := Front("new.exe")) => (TimeoutMs) => Called("read", TimeoutMs, A_IsCritical) ? Answer : 0
	Clock.Length := 0, Clock.Push(1049)
	Same(false, _MF_RefreshFocusNonCritical(false, Read(), Now))
	Same("10 20 30", Epochs() . Calls(), "read less than 50 ms ago")
	Clock.Length := 0, Clock.Push(1050, 1060)
	Same(true, _MF_RefreshFocusNonCritical(false, Read(), Now))
	Same("read 3 0, timed Metrics.FocusRefresh 44 new.exe 1 1060 80 new.exe Title Class  0", Calls() . " " . Shown())
	Same(true, _MF_RefreshFocusNonCritical(true, Read(), Now))
	Same(false, _MF_RefreshFocusNonCritical(true, Read({ok: false, failure_reason: "focus_changed"}), Now))
	Same("info MetricsFilters Bounded focus snapshot unavailable (focus_changed); privacy filtering is fail-closed.", Logs())
	Same("timed Metrics.FocusRefresh 44 failed:focus_changed", SubStr(Calls(), -50))
	Same(false, _MF_RefreshFocusNonCritical(true, Refuse, Now))
	Same("error MetricsFilters Focus snapshot probe failed: it broke., "
		. "warn MetricsFilters Bounded focus snapshot unavailable (probe_exception); privacy filtering is fail-closed.", Logs())
	Same("0 1060 0    probe_exception 0", Shown())
	Child.answers["capture"] := Front("own.exe")
	Calls()
	Same(true, MF_RefreshFocus(true))
	Same("capture 3, timed Metrics.FocusRefresh 44 own.exe", Calls())
}

Case_RefreshGuards() {
	Child.answers["capture"] := Front("own.exe")
	Same(false, MF_RefreshFocus())
	Same(false, Suspended(() => MF_RefreshFocus(true)))
	Same("", Calls())
	MetricsFocusCache.running := true
	Same(true, MF_RefreshFocus())
	Pause(TimeoutMs) {
		Suspend(true)
		return Front("paused.exe")
	}
	try Same(false, _MF_RefreshFocusNonCritical(true, Pause, 0))
	finally Suspend(false)
	Same("own.exe", MetricsFocusCache.state.process_name)
	Overtaken(TimeoutMs) {
		_MF_BeginFocusRefresh()
		return Front("late.exe")
	}
	Same(false, MF_RefreshFocus(true, Overtaken))
	Same("own.exe", MetricsFocusCache.state.process_name)
	Free := []
	KeepsCritical(() => MF_RefreshFocus(true, (*) => (Free.Push(A_IsCritical), Front())))
	Same("[0+0]", Joined(Free))
}

Case_Tick() {
	Child.answers["capture"] := Front("own.exe")
	Same(false, _MF_FocusTimerTick(30))
	MetricsFocusCache.running := true
	Same(false, _MF_FocusTimerTick(29))
	Same("", Calls())
	Same(true, _MF_FocusTimerTick(30))
	KeepsCritical(() => _MF_FocusTimerTick(29))
	Same(true, InOneStep(MetricsFocusCache, "lifecycle_generation", () => _MF_FocusTimerTick(29)))
}





; =========================
; =========================
; ======= 2/ Asking =======
; =========================
; =========================

Case_Title() {
	State := MetricsFocusCache.state
	Child.answers["title"] := {ok: true, title: "Title"}
	Same(false, _MF_FocusTitleMoved(State, 1049))
	Same("0", MetricsFocusCache.title_checked_at . Calls())
	Same(false, _MF_FocusTitleMoved(State, 1050))
	Same("1050title 80", MetricsFocusCache.title_checked_at . Calls())
	Child.answers["title"] := {ok: true, title: "title"}
	Same(false, _MF_FocusTitleMoved(State, 1099))
	Same("", Calls())
	Same(true, _MF_FocusTitleMoved(State, 1100))
	Child.answers["title"] := {ok: false, title: "Title"}
	Same(true, _MF_FocusTitleMoved(State, 1150), "a title that cannot be read has moved")
	MetricsFocusCache.title_read_fn := (Hwnd) => Called("own", Hwnd) ? {ok: true, title: "Title"} : 0
	Calls()
	Same(false, _MF_FocusTitleMoved(State, 1200))
	Same("own 80", Calls())
}

Case_Snapshot() {
	Child.answers["capture"] := Front("new.exe"), Child.answers["title"] := {ok: true, title: "Title"}
	Same("app.exe", MF_GetFocusSnapshot().process_name)
	Child.answers["front"] := 81
	Same("app.exe", MF_GetFocusSnapshot().process_name, "without events, the timer reads")
	Same("", Calls())
	MetricsFocusCache.event_mode := true
	Same("new.exe", MF_GetFocusSnapshot().process_name)
	Same("count metrics.focus_read_refresh, capture 3, timed Metrics.FocusRefresh 44 new.exe", Calls())
	Child.answers["front"] := 80
	MetricsFocusCache.state.last_at := 0
	MF_GetFocusSnapshot()
	Same("title 80", Calls())
	Child.answers["title"] := {ok: true, title: "Other"}, MetricsFocusCache.title_checked_at := 0
	MF_GetFocusSnapshot()
	Same("title 80, count metrics.focus_read_refresh, capture 3, timed Metrics.FocusRefresh 44 new.exe", Calls())
	Child.answers["front"] := 81
	MetricsFocusCache.state := _MF_NormalizeFocusProbe(0, 5)
	Same(false, MF_GetFocusSnapshot().valid)
	Same("", Calls(), "a window that is not known is not read again at each key")
}

Before() {
	C := MetricsFocusCache
	return Shown() . ", " . Epochs() . ", " . C.running . " " . C.timer_fn . " " . C.hooks.Length . " " . C.event_callback . " " . C.event_mode . " "
		. C.event_refresh_pending . " " . C.title_checked_at . " " . C.title_read_fn
}
global Untouched := Before(), Untold := MF_ShouldFilter()

Child_RunCases(Reset, Case_Untouched, Case_Normalize, Case_Clock, Case_Publish, Case_LatestReader, Case_Report, Case_Refresh, Case_RefreshGuards, Case_Tick,
	Case_Title, Case_Snapshot)
