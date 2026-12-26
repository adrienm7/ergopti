; tests/unit/metrics/engine/view/test_first_paint.ahk

; ==============================================================================
; MODULE: Dashboard Painting Tests
; DESCRIPTION:
; When an opened dashboard shows its last read, when it asks for a new one, how
; often a failed one is tried again and what a pause leaves for later.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; What happened since the last call: jobs/posts/timers. Jobs are canceled first
; when Stop is set.
_DWF_Left(Home, Stop := false) {
	Text := PrefetchHome_Jobs() . "/" . Home.Posts.Length . "/" . Dashboard_Timers(Home)
	Home.Posts := []
	if Stop {
		KLPFWorker.jobs := Map()
		Dashboard_Timers(Home)
	}
	return Text
}
; The retry an entry keeps: "attempt fallback", or "none".
_DWF_Waiting(Entry, Slot := "pending_first_paint_retry") {
	if !Entry.Has(Slot)
		return "none"
	return Entry[Slot]["attempt"] . (Entry[Slot].Has("fallback") ? " " . Entry[Slot]["fallback"] : "")
}
_DWF_Sidecar(Home, Which := "apps") {
	Path := KLPF_PrefetchPath(Which, Home.Root)
	FSDelete(Path), FileAppend(Which = "typing" ? Dashboard_Snapshot(Home) : "{}", Path, "UTF-8-RAW")
	return Path
}





; ==============================
; ==============================
; ======= 1/ First paint =======
; ==============================
; ==============================

_DWF_First(Home) {
	global KLPF_LAST_JSON
	AssertEqual("", KLWV_DelayedFirstPush("apps", 1))
	Entry := Dashboard_Window(Home)
	KLWV_DelayedFirstPush("apps", 2)
	AssertEqual("/0/", _DWF_Left(Home))
	KLWV_DelayedFirstPush("apps", 1, 1)
	AssertEqual("apps:prefetch:manifest:1/0/ 1", _DWF_Left(Home) . " " . KLPFWorker.jobs["apps"]["epoch"], "without a last read a short one is made")
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("apps:prefetch:manifest:1/0/", _DWF_Left(Home), "one is under way")
	Path := _DWF_Sidecar(Home)
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("apps:prefetch:manifest:1/1/ 0", _DWF_Left(Home, true) . " " . Entry.Get("first_paint_done", false), "the last read is shown meanwhile")
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("/1/full_build -2000 1", _DWF_Left(Home) . " " . Entry["first_paint_done"])
	AssertEqual("0 /0/", KLWV_DelayedFirstPush("apps", 1) . " " . _DWF_Left(Home), "painted once")
	Entry["first_paint_done"] := false
	Dashboard_Paused(() => KLWV_DelayedFirstPush("apps", 1, 2))
	AssertEqual("/0/ 2 0", _DWF_Left(Home) . " " . _DWF_Waiting(Entry))
	Home.Post := Error("gone")
	KLWV_DelayedFirstPush("apps", 1, 0)
	AssertEqual("/1/first_paint -500 0", _DWF_Left(Home) . " " . Entry["first_paint_done"])
	Home.Post := 0
	FileDelete(Path)
	KLPF_LAST_JSON := Map(Path, "{}")
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("/1/full_build -2000", _DWF_Left(Home), "a read in memory will do")
}
Test("Dashboard painting: the last read shows at once (paint-first)", Dashboard_Run.Bind(_DWF_First))

_DWF_Loaded(Home) {
	Entry := Dashboard_Window(Home, "apps", 1, "navigation_url", "u"), _DWF_Sidecar(Home)
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("/1/full_build -2000 0", _DWF_Left(Home) . " " . Entry["controller"].IsVisible, "a page still loading stays hidden")
	AssertEqual("", Dashboard_Calls(Home), "and takes no key from the window in front")
	Entry["first_paint_done"] := false, Entry["webview"].Source := "u", Dashboard_Calls(Home)
	KLWV_DelayedFirstPush("apps", 1)
	AssertEqual("1 controller.MoveFocus 0", Entry["controller"].IsVisible . " " . Dashboard_Calls(Home))
	AssertTrue(InStr(Home.Posts[1], '{"host_epoch":1,') = 1)
}
Test("Dashboard painting: a loaded page shows and takes the keys (paint-loaded)", Dashboard_Run.Bind(_DWF_Loaded))

