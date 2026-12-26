; tests/unit/metrics/engine/view/test_background_warmup.ahk

; ==============================================================================
; MODULE: Background Read Tests
; DESCRIPTION:
; The reads made before any dashboard is opened: when they start, what holds them
; back, and what a dashboard opened meanwhile makes of them.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_DWW_Left(Home) => PrefetchHome_Jobs() . "/" . Dashboard_Timers(Home)
_DWW_Budget(Entry) => (Entry.Has("full_build_retry_owner") ? Entry["full_build_retry_owner"]["revision"] . ":" . Entry["full_build_retry_owner"]["attempt"] : "none") . (Entry.Get("full_build_retry_exhausted", false) ? "!" : "")





; ============================
; ============================
; ======= 1/ The chain =======
; ============================
; ============================

_DWW_Schedule(Home) {
	for Folder in ["", 5]
		AssertEqual("ValueError: Metrics warm-up requires a metrics directory.", ReaderLedger_Refusal(KLWV_WarmSchedule.Bind(Folder, 5)))
	for Delay in [0, -1, "5", 1.5]
		AssertEqual("ValueError: Metrics warm-up delay must be a positive integer.", ReaderLedger_Refusal(KLWV_WarmSchedule.Bind(Home.Root, Delay)))
	AssertEqual("0 /", KLWV_WarmOnIngestCommitted() . " " . _DWW_Left(Home), "nobody named a store")
	AssertEqual("1 /warm -5 " . Home.Root, KLWV_WarmSchedule(Home.Root, 5) . " " . _DWW_Left(Home) . " " . KLWV.warm_metrics_dir)
	First := Home.Last
	AssertEqual("1 /warm -60000 1", KLWV_WarmOnIngestCommitted() . " " . _DWW_Left(Home) . " " . (Home.Last == First), "one timer, wound up again")
	AssertEqual("1 1", KLWV_WarmSchedule(Home.Root, 1) . " " . First.Call())
}
Test("Background read: new rows put it off (warmup-schedule)", Dashboard_Run.Bind(_DWW_Schedule))

