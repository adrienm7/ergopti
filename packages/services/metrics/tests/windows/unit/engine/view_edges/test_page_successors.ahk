; tests/unit/metrics/engine/view_edges/test_page_successors.ahk

; ==============================================================================
; MODULE: Dashboard Page Successor Tests
; DESCRIPTION:
; Work begun for a page that another one replaced since: the new page keeps the
; delivery and the range it was given, and the news of the journal reach each open
; page once.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; The page is opened again right after the driver first took the last one.
_VPU_Range(Home) {
	Late := Home.Root . "late", Kept := Home.Root . "kept"
	for Path in [Late, Kept]
		FSDelete(Path), FileAppend("{}", Path, "UTF-8-RAW")
	Dashboard_Window(Home, "typing", 1)
	Own := Map("token", "own", "stage", Kept), Reopened := false
	Watched := KLWV.windows := Dashboard_Watch(KLWV.windows)
	Watched.Told := (Verb, *) => Verb != "has" && !Reopened
		? (Reopened := true, Dashboard_Window(Home, "typing", 2, "range_stage", Own)) : 0
	Answer := KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Late)
	Watched.Told := (*) => 0
	AssertTrue(Reopened, "the page was opened again")
	AssertFalse(Answer)
	AssertFalse(FSExists(Late), "no typed word stays behind")
	AssertTrue(KLWV.windows["typing"].Get("range_stage", 0) == Own && FSExists(Kept), "the new page keeps the range it waits for")
	AssertEqual(0, Home.Scripts.Length)
}
Test("Page successor: a late range leaves the new page's own (page-successor-range)", Dashboard_Run.Bind(_VPU_Range))

_VPU_Delivery(Home) {
	Path := KLPF_PrefetchPath("apps", Home.Root)
	FSDelete(Path), FileAppend("{}", Path, "UTF-8-RAW")
	Dashboard_Window(Home, "apps", 2)
	Stale := ""
	Read(*) {
		Stale := KLWV_PushPrefetch("apps", , 1)
		return "{}"
	}
	AssertEqual("1 0", KLWV_PushPrefetch("apps", , 2, Read) . " " . Stale, "a push for the last page does not end the new one's")
	AssertEqual(1, Home.Posts.Length)
	Dashboard_Posts(Home)
	Dashboard_Window(Home, "apps", 1).Delete("epoch")
	AssertEqual("0 ", KLWV_PushPrefetch("apps", , 1) . " " . Dashboard_Posts(Home), "a page without a number is not the first one")
	AssertTrue(KLWV_PushPrefetch("apps"))
}
Test("Page successor: a late push leaves the new page's delivery (page-successor-delivery)", Dashboard_Run.Bind(_VPU_Delivery))

_VPU_News(Home) {
	KLWV.metrics_dir := Home.Root
	Dashboard_Window(Home, "apps", 4, "first_paint_done", true, "full_build_done", true)
	KLWV_NotifyIngest("live")
	AssertEqual(4, KLPFWorker.jobs["apps"]["epoch"], "the read belongs to this page alone")
	; The worker is taken from here on
	Entry := Dashboard_Window(Home, "apps", 4, "first_paint_done", true, "pending_ingest_mode", "live")
	Dashboard_Timers(Home)
	AssertTrue(KLWV_ScheduleIngestDrain("apps", 4))
	AssertEqual("ingest_drain -1", Dashboard_Timers(Home))
	KLWV_NotifyIngest("live")
	AssertTrue(KLWV_ScheduleIngestDrain("apps", 4))
	AssertEqual("", Dashboard_Timers(Home), "one timer is armed already")
	Entry := Dashboard_Window(Home, "apps", 4, "first_paint_done", true)
	Entry.Delete("epoch")
	KLWV_NotifyIngest("manifest")
	AssertEqual("manifest", Entry.Get("pending_ingest_mode", ""), "a page without a number hears the news too")
}
Test("Page successor: the news of the journal reach each page once (page-successor-news)", Dashboard_Run.Bind(_VPU_News))