_DWF_FirstEnd(Home) {
	End(Status, Attempt := 0, Epoch := 1, Stage := "") => KLWV_OnFirstBuildTerminal("apps", Epoch, Attempt, Status, Stage) . "/" . _DWF_Left(Home)
	AssertEqual("0//0/", End("ok"))
	Entry := Dashboard_Window(Home)
	AssertEqual("0//0/|1//0/first_paint -500", End("ok", , 2) . "|" . End("failed"))
	AssertEqual("1//0/first_paint -500", End("ok"), "nothing to show after all")
	Dashboard_Paused(() => End("ok", 1))
	AssertEqual("1 0", _DWF_Waiting(Entry), "a read finished while paused is no failure")
	Path := _DWF_Sidecar(Home)
	AssertEqual("1//1/full_build -2000 1", End("ok") . " " . Entry["first_paint_done"])
	Entry["first_paint_done"] := false, FileDelete(Path)
	Stage := Home.Root . "stage"
	FileAppend("{}", Stage)
	AssertEqual("1//1/full_build -2000 1", End("incomplete", , , Stage) . " " . Entry["first_paint_done"], "a part is better than nothing")
	Entry["pending_ingest_mode"] := "live"
	AssertEqual("0//0/ingest_drain -1", End("failed"), "news that waited come next")
	Entry["first_paint_done"] := false, Entry["pending_ingest_mode"] := "", KLWV_DelayedFirstPush("apps", 1)
	Dashboard_Finish(Home)
	AssertEqual("/1/full_build -2000", _DWF_Left(Home), "the worker's end arrives here")
}
Test("Dashboard painting: the short read paints and orders the whole one (paint-first-end)", Dashboard_Run.Bind(_DWF_FirstEnd))

_DWF_FirstRetry(Home) {
	Retry(Attempt, Reason := "failed", Epoch := 1) => KLWV_ScheduleFirstPaintRetry("apps", Epoch, Attempt, Reason) . "/" . _DWF_Left(Home)
	AssertEqual("0//0/", Retry(0))
	Entry := Dashboard_Window(Home), Dashboard_Logged(Home)
	AssertEqual("0//0/", Retry(0, , 2))
	for Attempt in [0, 1]
		AssertEqual("1//0/first_paint -500 WARNING First metrics paint retry " . Attempt + 1 . "/2 for 'apps' after failed.", Retry(Attempt) . " " . Dashboard_Logged(Home))
	AssertEqual("1//0/first_paint -500 |1//0/first_paint -500 ", Retry(2, "canceled") . " " . Dashboard_Logged(Home) . "|" . Retry(2, "ok") . " " . Dashboard_Logged(Home), "neither is a failure")
	AssertEqual("0//0/ 1 ERROR First metrics paint exhausted retries for 'apps' (failed); waiting for live recovery.", Retry(2) . " " . Entry["first_paint_done"] . " " . Dashboard_Logged(Home))
	AssertEqual("0//0/", Retry(0), "painted")
	Entry["first_paint_done"] := false, _DWF_Sidecar(Home)
	AssertEqual("1//1/full_build -2000 1 ", Retry(2) . " " . Entry["first_paint_done"] . " " . Dashboard_Logged(Home), "an old read is shown in the end")
	Entry["first_paint_done"] := false
	Dashboard_Paused(() => Retry(2))
	AssertEqual("2 1", _DWF_Waiting(Entry))
	Entry.Delete("pending_first_paint_retry")
	Dashboard_Paused(() => Retry(0))
	AssertEqual("1 0 1 1 2 2 3", _DWF_Waiting(Entry) . " " . KLWV_NextRetryAttempt(1, "ok") . " " . KLWV_NextRetryAttempt(1, "canceled") . " " . KLWV_NextRetryAttempt(1, "failed") . " " . KLWV_NextRetryAttempt(1, "OK") . " " . KLWV_NextRetryAttempt(2, ""))
}
Test("Dashboard painting: a failed first read is tried twice more (paint-first-retry)", Dashboard_Run.Bind(_DWF_FirstRetry))

