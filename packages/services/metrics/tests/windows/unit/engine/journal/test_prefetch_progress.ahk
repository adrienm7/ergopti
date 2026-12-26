; tests/unit/metrics/engine/journal/test_prefetch_progress.ahk

; ==============================================================================
; MODULE: Rebuild Progress Tests
; DESCRIPTION:
; What a page shows while the history is read again: the bar, the time left and
; the newest days first, and how often each may be written.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_PFR_Info(Changes*) {
	Info := Map("final", false, "total_bytes", 10000000, "done_bytes", 4000000, "run_bytes", 2000000, "elapsed_ms", 4000, "oldest_complete", "")
	loop Changes.Length // 2
		Info[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Info
}

_PFR_Progress() {
	Shown(Changes*) {
		Progress := KLPF_RebuildProgress(_PFR_Info(Changes*))
		return Progress["state"] . " " . Progress["percent"] . " " . Progress["eta_s"] . " " . Progress["oldest_complete"] . Progress.Count
	}
	AssertEqual("running 40 12 4", Shown())
	AssertEqual("running 40 12 2026-03-014", Shown("oldest_complete", "2026-03-01"))
	AssertEqual("finalizing 40 -1 4", Shown("final", true))
	AssertEqual("running 99 0 4", Shown("done_bytes", 9999999), "never 100 before the end")
	AssertEqual("finalizing 100 -1 4", Shown("done_bytes", 12000000, "final", true), "nor more after it")
	AssertEqual("running 100 -1 4", Shown("total_bytes", 0, "done_bytes", 0, "run_bytes", 0), "nothing to read is all read")
	AssertEqual("running 100 -1 4", Shown("total_bytes", 1, "done_bytes", 1, "run_bytes", 1))
	AssertEqual("running 40 -1 4", Shown("run_bytes", 1048575))
	AssertEqual("running 40 23 4", Shown("run_bytes", 1048576))
	AssertEqual("running 40 -1 4", Shown("elapsed_ms", 0))
	AssertEqual("running 40 0 4", Shown("elapsed_ms", 1))
	Info := _PFR_Info()
	Info.Delete("oldest_complete")
	AssertEqual("", KLPF_RebuildProgress(Info)["oldest_complete"])
}
Test("Rebuild progress: the bar and the time left (rebuild-bar)", _PFR_Progress)

_PFR_Paths(Home) {
	Typing := KLPF_PrefetchPath("typing", Home.Root)
	AssertEqual(StrReplace(Typing, "_typing.json", "_rebuild.json"), KLPF_RebuildProgressPath(Home.Root))
	AssertEqual(Typing . ".partial " . KLPF_PrefetchPath("apps", Home.Root) . ".partial", KLPF_PartialSnapshotPath("typing", Home.Root) . " " . KLPF_PartialSnapshotPath("apps", Home.Root))
}
Test("Rebuild progress: the files a page watches (rebuild-paths)", PrefetchHome_Run.Bind(_PFR_Paths))

_PFR_Bar(Home) {
	Now := 5000
	Publisher := KLPFRebuildPublisher(Home.Root, () => Now), Path := KLPF_RebuildProgressPath(Home.Root)
	AssertEqual("1 0", Publisher.Retire() . " " . (FileExist(Path) ? 1 : 0), "nothing written, nothing to remove")
	AssertEqual(1, Publisher.PublishProgress(_PFR_Info()))
	AssertEqual('{"eta_s":12,"oldest_complete":"","percent":40,"pid":' . KLPFWorker.process_id . ',"state":"running"}', FileRead(Path, "UTF-8"))
	Now += 999
	AssertEqual("0 40", Publisher.PublishProgress(_PFR_Info("done_bytes", 5000000)) . " " . JsonParse(FileRead(Path))["percent"], "at most once a second")
	Now += 1
	AssertEqual("1 50", Publisher.PublishProgress(_PFR_Info("done_bytes", 5000000)) . " " . JsonParse(FileRead(Path))["percent"])
	AssertEqual("1 finalizing", Publisher.PublishProgress(_PFR_Info("final", true)) . " " . JsonParse(FileRead(Path))["state"], "the end is told at once")
	Now += 1000
	Guard := FSOpenExclusiveGuard(Path)
	try AssertEqual("0 0", Publisher.PublishProgress(_PFR_Info()) . " " . Publisher.Retire())
	finally FSCloseExclusiveGuard(Guard)
	AssertEqual("1 running", Publisher.PublishProgress(_PFR_Info()) . " " . JsonParse(FileRead(Path))["state"], "a refused write is tried at the next report")
	AssertEqual("1 0", Publisher.Retire() . " " . (FileExist(Path) ? 1 : 0))
	Fresh := KLPFRebuildPublisher(Home.Root)
	Tick := A_TickCount
	Fresh.PublishProgress(_PFR_Info())
	AssertTrue(Fresh.last_progress >= Tick && Fresh.last_progress <= A_TickCount, "its clock is the computer's")
	AssertEqual(1, Fresh.Retire())
}
Test("Rebuild progress: the bar moves once a second (rebuild-bar-written)", PrefetchHome_Run.Bind(_PFR_Bar))

; What a partial file of a dashboard says: its days, "none" without the file.
_PFR_Partial(Home, Which) {
	Path := KLPF_PartialSnapshotPath(Which, Home.Root)
	if !FileExist(Path)
		return "none"
	Json := JsonParse(FileRead(Path, "UTF-8"))
	return Json["_partial"]["oldest"] . ">" . Json["_partial"]["newest"] . ":" . Json["metrics_manifest"].Count . (Json.Has("_prefetch_data") ? "p" : "") . (Json.Has("user_categories") ? "c" : "")
}

_PFR_Newest(Home) {
	Db := ReaderStore_Open(), Now := 5000, Step := 0
	try {
		KLR_LoadSchema(Db)
		ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", 3)
		Clock() => (Now += Step)
		Publisher := KLPFRebuildPublisher(Home.Root, Clock)
		Report(Oldest, Final := false) => _PFR_Info("db", Db, "oldest_complete", Oldest, "newest_complete", "2026-03-04", "final", Final)
		Both() => _PFR_Partial(Home, "typing") . " " . _PFR_Partial(Home, "apps")
		AssertEqual("0 none none", Publisher.PublishPartial(Report("")) . " " . Both(), "no day is whole yet")
		AssertEqual("1 2026-03-04>2026-03-04:1p 2026-03-04>2026-03-04:1c", Publisher.PublishPartial(Report("2026-03-04")) . " " . Both())
		Now += 100000
		AssertEqual("0", Publisher.PublishPartial(Report("2026-03-04")), "without a new day nothing is written")
		Now := Publisher.last_partial + 9999
		AssertEqual(0, Publisher.PublishPartial(Report("2026-03-03")), "ten seconds apart at least")
		Now += 1
		Step := 4000
		AssertEqual("1 4000 2026-03-03>2026-03-04:1p", Publisher.PublishPartial(Report("2026-03-03")) . " " . Publisher.partial_cost . " " . _PFR_Partial(Home, "typing"))
		Step := 0, Now := Publisher.last_partial + 15999
		AssertEqual(0, Publisher.PublishPartial(Report("2026-03-02")), "a slow one is written less often")
		Now += 1
		AssertEqual(1, Publisher.PublishPartial(Report("2026-03-02")))
		Now += 100000
		Publisher.Call(Report("2026-03-01", true)), Bare := _PFR_Info("oldest_complete", "2026-03-01")
		Publisher.last_progress := 0, Publisher.Call(Bare)
		AssertEqual("2026-03-02>2026-03-04:1p 2026-03-01", _PFR_Partial(Home, "typing") . " " . JsonParse(FileRead(KLPF_RebuildProgressPath(Home.Root)))["oldest_complete"], "the end shows the whole read instead")
		Path := KLPF_PartialSnapshotPath("apps", Home.Root), Guard := FSOpenExclusiveGuard(Path)
		try AssertEqual("0 2026-03-02 0 none", Publisher.PublishPartial(Report("2026-03-01")) . " " . Publisher.published_oldest . " " . Publisher.Retire() . " " . _PFR_Partial(Home, "typing"))
		finally FSCloseExclusiveGuard(Guard)
		Publisher.Call(Report("2026-03-01"))
		AssertEqual("2026-03-01>2026-03-04:1p 2026-03-01>2026-03-04:1c 1 none none 0", Both() . " " . Publisher.Retire() . " " . Both() . " " . (FileExist(KLPF_RebuildProgressPath(Home.Root)) ? 1 : 0))
	} finally SQLite_Close(Db)
}
Test("Rebuild progress: the newest days are shown first (rebuild-newest)", PrefetchHome_Run.Bind(_PFR_Newest))
