; tests/unit/metrics/engine/view/test_ingest_notices.ahk

; ==============================================================================
; MODULE: Dashboard News Tests
; DESCRIPTION:
; How the rows just stored reach the open dashboards: one read at a time, the
; richest one asked for, and none while the driver is paused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; A painted apps page with its whole history.
_DWI_Painted(Home, Extra*) => Dashboard_Window(Home, "apps", 1, "first_paint_done", true, "full_build_done", true, Extra*)
_DWI_Left(Home) => PrefetchHome_Jobs() . "/" . Dashboard_Timers(Home)

_DWI_Mark(Home) {
	AssertEqual("1 2 3 0 0", KLWV_IngestModePriority("manifest") . " " . KLWV_IngestModePriority("live") . " " . KLWV_IngestModePriority("full") . " " . KLWV_IngestModePriority("") . " " . KLWV_IngestModePriority("other"))
	AssertEqual(0, KLWV_MarkIngestDirty("apps", 1))
	Entry := Dashboard_Window(Home), Mark := (Mode, Epoch := 1) => KLWV_MarkIngestDirty("apps", Epoch, Mode) . Entry.Get("pending_ingest_mode", "none")
	AssertEqual("0none 0none 1manifest 1manifest 1live 1live 1full 1full 1full", Mark("live", 2) . " " . Mark("other") . " " . Mark("manifest") . " " . Mark("manifest") . " " . Mark("live") . " " . Mark("manifest") . " " . Mark("full") . " " . Mark("live") . " " . Mark("full"))
	Entry["pending_ingest_mode"] := ""
	KLWV_MarkIngestDirty("apps", 1)
	AssertEqual("live", Entry["pending_ingest_mode"])
}
Test("Dashboard news: the richest read asked for wins (news-mark)", Dashboard_Run.Bind(_DWI_Mark))

_DWI_Schedule(Home) {
	AssertEqual(0, KLWV_ScheduleIngestDrain("apps", 1))
	Entry := _DWI_Painted(Home)
	AssertEqual("0 /", KLWV_ScheduleIngestDrain("apps", 1) . " " . _DWI_Left(Home), "nothing waits")
	Entry["pending_ingest_mode"] := "live"
	AssertEqual("0 1 1 /ingest_drain -1", KLWV_ScheduleIngestDrain("apps", 2) . " " . KLWV_ScheduleIngestDrain("apps", 1) . " " . KLWV_ScheduleIngestDrain("apps", 1) . " " . _DWI_Left(Home), "one turn for them all")
	AssertEqual("1 apps:prefetch:live:1/ 0", Home.Last.Call() . " " . _DWI_Left(Home) . " " . Entry["ingest_drain_armed"])
	Entry["pending_ingest_mode"] := "live", Home.Arm := Error("busy"), Dashboard_Logged(Home)
	AssertEqual("0 0 ERROR Could not arm coalesced metrics drain for 'apps': busy", KLWV_ScheduleIngestDrain("apps", 1) . " " . Entry["ingest_drain_armed"] . " " . Dashboard_Logged(Home))
}
Test("Dashboard news: a finished read is followed by one other (news-schedule)", Dashboard_Run.Bind(_DWI_Schedule))