_DWF_FirstWaiting(Home) {
	Entry := Dashboard_Window(Home), Queue := (Attempt, Fallback, Epoch := 1) => KLWV_QueueFirstPaintRetry("apps", Epoch, Attempt, Fallback) . " " . _DWF_Waiting(Entry)
	AssertEqual("0 none|1 1 0|0 1 0|1 1 0|1 2 0|1 0 1|0 0 1", Queue(1, false, 2) . "|" . Queue(1, false) . "|" . Queue(0, false) . "|" . Queue(1, false) . "|" . Queue(2, false) . "|" . Queue(0, true) . "|" . Queue(9, false))
	Dashboard_Paused(() => KLWV_OnSuspendResume())
	AssertEqual("0 1", _DWF_Waiting(Entry))
	Entry["pending_first_paint_retry"]["attempt"] := 2
	KLWV_OnSuspendResume()
	AssertEqual("none /0/ 1", _DWF_Waiting(Entry) . " " . _DWF_Left(Home) . " " . Entry["first_paint_done"], "the last resort")
	Entry["first_paint_done"] := false, KLWV_QueueFirstPaintRetry("apps", 1, 1, false), Dashboard_Window(Home, "typing")
	KLWV_OnSuspendResume()
	AssertEqual("none /0/first_paint -1", _DWF_Waiting(Entry) . " " . _DWF_Left(Home))
	Home.Last.Call()
	AssertEqual("apps:prefetch:manifest:1/0/", _DWF_Left(Home))
	Dashboard_Finish(Home, 1), Dashboard_Logged(Home)
	AssertEqual("/0/first_paint -500", _DWF_Left(Home))
}
Test("Dashboard painting: a paused retry goes on at resume (paint-first-waiting)", Dashboard_Run.Bind(_DWF_FirstWaiting))





; =============================
; =============================
; ======= 2/ Whole read =======
; =============================
; =============================

_DWF_Full(Home) {
	AssertEqual(0, KLWV_DelayedFullBuild("apps", 1))
	Entry := Dashboard_Window(Home, "apps", 1, "full_build_retry_exhausted", true, "full_build_retry_revision", 1, "ingest_revision", 2)
	AssertEqual("0 1 apps:prefetch:full:1/0/ 2 0", KLWV_DelayedFullBuild("apps", 2) . " " . KLWV_DelayedFullBuild("apps", 1) . " " . _DWF_Left(Home) . " " . Entry["full_build_requested_revision"] . " " . Entry.Has("full_build_retry_exhausted"))
	AssertEqual("0 apps:prefetch:full:1/0/", KLWV_DelayedFullBuild("apps", 1) . " " . _DWF_Left(Home, true), "one is under way")
	Entry["full_build_retry_exhausted"] := true, Entry["full_build_retry_revision"] := 2
	AssertEqual("0 1", KLWV_DelayedFullBuild("apps", 1) . " " . KLWV_FullRetryBlocksIngest(Entry), "it failed too often for these rows")
	Entry["full_build_retry_exhausted"] := false
	AssertEqual(0, KLWV_FullRetryBlocksIngest(Entry))
	Owner := Map("revision", 2, "attempt", 1), Entry["full_build_retry_owner"] := Owner
	AssertEqual("1 0 0 1", KLWV_FullRetryBlocksIngest(Entry) . " " . KLWV_DelayedFullBuild("apps", 1, 1) . " " . KLWV_DelayedFullBuild("apps", 1, 1, Map("revision", 2)) . " " . KLWV_DelayedFullBuild("apps", 1, 1, Owner))
	AssertEqual("0 apps:prefetch:full:2/0/", Entry.Has("full_build_retry_owner") . " " . _DWF_Left(Home, true))
	Entry["full_build_retry_owner"] := Owner, Entry["ingest_revision"] := 3
	AssertEqual(0, KLWV_DelayedFullBuild("apps", 1, 1, Owner), "there are newer rows")
	Entry.Delete("full_build_retry_owner"), Entry["full_build_done"] := true
	AssertEqual(0, KLWV_DelayedFullBuild("apps", 1))
	Entry["full_build_done"] := false
	AssertEqual("1 2", Dashboard_Paused(() => KLWV_DelayedFullBuild("apps", 1, 2)) . " " . _DWF_Waiting(Entry, "pending_full_build_retry"))
	Entry.Delete("full_build_retry_owner"), Entry["metrics_dir"] := "", _DWF_Left(Home), Dashboard_Logged(Home)
	AssertEqual("1 /0/full_build -1000 WARNING Full metrics build retry 1/2 for 'apps' after missing metrics dir.", KLWV_DelayedFullBuild("apps", 1) . " " . _DWF_Left(Home) . " " . Dashboard_Logged(Home))
}
Test("Dashboard painting: the whole read runs once for the same rows (paint-full)", Dashboard_Run.Bind(_DWF_Full))

