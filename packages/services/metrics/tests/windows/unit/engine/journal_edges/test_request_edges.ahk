; tests/unit/metrics/engine/journal_edges/test_request_edges.ahk

; ==============================================================================
; MODULE: Dashboard Request Edge Tests
; DESCRIPTION:
; What may happen between two steps of a dashboard's request: a canceled job, a
; window that changes, a file already there. Whatever comes in between, the page
; hears one answer and no private file is left.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/open_interval.ahk

_PXR_Said(Home) => PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason()

; Asks for a dashboard and writes what its worker would have staged.
_PXR_Staged(Home, Which := "apps", Mode := "full") {
	AssertEqual(1, KLPF_RequestBuild(Which, Home.Root, Mode, 0, Home.Listen))
	Job := KLPFWorker.jobs[Which]
	FileAppend("new", Job["stage"], "UTF-8-RAW")
	return Job
}





; ===================================
; ===================================
; ======= 1/ While it is made =======
; ===================================
; ===================================

; A history receipt that does something as it is written down: it cancels the job.
class _PXR_Receipt extends Map {
	static Act := 0
	__Enum(Count) {
		if _PXR_Receipt.Act
			(_PXR_Receipt.Act)()
		else
			KLPF_CancelBuild("typing")
		return super.__Enum(Count)
	}
}

_PXR_Seeded(Home) {
	Ask(Seed) => KLPF_RequestBuild("typing", Home.Root, "live", 0, Home.Listen, , Seed) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home)
	Next() => KLPF_PrefetchPath("typing", Home.Root) . ".stage." . KLPFWorker.process_id . "." . KLPFWorker.owner_id . "." . KLPFWorker.generation + 1
	Text := StrReplace(Format("{:" . KLPFWorker.MAX_SEED_HEADER_CHARS - 10 . "}", ""), " ", "x")
	AssertEqual("1  ", Ask(Map("day", Text)), "the longest receipt")
	AssertEqual("0 the history request could not be prepared canceled:|failed:", Ask(Map("day", Text . "x")))
	Request := Next() . ".request"
	AssertEqual("0 the reservation changed while the history request was written canceled:", Ask(_PXR_Receipt("day", "d")))
	AssertFalse(FSExists(Request), "a receipt nobody waits for goes")
	AssertEqual(1, Home.Spawns.Length)
	PrefetchHome_Logged(Home)
	Request := Next() . ".request"
	DirCreate(Request)
	try AssertEqual("0 the history request could not be prepared failed:", Ask(Map("day", "d")))
	finally DirDelete(Request)
	AssertContains(PrefetchHome_Logged(Home), "Could not prepare metrics history request: Metrics history request could not be written.")
	Stage := Next()
	FileAppend("old", Stage)
	Before := A_Now
	AssertEqual("1  ", Ask(Map("day", "d")))
	AssertFalse(FSExists(Stage), "an old file is no answer")
	Asked := KLPFWorker.jobs["typing"]["started_at"]
	AssertTrue(StrCompare(Asked, Before) >= 0 && StrCompare(Asked, A_Now) <= 0, "the job knows when it began")
}
Test("Request edges: a receipt at its limits, or canceled as it is written (request-edge-seeded)", PrefetchHome_Run.Bind(_PXR_Seeded))

_PXR_Foreground(Home) {
	Ask() => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home)
	AssertEqual("1  ", Ask())
	Args := Home.Spawns[1].Args
	AssertEqual("", Args[Args.Length - 1], "no receipt comes before the window")
	Wire := JsonParse(Args[Args.Length])
	AssertEqual("a.exe " . KLHook.app_entered_at, Wire["app"] . " " . Wire["origin"], "the worker counts the window in front")
	KLPF_CancelAll(), PrefetchHome_Heard(Home), PrefetchHome_Logged(Home)
	KLHook.context_observations := 0
	Said := Ask()
	AssertTrue(RegExMatch(Said, "^0 foreground capture threw: (.+) \((.+):(\d+)\) failed:$", &Match), Said)
	AssertEqual("ERROR Could not capture the foreground projection for 'apps': " . Match[1] . " (" . Match[2] . ":" . Match[3] . ")", PrefetchHome_Logged(Home))
	OpenInterval_Settle(Home)
	KLHook.DefineProp("last_tick", {Get: (*) => (KLPF_CancelBuild("apps"), A_TickCount)})
	AssertEqual("0 the reservation changed during the foreground capture canceled:", Ask())
	AssertEqual(1, Home.Spawns.Length, "a canceled request starts nothing")
}
Test("Request edges: the window in front goes with the request (request-edge-foreground)", OpenInterval_Run.Bind(_PXR_Foreground))

