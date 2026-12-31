; tests/unit/metrics/engine/view_edges/test_page_receivers.ahk

; ==============================================================================
; MODULE: Dashboard Page Receiver Tests
; DESCRIPTION:
; Who may receive what: the opening, the store and the history an answer belongs
; to, and what a paused driver or a page that gave up keeps for later.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_VPR_Put(Path, Text) => (FSDelete(Path), FileAppend(Text, Path, "UTF-8-RAW"))
_VPR_Left(Home) => PrefetchHome_Jobs() . "/" . Dashboard_Posts(Home) . "/" . Dashboard_Timers(Home)
_VPR_Waiting(Entry) => Entry.Has("pending_range_terminal") ? Entry["pending_range_terminal"]["request_id"] . Entry["pending_range_terminal"]["status"] : "none"





; =========================
; =========================
; ======= 1/ Ranges =======
; =========================
; =========================

_VPR_Ranges(Home) {
	Entry := Dashboard_Window(Home, "typing"), Stage := Home.Root . "range"
	AssertEqual(1, KLWV_NormalizeRangeRequest('{"request_id":1}')["request_id"], "the first request of a page")
	; Paused, the page is told that nothing was read, whatever the request was worth
	Dashboard_Paused(() => KLWV_OnWebMessage("typing", 1, Entry["webview"], {TryGetWebMessageAsString: (*) => '{"action":"range","request_id":7,"start_date":"x"}'}))
	AssertEqual("7canceled", _VPR_Waiting(Entry)), Entry.Delete("pending_range_terminal")
	Dashboard_Paused(() => KLWV_OnRangeBuildTerminal("typing", 1, 8, "failed"))
	AssertEqual("8canceled", _VPR_Waiting(Entry)), Entry.Delete("pending_range_terminal")
	; Only the page the range was read for fetches it
	Entry["navigation_url"] := "https://page/", _VPR_Put(Stage, "{}")
	AssertEqual(1, KLWV_OnRangeBuildTerminal("typing", 1, 9, "ok", Stage))
	AssertEqual(1, InStr(Home.Scripts[1].Text, 'if(location.href==="https://page/"){fetch('), Home.Scripts[1].Text)
	; A newer range that came as this one was let go answers for itself
	Newer := Map("token", "n", "stage", "")
	Entry["webview"].DefineProp("ClearVirtualHostNameToFolderMapping", {Call: (*) => Entry["range_stage"] := Newer})
	Dashboard_Posts(Home), Home.Scripts[1].Fail.Call(Error("x"))
	AssertEqual(" 1", Dashboard_Posts(Home) . " " . (Entry["range_stage"] == Newer))
	Script := KLWV_BuildRangeScript("u", 7, "t")
	for Pair in ["()", "{}"] {
		StrReplace(Script, SubStr(Pair, 1, 1), , , &Opened), StrReplace(Script, SubStr(Pair, 2, 1), , , &Closed)
		AssertEqual(Opened, Closed, "a script cut short would run nothing at all: " . Script)
	}
}
Test("Page receivers: a range is its own page's (page-receiver-ranges)", Dashboard_Run.Bind(_VPR_Ranges))





; ==========================
; ==========================
; ======= 2/ Closing =======
; ==========================
; ==========================

_VPR_Closed(Home) {
	; Both ways to close a window end what it was asked for
	for Close in [(Entry) => KLWV_Hide("apps", Entry["gui"]), (Entry) => KLWV_Close("apps")] {
		Entry := Dashboard_Window(Home, "apps", 1, "navigation_url", "u", "apps_editor_ports", Map("defer", (*) => 0))
		Entry["webview"].Source := "u", Stage := Home.Root . "range"
		KLWV_OnWebMessage("apps", 1, Entry["webview"], {Source: "u", TryGetWebMessageAsString: (*) => '{"action":"pick"}'})
		_VPR_Put(Stage, "{}"), Entry["range_stage"] := Map("token", "t", "stage", Stage)
		AssertEqual("1 1", Entry.Has("apps_editor_request") . " " . FSExists(Stage))
		Close(Entry)
		AssertEqual("0 0 0", Entry.Has("apps_editor_request") . " " . Entry.Has("range_stage") . " " . FSExists(Stage), "way " . A_Index)
	}
	Dashboard_Window(Home), Dashboard_Calls(Home)
	KLWV_OnGuiSize("apps", 0, -1, 0, 0)
	AssertEqual("", Dashboard_Calls(Home), "a minimized window has no size to fill")
	KLWV_OnGuiSize("apps", 0, 1, 1900, 1000)
	AssertEqual("controller.Fill", Dashboard_Calls(Home), "a maximized one does")
}
Test("Page receivers: a window that closes leaves no question open (page-receiver-closed)", Dashboard_Run.Bind(_VPR_Closed))