_DWF_FullEnd(Home) {
	End(Status, Attempt := 0, Epoch := 1, Stage := "") => KLWV_OnFullBuildTerminal("apps", Epoch, Attempt, Status, Stage) . "/" . _DWF_Left(Home)
	AssertEqual("0//0/", End("ok"))
	Entry := Dashboard_Window(Home), Stage := Home.Root . "stage", FileAppend("{}", Stage)
	AssertEqual("0//0/", End("ok", , 2))
	AssertEqual("1//0/full_build -1000|1//0/full_build -1000", End("failed") . "|" . End("ok"), "a read nobody can show is tried again")
	AssertEqual("1//1/full_build -1000 1 0", End("incomplete", , , Stage) . " " . Entry["first_paint_done"] . " " . Entry["full_build_done"], "a part is shown and read again")
	AssertEqual("1//0/full_build -1000", End("incomplete"))
	Dashboard_Logged(Home)
	AssertEqual("0//1/ ERROR Full metrics build exhausted retries for 'apps' (incomplete); waiting for new committed input.", End("incomplete", 2, , Stage) . " " . Dashboard_Logged(Home))
	Entry.Delete("full_build_retry_exhausted")
	for Status in ["ok", "canceled"] {
		AssertEqual("1", SubStr(Dashboard_Paused(End.Bind(Status, 1, 1, Stage)), 1, 1))
		AssertEqual("1", _DWF_Waiting(Entry, "pending_full_build_retry"))
		Entry.Delete("pending_full_build_retry"), Entry.Delete("full_build_retry_owner")
	}
	_DWF_Sidecar(Home), Entry["pending_ingest_mode"] := "live"
	AssertEqual("1//1/ingest_drain -1 1", End("ok") . " " . Entry["full_build_done"])
	AssertEqual("0//0/", End("failed"), "a whole history is not lost by a later failure")
}
Test("Dashboard painting: the whole read's end is shown and counted (paint-full-end)", Dashboard_Run.Bind(_DWF_FullEnd))

_DWF_FullRetry(Home) {
	Entry := Dashboard_Window(Home, "apps", 1, "ingest_revision", 4), Dashboard_Logged(Home)
	Retry(Attempt, Reason := "failed", Epoch := 1) => KLWV_ScheduleFullBuildRetry("apps", Epoch, Attempt, Reason) . "/" . _DWF_Left(Home)
	AssertEqual("0//0/", Retry(0, , 2))
	AssertEqual("1//0/full_build -1000 4 1 4 WARNING Full metrics build retry 1/2 for 'apps' after failed.", Retry(0) . " " . Entry["full_build_retry_owner"]["revision"] . " " . Entry["full_build_retry_owner"]["attempt"] . " " . Entry["full_build_retry_revision"] . " " . Dashboard_Logged(Home))
	AssertEqual("1//0/full_build -1000 2 ", Retry(2, "canceled") . " " . Entry["full_build_retry_owner"]["attempt"] . " " . Dashboard_Logged(Home))
	AssertEqual("0//0/ 1 0", Retry(2) . " " . Entry["full_build_retry_exhausted"] . " " . Entry.Has("full_build_retry_owner"))
	Entry["full_build_requested_revision"] := 3
	AssertEqual("0//0/", Retry(0), "newer rows ask for their own read")
	Entry["full_build_requested_revision"] := 4, Dashboard_Logged(Home)
	for Answer in [false, Error("busy")] {
		Home.Arm := Answer
		AssertEqual("0//0/full_build -1000 0 1", Retry(0) . " " . Entry.Has("full_build_retry_owner") . " " . Entry["full_build_retry_exhausted"])
		AssertTrue(InStr(Dashboard_Logged(Home), "ERROR Could not arm full metrics retry for 'apps': " . (A_Index = 1 ? "Full metrics retry scheduler refused the timer." : "busy")))
	}
	Home.Arm := true
	AssertEqual("1", SubStr(Dashboard_Paused(() => Retry(0)), 1, 1))
	Dashboard_Paused(() => KLWV_FlushPendingFullBuildRetries())
	AssertEqual("1", _DWF_Waiting(Entry, "pending_full_build_retry"))
	Dashboard_Window(Home, "typing")
	KLWV_OnSuspendResume()
	AssertEqual("none /0/full_build -1", _DWF_Waiting(Entry, "pending_full_build_retry") . " " . _DWF_Left(Home))
	AssertEqual("1 apps:prefetch:full:1/0/", Home.Last.Call() . " " . _DWF_Left(Home))
	Entry["pending_full_build_retry"] := Map("epoch", 1, "attempt", 1, "owner", Map()), KLPFWorker.jobs := Map()
	KLWV_OnSuspendResume()
	AssertEqual("none /0/", _DWF_Waiting(Entry, "pending_full_build_retry") . " " . _DWF_Left(Home), "another retry took over")
	Entry["full_build_done"] := true
	AssertEqual("0//0/ 0", Retry(0) . " " . KLWV_QueueFullBuildRetry("apps", 1, 1))
}
Test("Dashboard painting: a failed whole read is tried twice more (paint-full-retry)", Dashboard_Run.Bind(_DWF_FullRetry))

