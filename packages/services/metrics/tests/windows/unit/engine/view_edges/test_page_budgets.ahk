; tests/unit/metrics/engine/view_edges/test_page_budgets.ahk

; ==============================================================================
; MODULE: Dashboard Page Budget Tests
; DESCRIPTION:
; How often a dashboard's read is tried again whoever asked for it, what the
; driver notes of each step, and the state of the host before any window.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Page budgets: an opening can be read from the log (page-budget-opening)", ChildCases_Run.Bind("view\open_notes_body.ahk", 2))

_VPB_Fields() {
	Text := ""
	for Name in ["epoch", "metrics_dir", "first_paint_push_fn", "first_paint_timer_fn", "full_build_timer_fn", "ingest_drain_timer_fn", "history_day_fn",
		"rebuild_watch_timer_fn", "memory_load_fn", "warm_metrics_dir", "warm_timer", "warm_timer_fn"]
		Text .= "<" . KLWV.%Name% . ">"
	return Text . " " . KLWV.windows.Count . KLWV.warm_hosts.Count . KLWV.opening.Count . KLWV.close_during_open.Count . KLWV.retiring.Count . " " . KLWV.WARM_START_DELAY_MS
}
global _VPB_AtLoad := _VPB_Fields()
Test("Page budgets: no window is known before the first (page-budget-start)", () => AssertEqual("<0><><0><0><0><0><0><0><0><><0><0> 00000 20000", _VPB_AtLoad))

_VPB_Sidecar(Home) => (Path := KLPF_PrefetchPath("apps", Home.Root), FSDelete(Path), FileAppend("{}", Path, "UTF-8-RAW"))

; The try a failed read counts as: "n/2 why", for a whole or a first read.
_VPB_Tried(Home, Kind := "Full metrics build") {
	Text := Dashboard_Logged(Home), Dashboard_Timers(Home)
	return RegExMatch(Text, Kind . " retry (\d/\d) for 'apps' after ([^|]+)\.", &Found) ? Found[1] . " " . Found[2] : "none in " . Text
}

_VPB_Whole(Home) {
	; Each way a whole read starts: its first failure is the first try.
	Send(Entry, Text) => KLWV_OnWebMessage("apps", 1, Entry["webview"], {Source: "", TryGetWebMessageAsString: (*) => Text})
	Later(Body) => (Entry) => (Dashboard_Timers(Home), Body(Entry), Dashboard_Timers(Home), Home.Last.Call())
	Starts := [(Entry) => Send(Entry, '{"action":"request_refresh"}'), (Entry) => Send(Entry, '{"action":"clear_cache","reset_id":3}'),
		Later((Entry) => Send(Entry, '{"action":"ready"}')), Later((Entry) => KLWV_DelayedFirstPush("apps", 1)),
		Later((Entry) => KLWV_OnFirstBuildTerminal("apps", 1, 1, "ok")), Later((Entry) => KLWV_OnBuildTerminal("apps", 1, "ok")),
		Later((Entry) => KLWV_ScheduleFirstPaintRetry("apps", 1, 2, "failed")),
		(Entry) => (Entry["first_paint_done"] := true, Entry["pending_ingest_mode"] := "live", KLWV_DrainPendingIngest("apps", 1))]
	for Start in Starts {
		KLPFWorker.jobs := Map(), _VPB_Sidecar(Home)
		Start(Dashboard_Window(Home))
		Dashboard_Logged(Home)
		Dashboard_Finish(Home, 1)
		AssertEqual("1/2 failed", _VPB_Tried(Home), "start " . A_Index)
	}
}
Test("Page budgets: every whole read has the same tries (page-budget-whole)", Dashboard_Run.Bind(_VPB_Whole))

_VPB_Reasons(Home) {
	First := "First metrics paint"
	Entry := Dashboard_Window(Home), Dashboard_Logged(Home)
	KLWV_DelayedFirstPush("apps", 1), Dashboard_Finish(Home, 1)
	AssertEqual("1/2 failed", _VPB_Tried(Home, First))
	KLWV_OnBuildTerminal("apps", 1, "failed")
	AssertEqual("1/2 failed", _VPB_Tried(Home, First))
	KLWV_OnBuildTerminal("apps", 1, "ok")
	AssertEqual("1/2 push failed", _VPB_Tried(Home, First))
	KLWV_OnFirstBuildTerminal("apps", 1, 0, "ok")
	AssertEqual("1/2 push failed", _VPB_Tried(Home, First))
	KLWV_OnFullBuildTerminal("apps", 1, 0, "ok")
	AssertEqual("1/2 push failed", _VPB_Tried(Home))
	KLWV_OnFullBuildTerminal("apps", 1, 0, "incomplete", Home.Root . "none")
	AssertEqual("1/2 push failed", _VPB_Tried(Home))
	_VPB_Sidecar(Home), Home.Post := Error("gone")
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("1/2 push failed", _VPB_Tried(Home, First))
}
Test("Page budgets: a new try says why (page-budget-reasons)", Dashboard_Run.Bind(_VPB_Reasons))