; Another job takes the place of the one being made, or changes what it holds.
_PXR_Taken(Home) {
	Next := Map("generation", 99, "kind", "next", "on_terminal", 0)
	Take() => KLPFWorker.jobs["typing"] := Next
	Ask() {
		KLPFWorker.jobs := Map(), PrefetchHome_Heard(Home)
		return KLPF_RequestBuild("typing", Home.Root, "live", 0, Home.Listen, , _PXR_Receipt("day", "d")) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs()
	}
	try {
		_PXR_Receipt.Act := Take
		AssertEqual("0 the reservation changed while the history request was written  typing:next:-:99", Ask(), "the next job is left alone")
		_PXR_Receipt.Act := () => KLPFWorker.jobs["typing"]["foreground"].Wire := _PXR_Unreadable("app", 1)
		AssertEqual("0 the foreground receipt could not be encoded failed: ", Ask())
	} finally _PXR_Receipt.Act := 0
	KLHook.DefineProp("last_tick", {Get: (*) => (Take(), A_TickCount)})
	AssertEqual("0 the reservation changed during the foreground capture  typing:next:-:99", Ask())
	AssertEqual(0, Home.Spawns.Length)
}
class _PXR_Unreadable extends Map {
	__Enum(*) {
		throw Error("no")
	}
}
Test("Request edges: a job that takes its place is left alone (request-edge-taken)", OpenInterval_Run.Bind(_PXR_Taken))

_PXR_Doubt(Home) {
	Changes := [[Keystats, "initialized", false], [KLHook, "capture_stopping", true], [KLHook, "app_entered_at", A_TickCount + 100000], [MetricsFilters, "disabled_apps", Map("a.exe", true)], [MetricsFocusCache, "state", {valid: true, process_name: "a.exe", title: "Letter"}],
		[Keystats, "data_sql_path", Home.Root . "none.sql"]]
	for Entry in Changes {
		OpenInterval_Settle(Home)
		Entry[1].%Entry[2]% := Entry[3]
		Answer := KLPF_CaptureForegroundProjection(Home.Root)
		AssertTrue(Answer is Integer && Answer = 0, Entry[2] . " " . A_Index)
	}
	OpenInterval_Settle(Home)
	Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire()
	try Answer := KLPF_CaptureForegroundProjection(Home.Root)
	finally Owner.Release(Token)
	AssertTrue(Answer is Integer && Answer = 0, "a row is being written")
}
Test("Request edges: a window in doubt is no window at all (request-edge-doubt)", OpenInterval_Run.Bind(_PXR_Doubt))





; ===============================
; ===============================
; ======= 2/ When it ends =======
; ===============================
; ===============================

_PXR_WindowChanged(Home) {
	End(Code) {
		Job := _PXR_Staged(Home), KLPFWorker.last_cancel_reason := "none"
		KLHook.prev_title := "Other"
		Home.Spawns[Home.Spawns.Length].Done.Call(Code, "", "")
		KLHook.prev_title := "Letter"
		return _PXR_Said(Home) . " " . FSExists(Job["stage"])
	}
	Changed := "the foreground window, its title or the ledger changed during the build 0"
	AssertEqual("canceled: " . Changed, End(0))
	AssertEqual("canceled: " . Changed, End(KLPFWorker.INCOMPLETE_EXIT_CODE))
	AssertEqual("failed: none 0", End(1), "a failure stays one")
	Job := _PXR_Staged(Home), Job["cancel_requested"] := true, KLHook.prev_title := "Other"
	KLPF_CompleteJob("apps", Job["generation"], "ok", Job["stage"])
	AssertEqual("canceled: " . Changed, _PXR_Said(Home) . " " . FSExists(Job["stage"]), "the first reason is told")
	KLHook.prev_title := "Letter", Job := _PXR_Staged(Home)
	Home.Spawns[Home.Spawns.Length].Done.Call(0, "", "")
	AssertEqual("ok:", PrefetchHome_Heard(Home))
}
Test("Request edges: a window that changed meanwhile cancels the read (request-edge-window)", OpenInterval_Run.Bind(_PXR_WindowChanged))

