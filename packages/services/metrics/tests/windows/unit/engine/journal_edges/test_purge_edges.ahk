; tests/unit/metrics/engine/journal_edges/test_purge_edges.ahk

; ==============================================================================
; MODULE: Purge Against Running Reads Tests
; DESCRIPTION:
; A worker that read the history before it was deleted must not put it back: not by
; its answer, not by the file it publishes, not by what it writes while it dies.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_PGE_Build(Home, which) => KLPF_RequestBuild(which, Home.Root, "full", 0, Home.Listen)

; The worker of a job ends well, with what it read before the purge.
_PGE_Ends(Home, Key) {
	Stage := KLPFWorker.jobs[Key]["stage"]
	FileAppend("typed words", Stage, "UTF-8-RAW")
	Home.Spawns[Home.Spawns.Length].Done.Call(0, "", "")
	return PrefetchHome_Heard(Home) . " " . FSExists(Stage)
}

_PGE_ReadBefore(Home) {
	Snapshot := KLPF_PrefetchPath("typing", Home.Root), Generation := KLMaintenance.purge_generation
	try {
		AssertEqual(1, _PGE_Build(Home, "typing"))
		KLMaintenance.purge_generation += 2
		AssertEqual("canceled: 0", _PGE_Ends(Home, "typing"), "it is asked for again, not shown")
		AssertEqual(0, FSExists(Snapshot), "nor saved")
		AssertEqual("the history was deleted during the build", KLPF_LastCancelReason())
		AssertEqual(1, KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", []), 0, Home.Listen))
		KLMaintenance.purge_generation += 2
		AssertEqual("canceled: 0", _PGE_Ends(Home, "range:typing"))
		Query := Map("start_date", "", "end_date", "", "apps", [])
		for Key, Ask in Map("usage:typing", () => KLPF_RequestHotstringUsage(Home.Root, Query, Home.Listen), "studio:typing", () => KLPF_RequestStudio(Home.Root, Home.Listen)) {
			AssertEqual(1, Ask())
			KLMaintenance.purge_generation += 2
			AssertEqual("canceled: 0", _PGE_Ends(Home, Key), Key)
		}
		; The purge comes while the file is moved
		KLPFWorker.publish_fn := (From, To) => (KLMaintenance.purge_generation += 2, KLPF_MoveAtomic(From, To))
		AssertEqual(1, _PGE_Build(Home, "typing"))
		AssertEqual("canceled: 0", _PGE_Ends(Home, "typing"))
		AssertEqual(0, FSExists(Snapshot), "what was moved after it goes too")
		KLPFWorker.publish_fn := 0
		AssertEqual(1, _PGE_Build(Home, "typing"))
		AssertEqual("ok: 0", _PGE_Ends(Home, "typing"), "a read begun after it is shown")
		AssertEqual(1, FSExists(Snapshot))
	} finally {
		FSDelete(Snapshot)
		KLMaintenance.purge_generation := Generation
	}
}
Test("Purge: a read begun before it is neither shown nor saved (purge-edge-before)", PrefetchHome_Run.Bind(_PGE_ReadBefore))

_PGE_StopsWorkers(Home) {
	Partial := KLPF_PartialSnapshotPath("apps", Home.Root)
	try {
		_PGE_Build(Home, "typing"), _PGE_Build(Home, "apps")
		FileAppend("typed words", Partial)
		AssertEqual(1, KLPF_ForgetPurged(Home.Root))
		AssertEqual("0 2 0", KLPFWorker.jobs.Count . " " . Home.Kills . " " . FSExists(Partial), "both dashboards' workers are stopped")
		AssertEqual("canceled:|canceled:", PrefetchHome_Heard(Home))
		; A worker that does not stop may still write: its copy is removed once it is gone
		_PGE_Build(Home, "apps"), Home.Kill := false
		AssertEqual(0, KLPF_ForgetPurged(Home.Root), "a copy may come back")
		FileAppend("typed words", Partial)
		AssertEqual("0 1", KLPF_RetryPrivateStageCleanup() . " " . FSExists(Partial))
		Home.Kill := true
		AssertEqual("1 0", KLPF_RetryPrivateStageCleanup() . " " . FSExists(Partial))
		; The same for one that is saving the reader image
		KLPFWorker.settling[7] := {terminate: (*) => false}
		AssertEqual(0, KLPF_ForgetPurged(Home.Root))
		KLPFWorker.settling.Delete(7)
		AssertEqual(1, KLPF_RetryPrivateStageCleanup())
	} finally FSDelete(Partial)
}
Test("Purge: the workers stop before their copies are removed (purge-edge-workers)", PrefetchHome_Run.Bind(_PGE_StopsWorkers))
