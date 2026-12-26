; tests/unit/metrics/engine/journal/test_prefetch_cleanup.ahk

; ==============================================================================
; MODULE: Private Stage Cleanup Tests
; DESCRIPTION:
; Which of the files a dashboard worker leaves may go, how one that is held is
; tried again, and how a file replaces another without a gap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk





; ============================
; ============================
; ======= 1/ One stage =======
; ============================
; ============================

_PFK_Delete(Home) {
	Path := Home.Root . "stage"
	AssertEqual("1 1 1", KLPF_DeletePrivateStage("") . " " . KLPF_DeletePrivateStage(Path) . " " . _KLPF_DeleteRangeStage(Path), "what is not there is gone")
	FileAppend("x", Path)
	AssertEqual("1 0 0", _KLPF_DeleteRangeStage(Path) . " " . FSExists(Path) . " " . _KLPF_CLEANUP_DEBTS.Count)
	Answer := false
	Remove := (Asked) => (AssertEqual(Path, Asked), PrefetchHome_Answer(Answer))
	for Value in [false, "1", 2] {
		Answer := Value
		AssertEqual("0 1", KLPF_DeletePrivateStage(Path, Remove) . " " . _KLPF_CLEANUP_DEBTS.Count, "only a sure answer counts")
	}
	Answer := Error("held")
	AssertEqual("0 ERROR Private metrics stage deletion failed for '" . Path . "': held.", KLPF_DeletePrivateStage(Path, Remove) . " " . PrefetchHome_Logged(Home))
	AssertEqual("1 " . -KLPF_CLEANUP_RETRY_MS, Home.Retries.Length . " " . Home.Retries[1][2], "one later try for them all")
	Answer := true
	AssertEqual("1 0", KLPF_DeletePrivateStage(Path, Remove) . " " . _KLPF_CLEANUP_DEBTS.Count, "a file that went is owed no more")
}
Test("Stage cleanup: a held file is remembered and tried again (cleanup-delete)", PrefetchHome_Run.Bind(_PFK_Delete))

_PFK_Retry(Home) {
	Answers := Map("a", false, "b", false), Asked := ""
	Remove(Path) {
		Asked .= Path
		return PrefetchHome_Answer(Answers[Path])
	}
	KLPF_DeletePrivateStage("a", Remove), KLPF_DeletePrivateStage("b", Remove)
	First := Home.Retries[1][1], Asked := ""
	Answers["a"] := true
	AssertEqual("0 ab 1 1 2", First() . " " . Asked . " " . _KLPF_CLEANUP_DEBTS.Count . " " . _KLPF_CLEANUP_DEBTS.Has("b") . " " . Home.Retries.Length)
	Asked := ""
	AssertEqual("0 ", First() . " " . Asked, "an older try does nothing")
	Answers["b"] := Error("held")
	AssertEqual("0 1 3", Home.Retries[2][1].Call() . " " . _KLPF_CLEANUP_DEBTS.Count . " " . Home.Retries.Length)
	Renew(Path) {
		_KLPF_CLEANUP_DEBTS["b"] := Map("path", "b", "delete", Remove)
		return true
	}
	_KLPF_CLEANUP_DEBTS["b"]["delete"] := Renew
	AssertEqual("0 1", Home.Retries[3][1].Call() . " " . _KLPF_CLEANUP_DEBTS.Count, "a file owed anew meanwhile is still owed")
	Answers["b"] := true
	AssertEqual("1 0 0 4", KLPF_RetryPrivateStageCleanup() . " " . _KLPF_CLEANUP_DEBTS.Count . " " . IsObject(_KLPF_CLEANUP_TIMER) . " " . Home.Retries.Length, "nothing owed, no try to come")
	Stops := false
	KLPFWorker.jobs["apps"] := Map("generation", 1, "stage", "", "handle", {terminate: (*) => Stops}, "on_terminal", Home.Listen, "terminal_claimed", true, "cancel_retry_pending", true)
	KLPFWorker.jobs["typing"] := Map("generation", 2, "stage", "", "handle", 0, "on_terminal", Home.Listen)
	AssertEqual("0  5", KLPF_RetryPrivateStageCleanup() . " " . PrefetchHome_Heard(Home) . " " . Home.Retries.Length, "a worker that would not stop is asked again")
	Stops := true
	AssertEqual("1 canceled: 1", KLPF_RetryPrivateStageCleanup() . " " . PrefetchHome_Heard(Home) . " " . KLPFWorker.jobs.Count, "a job under way is left alone")
}
Test("Stage cleanup: a later try asks for what is still owed (cleanup-retry)", PrefetchHome_Run.Bind(_PFK_Retry))