; What was planned for a window is not done for the one opened after it.
_VPR_Reopened(Home) {
	Reopen() => Dashboard_Window(Home, "apps", 4, "first_paint_done", true, "pending_ingest_mode", "live", "full_build_done", true)
	; The strings are due at once: on a loaded host they came before the window reopened.
	TestTimersHeld(() => (Dashboard_Window(Home, "apps", 3), KLWV_InjectI18n("apps"), Reopen()))
	Dashboard_LetTimersRun()
	AssertEqual(0, Home.Scripts.Length, "strings asked for by the one before")
	Dashboard_Window(Home, "apps", 3, "pending_ingest_mode", "live"), KLWV_OnSuspendResume()
	AssertEqual("ingest_drain -1", Dashboard_Timers(Home)), Reopen()
	AssertEqual("0 //", Home.Last.Call() . " " . _VPR_Left(Home), "news that waited for a pause")
	Dashboard_Window(Home, "apps", 3), KLWV_HistoryDeleted(Home.Root)
	AssertEqual("ingest_drain -1", Dashboard_Timers(Home)), Reopen()
	AssertEqual("0 //", Home.Last.Call() . " " . _VPR_Left(Home), "a read after a purge")
	Entry := Reopen()
	AssertEqual("0  1", KLWV_OnFullBuildTerminal("apps", 3, 0, "incomplete") . " " . Dashboard_Posts(Home) . " " . Entry["full_build_done"], "nor does it lose its history")
	AssertEqual("0 ", KLWV_SendCacheReset("apps", 3, 5, true) . " " . Dashboard_Posts(Home), "nor hear of a Reset it did not ask for")
	AssertEqual("1 x", KLWV_RunScript("apps", "x", "fr") . " " . Home.Scripts[1].Text, "a script for no opening in particular runs in the one on show")
}
Test("Page receivers: a new window gets nothing of the one before (page-receiver-reopened)", Dashboard_Run.Bind(_VPR_Reopened))

_VPR_Purged(Home) {
	Of(Which, Extra*) => Dashboard_Window(Home, Which, 3, "first_paint_done", true, "full_build_done", true, Extra*)
	State(Entry) => Entry["full_build_done"] . Entry.Get("pending_ingest_mode", "")
	Typing := Of("typing"), Apps := Of("apps")
	KLWV_HistoryDeleted(Home.Root)
	AssertEqual('0live 0live /{"type":"history_deleted"}/ingest_drain -1|ingest_drain -1', State(Typing) . " " . State(Apps) . " " . _VPR_Left(Home), "both are read again")
	Typing := Of("typing"), Apps := Of("apps"), Typing["metrics_dir"] := Apps["metrics_dir"] := "C:\other\"
	KLWV_HistoryDeleted(Home.Root)
	AssertEqual("1 1 //", State(Typing) . " " . State(Apps) . " " . _VPR_Left(Home), "the pages of another store keep theirs")
	KLWV.windows["apps"] := 0
	KLWV_HistoryDeleted(Home.Root)
}
Test("Page receivers: a purge is told to the pages of its store (page-receiver-purged)", Dashboard_Run.Bind(_VPR_Purged))

_VPR_PurgeUntold(Home) {
	Entry := Dashboard_Window(Home, "typing", 3, "first_paint_done", true, "full_build_done", true)
	Home.Post := Error("it broke")
	KLWV_HistoryDeleted(Home.Root)
	AssertEqual(1, JournalHome_Logged(Home, "KLWV_HistoryDeleted: 'typing' could not be told: it broke"))
	AssertEqual("0live ingest_drain -1", Entry["full_build_done"] . Entry["pending_ingest_mode"] . " " . Dashboard_Timers(Home), "it is read again all the same")
}
Test("Page receivers: a page that hears nothing of a purge is read again (page-receiver-untold)", Dashboard_Run.Bind(_VPR_PurgeUntold))

