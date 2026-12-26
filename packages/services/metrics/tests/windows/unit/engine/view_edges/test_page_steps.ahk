; tests/unit/metrics/engine/view_edges/test_page_steps.ahk

; ==============================================================================
; MODULE: Dashboard Page Step Tests
; DESCRIPTION:
; What becomes of a dashboard whose window closes, changes or pauses between two
; steps of the driver: nothing is sent to it, counted for it or read for it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; Runs Change once, when a line holding Text is logged.
_VPS_AtLine(Home, Text, Change) {
	Done := false
	LoggerSetTestSink(Heard)
	Heard(Line) {
		Home.Lines.Push(Line)
		if !Done && InStr(Line, Text) {
			Done := true
			Change()
		}
	}
}

; What was left: jobs/posts/timers.
_VPS_Left(Home) {
	Text := PrefetchHome_Jobs() . "/" . Home.Posts.Length . "/" . Dashboard_Timers(Home)
	KLPFWorker.jobs := Map(), Home.Posts := []
	return Text
}

_VPS_Sidecar(Home, Which := "apps") {
	Path := KLPF_PrefetchPath(Which, Home.Root)
	FSDelete(Path), FileAppend(Which = "typing" ? Dashboard_Snapshot(Home) : "{}", Path, "UTF-8-RAW")
}

_VPS_Close(Which := "apps") {
	KLWV.windows.Delete(Which)
}

_VPS_Message(Home) {
	Entry := Dashboard_Window(Home), Page := Entry["webview"]
	Send(Text) => KLWV_OnWebMessage("apps", 1, Page, {Source: "u", TryGetWebMessageAsString: (*) => Text})
	Close := _VPS_Close.Bind()
	_VPS_AtLine(Home, "KLWV_OnWebMessage: dashboard=apps, payload_length=28.", Close)
	Send('{"action":"request_refresh"}')
	AssertEqual("0 /0/", KLWV.windows.Count . " " . _VPS_Left(Home), "it closed as its message was noted")
	KLWV.windows["apps"] := Entry
	_VPS_AtLine(Home, "KLWV_OnWebMessage: dashboard caches purged.", Close)
	Send('{"action":"clear_cache","reset_id":3}')
	AssertEqual("0 /0/", KLWV.windows.Count . " " . _VPS_Left(Home), "it closed during its Reset")
	Entry["navigation_url"] := "u", KLWV.windows["apps"] := Entry
	Leaving := {TryGetWebMessageAsString: (*) => '{"action":"request_refresh"}'}
	Leaving.DefineProp("Source", {Get: (*) => (Entry["navigation_url"] := "v", "u")})
	KLWV_OnWebMessage("apps", 1, Page, Leaving)
	AssertEqual("/0/", _VPS_Left(Home), "it went elsewhere as its address was read")
}
Test("Page steps: a closed page's message starts nothing (page-steps-message)", Dashboard_Run.Bind(_VPS_Message))

_VPS_Paused(Home) {
	Entry := Dashboard_Window(Home), Home.Lines.Length := 0
	Paused_Toast() {
		Count := 0
		for Line in Home.Lines
			Count += InStr(Line, "A metrics page action was refused while paused.") ? 1 : 0
		Home.Lines.Length := 0
		return Count
	}
	Send(Text) => Dashboard_Paused(() => KLWV_OnWebMessage("apps", 1, Entry["webview"], {Source: "", TryGetWebMessageAsString: (*) => Text}))
	Send("")
	AssertEqual(0, Paused_Toast(), "an empty message asked for nothing")
	Send('{"action":"request_refresh"}')
	AssertEqual("1 /0/", Paused_Toast() . " " . _VPS_Left(Home), "the person is told why nothing happens")
	Send('{"action":"range"}'), Send('{"action":"hotstring_usage"}'), Send('{"action":"range_consumed"}')
	AssertEqual(0, Paused_Toast(), "the page asks for these by itself")
}
Test("Page steps: a paused driver says what it refused (page-steps-paused)", Dashboard_Run.Bind(_VPS_Paused))

_VPS_Painting(Home) {
	_VPS_Sidecar(Home)
	Entry := Dashboard_Window(Home), Close := _VPS_Close.Bind()
	_VPS_AtLine(Home, "KLWV_InjectI18n: dashboard=apps", Close)
	AssertEqual("0 /0/ 0", KLWV_DelayedFirstPush("apps", 1) . " " . _VPS_Left(Home) . " " . Entry.Get("first_paint_done", false), "closed as its strings were read")
	Entry := Dashboard_Window(Home, "apps", 1, "navigation_url", "u", "open_started", BootClockWallMs())
	Entry["webview"].Source := "u"
	_VPS_AtLine(Home, "page ready in", Close)
	AssertEqual("0 /0/", KLWV_OnNavigationCompleted("apps", 1) . " " . _VPS_Left(Home), "closed as it was shown")
	; The address is read from the page, which may answer late
	for Step in [KLWV_OnNavigationCompleted, KLWV_DelayedFirstPush] {
		Entry := Dashboard_Window(Home, "apps", 1, "navigation_url", "u", "open_started", BootClockWallMs())
		Entry["webview"].DefineProp("Source", {Get: (*) => (KLWV.windows.Has("apps") && KLWV.windows.Delete("apps"), "u")})
		Dashboard_Calls(Home)
		AssertEqual("0 /0/ 0 ", Step("apps", 1) . " " . _VPS_Left(Home) . " " . Entry["controller"].IsVisible . " " . Dashboard_Calls(Home), "step " . A_Index)
		Entry := Dashboard_Window(Home, "apps", 1, "navigation_url", "u", "open_started", BootClockWallMs())
		Entry["webview"].Source := "u"
		Entry["controller"].DefineProp("IsVisible", {Set: (*) => Entry["navigation_url"] := "v"})
		AssertEqual("0 /0/ 0", Step("apps", 1) . " " . _VPS_Left(Home) . " " . Entry.Get("first_paint_done", false), "it went to another page as it was shown: step " . A_Index)
	}
}
Test("Page steps: a closed page is neither shown nor painted (page-steps-painting)", Dashboard_Run.Bind(_VPS_Painting))