_PFK_NoTimer(Home) {
	Previous := Critical("Off")
	try {
		for Answer in [false, Error("no")] {
			KLPFWorker.cleanup_schedule_fn := _PFK_Schedule.Bind(Answer)
			AssertEqual("0 0", _KLPF_ArmCleanupRetry() . " " . IsObject(_KLPF_CLEANUP_TIMER))
			AssertEqual("ERROR Could not schedule private metrics stage cleanup: " . (A_Index = 1 ? "cleanup retry scheduler refused the timer." : "no."), PrefetchHome_Logged(Home))
		}
		KLPFWorker.cleanup_schedule_fn := (*) => true
		Critical(50)
		AssertEqual("1 1 50", _KLPF_ArmCleanupRetry() . " " . _KLPF_ArmCleanupRetry() . " " . A_IsCritical)
		KLPF_DeletePrivateStage("a", (*) => false), KLPF_DeletePrivateStage("a", (*) => true), KLPF_RetryPrivateStageCleanup()
		AssertEqual(50, A_IsCritical, "a caller stays as interruptible as it was")
	} finally Critical(Previous)
}
_PFK_Schedule(Answer, *) => PrefetchHome_Answer(Answer)
Test("Stage cleanup: a try that cannot be scheduled is told (cleanup-no-timer)", PrefetchHome_Run.Bind(_PFK_NoTimer))





; ==============================
; ==============================
; ======= 2/ Left behind =======
; ==============================
; ==============================

; The names of a folder's entries that are still there, of those given.
_PFK_Left(Folder, Names) {
	Text := ""
	for Name in Names
		Text .= FileExist(Folder . Name) ? A_Index . " " : ""
	return RTrim(Text)
}

