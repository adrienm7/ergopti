; tests/fixtures/metrics/journal/worker_edges_body.ahk

; ==============================================================================
; MODULE: Metrics Worker Edge Child
; DESCRIPTION:
; The order in which the detached worker asks its reader, what it removes when it
; is done, and what the requests hold before the first one. Writes one line per
; case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include worker_doubles.ahk

Reset() {
	global Worker_Printed := ""
	KLRRebuild.observer := 0, KLRRebuild.index_observer := 0, KLRCache.schema_refusal := ""
}

; Runs the worker for one read and answers its exit code and what it printed.
Run_Worker(Which, Mode, Extra*) {
	global Worker_Running, Worker_Printed
	Report := A_Args[1], Worker_Printed := ""
	A_Args.Length := 0, A_Args.Push("--keystats-prefetch-worker", Which, "C:\m\", Mode, Worker_Files . "stage", "C:\config\", "1", "2", "3", "4", "5", "6", Extra*)
	Worker_Running := true
	try {
		KLPF_WorkerMain()
		return "returned"
	} catch Worker_End as End
		return End.Code . " " . Worker_Printed
	finally {
		Worker_Running := false
		A_Args.Length := 0, A_Args.Push(Report)
	}
}

Case_FirstState() {
	Text := ""
	for Name in ["generation", "stage_watch_fn", "last_build_refusal", "last_cancel_reason", "last_projection_refusal", "spawn_fn", "publish_fn", "range_delete_fn", "range_encode_fn", "cleanup_schedule_fn"]
		Text .= "<" . KLPFWorker.%Name% . ">"
	Same("<0><0><><><><0><0><0><0><0>", Text)
	Same("0 0 0", KLPFWorker.jobs.Count . " " . KLPFWorker.settling.Count . " " . KLPFWorker.incomplete_reads.Count)
	Same("0 0 1000", _KLPF_CLEANUP_TIMER . " " . _KLPF_CLEANUP_DEBTS.Count . " " . KLPF_CLEANUP_RETRY_MS)
	Same("65536 3 4", KLPFWorker.MAX_SEED_HEADER_CHARS . " " . KLPFWorker.FULL_REQUIRED_EXIT_CODE . " " . KLPFWorker.INCOMPLETE_EXIT_CODE)
	Same("1000 1048576 10000 4", KLPFRebuildPublisher.MIN_PROGRESS_INTERVAL_MS . " " . KLPFRebuildPublisher.MIN_ETA_BYTES . " " . KLPFRebuildPublisher.MIN_PARTIAL_INTERVAL_MS . " " . KLPFRebuildPublisher.PARTIAL_COST_FACTOR)
	Same(1, KLPF_WorkerDiagnostic() == "no output captured" ? 1 : 0)
}

; The stage of the last read, a real file, goes.
Drop_File(Name) => DllCall("DeleteFileW", "Str", Worker_Files . Name)

; A question refused during the read is counted, so the read is opened first.
Case_RangeOrder() {
	Same("0 ", Run_Worker("typing", "range", "from", "to", "[]"))
	Same("memory, build, begin, range, end, write stage~, check, save", Calls(), "its memory is given up before anything is read")
	Drop_File("stage")
}

; The bar of a rebuild is removed once the whole read is written, not before.
Case_Retired() {
	Child.answers["build"] := (*) => (KLRRebuild.observer.progress_written := true, 7)
	Same("0 ", Run_Worker("apps", "full"))
	Same("memory, build, begin, end, write stage~, check, save, remove rebuild.json", Calls())
	Same("logs\prefetch_debug.log", Child.answers["notes"])
	Drop_File("stage")
	Child.answers["write"] := 0
	Run_Worker("apps", "full")
	Same(0, InStr(Calls(), "remove"), "the bar stays with an unfinished read")
}

; What was read back is not what was written: the last file stays.
Case_Unproven() {
	Child.answers["check"] := 0
	Same(0, KLPF_WriteAtomic(Worker_Files . "blob", "x"))
	Same("write blob~, check, delete blob~", Calls())
	Same("", FileExist(Worker_Files . "blob"))
	loop files Worker_Files . "blob*"
		DllCall("DeleteFileW", "Str", A_LoopFileFullPath)
}

Case_Receipt() {
	Request := A_Args[1] . ".request", Seen := ""
	File := FileOpen(Request, "w", "UTF-8-RAW")
	File.Write(StrReplace(Format("{:" . KLPFWorker.MAX_SEED_HEADER_CHARS - 1 . "}", ""), " ", "x") . "é"), File.Close()
	Child.answers["build"] := 0
	try Said := Run_Worker("apps", "full", Request)
	finally DllCall("DeleteFileW", "Str", Request)
	Same("logs\prefetch_debug.log", Child.answers["notes"])
	Same("1 keystats-prefetch-worker: projection failed (the metrics database could not be built).`n", Said, "a letter with an accent is one letter")
}

Child_RunCases(Reset, Case_FirstState, Case_RangeOrder, Case_Retired, Case_Unproven, Case_Receipt)