; A window that carries no opening's number is known by itself alone.
_VPR_Unnumbered(Home) {
	Bare(Extra*) => (Entry := Dashboard_Window(Home, "apps", 3, Extra*), Entry.Delete("epoch"), Entry)
	Entry := Bare("full_build_done", true)
	KLWV_HistoryDeleted(Home.Root)
	AssertEqual("live ingest_drain -1", Entry["pending_ingest_mode"] . " " . Dashboard_Timers(Home))
	Entry := Bare("pending_ingest_mode", "live"), KLWV_OnSuspendResume()
	AssertEqual("ingest_drain -1", Dashboard_Timers(Home))
	Entry := Bare("full_build_retry_exhausted", true), KLWV_RecordCommittedIngest()
	AssertEqual("live warm -1000", Entry["pending_ingest_mode"] . " " . Dashboard_Timers(Home))
	Entry := Bare(), KLWV_OnWarmTerminal("apps", 2, Home.Root, "failed")
	AssertEqual("warm -1000 1", Dashboard_Timers(Home) . " " . Entry["full_build_retry_owner"]["attempt"], "its failed read is one of its tries")
}
Test("Page receivers: a window without a number is served too (page-receiver-unnumbered)", Dashboard_Run.Bind(_VPR_Unnumbered))





; ============================
; ============================
; ======= 3/ Histories =======
; ============================
; ============================

_VPR_History(Home) {
	Seed := KLPF_ParseHistorySeedPrefix(Dashboard_Snapshot(Home)), Stage := Home.Root . "stage"
	; A page that holds its history is loaded again after midnight, before the next read
	Entry := Dashboard_Window(Home, "typing", 1, "full_build_done", true, "history_seed", Seed)
	_VPR_Put(KLPF_PrefetchPath("typing", Home.Root), Dashboard_Snapshot(Home, "2026-03-04"))
	AssertEqual("1 1 1", KLWV_PushPrefetch("typing", , 1) . " " . Home.Posts.Length . " " . Entry["full_build_done"], "the last read shows meanwhile")
	; Its history goes while today's news are on their way
	_VPR_Put(Stage, Dashboard_Snapshot(Home)), Dashboard_Posts(Home)
	Home.Post := () => Entry["history_seed"] := 0
	AssertEqual("0 0 full", KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Entry["full_build_done"] . " " . Entry["pending_ingest_mode"], "news without it need the whole history")
	Home.Post := 0
	Entry := Dashboard_Window(Home, "typing")
	AssertEqual("1 0", KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Entry.Has("history_seed"), "a part is no history to build on")
	Dashboard_Logged(Home)
	AssertEqual("0 ", KLWV_PushPrefetch("typing", , 1, (*) => (KLWV.windows.Delete("typing"), '{"_history_seed":')) . " " . Dashboard_Logged(Home), "a page that closed as its read was opened is no failure")
}
Test("Page receivers: news follow a history that is still there (page-receiver-history)", Dashboard_Run.Bind(_VPR_History))

_VPR_Shown(Home) {
	Entry := Dashboard_Window(Home), Pushed := 0
	KLWV.first_paint_push_fn := (*) => Pushed += 1
	KLPF_RequestBuild("apps", Home.Root, "manifest")
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual(0, Pushed, "there is nothing to show yet")
	KLWV.first_paint_push_fn := 0, KLPFWorker.jobs := Map(), _VPR_Put(KLPF_PrefetchPath("apps", Home.Root), "{}"), Dashboard_Posts(Home)
	Entry := Dashboard_Window(Home, "apps", 3)
	KLWV_DeliverWarmWindow("apps", Entry, 3, Home.Root, "incomplete", 0, 0)
	AssertEqual('{"type":"prefetch","blob":{}}', Dashboard_Posts(Home), "an unfinished read that names no part shows the last whole one")
	Entry := Dashboard_Window(Home, "apps", 3, "navigation_url", "u"), Entry["webview"].Source := "u"
	loop 8 {
		Entry["open_started"] := BootClockWallMs() - 5000.123, Dashboard_Logged(Home)
		KLWV_OnNavigationCompleted("apps", 3)
		AssertTrue(RegExMatch(Dashboard_Logged(Home), "^INFO Dashboard apps page ready in (\d+(?:\.\d{1,2})?) ms\.$", &Found), "to the hundredth")
		AssertTrue(Found[1] >= 5000 && Found[1] < 5000 + TEST_NATIVE_SETTLE_TIMEOUT_MS, "counted from its opening: " . Found[1])
	}
}
Test("Page receivers: what a page shows while it waits, and since when (page-receiver-shown)", Dashboard_Run.Bind(_VPR_Shown))





