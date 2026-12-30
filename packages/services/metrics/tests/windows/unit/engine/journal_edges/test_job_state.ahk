; tests/unit/metrics/engine/journal_edges/test_job_state.ahk

; ==============================================================================
; MODULE: Worker Job State Tests
; DESCRIPTION:
; What a job holds while its worker runs, and what a stop answers when one worker
; ends because of another: a refusal is told even if everything is over by then.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/open_interval.ahk

_JST_Asks(Home) => Map("apps", () => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen),
	"range:typing", () => KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", []), 0, Home.Listen),
	"studio:typing", () => KLPF_RequestStudio(Home.Root, Home.Listen))





; ================================
; ================================
; ======= 1/ What it holds =======
; ================================
; ================================

_JST_Fields(Home) {
	Spawn := KLPFWorker.spawn_fn, Seen := "", Asked := ""
	KLPFWorker.spawn_fn := (Args*) => (Seen .= KLPFWorker.jobs[Asked]["handle"] . " ", Spawn(Args*))
	for Key, Ask in _JST_Asks(Home) {
		Asked := Key
		AssertEqual(1, Ask(), Key)
	}
	Asked := "apps"
	AssertEqual("0 0 0 ", Seen, "no worker is named before it exists")
	AssertContains(KLPFWorker.jobs["studio:typing"]["label"], " Studio", "a log line names what was read")
	Home.Kill := false
	AssertEqual(0, KLPF_CancelBuild("apps"))
	AssertEqual(1, KLPFWorker.jobs["apps"]["cancel_requested"], "a worker that does not stop was still asked to")
	KLPF_NoteReadCompleteness("k", false)
	AssertEqual(1, KLPFWorker.incomplete_reads["k"])
	; The window in front is not known until it was looked at
	KLPFWorker.jobs := Map(), Front := ""
	KLHook.DefineProp("last_tick", {Get: (*) => (Front := KLPFWorker.jobs["apps"]["foreground"], A_TickCount)})
	AssertEqual("1 0", _JST_Asks(Home)["apps"]() . " " . Front)
}
Test("Job state: a job says what it has so far (job-state-fields)", OpenInterval_Run.Bind(_JST_Fields))

; A job that says less than the requests write is read as the oldest one would be.
_JST_Bare(Home) {
	Generation := KLMaintenance.purge_generation
	KLMaintenance.purge_generation := 0
	try AssertEqual(0, _KLPF_PurgedSince(Map()), "it began before any deletion")
	finally KLMaintenance.purge_generation := Generation
	KLPFWorker.settling[4] := {}
	AssertEqual(1, KLPF_OnWorkerDone("studio:typing", 4, 0, "", ""), "a save whose store nobody wrote down")
	Stage := Home.Root . "stage"
	FileAppend("read", Stage)
	KLPFWorker.jobs["typing"] := Map("generation", 5, "stage", Stage, "kind", "delta", "on_terminal", Home.Listen)
	KLPF_OnWorkerDone("typing", 5, KLPFWorker.FULL_REQUIRED_EXIT_CODE, "", "")
	AssertEqual("failed:", PrefetchHome_Heard(Home), "without a receipt a full read is not what is missing")
	Now := 5000, Publisher := KLPFRebuildPublisher(Home.Root, () => Now)
	Report := Map("final", false, "total_bytes", 10, "done_bytes", 4, "run_bytes", 2, "elapsed_ms", 4)
	AssertEqual("1 0", Publisher.PublishProgress(Report) . " " . Publisher.PublishProgress(Map()), "a report comes too soon whatever it says")
	AssertEqual("out mutated", KLPF_WorkerDiagnostic("out", "mutated"), "two outputs are two words")
	AssertEqual("mutated err", KLPF_WorkerDiagnostic("mutated", "err"), "whatever the first one says")
}
Test("Job state: what a job leaves out has its first value (job-state-bare)", PrefetchHome_Run.Bind(_JST_Bare))





; ================================
; ================================
; ======= 2/ What stops it =======
; ================================
; ================================

_JST_Refused(Home) {
	Tries := 0
	KLPFWorker.jobs["apps"] := Map("generation", 1, "stage", "", "handle", {terminate: (*) => ++Tries > 1}, "on_terminal", 0)
	KLPFWorker.jobs["typing"] := Map("generation", 2, "stage", "", "handle", 0, "on_terminal", (*) => KLPF_CancelBuild("apps"))
	AssertEqual("0 0 2", KLPF_CancelAll() . " " . KLPFWorker.jobs.Count . " " . Tries, "a refused stop is told, though a later one worked")
	KLPFWorker.settling[8] := {terminate: (*) => (KLPF_OnWorkerDone("studio:typing", 8, 0, "", ""), false)}
	AssertEqual("0 0", KLPF_CancelAll() . " " . KLPFWorker.settling.Count, "the same for a save that ended while it was stopped")
	AssertEqual(1, KLPF_CancelAll())
}
Test("Job state: a stop that was refused is told (job-state-refused)", PrefetchHome_Run.Bind(_JST_Refused))