; A page that never saw a stored row counts its reads for revision zero.
_VPB_NoRows(Home) {
	Entry := Dashboard_Window(Home)
	KLWV_ScheduleFullBuildRetry("apps", 1, 2, "failed")
	AssertEqual("0 1 0", Entry["full_build_retry_revision"] . " " . KLWV_FullRetryBlocksIngest(Entry) . " " . KLWV_DelayedFullBuild("apps", 1))
	KLWV_ClaimFullBuild(Entry)
	AssertEqual("0 0", Entry["full_build_requested_revision"] . " " . KLWV_FullRetryBlocksIngest(Entry))
	Owner := Map("revision", 0, "attempt", 1), Entry["full_build_retry_owner"] := Owner
	AssertEqual("1", KLWV_DelayedFullBuild("apps", 1, 1, Owner))
	Entry := Dashboard_Window(Home)
	AssertEqual("1 0", KLWV_QueueFullBuildRetry("apps", 1, 1) . " " . Entry["full_build_retry_revision"])
}
Test("Page budgets: a page without a stored row is counted too (page-budget-no-rows)", Dashboard_Run.Bind(_VPB_NoRows))

; The driver's notes of the steps, each asked for by one call.
_VPB_Notes(Home) {
	global _ReloadTerminalHandoff
	Noted(Body, Text) {
		Home.Lines.Length := 0, Body()
		Count := 0
		for Line in Home.Lines
			Count += InStr(Line, "[DEBUG] [Keystats] " . Text) ? 1 : 0
		AssertEqual(1, Count, Text)
	}
	Entry := Dashboard_Window(Home), KLWV.warm_metrics_dir := Home.Root
	Noted(() => KLWV_DelayedFirstPush("typing", 1), "KLWV_DelayedFirstPush: dashboard=typing, has_window=0.")
	Noted(() => KLWV_DelayedFirstPush("apps", 2), "KLWV_DelayedFirstPush: dashboard=apps, has_window=1.")
	Noted(() => KLWV_InjectI18n("typing"), "KLWV_InjectI18n: dashboard=typing, has_window=0.")
	Noted(() => KLWV_InjectI18n("apps", 2), "KLWV_InjectI18n: dashboard=apps, has_window=1.")
	Noted(() => KLWV_ScheduleFirstPaintRetry("apps", 1, 1, "canceled"), "First metrics paint retains retry budget for 'apps': epoch=1, attempt=1, outcome=canceled, suspended=0.")
	Noted(() => KLWV_ScheduleFullBuildRetry("apps", 1, 1, "ok"), "Full metrics build retains retry budget for 'apps': epoch=1, attempt=1, outcome=ok, suspended=0.")
	Noted(() => KLWV_WarmSchedule(Home.Root, 7), "Metrics sidecar warm-up armed in 7 ms.")
	Noted(() => Dashboard_Paused(KLWV_WarmRun), "Metrics sidecar warm-up skipped while suspended.")
	Noted(() => KLWV_WarmRun(2), "Metrics sidecar warm-up leaves 'apps' to its current owner.")
	Saved := _ReloadTerminalHandoff
	try {
		_ReloadTerminalHandoff := Map("state", "waiting")
		Noted(KLWV_WarmRun, "Metrics sidecar warm-up skipped while a reload is under way.")
	} finally _ReloadTerminalHandoff := Saved
	Noted(() => KLWV_Hide("apps", Entry["gui"]), "Dashboard apps session retired; native host retained.")
	; A try that counts is no retained budget
	Entry := Dashboard_Window(Home), Home.Lines.Length := 0
	KLWV_ScheduleFirstPaintRetry("apps", 1, 0, "failed"), KLWV_ScheduleFullBuildRetry("apps", 1, 0, "failed")
	for Line in Home.Lines
		AssertFalse(InStr(Line, "retains retry budget"), Line)
}
Test("Page budgets: each step leaves its note (page-budget-notes)", Dashboard_Run.Bind(_VPB_Notes))

; A strings file saved with a second mark at its start is read all the same.
_VPB_Strings(Home) {
	global _SharedDir
	Dashboard_Window(Home)
	Saved := _SharedDir, Folder := Home.Root . "shared\core\i18n\data\locales\"
	DirCreate(Folder), FileAppend(Chr(0xFEFF) . '{"a":1}', Folder . I18nGetLocale() . ".json", "UTF-8")
	try {
		_SharedDir := Home.Root . "shared"
		KLWV_InjectI18n("apps", 1)
		Dashboard_LetTimersRun()
	} finally _SharedDir := Saved
	AssertEqual('1 window._i18n_strings={"a":1};', Home.Scripts.Length . " " . SubStr(Home.Scripts[1].Text, 1, 29))
}
Test("Page budgets: the strings are sent without a mark (page-budget-strings)", Dashboard_Run.Bind(_VPB_Strings))
