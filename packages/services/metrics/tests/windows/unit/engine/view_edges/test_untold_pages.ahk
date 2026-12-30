; tests/unit/metrics/engine/view_edges/test_untold_pages.ahk

; ==============================================================================
; MODULE: Untold Page Tests
; DESCRIPTION:
; A dashboard that closes while it is told something: the others are still served,
; and nothing is read for the one that left.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_DUP_Purged(Home) {
	Apps := Dashboard_Window(Home, "apps", 3, "full_build_done", true), Typing := Dashboard_Window(Home, "typing", 3, "full_build_done", true)
	Home.Post := Error("page gone")
	Dashboard_Logged(Home)
	KLWV_HistoryDeleted(Home.Root)
	AssertEqual("ERROR KLWV_HistoryDeleted: 'typing' could not be told: page gone", Dashboard_Logged(Home))
	AssertEqual("0live 0live", Apps["full_build_done"] . Apps["pending_ingest_mode"] . " " . Typing["full_build_done"] . Typing["pending_ingest_mode"], "both are read again all the same")
}
Test("Untold pages: a page that cannot hear of a purge is still read again (untold-purge)", Dashboard_Run.Bind(_DUP_Purged))

_DUP_Closed(Home) {
	KLWV.metrics_dir := Home.Root
	Leaves := Dashboard_Watched()
	for Name, Value in Dashboard_Window(Home, "apps", 1, "first_paint_done", true, "full_build_done", true)
		Leaves[Name] := Value
	KLWV.windows["apps"] := Leaves
	Leaves.Told := (Verb, Key) => Verb == "get" && Key == "epoch" ? KLWV.windows.Delete("apps") : 0
	Before := Home.Lines.Length
	KLWV_NotifyIngest("manifest")
	AssertEqual("0  0", KLWV.windows.Count . " " . PrefetchHome_Jobs() . " " . Leaves.Has("pending_ingest_mode"), "nothing is read for it")
	AssertEqual(Before, Home.Lines.Length, "and it is not counted")
}
Test("Untold pages: a window that closes during the news gets none (untold-closed)", Dashboard_Run.Bind(_DUP_Closed))