; The calendar is read between the steps of a delivery.
_VPS_Delivery(Home) {
	Seed := KLPF_ParseHistorySeedPrefix(Dashboard_Snapshot(Home)), Stage := Home.Root . "stage", Asked := 0
	FileAppend(Dashboard_Snapshot(Home), Stage, "UTF-8-RAW")
	Push(At, Day) {
		Entry := Dashboard_Window(Home, "typing", 1, "full_build_done", true, "history_seed", Seed), Asked := 0
		KLWV.history_day_fn := () => (++Asked == At ? _VPS_Close("typing") : 0, Day)
		return KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Home.Posts.Length . " " . Entry["full_build_done"] . " " . Entry.Get("pending_ingest_mode", "none")
	}
	AssertEqual("0 0 1 none", Push(1, "2020-01-01"), "a page that closed owes nothing")
	AssertEqual("0 0 1 none", Push(2, Home.Day), "nor gets what was read")
	AssertEqual("1 1 1 none", Push(9, Home.Day))
}
Test("Page steps: a delivery stops when its page closes (page-steps-delivery)", Dashboard_Run.Bind(_VPS_Delivery))

_VPS_Background(Home) {
	Of := (Entry) => " " . _VPS_Left(Home) . " " . Entry.Get("first_paint_done", false) . Entry.Get("full_build_done", false)
	Deliver(Entry, Status := "ok") => KLWV_DeliverWarmWindow("apps", Entry, 3, Home.Root, Status, 1, 0) . Of(Entry)
	Moved(Entry) => Entry["metrics_dir"] := "C:\other\"
	Entry := Dashboard_Window(Home, "apps", 3, "rebuild_shown", true)
	Home.Post := Moved.Bind(Entry)
	AssertEqual("0 /1/ 00", Deliver(Entry), "the page took another store as its bar ended")
	Entry := Dashboard_Window(Home, "apps", 3, "rebuild_shown", true, "full_build_done", true)
	Home.Post := Moved.Bind(Entry)
	AssertEqual("0 /1/ 01", Deliver(Entry, "incomplete"), "what it holds of that store stays")
	Home.Post := 0
	Entry := Dashboard_Window(Home, "apps", 3, "rebuild_shown", true), Moved(Entry)
	AssertEqual("0 /0/ 00", Deliver(Entry), "or before: its own bar goes on")
	Entry := Dashboard_Window(Home, "apps", 3, "pending_ingest_mode", "live")
	KLWV.first_paint_push_fn := (*) => (Moved(Entry), false)
	AssertEqual("0 /0/ 00", Deliver(Entry), "or as it could not be painted")
	Entry := Dashboard_Window(Home, "apps", 3, "pending_ingest_mode", "live")
	KLWV.first_paint_push_fn := (*) => (Moved(Entry), true)
	AssertEqual("0 /0/ 00", Deliver(Entry), "or as it was painted")
	Entry := Dashboard_Window(Home, "apps", 3, "pending_ingest_mode", "live")
	KLWV.first_paint_push_fn := (*) => (Suspend(true), true)
	try AssertEqual("1 /0/ingest_drain -1 00 1", Deliver(Entry) . " " . Entry["pending_full_build_retry"]["attempt"], "a pause as it was painted costs no try")
	finally Suspend(false)
	KLWV.first_paint_push_fn := (*) => true
	Entry := Dashboard_Window(Home, "apps", 3)
	AssertEqual("1 /0/ 11", Deliver(Entry))
}
Test("Page steps: a background read is given to its own page only (page-steps-background)", Dashboard_Run.Bind(_VPS_Background))

; Another read may take the worker's turn while a page's own is being started.
_VPS_Turn(Home) {
	Go(Changes*) {
		Entry := Dashboard_Window(Home, "apps", 3), KLPFWorker.jobs := Map()
		Owner := Map("revision", 0, "attempt", 1, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner
		Home.Start := () => (KLPFWorker.jobs["apps"].Set(Changes*), true)
		return KLWV_ResumeWarmWindow("apps", Entry, 3, Owner) . " " . Entry.Has("full_build_retry_owner") . " " . Owner.Has("generation")
	}
	AssertEqual("1 1 1", Go("mode", "full"), "the page's own read is under way")
	AssertEqual("1 0 0", Go("on_terminal", 0), "it answers someone else")
	AssertEqual("1 0 0", Go("destination", "other"), "it is another store's")
	AssertEqual("1 0 0", Go("epoch", 2), "it is another opening's")
}
Test("Page steps: a page waits for its own read only (page-steps-turn)", Dashboard_Run.Bind(_VPS_Turn))
