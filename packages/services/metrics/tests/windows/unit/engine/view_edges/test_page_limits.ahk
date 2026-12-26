; tests/unit/metrics/engine/view_edges/test_page_limits.ahk

; ==============================================================================
; MODULE: Dashboard Page Limit Tests
; DESCRIPTION:
; The last value on each side of what a dashboard accepts: the length of a read's
; receipt, the second its files were written, the number of its read, a window
; that closes while its next try is planned.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; A read whose receipt, up to the end of its line, is this many characters.
_VPL_Receipt(Home, Length) {
	Text := Dashboard_Snapshot(Home), Line := InStr(Text, "`n") - 1
	return StrReplace(Text, '{"_history_seed":', '{"_history_seed":' . Format("{:" . Length - Line . "}", ""))
}

_VPL_Sent(Home) {
	Stage := Home.Root . "stage"
	Push(Which, Text) {
		Dashboard_Window(Home, Which, 3)
		FSDelete(Stage), FileAppend(Text, Stage, "UTF-8-RAW")
		Dashboard_Posts(Home)
		return KLWV_PushPrefetch(Which, , 3, , Stage) . " " . Dashboard_Posts(Home)
	}
	AssertEqual('1 {"type":"prefetch","blob":{"a":"é"}}', Push("apps", '{"a":"é"}'), "names keep their accents")
	AssertEqual('1 {"type":"prefetch","blob":{}}', Push("typing", "{}"), "a page without any history takes what there is")
	Most := KLPFWorker.MAX_SEED_HEADER_CHARS
	AssertEqual("1", SubStr(Push("typing", _VPL_Receipt(Home, Most)), 1, 1), "the longest receipt")
	Dashboard_Logged(Home)
	AssertEqual("0 ", Push("typing", _VPL_Receipt(Home, Most + 1)))
	AssertContains(Dashboard_Logged(Home), "header is truncated or oversized")
	Path := KLPF_PrefetchPath("apps", Home.Root)
	FileAppend("{}", Path, "UTF-8-RAW")
	Entry := Dashboard_Window(Home, "apps", 3)
	AssertEqual("1", KLWV_FirstPaintPush("apps"), "asked without an opening's number")
	; An unfinished read that names no part shows the last whole one
	Dashboard_Posts(Home)
	KLWV_OnFullBuildTerminal("apps", 3, 0, "incomplete")
	AssertEqual('{"type":"prefetch","blob":{}}', Dashboard_Posts(Home))
	KLWV_OnWarmTerminal("apps", 2, Home.Root, "incomplete")
	AssertEqual('{"type":"prefetch","blob":{}}', Dashboard_Posts(Home))
	Owner := Map("revision", 0, "attempt", 0, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner
	KLWV_OnWarmWindowTerminal("apps", Entry, 3, Home.Root, Owner, "incomplete")
	AssertEqual('{"type":"prefetch","blob":{}}', Dashboard_Posts(Home))
}
Test("Page limits: the longest receipt and the shortest call are taken (page-limit-sent)", Dashboard_Run.Bind(_VPL_Sent))

_VPL_Drain(Home) {
	Entry := Dashboard_Window(Home, "apps", 1, "pending_ingest_mode", "live")
	AssertEqual("0  live", KLWV_DrainPendingIngest("apps", 1) . " " . PrefetchHome_Jobs() . " " . Entry["pending_ingest_mode"], "a page that was never painted")
	Entry["first_paint_done"] := true
	AssertEqual("1 apps:prefetch:full:1", KLWV_DrainPendingIngest("apps", 1) . " " . PrefetchHome_Jobs(), "nor ever read whole")
}
Test("Page limits: a new page's first read is a whole one (page-limit-drain)", Dashboard_Run.Bind(_VPL_Drain))

_VPL_Files(Home) {
	Entry := Dashboard_Window(Home), Bar := KLPF_RebuildProgressPath(Home.Root)
	FSDelete(Bar), FileAppend("{}", Bar, "UTF-8-RAW")
	Written := FileGetTime(Bar, "M")
	KLPFWorker.jobs["apps"] := Map("generation", 1, "started_at", DateAdd(Written, 1, "Seconds"))
	AssertEqual(0, KLWV_RebuildWatchTick("apps", 1), "older than its read by a second")
	KLPFWorker.jobs["apps"]["started_at"] := Written
	AssertEqual(1, KLWV_RebuildWatchTick("apps", 1), "written in its first second")
}
Test("Page limits: a file of the read's first second is shown (page-limit-files)", Dashboard_Run.Bind(_VPL_Files))

_VPL_Arming(Home) {
	Entry := 0
	Arm(Change) {
		Entry := Dashboard_Window(Home), Dashboard_Logged(Home)
		Home.Arm := () => (Change(), false)
		Answer := KLWV_ScheduleFullBuildRetry("apps", 1, 0, "canceled")
		Home.Arm := true
		return Answer . " " . Entry.Has("full_build_retry_owner") . " " . Entry.Get("full_build_retry_exhausted", false) . " " . Dashboard_Logged(Home)
	}
	Refused := " ERROR Could not arm full metrics retry for 'apps': Full metrics retry scheduler refused the timer."
	AssertEqual("0 0 1" . Refused, Arm(() => 0))
	AssertEqual("0 1 0" . Refused, Arm(() => KLWV.windows.Delete("apps")), "it closed meanwhile")
	AssertEqual("0 1 0" . Refused, Arm(() => Entry["full_build_retry_owner"] := Map()), "another try took over")
	Entry := Dashboard_Window(Home), Dashboard_Timers(Home)
	KLWV.first_paint_push_fn := (*) => (KLWV.windows.Delete("apps"), true)
	AssertEqual("0  ", KLWV_ScheduleFirstPaintRetry("apps", 1, 2, "failed") . " " . Dashboard_Logged(Home) . " " . Dashboard_Timers(Home), "it closed as its last try was painted")
	KLWV.first_paint_push_fn := 0
	Entry := Dashboard_Window(Home, "apps", 1, "pending_first_paint_retry", Map("epoch", 1, "attempt", 2, "fallback", true))
	KLWV_FlushPendingFirstPaintRetries()
	AssertEqual("ERROR First metrics paint exhausted retries for 'apps' (suspend); waiting for live recovery.", Dashboard_Logged(Home))
}
Test("Page limits: a page that closes as its try is planned keeps none (page-limit-arming)", Dashboard_Run.Bind(_VPL_Arming))

_VPL_Background(Home) {
	KLWV_WarmSchedule(Home.Root, 5), Dashboard_Timers(Home)
	AssertEqual("1 typing:prefetch:full:1", Home.Last.Call() . " " . PrefetchHome_Jobs(), "the typing page's read comes first")
	KLPFWorker.jobs := Map(), Dashboard_Logged(Home)
	KLWV.memory_load_fn := () => (KLWV.warm_metrics_dir := "C:\other\", 10)
	AssertEqual("0  ", KLWV_WarmRun() . " " . PrefetchHome_Jobs() . " " . Dashboard_Logged(Home), "another store was named meanwhile")
	; The first read of a process is number one, a retry without a read has none
	Entry := Dashboard_Window(Home, "apps", 3), Owner := Map("revision", 0, "attempt", 1, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner
	KLPFWorker.jobs["apps"] := Map("generation", 1, "destination", KLPF_PrefetchPath("apps", Home.Root), "epoch", 3)
	AssertEqual("1 0", KLWV_ResumeWarmWindow("apps", Entry, 3, Owner) . " " . Entry.Has("full_build_retry_owner"), "the page's own read is not the retry's")
}
Test("Page limits: whose read the first one is (page-limit-background)", Dashboard_Run.Bind(_VPL_Background))

_VPL_Range(Home) {
	Entry := Dashboard_Window(Home, "typing"), Stage := Home.Root . "range"
	FileAppend("{}", Stage, "UTF-8-RAW")
	AssertEqual(1, KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Stage))
	Dashboard_Logged(Home), Home.Scripts[1].Fail.Call(Error("x"))
	AssertContains(Dashboard_Logged(Home), "ERROR Keystats.range.typing: script operation failed")
}
Test("Page limits: a range the page could not read is named in the log (page-limit-range)", Dashboard_Run.Bind(_VPL_Range))