_JST_Critical(Home) {
	KLPFWorker.cleanup_schedule_fn := (*) => (Critical("On"), false)
	Previous := Critical("Off")
	try AssertEqual("0 1", _KLPF_ArmCleanupRetry() . " " . (A_IsCritical ? 1 : 0), "what the scheduler left is put back")
	finally Critical(Previous)
}
Test("Job state: a refused try changes no protection (job-state-critical)", PrefetchHome_Run.Bind(_JST_Critical))





; ================================
; ================================
; ======= 3/ What it reads =======
; ================================
; ================================

_JST_Unknown(Home) {
	Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db)
		ReaderStore_Put(Db, "ngram_chars", "device_id", "pc", "date", "2026-01-01", "app", "Unknown", "token", "x", "c", 1, "td", 2, "cd", 1, "e", 0, "esrc_json", "{}")
		Read := JsonParse(KLPF_BuildTyping(Db, "full", true, "2026-01-02", true)["__klpf_prefetch_json"])
		AssertEqual("1", Read["historical"]["c"].Count, "without a counted day the read has no first one")
		AssertEqual("__KLPF_TODAY_PLACEHOLDER__", KLPF_BuildTyping(Db, "live")["_prefetch_data"]["today"], "the place of today's table is marked")
	} finally SQLite_Close(Db)
}
Test("Job state: a read without a counted day has no first day (job-state-unknown)", PrefetchHome_Run.Bind(_JST_Unknown))

_JST_Unsaved(Home) {
	Day := FormatTime(, "yyyy-MM-dd"), Dll := SQLiteConst.DLL
	ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch(Day, ReaderLedger_Typing(1, Day, "a.exe", "ab")))
	KLRCache.disposable := true, KLRCache.defer_saves := true
	AssertTrue(KLR_BuildDatabase(Home.Root) != 0)
	AssertTrue(KLRCache.deferred_save is Map, "a save waits for the end of the read")
	try {
		SQLiteConst.DLL := Home.Root . "none.dll"
		AssertEqual(0, KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Root . "read.json", Home.Log))
	} finally SQLiteConst.DLL := Dll
	AssertEqual("0 0", FSExists(KLR_CachePath(Home.Root)) . " " . IsObject(KLRCache.deferred_save), "a read that failed saves nothing")
}
Test("Job state: a failed read drops the save that waited (job-state-unsaved)", PrefetchHome_Run.Bind(_JST_Unsaved))

; A folder that leads elsewhere, as Windows makes one, or as Wine shows a Unix one.
_JST_Linked(Home) {
	Name := "ergopti_metrics_range_typing.stage.4294967295.01234567-0123-0123-0123-0123456789AB.1.json.mount"
	Inside := Home.Root . "in", Outside := Home.Root . "outside", Link := Inside . "\" . Name
	DirCreate(Inside), DirCreate(Outside), FileAppend("mine", Outside . "\range.json")
	RunWait('"' . A_ComSpec . '" /D /C mklink /J "' . Link . '" "' . Outside . '"', , "Hide")
	if !InStr(FileExist(Link), "L") && FileExist("Z:\bin\ln") {
		if FileExist(Link)
			DirDelete(Link)
		_JST_Unix('"Z:\bin\ln" -s ../outside ' . Name, Inside, () => FileExist(Link))
	}
	if !InStr(FileExist(Link), "L")
		TestNotExecuted("This host makes no folder that leads elsewhere.")
	try {
		AssertEqual(1, KLPF_ReapOrphanRangeMounts(Inside))
		AssertEqual("mine", FileRead(Outside . "\range.json"), "a file elsewhere stays")
	} finally {
		try DirDelete(Link)
		catch Error
			_JST_Unix('"Z:\bin\rm" ' . Name, Inside, () => !FileExist(Link)) ; Wine does not remove a Unix one
	}
	AssertEqual("", FileExist(Link))
}
; Runs a program of the system below Wine, which Wine does not wait for, until it is Done.
_JST_Unix(Command, Folder, Done) {
	Run(Command, Folder, "Hide")
	Start := A_TickCount
	while !Done() && A_TickCount - Start < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(1)
}
Test("Job state: a folder that leads elsewhere is not followed (job-state-linked)", PrefetchHome_Run.Bind(_JST_Linked))
