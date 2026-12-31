; tests/unit/metrics/engine/journal_edges/test_job_answers.ahk

; ==============================================================================
; MODULE: Worker Answer Edge Tests
; DESCRIPTION:
; What a dashboard's worker may still change when it ends: a history deleted
; meanwhile, on this computer or on another, and a job another one replaced. The
; page hears one answer with its true reason, and no trouble is logged for nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_JAN_Range(Home) => KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", []), 0, Home.Listen)
_JAN_Studio(Home) => KLPF_RequestStudio(Home.Root, Home.Listen)
_JAN_Build(Home) => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen)

; Asks for a read and writes what its worker would have staged.
_JAN_Staged(Home, Ask, Key) {
	AssertEqual(1, Ask.Call(Home))
	Job := KLPFWorker.jobs[Key]
	FileAppend("read", Job["stage"], "UTF-8-RAW")
	return Job
}
_JAN_End(Home, Code, Output := "") => Home.Spawns[Home.Spawns.Length].Done.Call(Code, Output, "")





; ======================================
; ======================================
; ======= 1/ A history that goes =======
; ======================================
; ======================================

_JAN_Deleted(Home) {
	Generation := KLMaintenance.purge_generation, Snapshot := KLPF_PrefetchPath("apps", Home.Root)
	try {
		KLMaintenance.purge_generation := 6
		for Key, Ask in Map("range:typing", _JAN_Range, "studio:typing", _JAN_Studio) {
			_JAN_Staged(Home, Ask, Key), _JAN_End(Home, 0)
			AssertEqual("ok:read", PrefetchHome_Heard(Home), Key . ": what was deleted before the question is no reason")
		}
		_JAN_Staged(Home, _JAN_Build, "apps"), KLMaintenance.purge_generation += 1
		_JAN_End(Home, KLPFWorker.INCOMPLETE_EXIT_CODE)
		AssertEqual("canceled: the history was deleted during the build", PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason(), "a part of what was deleted is not shown either")
		_JAN_Staged(Home, _JAN_Build, "apps"), KLMaintenance.purge_generation += 1
		_JAN_End(Home, 1)
		AssertEqual("failed:", PrefetchHome_Heard(Home), "a failure stays one")
		KLPFWorker.publish_fn := (From, To) => (KLMaintenance.purge_generation += 1, KLPF_MoveAtomic(From, To))
		_JAN_Staged(Home, _JAN_Build, "apps"), _JAN_End(Home, 0)
		AssertEqual("canceled: the history was deleted during the publication 0", PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason() . " " . FSExists(Snapshot))
	} finally {
		FSDelete(Snapshot)
		KLMaintenance.purge_generation := Generation
	}
}
Test("Worker answers: a deletion is told when it came, and only then (job-answer-deleted)", PrefetchHome_Run.Bind(_JAN_Deleted))

; Every worker that ends has the purges of the other devices looked for. The list of
; those it read is held here, which the log tells.
_JAN_Looked(Home) {
	List := KLPF_PurgeListPath(Home.Root, "read"), Unread := "The purges of the other devices could not be looked for"
	FileAppend("", List)
	Guard := FSOpenExclusiveGuard(List)
	try {
		_JAN_Staged(Home, _JAN_Range, "range:typing"), _JAN_End(Home, 0)
		AssertContains(PrefetchHome_Logged(Home), Unread, "after a range")
		AssertEqual("ok:read", PrefetchHome_Heard(Home))
		for Code, Clean in Map(0, 1, 1, 0) {
			Job := _JAN_Staged(Home, _JAN_Studio, "studio:typing"), Number := Job["generation"]
			Home.Watches[Home.Watches.Length][1].Call()
			AssertEqual("ok:read 1 1", PrefetchHome_Heard(Home) . " " . KLPFWorker.settling.Has(Number) . " " . KLPFWorker.settling_stores.Has(Number), "the read does not wait for the save")
			PrefetchHome_Logged(Home)
			Answer := KLPF_OnWorkerDone("studio:typing", Number, Code, "", "")
			AssertTrue(Answer is Integer && Answer = Clean, "whether the save ended well")
			AssertContains(PrefetchHome_Logged(Home), Unread, "after the save")
			AssertFalse(KLPFWorker.settling_stores.Has(Number), "its store is not kept")
		}
		; What is found there may cancel the job that just ended
		_JAN_Staged(Home, _JAN_Build, "apps")
		Lines := []
		LoggerSetTestSink((Line) => (Lines.Push(Line), InStr(Line, Unread) ? KLPF_CancelBuild("apps") : 0))
		try _JAN_End(Home, 1, "boom")
		finally LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		AssertEqual("canceled: 1", PrefetchHome_Heard(Home) . " " . Lines.Length, "a canceled read did not fail")
	} finally {
		FSCloseExclusiveGuard(Guard)
		FSDelete(List)
	}
}
Test("Worker answers: each end looks for the other devices' deletions (job-answer-looked)", PrefetchHome_Run.Bind(_JAN_Looked))





; =================================
; =================================
; ======= 2/ A job replaced =======
; =================================
; =================================

_JAN_Replaced(Home) {
	Asked := 0
	KLPFWorker.range_delete_fn := (*) => (KLPF_CancelBuild("range:typing"), true)
	KLPFWorker.range_encode_fn := (*) => (Asked += 1, "[]")
	AssertEqual("0 canceled: 0", _JAN_Range(Home) . " " . PrefetchHome_Heard(Home) . " " . Asked, "a canceled request goes no further")
	KLPFWorker.range_delete_fn := 0, KLPFWorker.range_encode_fn := 0
	; The page asks again as soon as it hears of the end
	Next := Map("generation", 99, "stage", "", "handle", 0, "kind", "next", "on_terminal", 0)
	Home.Listen := (*) => KLPFWorker.jobs["typing"] := Next
	_JAN_Build(Home)
	AssertEqual("0 typing:next:-:99", KLPF_CancelAll() . " " . PrefetchHome_Jobs(), "a job that began meanwhile still runs")
}
Test("Worker answers: a stop sees the job that comes after (job-answer-replaced)", PrefetchHome_Run.Bind(_JAN_Replaced))

_JAN_Described(Home) {
	KLPFWorker.settling[4] := {}
	AssertEqual("0 WARNING A metrics worker failed after its read was delivered; the reader image was not saved (exit=1): no output captured", KLPF_SettleStudioWorker(4, 1) . " " . PrefetchHome_Logged(Home))
	AssertEqual("1 WARNING Metrics history read 'k' was incomplete; the dashboard shows the partial counts, not cached: ", KLPF_NoteReadCompleteness("k", false) . " " . PrefetchHome_Logged(Home))
	Failure := Error("private")
	Failure.File := "C:\private\here.ahk", Failure.Line := 1
	AssertEqual("keystats-prefetch-worker: p failed (Error at here.ahk:1).`n", KLPF_WorkerFailureDiagnostic("p", Failure), "a script begins with its first line")
	AssertEqual("keystats-prefetch-worker: p failed (Object).`n", KLPF_WorkerFailureDiagnostic("p", {File: "C:\private\here.ahk", Line: 1}), "only an error says where it is")
}
Test("Worker answers: an end is described with what is known (job-answer-described)", PrefetchHome_Run.Bind(_JAN_Described))