_DWI_Drained(Home) {
	Drain(Epoch := 1) => KLWV_DrainPendingIngest("apps", Epoch) . " " . _DWI_Left(Home)
	AssertEqual("0 /", Drain())
	Entry := _DWI_Painted(Home, "ingest_drain_armed", true)
	AssertEqual("0 / 1", Drain(2) . " " . Entry["ingest_drain_armed"])
	AssertEqual("0 / 0", Drain() . " " . Entry["ingest_drain_armed"])
	Entry["pending_ingest_mode"] := "manifest"
	AssertEqual("0 / manifest", Dashboard_Paused(Drain) . " " . Entry["pending_ingest_mode"])
	Entry["first_paint_done"] := false
	AssertEqual("0 /", Drain())
	Entry["first_paint_done"] := true
	AssertEqual("1 apps:prefetch:manifest:1/ ", Drain() . " " . Entry["pending_ingest_mode"])
	Entry["pending_ingest_mode"] := "live"
	AssertEqual("0 apps:prefetch:manifest:1/ live", Drain() . " " . Entry["pending_ingest_mode"], "one read at a time")
	Dashboard_Finish(Home, 0, "{}")
	AssertEqual("/ingest_drain -1 1", _DWI_Left(Home) . " " . Home.Posts.Length)
	Entry["full_build_done"] := false, Entry["full_build_retry_exhausted"] := true, Entry["ingest_revision"] := 5, Entry["full_build_retry_revision"] := 5
	AssertEqual("0 / live", Drain() . " " . Entry["pending_ingest_mode"], "the whole read failed too often for these rows")
	Entry["full_build_retry_revision"] := 4
	AssertEqual("1 apps:prefetch:full:2/ 5 0", Drain() . " " . Entry["full_build_requested_revision"] . " " . Entry.Has("full_build_retry_exhausted"), "without a history all of it is read")
	KLPFWorker.jobs := Map(), Entry["full_build_done"] := true, Entry["pending_ingest_mode"] := "live", Home.Start := false
	AssertEqual("0 / live", Drain() . " " . Entry["pending_ingest_mode"], "a read that did not start is still owed")
}
Test("Dashboard news: one read answers them all (news-drain)", Dashboard_Run.Bind(_DWI_Drained))

_DWI_Typing(Home) {
	Seed := KLPF_ParseHistorySeedPrefix(Dashboard_Snapshot(Home))
	Entry := Dashboard_Window(Home, "typing", 1, "first_paint_done", true, "full_build_done", true, "history_seed", Seed, "pending_ingest_mode", "live")
	AssertEqual("1 typing:delta:live:1/", KLWV_DrainPendingIngest("typing", 1) . " " . _DWI_Left(Home))
	Request := KLPFWorker.jobs["typing"]["request"]
	AssertEqual(KL_JsonEncode(Seed), FileRead(Request, "UTF-8"), "today's news come with the receipt of the history")
	Dashboard_Finish(Home, 3, "")
	AssertEqual("/ingest_drain -1 0 full", _DWI_Left(Home) . " " . Entry["full_build_done"] . " " . Entry["pending_ingest_mode"])
	Entry["full_build_done"] := true, Entry["pending_ingest_mode"] := "live", Home.Day := "2020-01-01"
	AssertEqual("1 typing:prefetch:full:2/ 0", KLWV_DrainPendingIngest("typing", 1) . " " . _DWI_Left(Home) . " " . Entry["full_build_done"], "a new day starts from the whole history")
	KLPFWorker.jobs := Map(), Entry["full_build_done"] := true, Entry["pending_ingest_mode"] := "manifest", Entry.Delete("history_seed")
	AssertEqual("1 typing:prefetch:full:3/", KLWV_DrainPendingIngest("typing", 1) . " " . _DWI_Left(Home))
}
Test("Dashboard news: the typing page gets news of its own history only (news-typing)", Dashboard_Run.Bind(_DWI_Typing))

_DWI_Notify(Home) {
	Entry := _DWI_Painted(Home), Cold := Dashboard_Window(Home, "typing")
	Notify(Mode*) {
		KLWV_NotifyIngest(Mode*)
		return Entry.Get("ingest_revision", 0) . Cold.Get("ingest_revision", 0) . " " . Entry.Get("pending_ingest_mode", "") . "," . Cold.Get("pending_ingest_mode", "") . " " . _DWI_Left(Home)
	}
	AssertEqual("00 , /", Notify("live"), "no dashboard was ever opened")
	KLWV.metrics_dir := Home.Root
	AssertEqual("00 , /", Notify("other"))
	AssertEqual("00 , apps:prefetch:manifest:1/", Notify("manifest"), "a tick of the counters stored no row")
	AssertEqual("11 live,live apps:prefetch:manifest:1/", Notify(), "the read under way goes on")
	AssertEqual("22 full,live apps:prefetch:manifest:1/", Notify("full"))
	Home.Lines.Length := 0, KLWV_NotifyIngest("manifest")
	AssertTrue(InStr(Home.Lines[Home.Lines.Length], "KLWV_NotifyIngest: mode=manifest, coalesced_windows=1."), "an unpainted page is not counted")
	KLWV.windows := Map("typing", Cold), Before := Home.Lines.Length
	KLWV_NotifyIngest("manifest")
	AssertEqual(Before, Home.Lines.Length)
	KLWV.windows := Map("typing", 0)
	KLWV_NotifyIngest()
}
Test("Dashboard news: stored rows reach the painted pages (news-notify)", Dashboard_Run.Bind(_DWI_Notify))