_DWF_FullQueue(Home) {
	Entry := Dashboard_Window(Home, "apps", 1, "ingest_revision", 4), Owner := Map("revision", 3, "attempt", 1)
	Queue(Attempt, By := 0, Epoch := 1) => KLWV_QueueFullBuildRetry("apps", Epoch, Attempt, By) . " " . _DWF_Waiting(Entry, "pending_full_build_retry")
	AssertEqual("0 none|1 1", Queue(1, , 2) . "|" . Queue(1))
	AssertEqual("4 1 4 1", Entry["full_build_retry_owner"]["revision"] . " " . Entry["full_build_retry_owner"]["attempt"] . " " . Entry["full_build_retry_revision"] . " " . Entry["pending_full_build_retry"]["epoch"])
	AssertEqual("1 1|0 1|0 1|1 2", Queue(1, Owner) . "|" . Queue(1, Owner) . "|" . Queue(0, Owner) . "|" . Queue(2, Owner))
	Entry["full_build_retry_revision"] := 9
	AssertEqual("1 2 3", Queue(2, Owner) . " " . Entry["full_build_retry_revision"])
}
Test("Dashboard painting: one paused whole read waits at most (paint-full-queue)", Dashboard_Run.Bind(_DWF_FullQueue))





; ==============================
; ==============================
; ======= 3/ Later reads =======
; ==============================
; ==============================

_DWF_LiveEnd(Home) {
	Stage := Home.Root . "stage"
	FileAppend("{}", Stage)
	End(Status, Epoch := 1, Path := Stage) => KLWV_OnBuildTerminal("apps", Epoch, Status, Path) . "/" . _DWF_Left(Home)
	AssertEqual("0//0/", End("ok"))
	Entry := Dashboard_Window(Home)
	AssertEqual("0//0/|1//1/full_build -2000 1", End("ok", 2) . "|" . End("ok") . " " . Entry["first_paint_done"])
	AssertEqual("1//1/|1//1/|0//0/|0//0/", End("ok") . "|" . End("incomplete") . "|" . End("failed") . "|" . End("ok", , Home.Root . "none"), "a painted page waits for the next news")
	AssertEqual("0//0/ingest_drain -1 0 full", End("full_required") . " " . Entry["full_build_done"] . " " . Entry["pending_ingest_mode"])
	Entry["pending_ingest_mode"] := "", Entry["ingest_drain_armed"] := false
	AssertEqual("0//0/ none", Dashboard_Paused(() => End("ok")) . " " . _DWF_Waiting(Entry))
	Entry["first_paint_done"] := false
	AssertEqual("0//0/ 0 0", Dashboard_Paused(() => End("ok")) . " " . _DWF_Waiting(Entry))
	AssertEqual("1//0/first_paint -500|1//0/first_paint -500", End("failed") . "|" . End("ok", , Home.Root . "none"))
	KLWV.first_paint_push_fn := (Which) => (KLWV.windows.Delete(Which), true)
	AssertEqual("0//0/", End("ok"), "the window closed as it was painted")
}
Test("Dashboard painting: news end on the page or wait (paint-live-end)", Dashboard_Run.Bind(_DWF_LiveEnd))

_DWF_Push(Home) {
	Entry := Dashboard_Window(Home), Asked := []
	KLWV.first_paint_push_fn := (Which) => (Asked.Push(Which), true)
	AssertEqual("1 1 0 0 2", KLWV_FirstPaintPush("apps") . " " . KLWV_FirstPaintPush("apps", 1) . " " . KLWV_FirstPaintPush("apps", 2) . " " . KLWV_FirstPaintPush("typing") . " " . Asked.Length)
	KLWV.first_paint_push_fn := (*) => false
	AssertEqual(0, KLWV_FirstPaintPush("apps"))
	KLWV.first_paint_push_fn := 0, KLWV.first_paint_timer_fn := 0, KLWV.full_build_timer_fn := 0, KLWV.ingest_drain_timer_fn := 0, KLWV.warm_timer_fn := 0, KLWV.rebuild_watch_timer_fn := 0
	Ticks := 0, Tick := () => Ticks += 1
	for Arm in [KLWV_ArmFirstPaintTimer, KLWV_ArmFullBuildTimer, KLWV_ArmIngestDrainTimer, KLWV_ArmWarmTimer]
		for Period in [10, -10] {
			Ticks := 0
			AssertEqual(1, Arm(Tick, Period))
			Dashboard_LetTimersRun(60)
			AssertEqual(1, Ticks, Arm.Name . " runs once whatever the sign")
		}
}
Test("Dashboard painting: every delay ends once (paint-timers)", Dashboard_Run.Bind(_DWF_Push))