_PFK_Reaped(Home) {
	Reap(Fn, Names) {
		for Name in Names
			FileAppend("x", Home.Root . Name)
		AssertEqual(1, Fn(RTrim(Home.Root, "\")))
		Left := _PFK_Left(Home.Root, Names)
		for Name in Names
			if FileExist(Home.Root . Name)
				FileDelete(Home.Root . Name)
		return Left
	}
	Range := RegExReplace(_PFK_StageName(Home, "range"), "typing\.stage\..*$"), Owner := KLPFWorker.owner_id, Self := KLPFWorker.process_id
	Dead := 0xFFFFFFFF, Guid := "0A1B2C3D-0000-1111-2222-333344445555"
	Tail := ".stage." . Dead . "." . Guid . ".7.json"
	AssertEqual("5 6 7 8 9 10 11", Reap(KLPF_ReapOrphanRangeStages, [Range . "typing" . Tail, Range . "apps" . Tail, Range . "usage" . Tail, Range . "typing.stage." . Guid . ".7.json",
		Range . "typing.stage." . Self . "." . Owner . ".7.json", Range . "typing.stage." . Self . "." . Guid . ".7.json", Range . "other" . Tail, Range . "typing.stage.4294967296." . Guid . ".7.json",
		Range . "typing.stage.0." . Guid . ".7.json", Range . "usage.stage." . Guid . ".7.json", Range . "typing" . Tail . ".json"]), "only a dead worker's stage goes")
	Base := RegExReplace(KLPF_PrefetchPath("typing", Home.Root), "^.*\\"), Older := StrReplace(Base, "_v3_", "_")
	Tail := ".stage." . Dead . "." . Guid . ".7"
	AssertEqual("7 8 9 10 11 12", Reap(KLPF_ReapOrphanPrefetchStages, [Base . Tail, Older . Tail, StrReplace(Base, "typing", "apps") . Tail, Base . Tail . ".request", Base . Tail . ".12-3.tmp", Base . Tail . ".request.12-3.tmp",
		Base . ".stage." . Self . "." . Guid . ".7", Base . ".stage.4294967296." . Guid . ".7", Base . ".stage." . Dead . ".x.7", Base . Tail . ".other", Base . ".stage." . Dead . "." . Guid . ".0", StrReplace(Base, "typing", "other") . Tail]))
}
; The file name a request of this kind stages.
_PFK_StageName(Home, Kind) {
	AssertEqual(1, KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", [])))
	Name := RegExReplace(KLPFWorker.jobs[Kind . ":typing"]["stage"], "^.*\\")
	KLPF_CancelAll()
	return Name
}
Test("Stage cleanup: a dead worker's files are removed, a live one's kept (cleanup-reaped)", PrefetchHome_Run.Bind(_PFK_Reaped))

_PFK_Mounts(Home) {
	Range := RegExReplace(_PFK_StageName(Home, "range"), "typing\.stage\..*$")
	Dead := 0xFFFFFFFF, Guid := "0A1B2C3D-0000-1111-2222-333344445555", Self := KLPFWorker.process_id
	Names := [Range . "typing.stage." . Dead . "." . Guid . ".7.json.mount", Range . "usage.stage." . Dead . "." . Guid . ".7.json.mount", Range . "typing.stage." . Self . "." . Guid . ".7.json.mount",
		Range . "typing.stage.4294967296." . Guid . ".7.json.mount", Range . "typing.stage." . Dead . ".x.7.json.mount"]
	for Name in Names
		DirCreate(Home.Root . Name)
	FileAppend("x", Home.Root . Names[1] . "\range.json")
	AssertEqual("1 3 4 5 0", KLPF_ReapOrphanRangeMounts(RTrim(Home.Root, "\")) . " " . _PFK_Left(Home.Root, Names) . " " . _KLPF_CLEANUP_DEBTS.Count)
	Folder := Home.Root . Names[3], File := Folder . "\range.json"
	FileAppend("x", File)
	Guard := FSOpenExclusiveGuard(File)
	try AssertEqual("0 1", _KLPF_DeleteRangeMount(Folder, File) . " " . (DirExist(Folder) ? 1 : 0))
	finally FSCloseExclusiveGuard(Guard)
	AssertEqual("1 0 1", _KLPF_DeleteRangeMount(Folder, File) . " " . (DirExist(Folder) ? 1 : 0) . " " . _KLPF_DeleteRangeMount(Folder, File))
	FileAppend("x", Home.Root . Names[4] . "\mine")
	AssertTrue(ReaderLedger_Refusal(() => _KLPF_DeleteRangeMount(Home.Root . Names[4], Home.Root . Names[4] . "\range.json")) != "")
	AssertEqual("x", FileRead(Home.Root . Names[4] . "\mine"), "a file it did not put there stays")
	AssertEqual(1, KLPF_InitializeCleanup())
}
Test("Stage cleanup: a dead worker's folder goes with its one file (cleanup-mounts)", PrefetchHome_Run.Bind(_PFK_Mounts))





; ==============================
; ==============================
; ======= 3/ Replacement =======
; ==============================
; ==============================

_PFK_Replace(Home) {
	Path := Home.Root . "blob.json"
	AssertEqual("1 é", KLPF_WriteAtomic(Path, "é") . " " . FileRead(Path, "UTF-8-RAW"))
	AssertEqual("1 2", KLPF_WriteAtomic(Path, "new") . " " . FileGetSize(Path) - 1, "without a mark at its start")
	Guard := FSOpenExclusiveGuard(Path)
	try AssertEqual(0, KLPF_WriteAtomic(Path, "never"))
	finally FSCloseExclusiveGuard(Guard)
	Count := 0
	loop files Path . "*"
		Count += 1
	AssertEqual("new 1", FileRead(Path) . " " . Count, "a refused file leaves the last one and no other")
	AssertEqual(0, KLPF_WriteAtomic(Home.Root . "none\blob.json", "x"))
	FileAppend("a", Home.Root . "a"), FileAppend("b", Home.Root . "b")
	AssertEqual("0 1 a 0", KLPF_MoveAtomic(Home.Root . "a", Home.Root . "b", 8) . " " . KLPF_MoveAtomic(Home.Root . "a", Home.Root . "b") . " " . FileRead(Home.Root . "b") . " " . (FileExist(Home.Root . "a") ? 1 : 0))
	AssertEqual(0, KLPF_MoveAtomic(Home.Root . "a", Home.Root . "b"))
}
Test("Stage cleanup: a file replaces another whole or not at all (cleanup-replace)", PrefetchHome_Run.Bind(_PFK_Replace))

_PFK_StaleTemps(Home) {
	Path := Home.Root . "blob.json", Dead := 0xFFFFFFF0
	Names := ["blob.json." . Dead . "-1.tmp", "blob.json." . Dead . "-2.tmp", "blob.json." . A_ScriptHwnd . "-1.tmp", "blob.json.mine.tmp", "other.json." . Dead . "-1.tmp"]
	for Name in Names {
		FileAppend("x", Home.Root . Name)
		if A_Index != 2
			FileSetTime("20200101000000", Home.Root . Name, "M")
	}
	_KLPF_ReapStaleTemps(Path, 60000)
	AssertEqual("2 3 4 5", _PFK_Left(Home.Root, Names), "only an old one of a dead writer goes")
	_KLPF_ReapStaleTemps(Path, 0)
	AssertEqual("3 4 5", _PFK_Left(Home.Root, Names))
	_KLPF_ReapStaleTemps("", 0), _KLPF_ReapStaleTemps("name", 0), _KLPF_ReapStaleTemps(Home.Root, 0)
	AssertEqual("3 4 5", _PFK_Left(Home.Root, Names))
}
Test("Stage cleanup: an unfinished file of a dead writer is removed (cleanup-stale-temps)", PrefetchHome_Run.Bind(_PFK_StaleTemps))

_PFK_Paths(Home) {
	global _SharedDir
	Digest := StrReplace(Format("{:064}", 0), "0", "a")
	Path(Which, Folder, Hash := unset) => RegExReplace(KLPF_PrefetchPath(Which, Folder, Hash?), "^.*_v3_")
	AssertEqual(Digest . "_typing.json " . Digest . "_apps.json", Path("typing", "C:\m", (*) => Digest) . " " . Path("apps", "C:\m", (*) => Digest))
	AssertEqual(1, InStr(KLPF_PrefetchPath("typing", "C:\m"), A_Temp . "\"))
	Seen := ""
	Path("typing", "C:/M", (Text) => (Seen := Text, Digest))
	AssertEqual("C:\M\", Seen, "one folder has one name, its letters kept")
	AssertTrue(Path("typing", "C:\m") !== Path("typing", "C:\M"))
	AssertEqual("ValueError: Metrics prefetch requires an absolute store directory.", ReaderLedger_Refusal(() => KLPF_PrefetchPath("typing", "relative")))
	for Hash in ["", 5, Digest . "a", StrReplace(Digest, "a", "g")]
		AssertEqual("Error: Metrics prefetch store hashing failed.", ReaderLedger_Refusal(KLPF_PrefetchPath.Bind("typing", "C:\m", _PFK_Hash.Bind(Hash))))
	One := KLPF_NewOwnerId()
	AssertTrue(RegExMatch(One, "^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$") && One != KLPF_NewOwnerId(), One)
	AssertEqual("0 0", KLPF_WorkerFlagIndex() . " " . KLPF_IsWorkerInvocation(), "this process is no worker")
	Saved := _SharedDir
	try {
		_SharedDir := Home.Root . "shared"
		AssertEqual(_SharedDir . "\ui\metrics_apps\", KLPF_AssetsDir("apps"), "a missing folder is still named")
	} finally _SharedDir := Saved
	AssertTrue(FileExist(KLPF_AssetsDir("typing") . "index.html") != "")
}
_PFK_Hash(Answer, *) => Answer
Test("Stage cleanup: each store and dashboard has its own files (cleanup-paths)", PrefetchHome_Run.Bind(_PFK_Paths))