; An entry whose window is closed and opened again while its number is read, as a
; click may do between two lines.
class _DWI_Leaving extends Map {
	Get(Name, Default*) {
		if Name = "epoch" && this.HasOwnProp("Leave") {
			Leave := this.DeleteProp("Leave")
			Leave()
		}
		return super.Get(Name, Default*)
	}
}

_DWI_Reopened(Home) {
	Entry := _DWI_Leaving()
	for Name, Value in _DWI_Painted(Home)
		Entry[Name] := Value
	KLWV.metrics_dir := Home.Root, KLWV.windows := Map("apps", Entry), Next := 0
	Entry.Leave := () => Next := Dashboard_Window(Home, "apps", 9, "first_paint_done", true)
	Dashboard_Logged(Home), KLWV_NotifyIngest("manifest")
	AssertTrue(IsObject(Next), "setup: the window was replaced meanwhile")
	AssertEqual("/  ", _DWI_Left(Home) . " " . Next.Get("pending_ingest_mode", "") . " " . Entry.Get("pending_ingest_mode", ""), "news of the old window starts nothing for the new one")
	AssertFalse(InStr(Dashboard_Logged(Home), "coalesced_windows"), "nor is it counted as told")
}
Test("Dashboard news: a window opened again meanwhile is not told in place of the old (news-reopened)", Dashboard_Run.Bind(_DWI_Reopened))

_DWI_Resume(Home) {
	Entry := _DWI_Painted(Home), Dashboard_Window(Home, "typing")
	KLWV_OnSuspendResume()
	AssertEqual("/", _DWI_Left(Home))
	Entry["pending_ingest_mode"] := "live"
	KLWV_OnSuspendResume()
	AssertEqual("/ingest_drain -1", _DWI_Left(Home))
}
Test("Dashboard news: what waited for the pause is read at resume (news-resume)", Dashboard_Run.Bind(_DWI_Resume))

_DWI_Cold(Home) {
	; An unpainted page whose reads all failed gets a new chance with new rows.
	Retry(Extra*) {
		Entry := Dashboard_Window(Home, "apps", 1, "full_build_retry_exhausted", true, "full_build_retry_revision", 0, Extra*)
		KLWV_RecordCommittedIngest()
		return _DWI_Left(Home) . " " . Entry["ingest_revision"] . " " . Entry.Get("full_build_retry_exhausted", false) . " " . (Entry.Has("full_build_retry_owner") ? (Entry["full_build_retry_owner"] is Map ? Entry["full_build_retry_owner"]["attempt"] : "x") : "none")
	}
	AssertEqual("/warm -1000 1 0 0", Retry())
	AssertEqual("/ 1 1 none", Retry("first_paint_done", true))
	AssertEqual("/ 1 1 none", Retry("full_build_done", true))
	AssertEqual("/ 1 0 none", Retry("full_build_retry_exhausted", false))
	AssertEqual("/ 1 1 x", Retry("full_build_retry_owner", 5))
	AssertEqual("/ 4 1 none", Retry("ingest_revision", 3, "full_build_retry_revision", 4), "it failed with these very rows")
	KLWV.windows := Map("apps", 0)
	KLWV_RecordCommittedIngest()
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		KLWV_RecordCommittedIngest(), After := A_IsCritical, Critical(Previous)
		AssertEqual(Before, After)
	}
}
Test("Dashboard news: new rows reopen a page that gave up (news-cold)", Dashboard_Run.Bind(_DWI_Cold))