_PXR_Ends(Home) {
	Job := _PXR_Staged(Home), KLPFWorker.last_cancel_reason := "none"
	Home.Spawns[1].Done.Call(0, "", "")
	AssertEqual("ok: none", _PXR_Said(Home), "an answer has no reason to have none")
	Job := _PXR_Staged(Home), Number := Job["generation"]
	AssertEqual("1 failed: none", KLPF_CompleteJob("apps", Number, "incomplete") . " " . _PXR_Said(Home), "a part without its file is no part")
	Job := _PXR_Staged(Home)
	AssertEqual("1 canceled: the driver was paused", KLPF_CompleteJob("apps", Job["generation"], "canceled") . " " . _PXR_Said(Home))
	Job := _PXR_Staged(Home), KLPFWorker.last_cancel_reason := "none"
	Suspend(true)
	try KLPF_CompleteJob("apps", Job["generation"], "ok", Job["stage"])
	finally Suspend(false)
	AssertEqual("canceled: the driver was paused", _PXR_Said(Home))
	Job := _PXR_Staged(Home), PrefetchHome_Logged(Home)
	KLPF_OnWorkerDone("apps", Job["generation"] - 1, 1, "late", "")
	AssertEqual(" ", PrefetchHome_Heard(Home) . " " . PrefetchHome_Logged(Home), "nobody is told of an older worker")
}
Test("Request edges: every end has its own reason (request-edge-ends)", PrefetchHome_Run.Bind(_PXR_Ends))

; The listener of an answer changes who comes next.
_PXR_Followed(Home) {
	Next := Map("generation", 99, "kind", "next")
	Begin(Change) {
		Home.Listen := (*) => Change()
		return _PXR_Staged(Home)
	}
	Replace() => KLPFWorker.jobs["apps"] := Next
	Leave() => KLPFWorker.jobs.Delete("apps")
	for Change in [Replace, Leave] {
		Left := A_Index = 1 ? "apps:next:-:99" : ""
		Begin(Change)
		AssertEqual("1 " . Left, KLPF_CancelBuild("apps") . " " . PrefetchHome_Jobs(), "canceled " . A_Index)
		KLPFWorker.jobs := Map()
		Job := Begin(Change)
		AssertEqual("1 " . Left, KLPF_CompleteJob("apps", Job["generation"], "ok", Job["stage"]) . " " . PrefetchHome_Jobs(), "ended " . A_Index)
		KLPFWorker.jobs := Map()
	}
}
Test("Request edges: the next job is not ended with the last (request-edge-followed)", PrefetchHome_Run.Bind(_PXR_Followed))

_PXR_Stops(Home) {
	KLPFWorker.jobs["apps"] := Map("generation", 5, "stage", "", "handle", {}, "on_terminal", Home.Listen)
	AssertEqual("1 canceled:", KLPF_CancelBuild("apps") . " " . PrefetchHome_Heard(Home), "what cannot be stopped is not waited for")
	KLPFWorker.settling[8] := {terminate: (*) => true}, KLPFWorker.settling[9] := {}
	AssertEqual("0 0 1", KLPF_CancelAll() . " " . KLPFWorker.settling.Has(8) . " " . KLPFWorker.settling.Has(9), "each worker answers for itself")
	KLPFWorker.settling := Map(4, {})
	AssertEqual("1 0", KLPF_SettleStudioWorker(4, 0) . " " . KLPFWorker.settling.Count)
	for Kind, Ask in Map("range", () => KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", []), 0, Home.Listen), "studio", () => KLPF_RequestStudio(Home.Root, Home.Listen)) {
		KLPFWorker.last_cancel_reason := "none"
		Suspend(true)
		try AssertEqual("0 canceled: the driver was paused", Ask() . " " . _PXR_Said(Home), Kind)
		finally Suspend(false)
	}
	; An error without its place is described without one
	for Field in ["File", "Line"] {
		Failure := Error("private")
		Failure.DeleteProp(Field)
		AssertEqual("keystats-prefetch-worker: p failed (Error).`n", KLPF_WorkerFailureDiagnostic("p", Failure))
	}
}
Test("Request edges: a stop is counted for each worker (request-edge-stops)", PrefetchHome_Run.Bind(_PXR_Stops))