; ========================
; ========================
; ======= 4/ Tries =======
; ========================
; ========================

_VPR_Drain(Home) {
	Of(Extra*) => Dashboard_Window(Home, "apps", 1, "first_paint_done", true, "ingest_revision", 5, Extra*)
	Of()
	AssertEqual("0 //", KLWV_DrainPendingIngest("apps", 1) . " " . _VPR_Left(Home), "without news no read starts")
	Entry := Of("pending_ingest_mode", "live", "full_build_retry_exhausted", true, "full_build_retry_revision", 4)
	AssertEqual("0 1 live", Dashboard_Paused(() => KLWV_DrainPendingIngest("apps", 1)) . " " . Entry.Get("full_build_retry_exhausted", 0) . " " . Entry["pending_ingest_mode"], "a pause does not count as a new chance")
	Entry := Of("pending_ingest_mode", "live", "full_build_done", true)
	AssertEqual("1 apps:prefetch:live:1 0", KLWV_DrainPendingIngest("apps", 1) . " " . PrefetchHome_Jobs() . " " . Entry.Has("full_build_requested_revision"), "nor today's news as a read of the history")
	AssertEqual(1, KLWV_FullRetryBlocksIngest(Map("full_build_retry_exhausted", true)), "a page that gave up before any row waits for one")
}
Test("Page receivers: only a whole read uses up the tries (page-receiver-drain)", Dashboard_Run.Bind(_VPR_Drain))

_VPR_Retries(Home) {
	Entry := Dashboard_Window(Home, "apps", 3, "full_build_retry_owner", Map())
	AssertEqual("0  1", KLWV_ArmOwnedFullBuildRetry("apps", 3, Map("revision", 0, "attempt", 1, "warm_store", Home.Root), -1) . " " . Dashboard_Timers(Home) . " " . Entry.Has("full_build_retry_owner"), "another try took its place")
	Entry := Dashboard_Window(Home, "apps", 3, "full_build_retry_owner", Map("revision", 0, "attempt", 1))
	Entry["pending_full_build_retry"] := Map("epoch", 3, "attempt", 1, "owner", Map("revision", 0, "attempt", 1)), Dashboard_Logged(Home)
	KLWV_FlushPendingFullBuildRetries()
	AssertEqual(" ", Dashboard_Timers(Home) . " " . Dashboard_Logged(Home), "and so it did during a pause")
	; One retry waits; new rows do not add another
	Queue(Entry, Reason, Budget) => KLWV_QueueWarmWindow("apps", Entry, 3, Home.Root, Reason, 0, Budget) . " " . Dashboard_Timers(Home)
	Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2)
	AssertEqual("1 warm -1000", Queue(Entry, "failed", 2)), Waiting := Entry["full_build_retry_owner"], Entry["ingest_revision"] := 3
	AssertEqual("0  1", Queue(Entry, "failed", 2) . " " . (Entry["full_build_retry_owner"] == Waiting))
	; It gave up before any row: the first one is a new chance
	Entry := Dashboard_Window(Home, "apps", 3, "full_build_retry_exhausted", true)
	KLWV_RecordCommittedIngest()
	AssertEqual("warm -1000 1:0", Dashboard_Timers(Home) . " " . Entry["full_build_retry_owner"]["revision"] . ":" . Entry["full_build_retry_owner"]["attempt"])
}
Test("Page receivers: one try waits at a time (page-receiver-retries)", Dashboard_Run.Bind(_VPR_Retries))