_DWW_Held(Home) {
	global _ReloadTerminalHandoff
	Run(Args*) => KLWV_WarmRun(Args*) . " " . _DWW_Left(Home)
	AssertEqual("0 /", Run())
	KLWV.warm_metrics_dir := Home.Root
	AssertEqual("0 /", Dashboard_Paused(Run))
	Saved := _ReloadTerminalHandoff
	try {
		_ReloadTerminalHandoff := Map("state", "waiting")
		AssertEqual("0 / 0", Run() . " " . KLWV_WarmLaunchCurrent(Home.Root))
	} finally _ReloadTerminalHandoff := Saved
	AssertEqual("0 /", Run(1, Home.Root . "other"))
	Home.Memory := KLWV.WARM_MAX_MEMORY_LOAD_PCT, Dashboard_Logged(Home)
	AssertEqual("0 /warm -60000 INFO Metrics sidecar warm-up deferred: system memory is " . Home.Memory . "% in use (limit " . Home.Memory . "%); it retries in 60000 ms.", Run() . " " . Dashboard_Logged(Home))
	AssertEqual("1 apps:prefetch:full:1/", Run(2), "a chain under way goes on")
	KLPFWorker.jobs := Map(), Home.Memory -= 1
	AssertEqual("1 typing:prefetch:full:2/ 0", Run() . " " . KLPFWorker.jobs["typing"]["epoch"])
	AssertEqual("0", KLWV_WarmRun(3))
	AssertEqual("1 0 1 0", KLWV_WarmSameStore(Home.Root, RTrim(Home.Root, "\")) . " " . KLWV_WarmSameStore("relative", "relative") . " " . KLWV_WarmLaunchCurrent(Home.Root) . " " . KLWV_WarmLaunchCurrent("C:\x"))
	AssertEqual(0, Dashboard_Paused(() => KLWV_WarmLaunchCurrent(Home.Root)))
}
Test("Background read: a pause, a reload or a full memory holds it back (warmup-held)", Dashboard_Run.Bind(_DWW_Held))

_DWW_Chain(Home) {
	KLWV.warm_metrics_dir := Home.Root, Dashboard_Logged(Home)
	KLWV_WarmRun()
	Dashboard_Finish(Home, 0, Dashboard_Snapshot(Home))
	AssertEqual("/warm -1 INFO Metrics sidecar warm-up started for 'typing'.|INFO Metrics sidecar warm-up published 'typing'.", _DWW_Left(Home) . " " . Dashboard_Logged(Home))
	AssertEqual("1 apps:prefetch:full:2/ 1", Home.Last.Call() . " " . _DWW_Left(Home) . " " . FSExists(KLPF_PrefetchPath("typing", Home.Root)))
	Dashboard_Logged(Home)
	Dashboard_Finish(Home, 1)
	AssertEqual("/", _DWW_Left(Home), "the last one")
	AssertContains(Dashboard_Logged(Home), "WARNING Metrics sidecar warm-up for 'apps' ended: failed.")
	KLWV_WarmRun(2), KLPF_CancelBuild("apps")
	AssertContains(Dashboard_Logged(Home), "INFO Metrics sidecar warm-up for 'apps' stood down: ")
	Dashboard_Window(Home, "typing"), Dashboard_Logged(Home)
	AssertEqual("1 apps:prefetch:full:4/", KLWV_WarmRun() . " " . _DWW_Left(Home), "an open page reads for itself")
	Dashboard_Window(Home, "apps")
	AssertEqual("0 apps:prefetch:full:4/", KLWV_WarmRun() . " " . _DWW_Left(Home))
	KLWV.windows := Map(), KLWV.warm_metrics_dir := "C:\other\"
	AssertEqual("1 apps:prefetch:full:4/", KLWV_OnWarmTerminal("typing", 1, Home.Root, "ok") . " " . _DWW_Left(Home), "another store is wanted now")
}
Test("Background read: the two pages one after the other (warmup-chain)", Dashboard_Run.Bind(_DWW_Chain))





; ==============================
; ==============================
; ======= 2/ A page came =======
; ==============================
; ==============================

_DWW_Opened(Home) {
	KLWV.warm_metrics_dir := Home.Root
	KLWV_WarmRun(2)
	Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2)
	Dashboard_Finish(Home)
	AssertEqual("/ 1 1 1", _DWW_Left(Home) . " " . Home.Posts.Length . " " . Entry["first_paint_done"] . " " . Entry["full_build_done"], "the page takes the read as its own")
	End(Status, Of := Home.Root) => (KLWV_OnWarmTerminal("apps", 2, Of, Status), _DWW_Left(Home) . " " . _DWW_Budget(Entry))
	Fresh() => (Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2), Home.Posts := [])
	Fresh()
	AssertEqual("/warm -1000 2:1", End("failed"))
	Fresh()
	AssertEqual("/warm -1000 2:0", End("canceled"))
	Fresh()
	AssertEqual("/warm -1000 2:0 0", End("ok", "C:\other\") . " " . Home.Posts.Length, "another store's read is not the page's")
	Fresh()
	KLWV.first_paint_push_fn := (*) => false
	AssertEqual("/warm -1000 2:1", End("ok"))
	KLWV.first_paint_push_fn := 0, Fresh(), Entry["pending_ingest_mode"] := "live"
	AssertEqual("/ingest_drain -1 none 1", End("ok") . " " . Entry["full_build_done"], "news that waited come next")
	Fresh()
	Stage := Home.Root . "stage"
	FileAppend("{}", Stage)
	KLWV_OnWarmTerminal("apps", 2, Home.Root, "incomplete", Stage)
	AssertEqual("/warm -1000 2:1 1 1 0", _DWW_Left(Home) . " " . _DWW_Budget(Entry) . " " . Home.Posts.Length . " " . Entry["first_paint_done"] . " " . Entry["full_build_done"])
	Fresh()
	for Status in ["ok", "incomplete"] {
		Dashboard_Paused(End.Bind(Status))
		AssertEqual((A_Index = 1 ? "2:0" : "2:1") . " 1 0", _DWW_Budget(Entry) . " " . Entry.Has("pending_full_build_retry") . " " . Home.Posts.Length)
		Fresh()
	}
	Entry["rebuild_shown"] := true
	End("failed")
	AssertEqual('{"type":"rebuild_progress","progress":{"state":"failed"}}', Dashboard_Posts(Home))
}
Test("Background read: a page opened meanwhile takes it (warmup-opened)", Dashboard_Run.Bind(_DWW_Opened))

_DWW_Queue(Home) {
	Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2)
	Queue(Reason := "failed", Attempt := 0, Revision := 2, Epoch := 3, Of := Entry, Store := Home.Root) => KLWV_QueueWarmWindow("apps", Of, Epoch, Store, Reason, Attempt, Revision) . " " . _DWW_Left(Home) . " " . _DWW_Budget(Entry)
	Reset() {
		for Name in ["full_build_retry_owner", "full_build_retry_exhausted", "pending_full_build_retry", "full_build_retry_revision", "full_build_done", "first_paint_done"]
			if Entry.Has(Name)
				Entry.Delete(Name)
	}
	AssertEqual("0 / none|0 / none|0 / none", Queue(, , , 2) . "|" . Queue(, , , , Entry.Clone()) . "|" . Queue(, , , , , "C:\x\"))
	AssertEqual("1 /warm -1000 2:1|0 / 2:1", Queue() . "|" . Queue(), "one waits already")
	Reset()
	AssertEqual("1 /warm -1000 2:2", Queue("failed", 1)), Reset()
	AssertEqual("0 / none! 2", Queue("failed", 2) . " " . Entry["full_build_retry_revision"], "tried often enough")
	AssertEqual("0 / none!", Queue()), Reset()
	AssertEqual("1 /warm -1000 2:0", Queue("failed", 2, 1), "newer rows, a new count"), Reset()
	Entry["full_build_done"] := true
	AssertEqual("0 / none", Queue()), Reset()
	AssertEqual("0 / none", Queue("committed"))
	Entry["full_build_retry_exhausted"] := true, Entry["full_build_retry_revision"] := 1
	AssertEqual("0 / none!", Queue("committed", 0, 1))
	Entry["first_paint_done"] := true
	AssertEqual("0 / none!", Queue("committed"))
	Entry["first_paint_done"] := false
	AssertEqual("1 /warm -1000 2:0", Queue("committed", 2)), Reset()
	KLPFWorker.jobs["apps"] := Map("generation", 1, "kind", "x")
	AssertEqual("0 apps:x:-:1/ none", Queue())
	KLPFWorker.jobs["apps"]["terminal_claimed"] := true
	AssertEqual("1 apps:x:-:1/warm -1000 2:1", Queue()), Reset()
	KLPFWorker.jobs := Map(), Home.Arm := false, Dashboard_Logged(Home)
	AssertEqual("0 /warm -1000 none!", Queue())
	AssertContains(Dashboard_Logged(Home), "ERROR Could not arm full metrics retry for 'apps': ")
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		Queue(), After := A_IsCritical, Critical(Previous)
		AssertEqual(Before, After)
	}
}
Test("Background read: a page's own retries are counted by its rows (warmup-queue)", Dashboard_Run.Bind(_DWW_Queue))

_DWW_Resume(Home) {
	Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2), Owner := 0
	Fresh() {
		Entry := Dashboard_Window(Home, "apps", 3, "ingest_revision", 2), KLPFWorker.jobs := Map()
		Owner := Map("revision", 2, "attempt", 1, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner, _DWW_Left(Home)
	}
	Go(Epoch := 3) => KLWV_ResumeWarmWindow("apps", Entry, Epoch, Owner) . " " . _DWW_Left(Home) . " " . _DWW_Budget(Entry)
	Fresh()
	AssertEqual("1 / none", Go(4), "another opening retires it")
	AssertEqual("0 / none", Go())
	Fresh()
	AssertEqual("1 apps:prefetch:full:1/ 2:1 2 1 0", Go() . " " . Entry["full_build_requested_revision"] . " " . Owner["generation"] . " " . Owner.Has("launching"))
	AssertEqual("1 apps:prefetch:full:1/ 2:1", Go(), "its own read is under way")
	Dashboard_Finish(Home, 1), Dashboard_Logged(Home)
	AssertEqual("/warm -1000 2:2", _DWW_Left(Home) . " " . _DWW_Budget(Entry))
	AssertEqual("1", SubStr(Home.Last.Call(), 1, 1))
	Dashboard_Finish(Home)
	AssertEqual("/ none 1", _DWW_Left(Home) . " " . _DWW_Budget(Entry) . " " . Entry["full_build_done"])
	Fresh(), Entry["full_build_done"] := true
	AssertEqual("1 / none", Go())
	Fresh(), Entry["ingest_revision"] := 5, Entry["full_build_retry_exhausted"] := true
	AssertEqual("1 apps:prefetch:full:3/ 5:0 5", Go() . " " . Entry["full_build_retry_revision"], "it takes the newer rows with it")
	Fresh()
	AssertEqual("1 / 2:1 1", Dashboard_Paused(() => Go()) . " " . Entry.Has("pending_full_build_retry"))
	Entry["ingest_revision"] := 6
	AssertEqual("0 / 6:0 0", Dashboard_Paused(() => Go()) . " " . Entry["pending_full_build_retry"]["attempt"])
	Fresh(), Home.Start := false
	AssertEqual("0 /warm -1000 2:2", Go(), "a worker that did not start counts as a failed read")
}
Test("Background read: a page's retry starts, waits or gives way (warmup-resume)", Dashboard_Run.Bind(_DWW_Resume))

_DWW_Slots(Home) {
	global _ReloadTerminalHandoff
	Path := KLPF_PrefetchPath("apps", Home.Root)
	Go(Job, Generation := 0) {
		Entry := Dashboard_Window(Home, "apps", 3), Owner := Map("revision", 0, "attempt", 1, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner
		if Generation
			Owner["generation"] := Generation
		KLPFWorker.jobs := Job ? Map("apps", Job) : Map()
		return KLWV_ResumeWarmWindow("apps", Entry, 3, Owner) . " " . Dashboard_Timers(Home) . " " . _DWW_Budget(Entry)
	}
	Job(Destination := Path, Epoch := 3, Extra*) => Map("generation", 4, "destination", Destination, "epoch", Epoch, Extra*)
	AssertEqual("1  0:1", Go(Job(), 4), "its own read")
	AssertEqual("1  none", Go(Job()), "the page asked for the same itself")
	AssertEqual("1  none", Go(Job(), 5))
	AssertEqual("1 warm -1000 0:1", Go(Job("other")), "another store's read keeps its turn")
	AssertEqual("1 warm -1000 0:1", Go(Job(, 2)))
	AssertEqual("1 warm -1000 0:1", Go(Job(, , "terminal_claimed", true)), "a read just ending")
	Saved := _ReloadTerminalHandoff
	try {
		_ReloadTerminalHandoff := Map("state", "waiting")
		AssertEqual("1 warm -1000 0:1", Go(0), "a reload that may still fail")
	} finally _ReloadTerminalHandoff := Saved
	Entry := Dashboard_Window(Home, "apps", 3), Owner := Map("revision", 0, "attempt", 1, "warm_store", Home.Root, "launching", true), Entry["full_build_retry_owner"] := Owner, KLPFWorker.jobs := Map()
	AssertEqual("1 ", KLWV_ResumeWarmWindow("apps", Entry, 3, Owner) . " " . PrefetchHome_Jobs(), "it is starting")
	AssertEqual("0 1 0", KLWV_RetireWarmWindow(Entry, Map()) . " " . KLWV_RetireWarmWindow(Entry, Owner) . " " . KLWV_RetireWarmWindow(Entry, Owner))
	Entry["full_build_retry_owner"] := Owner, Entry["pending_full_build_retry"] := Map("owner", Owner)
	AssertEqual("1 0", KLWV_RetireWarmWindow(Entry, Owner) . " " . Entry.Has("pending_full_build_retry"))
	Entry["full_build_retry_owner"] := Owner, Entry["pending_full_build_retry"] := Map("owner", Map())
	AssertEqual("1 1", KLWV_RetireWarmWindow(Entry, Owner) . " " . Entry.Has("pending_full_build_retry"))
	Entry["full_build_retry_owner"] := Owner
	AssertEqual("1 1 0 0 1", KLWV_WarmOwnsWindow("apps", Entry, 3, Home.Root) . " " . KLWV_WarmOwnsWindow("apps", Entry, 3, Home.Root, Owner) . " " . KLWV_WarmOwnsWindow("apps", Entry, 3, Home.Root, Map()) . " " . KLWV_WarmOwnsWindow("apps", Entry, 0, Home.Root) . " "
		. KLWV_OnWarmWindowTerminal("apps", Entry, 4, Home.Root, Owner, "ok"))
	AssertEqual("0 0", KLWV_DeliverWarmWindow("apps", Entry, 4, Home.Root, "ok", 0, 0) . " " . Home.Posts.Length)
}
Test("Background read: whose turn the one worker is (warmup-slots)", Dashboard_Run.Bind(_DWW_Slots))
